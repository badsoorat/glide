"""Hands-free: an always-open microphone that costs nothing and keeps your
voice on this Mac.

The app streams the microphone (24 kHz PCM16) to the brain while hands-free is
on, the same way it does for Live mode. Here:

1. An energy VAD cuts the stream into utterances (pure Python, on this Mac).
2. Each utterance is transcribed by a speech model the brain runs on this Mac
   (Parakeet, Canary, Whisper) or the loopback Whisper server. A hosted
   speech service is never used: hands-free refuses to start without a local one.
3. The transcript must start with the wake word, "Glide" ("Hey Glide",
   "OK Glide" too). Anything else is dropped at once: not planned, not logged,
   not sent anywhere. Saying only "Glide" opens a short window in which the
   next sentence counts without the wake word.
4. What follows the wake word becomes a task, exactly like push to talk:
   that text and a screenshot go to the model you picked (your Claude plan in
   Glide). "Glide, stop" stops like Esc twice.

So a conversation with someone else in the room never leaves the Mac.
"""

from __future__ import annotations

import asyncio
import re
import time
from contextlib import suppress
from typing import Awaitable, Callable

from .utterance import clean_transcript, heard_speech, is_stop
from .vad import EnergyVAD

RATE = 24000
WAKE_WORDS = ("glide", "glyde", "glied", "glyd")  # what on-device models write for "Glide"
FOLLOW_UP_S = 8.0  # after a bare "Glide", the next sentence needs no wake word
MAX_PENDING = 3  # utterances waiting for speech-to-text; older ones are dropped

_WAKE = re.compile(
    r"^\W*(?:(?:hey|hay|he|hi|ok|okay|o\.k\.)\W+)?(?:" + "|".join(WAKE_WORDS) + r")\b[\W_]*(.*)$",
    re.IGNORECASE | re.DOTALL,
)


def match_wake(text: str, armed: bool = False) -> str | None:
    """The request after the wake word: "" for the wake word alone, None when
    the sentence is not for Glide. `armed`: a bare wake word came just before,
    so the whole sentence is the request."""
    t = clean_transcript(text)
    if not t:
        return None
    m = _WAKE.match(t)
    if m:
        return m.group(1).strip(" ,.!?;:")
    return t if armed else None


class HandsFree:
    """Turns an open microphone into Glide requests, on this Mac.

    `transcribe(pcm, rate) -> str` must be a local speech model. `on_request`
    gets the text after the wake word; `on_stop` runs for "Glide, stop";
    `on_wake` (optional) for a bare "Glide", so the app can show it heard."""

    name = "handsfree"
    max_fps = 1

    def __init__(
        self,
        transcribe: Callable[[bytes, int], Awaitable[str]],
        on_request: Callable[[str], Awaitable[None]],
        on_stop: Callable[[], Awaitable[None]],
        on_wake: Callable[[], Awaitable[None]] | None = None,
        *,
        clock: Callable[[], float] = time.monotonic,
        vad: EnergyVAD | None = None,
    ):
        self.transcribe = transcribe
        self.on_request = on_request
        self.on_stop = on_stop
        self.on_wake = on_wake
        self.clock = clock
        self.vad = vad or EnergyVAD(rate=RATE)
        self.armed_until = 0.0
        self.queue: asyncio.Queue[bytes] = asyncio.Queue()
        self.worker: asyncio.Task | None = None
        self.heard = 0  # utterances transcribed
        self.ignored = 0  # utterances without the wake word (dropped)
        self.closed = False

    @property
    def backend(self):  # the session reports `backend.name` like a Live backend
        return self

    async def start(self) -> None:
        self.worker = asyncio.create_task(self._run())

    def feed_audio(self, pcm: bytes) -> None:
        if self.closed:
            return
        for ev in self.vad.feed(pcm, emit_speech=False):
            if ev.kind == "end" and heard_speech(ev.pcm, RATE):
                while self.queue.qsize() >= MAX_PENDING:
                    with suppress(asyncio.QueueEmpty):
                        self.queue.get_nowait()  # fell behind: the oldest is dropped
                self.queue.put_nowait(ev.pcm)

    async def _run(self) -> None:
        while not self.closed:
            pcm = await self.queue.get()
            try:
                await self.handle(pcm)
            except asyncio.CancelledError:
                raise
            except Exception as exc:  # one bad utterance never ends hands-free
                print(f"hands-free: {type(exc).__name__}", flush=True)

    async def handle(self, pcm: bytes) -> None:
        text = await self.transcribe(pcm, RATE)
        self.heard += 1
        armed = self.clock() < self.armed_until
        request = match_wake(text, armed)
        if request is None:
            self.ignored += 1  # not for Glide: dropped here, nothing kept or sent
            return
        self.armed_until = 0.0
        if not request:
            self.armed_until = self.clock() + FOLLOW_UP_S
            if self.on_wake:
                await self.on_wake()
            return
        if is_stop(request):
            await self.on_stop()
            return
        await self.on_request(request)

    def cancel_tools(self) -> list:
        return []  # hands-free has no tools of its own: its requests are ordinary tasks

    async def close(self) -> None:
        self.closed = True
        if self.worker:
            self.worker.cancel()
            with suppress(asyncio.CancelledError, Exception):
                await self.worker
