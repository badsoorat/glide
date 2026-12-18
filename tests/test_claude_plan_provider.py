"""`claude-plan:` provider (personal build): the user's own Claude Code CLI.

Never runs the real Claude Code CLI or a model: tests/claude_stub.py stands in
for `claude -p` as a real child process speaking stream-json over stdio.
"""

import asyncio
import json
import os
import stat
import sys
from pathlib import Path

import pytest

from freefall.cli import _key_vendor
from freefall.config import Config
from freefall.providers import claude_plan, get_provider
from freefall.providers.base import Message, ProviderError
from freefall.types import Frame

STUB = Path(__file__).with_name("claude_stub.py")
MSGS = [Message("system", "SYSTEM PROMPT"), Message("user", "Task: open a new Safari tab")]
FRAME = Frame(b"\xff\xd8jpeg", 64, 40, 0.0)
posix_only = pytest.mark.skipif(sys.platform == "win32", reason="the stub runs by shebang")


def _stub(tmp_path: Path) -> str:
    exe = tmp_path / "claude"
    # A shell wrapper: the Python path may hold spaces, which a shebang cannot.
    exe.write_text(f'#!/bin/sh\nexec "{sys.executable}" "{STUB}" "$@"\n')
    exe.chmod(exe.stat().st_mode | stat.S_IXUSR)
    return str(exe)


def _provider(tmp_path: Path, mode: str = "ok", **kw) -> tuple[claude_plan.ClaudePlanProvider, Path]:
    log = tmp_path / "log.jsonl"
    env = {"PATH": os.environ.get("PATH", ""), "CLAUDE_STUB_MODE": mode, "CLAUDE_STUB_LOG": str(log)}
    p = claude_plan.ClaudePlanProvider(
        kw.pop("model", ""), claude_bin=_stub(tmp_path), workdir=str(tmp_path / "work"), env=env, **kw
    )
    return p, log


async def _collect(p, msgs=MSGS, images=(FRAME,)) -> str:
    out = []
    async for d in p.stream(msgs, images=images):
        out.append(d)
    return "".join(out)


def _run(coro):
    async def go():
        try:
            return await coro
        finally:
            await claude_plan.close_all()

    return asyncio.run(go())


def _log(log: Path) -> list[dict]:
    return [json.loads(x) for x in log.read_text().splitlines()] if log.exists() else []


def test_registry_and_no_key_needed():
    p = get_provider("claude-plan:", Config())
    assert isinstance(p, claude_plan.ClaudePlanProvider)
    assert p.name == "claude-plan:haiku"
    assert get_provider("claude-code:sonnet", Config()).name == "claude-plan:sonnet"
    assert _key_vendor("claude-plan:") is None
    assert _key_vendor("claude-plan:sonnet") is None
    # The API-key adapter keeps its own meaning.
    assert _key_vendor("claude:claude-haiku-5-5") == "anthropic"


def test_launch_is_locked_down():
    argv = claude_plan.launch_argv("/x/claude", "haiku", "SYS", "low")
    assert argv[:4] == ["/x/claude", "-p", "--model", "haiku"]
    for flag in ("--strict-mcp-config", "--disable-slash-commands", "--no-session-persistence"):
        assert flag in argv
    assert argv[argv.index("--tools") + 1] == ""
    assert argv[argv.index("--setting-sources") + 1] == ""
    assert argv[argv.index("--system-prompt") + 1] == "SYS"
    assert argv[argv.index("--effort") + 1] == "low"
    assert "--effort" not in claude_plan.launch_argv("/x/claude", "haiku", "SYS", "")


def test_child_env_has_no_keys():
    env = {
        "HOME": "/Users/x",
        "PATH": "/usr/bin",
        "ANTHROPIC_API_KEY": "sk-ant-secret",
        "CLAUDE_CODE_OAUTH_TOKEN": "tok",
        "OPENAI_API_KEY": "sk-x",
        "CLAUDE_CONFIG_DIR": "/Users/x/.claude-other",
    }
    out = claude_plan.child_env("/usr/bin/true", env, Path("/Users/x"))
    assert "ANTHROPIC_API_KEY" not in out and "OPENAI_API_KEY" not in out
    assert "CLAUDE_CODE_OAUTH_TOKEN" not in out
    assert out["CLAUDE_CONFIG_DIR"] == "/Users/x/.claude-other"
    assert out["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1"


def test_build_input_puts_images_first():
    system, blocks = claude_plan.build_input(MSGS, [FRAME])
    assert system == "SYSTEM PROMPT"
    assert blocks[0]["type"] == "image" and blocks[0]["source"]["media_type"] == "image/jpeg"
    assert blocks[-1] == {"type": "text", "text": "Task: open a new Safari tab"}


def test_missing_cli_says_how_to_install():
    p = claude_plan.ClaudePlanProvider("", claude_bin=None)

    async def go():
        async for _ in p.stream(MSGS):
            pass

    with pytest.raises(ProviderError, match="Claude Code CLI not found"):
        _run(go())


@posix_only
def test_streams_lines_and_sends_screen(tmp_path):
    p, log = _provider(tmp_path)
    text = _run(_collect(p))
    assert text == 'click 412 230\npress cmd+t\ndone "opened"'
    assert p.timing.input_tokens == 1234 and p.timing.output_tokens == 12
    assert p.timing.first_token_at is not None
    entries = _log(log)
    starts = [e for e in entries if "start" in e]
    sent = [e["message"] for e in entries if "message" in e]
    assert starts[0]["start"][starts[0]["start"].index("--system-prompt") + 1] == "SYSTEM PROMPT"
    assert not starts[0]["env_key"]  # the env given was used, no API key in it
    content = sent[0]["message"]["content"]
    assert content[0]["type"] == "image" and content[-1]["text"].startswith("Task:")


@posix_only
def test_next_turn_uses_the_spare_started_in_advance(tmp_path):
    p, log = _provider(tmp_path)

    async def two():
        await _collect(p)
        assert len(claude_plan._SPARES) == 1  # started while turn 1 ran
        spare = next(iter(claude_plan._SPARES.values()))
        await _collect(p)
        new = next(iter(claude_plan._SPARES.values()))
        return spare, new

    spare, new = _run(two())
    # Turn 2 took the spare (it served a turn and was closed) and left a new one.
    assert spare is not new and spare.proc.returncode is not None
    assert len([e for e in _log(log) if "message" in e]) == 2


@posix_only
@pytest.mark.parametrize("mode,match", [("tools", "tools"), ("mcp", "MCP"), ("apikey", "API key")])
def test_refuses_a_cli_that_is_not_locked_down(tmp_path, mode, match):
    p, _ = _provider(tmp_path, mode)
    with pytest.raises(ProviderError, match=match):
        _run(_collect(p))


@posix_only
def test_tool_use_stops_the_step(tmp_path):
    p, _ = _provider(tmp_path, "tool_use")
    with pytest.raises(ProviderError, match="tool"):
        _run(_collect(p))


@posix_only
def test_plan_limit_is_plain(tmp_path):
    p, _ = _provider(tmp_path, "limit")
    with pytest.raises(ProviderError, match="Claude plan limit"):
        _run(_collect(p))


@posix_only
def test_cli_that_dies_is_reported(tmp_path):
    p, _ = _provider(tmp_path, "die")
    with pytest.raises(ProviderError, match="stopped mid-turn"):
        _run(_collect(p))


@posix_only
def test_turn_timeout(tmp_path):
    p, _ = _provider(tmp_path, "silent", turn_timeout_s=0.5)
    with pytest.raises(ProviderError, match="took longer"):
        _run(_collect(p))
