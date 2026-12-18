"""Hands-free (Glide's free Live): wake word + speech-to-text on this Mac.

Never a model, never a microphone: synthetic PCM and a fake transcriber."""

import array
import asyncio
import math
from unittest.mock import AsyncMock

import pytest
from test_live import local_session

from freefall.audio import handsfree
from freefall.audio.handsfree import HandsFree, match_wake
from freefall.server.session import LiveStartError

RATE = 24000


def tone(ms: int, amp: int = 9000) -> bytes:
    n = RATE * ms // 1000
    return array.array("h", (int(amp * math.sin(2 * math.pi * 220 * i / RATE)) for i in range(n))).tobytes()


def silence(ms: int) -> bytes:
    return bytes(RATE * ms // 1000 * 2)


def utterance() -> bytes:
    return silence(300) + tone(600) + silence(900)


@pytest.mark.parametrize(
    "text,armed,want",
    [
        ("Glide, open Safari.", False, "open Safari"),
        ("hey Glide open a new tab", False, "open a new tab"),
        ("He glide, scroll down.", False, "scroll down"),  # how Whisper hears "Hey Glide"
        ("OK glide. Scroll down!", False, "Scroll down"),
        ("Glyde search for flights", False, "search for flights"),
        ("Glide.", False, ""),
        ("open Safari", False, None),
        ("I think we should glide over this", False, None),  # the word, not at the start
        ("open Safari", True, "open Safari"),  # right after a bare "Glide"
        ("[BLANK_AUDIO]", True, None),
        ("Gliders are fun", False, None),
    ],
)
def test_wake_word(text, armed, want):
    assert match_wake(text, armed) == want


@pytest.mark.parametrize(
    "text,want",
    [
        ("Jarvis, open Mail", "open Mail"),
        ("hey jarvis scroll down", "scroll down"),
        ("Jarvas, open Mail", "open Mail"),  # one letter off: a speech-model slip
        ("Jervis open Mail", None),  # the first two letters must match
        ("Glide, open Mail", None),  # the default no longer counts
        ("open Mail", None),
    ],
)
def test_a_custom_wake_word(text, want):
    assert match_wake(text, False, "jarvis") == want


def test_near_misses_of_glide():
    assert match_wake("Glyde, open Notes") == "open Notes"
    assert match_wake("Guide me through this") is None  # gu is not gl
    assert match_wake("Glider pilots fly") == "pilots fly"  # one letter off: counts (rare in speech)


@pytest.mark.parametrize("word,want", [("Jarvis", "jarvis"), (" Nova ", "nova"), ("", "glide"), ("two words", "glide"), ("x", "glide"), ("R2D2", "glide")])
def test_wake_word_is_cleaned(word, want):
    assert handsfree.clean_wake_word(word) == want


def _hf(texts, clock=None):
    said = list(texts)
    got = {"requests": [], "stops": 0, "wakes": 0}

    async def transcribe(pcm, rate):
        assert rate == RATE and pcm
        return said.pop(0)

    async def on_request(t):
        got["requests"].append(t)

    async def on_stop():
        got["stops"] += 1

    async def on_wake():
        got["wakes"] += 1

    kw = {"clock": clock} if clock else {}
    return HandsFree(transcribe, on_request, on_stop, on_wake, **kw), got


def test_only_wake_word_sentences_become_requests():
    async def run():
        hf, got = _hf(["we should get lunch", "Glide, open Safari", "Glide stop"])
        await hf.start()
        for _ in range(3):
            pcm = utterance()
            step = RATE * 2 * 40 // 1000  # the app sends 40 ms chunks
            for i in range(0, len(pcm), step):
                hf.feed_audio(pcm[i : i + step])
        for _ in range(50):
            if hf.heard == 3:
                break
            await asyncio.sleep(0.01)
        await hf.close()
        return hf, got

    hf, got = asyncio.run(run())
    assert got["requests"] == ["open Safari"]
    assert got["stops"] == 1
    assert hf.ignored == 1


def test_bare_wake_word_opens_a_short_window():
    now = [100.0]

    async def run():
        hf, got = _hf(["Glide", "open Notes", "open Mail"], clock=lambda: now[0])
        await hf.handle(b"x")  # "Glide"
        now[0] += 2
        await hf.handle(b"x")  # within the window: counts
        now[0] += 2
        await hf.handle(b"x")  # the window closed after one request
        return got

    got = asyncio.run(run())
    assert got["wakes"] == 1 and got["requests"] == ["open Notes"]


def test_the_window_expires():
    now = [0.0]

    async def run():
        hf, got = _hf(["Glide", "open Notes"], clock=lambda: now[0])
        await hf.handle(b"x")
        now[0] += handsfree.FOLLOW_UP_S + 1
        await hf.handle(b"x")
        return got

    assert asyncio.run(run())["requests"] == []


def test_silence_is_never_transcribed():
    async def run():
        hf, _ = _hf([])
        pcm, step = silence(3000), RATE * 2 * 40 // 1000
        for i in range(0, len(pcm), step):
            hf.feed_audio(pcm[i : i + step])
        return hf.queue.qsize()

    assert asyncio.run(run()) == 0


def test_session_refuses_hands_free_without_a_local_speech_model():
    async def run():
        s, _ = local_session()
        s.emit = AsyncMock()
        s.cfg.stt = "openai:gpt-4o-mini-transcribe"
        with pytest.raises(LiveStartError, match="speech model on this Mac"):
            await s.live_start("handsfree:glide")
        return s

    s = asyncio.run(run())
    assert s.live is None


def test_session_hands_free_turns_a_wake_sentence_into_a_task(monkeypatch):
    async def run():
        s, _ = local_session()
        s.emit = AsyncMock()
        s.cfg.stt = "whisper-local:base"  # a loopback server: the voice stays on this Mac

        class FakeSTT:
            async def transcribe(self, pcm, rate):
                return "Glide, open a new tab"

        monkeypatch.setattr("freefall.server.session.make_stt", lambda spec, cfg: FakeSTT())
        started = []

        async def start(text, user=False, **kw):
            started.append((text, user))

        s.start = start
        await s.live_start("handsfree:glide")
        assert isinstance(s.live, HandsFree) and s.live.wake == "glide"
        await s.live.handle(b"x")
        await s.live_stop()
        return s, started

    s, started = asyncio.run(run())
    assert started == [("open a new tab", True)]
    on = [c.kwargs for c in s.emit.await_args_list if c.args[0] == "live.state"]
    assert on[0]["on"] is True and on[0]["provider"] == "handsfree" and on[-1]["on"] is False


def test_session_takes_the_wake_word_from_the_spec(monkeypatch):
    async def run():
        s, _ = local_session()
        s.emit = AsyncMock()
        s.cfg.stt = "whisper-local:base"

        class FakeSTT:
            async def transcribe(self, pcm, rate):
                return "Jarvis, open Mail"

        monkeypatch.setattr("freefall.server.session.make_stt", lambda spec, cfg: FakeSTT())
        started = []

        async def start(text, user=False, **kw):
            started.append(text)

        s.start = start
        await s.live_start("handsfree:jarvis")
        wake = s.live.wake
        await s.live.handle(b"x")
        await s.live_stop()
        return wake, started

    assert asyncio.run(run()) == ("jarvis", ["open Mail"])
