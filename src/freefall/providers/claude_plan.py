"""Claude plan provider: plans through the user's own Claude Code CLI.

PERSONAL BUILD ONLY. This adapter was added for one person's own Mac. Anthropic
does not let third-party apps offer Claude plan sign-in or route requests
through Free, Pro, Max or Ultra plan credentials on behalf of their users
(code.claude.com/docs/en/legal-and-compliance), which is why upstream Freefall
leaves it out. Running your own, unmodified `claude -p` on your own plan draws
from that plan's limits. Do not ship or share a build with this provider.

`claude-plan:` (or `claude-plan:<model>`, e.g. `claude-plan:sonnet`) runs the
Claude Code CLI the user installed and signed in with (`claude auth login`), as
`claude -p` in stream-json mode. People with a Claude plan can then run
Freefall without an Anthropic API key.

What Freefall does and does not do here (same boundary as providers/chatgpt.py):

- It finds `claude` in the usual install folders, then absolute PATH folders,
  or takes an absolute `claude_bin` / FREEFALL_CLAUDE_BIN; the file and its
  folder must pass `trusted_executable`. It never installs or downloads it.
- It never reads, copies or forwards the Claude sign-in. It only runs the CLI,
  with a trimmed environment: no API keys (so the plan is used, never a key
  that happens to be set), no auto memory, an empty working folder.
- Claude Code runs locked down: no built-in tools (`--tools ""`), no MCP
  servers (`--strict-mcp-config` with none given), no settings files, so no
  hooks, plugins' hooks or permission rules from the user's setup
  (`--setting-sources ""`), no slash commands, no saved session. The CLI's
  first message must report no tools and no MCP servers, or the step stops
  (fail closed). Any tool use in the reply also stops the step.
- The reply is plain text: the brain's LineParser, safety gate and mode
  (dry-run, background, drive) handle it like every other text provider.

Speed: a fresh `claude -p` needs about two seconds before it can answer. Each
process serves one turn (the brain sends a full system prompt and context
every turn, so no history is wanted), and the next process is started as soon
as one is taken, so it is ready by the next turn. Spares are keyed by binary,
model, effort and system prompt; the prompt is stable within a session, so
only the very first turn waits for a start.
"""

from __future__ import annotations

import asyncio
import atexit
import json
import os
from pathlib import Path
from typing import Any, AsyncIterator, Sequence

from . import chatgpt
from .base import Frame, Message, ProviderError, StreamTiming, ToolSpec

DEFAULT_MODEL = "haiku"
SIGN_IN_HINT = "Run `claude auth login` in Terminal and sign in with your Claude account."
INSTALL_HINT = (
    "Claude Code CLI not found. Install it (https://code.claude.com/docs/en/setup), "
    "run `claude auth login`, then pick the Claude plan again."
)
LIMIT_WORDS = ("usage limit", "rate limit", "hit your limit", "limit reached", "out of extra usage")
STDOUT_LIMIT = 32 * 1024 * 1024  # stream-json lines carry whole messages

# Environment variables Claude Code may need besides chatgpt.child_env's:
# where it keeps its own settings and sign-in. Never a key.
_ENV_EXTRA = ("CLAUDE_CONFIG_DIR",)


# ------------------------------------------------------------------ finding the CLI
def find_claude(config: Any = None, env: dict[str, str] | None = None, home: Path | None = None) -> str | None:
    """Absolute path to the user's Claude Code CLI, or None. Looks only; never installs.
    Same search and trust rules as `chatgpt.find_codex`."""
    if chatgpt.ownership_issue():
        return None
    env = os.environ if env is None else env
    explicit = (getattr(config, "claude_bin", "") or env.get("FREEFALL_CLAUDE_BIN") or "").strip()
    if explicit:
        p = os.path.expanduser(explicit)
        return chatgpt.trusted_executable(p) if os.path.isabs(p) else None
    seen: set[str] = set()
    for folder in [*chatgpt._candidate_dirs(home or Path.home()), *chatgpt._path_dirs(env)]:
        if folder in seen or not chatgpt._safe_owner(Path(folder)):
            continue
        seen.add(folder)
        found = chatgpt.trusted_executable(os.path.join(folder, "claude"))
        if found:
            return found
    return None


def child_env(claude: str, env: dict[str, str] | None = None, home: Path | None = None) -> dict[str, str]:
    """A trimmed environment for Claude Code: no API keys or tokens, so it uses
    the plan sign-in it keeps itself; no auto memory; no auto-update."""
    env = os.environ if env is None else env
    out = chatgpt.child_env(claude, env, home)
    out.pop("CODEX_HOME", None)
    for k in _ENV_EXTRA:
        if env.get(k):
            out[k] = env[k]
    out["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1"
    out["DISABLE_AUTOUPDATER"] = "1"
    return out


def launch_argv(claude: str, model: str, system: str, effort: str = "") -> list[str]:
    """The locked-down `claude -p` command line for one planner turn."""
    argv = [
        claude,
        "-p",
        "--model",
        model,
        "--tools",
        "",
        "--strict-mcp-config",
        "--setting-sources",
        "",
        "--disable-slash-commands",
        "--no-session-persistence",
        "--system-prompt",
        system,
        "--input-format",
        "stream-json",
        "--output-format",
        "stream-json",
        "--include-partial-messages",
        "--verbose",
    ]
    if effort:
        argv += ["--effort", effort]
    return argv


def build_input(messages: Sequence[Message], images: Sequence[Frame]) -> tuple[str, list[dict]]:
    """(system prompt, content blocks of the one user message). Images go
    inline as base64, before the text, never to disk."""
    system = "\n\n".join(m.content for m in messages if m.role == "system" and m.content)
    convo = [m for m in messages if m.role != "system" and m.content]
    if len(convo) == 1:
        text = convo[0].content
    else:
        text = "\n\n".join(f"[{m.role}]\n{m.content}" for m in convo)
    blocks: list[dict] = [
        {"type": "image", "source": {"type": "base64", "media_type": f.mime, "data": f.b64()}} for f in images
    ]
    blocks.append({"type": "text", "text": text or "Look at the screen and choose the next commands."})
    return system, blocks


def check_init(msg: dict) -> None:
    """The CLI's own report of what it loaded. Anything to act with is refused."""
    tools = msg.get("tools")
    servers = msg.get("mcp_servers")
    if tools is None or servers is None:
        raise ProviderError("Claude Code did not say which tools it loaded, so Freefall will not use it")
    if tools:
        raise ProviderError(f"Claude Code started with tools ({', '.join(map(str, tools[:5]))}), so the step was stopped")
    if servers:
        raise ProviderError("Claude Code started with MCP servers, so the step was stopped")
    if msg.get("apiKeySource") not in (None, "none"):
        raise ProviderError("Claude Code picked up an API key instead of your plan sign-in, so the step was stopped")


def error_text(text: str) -> str:
    """Claude Code's error result in plain words, with a next step when we know one."""
    t = (text or "unknown error").strip()[:300]
    low = t.lower()
    if any(w in low for w in LIMIT_WORDS):
        return f"Claude plan limit: {t} Wait for the limit to reset or pick another model."
    if "login" in low or "log in" in low or "authenticat" in low or "oauth" in low:
        return f"Claude Code is not signed in ({t}). {SIGN_IN_HINT}"
    return f"Claude Code error: {t}"


# ---------------------------------------------------------------------- processes
_LIVE: set[asyncio.subprocess.Process] = set()
_REAPING: set[asyncio.Future] = set()


@atexit.register
def _kill_leftovers() -> None:
    for p in list(_LIVE):
        try:
            p.kill()
        except (OSError, ProcessLookupError):
            pass


class ClaudeProcess:
    """One `claude -p` process, used for exactly one turn."""

    def __init__(self, argv: list[str], cwd: str | None, env: dict[str, str] | None):
        self.argv, self.cwd, self.env = argv, cwd, env
        self.proc: asyncio.subprocess.Process | None = None
        self._err: list[str] = []
        self._err_task: asyncio.Task | None = None

    async def start(self) -> None:
        try:
            self.proc = await asyncio.create_subprocess_exec(
                *self.argv,
                cwd=self.cwd,
                env=self.env,
                stdin=asyncio.subprocess.PIPE,
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE,
                limit=STDOUT_LIMIT,
                start_new_session=True,
            )
        except OSError as exc:
            raise ProviderError(f"could not start the Claude Code CLI ({exc.strerror or exc})") from exc
        _LIVE.add(self.proc)
        self._err_task = asyncio.create_task(self._drain_stderr())

    @property
    def alive(self) -> bool:
        return self.proc is not None and self.proc.returncode is None

    async def _drain_stderr(self) -> None:
        assert self.proc and self.proc.stderr
        while line := await self.proc.stderr.readline():
            self._err = (self._err + [line.decode("utf-8", "replace").rstrip()])[-3:]

    def stderr_tail(self) -> str:
        return " | ".join(self._err)[-400:]

    async def send(self, msg: dict) -> None:
        if not self.alive or not self.proc or not self.proc.stdin:
            raise ProviderError("the Claude Code CLI is not running")
        self.proc.stdin.write((json.dumps(msg, separators=(",", ":")) + "\n").encode())
        try:
            await self.proc.stdin.drain()
        except (BrokenPipeError, ConnectionResetError) as exc:
            raise ProviderError("the Claude Code CLI closed its input") from exc

    async def recv(self) -> dict | None:
        assert self.proc and self.proc.stdout
        while True:
            try:
                line = await self.proc.stdout.readline()
            except (ValueError, asyncio.LimitOverrunError):
                continue
            if not line:
                return None
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            if isinstance(msg, dict):
                return msg

    def close(self) -> None:
        """Stop it now (fire and forget; never holds up a cancel)."""
        p = self.proc
        if p is None:
            return
        _LIVE.discard(p)
        if p.returncode is None:
            try:
                p.kill()
            except (OSError, ProcessLookupError):
                pass
        if self._err_task:
            self._err_task.cancel()
        try:
            reap = asyncio.ensure_future(p.wait())  # collect it, so no zombie or loose pipe is left
        except RuntimeError:
            return  # the event loop is already shutting down
        _REAPING.add(reap)
        reap.add_done_callback(_REAPING.discard)


# Ready processes, one per (argv, cwd): taken by the next turn with the same
# model and system prompt.
_SPARES: dict[tuple, ClaudeProcess] = {}
# The last system prompt per (binary, model, effort, workdir), so `warm` (called
# on a fresh provider instance while the user speaks) can start the right spare.
_LAST_SYSTEM: dict[tuple, str] = {}


async def _spawn(argv: list[str], cwd: str | None, env: dict[str, str] | None) -> ClaudeProcess:
    p = ClaudeProcess(argv, cwd, env)
    await p.start()
    return p


async def take(argv: list[str], cwd: str | None, env: dict[str, str] | None) -> ClaudeProcess:
    """A started process for this command line (a ready spare when there is
    one), and a new spare started in its place for the next turn."""
    key = (tuple(argv), cwd)
    spare = _SPARES.pop(key, None)
    proc = spare if spare is not None and spare.alive else await _spawn(argv, cwd, env)
    if spare is not None and spare is not proc:
        spare.close()
    for k in [k for k in _SPARES if k[0][:4] == key[0][:4] and k != key]:
        _SPARES.pop(k).close()  # an older prompt for the same model: not needed any more
    try:
        _SPARES[key] = await _spawn(argv, cwd, env)
    except ProviderError:
        pass  # the next turn starts its own
    return proc


async def close_all() -> None:
    """Stop every process this provider started (tests, shutdown)."""
    for key in list(_SPARES):
        _SPARES.pop(key).close()
    if _REAPING:
        await asyncio.wait(list(_REAPING), timeout=2)


# ------------------------------------------------------------------------ provider
class ClaudePlanProvider:
    """Plans with the user's Claude plan through their own Claude Code CLI."""

    supports_images = True
    supports_audio_in = False

    def __init__(
        self,
        model: str = "",
        *,
        claude_bin: str | None = None,
        workdir: str | None = None,
        effort: str = "",
        env: dict[str, str] | None = None,
        turn_timeout_s: float = 90.0,
    ):
        self.model = DEFAULT_MODEL if model in ("", "default") else model
        self.name = f"claude-plan:{self.model}"
        self.claude_bin = claude_bin
        self.workdir = workdir
        self.effort = effort
        self._env = env
        self.turn_timeout_s = turn_timeout_s
        self.timing = StreamTiming()

    def _prompt_key(self) -> tuple:
        return (self.claude_bin, self.model, self.effort, self.workdir)

    def _argv(self, system: str) -> list[str]:
        if not self.claude_bin:
            raise ProviderError(chatgpt.ownership_issue() or INSTALL_HINT)
        return launch_argv(self.claude_bin, self.model, system, self.effort)

    def _setup(self) -> tuple[str | None, dict[str, str] | None]:
        if self.workdir:
            Path(self.workdir).mkdir(mode=0o700, parents=True, exist_ok=True)
        env = self._env if self._env is not None else (child_env(self.claude_bin) if self.claude_bin else None)
        return self.workdir, env

    async def warm(self) -> None:
        """Start a process for the last system prompt this provider used, so a
        follow-up request does not wait for a start. Nothing about the screen
        is sent. Before the first turn the prompt is unknown: nothing starts."""
        system = _LAST_SYSTEM.get(self._prompt_key())
        if system is None:
            return
        cwd, env = self._setup()
        key = (tuple(self._argv(system)), cwd)
        if key not in _SPARES or not _SPARES[key].alive:
            _SPARES[key] = await _spawn(list(key[0]), cwd, env)

    async def stream(
        self,
        messages: list[Message],
        *,
        images: Sequence[Frame] = (),
        tools: Sequence[ToolSpec] = (),
        max_tokens: int = 800,
    ) -> AsyncIterator[str]:
        self.timing = StreamTiming()
        system, blocks = build_input(messages, images)
        _LAST_SYSTEM[self._prompt_key()] = system
        cwd, env = self._setup()
        proc = await take(self._argv(system), cwd, env)
        loop = asyncio.get_running_loop()
        try:
            await proc.send({"type": "user", "message": {"role": "user", "content": blocks}})
            deadline = loop.time() + self.turn_timeout_s
            initialised = False
            while True:
                if deadline - loop.time() <= 0:
                    raise TimeoutError
                async with asyncio.timeout_at(deadline):
                    msg = await proc.recv()
                if msg is None:
                    tail = proc.stderr_tail()
                    raise ProviderError("the Claude Code CLI stopped mid-turn" + (f": {tail}" if tail else ""))
                kind = msg.get("type")
                if kind == "system" and msg.get("subtype") == "init":
                    check_init(msg)
                    initialised = True
                    self.timing.mark_headers()
                elif kind == "stream_event":
                    if not initialised:
                        raise ProviderError("Claude Code answered before reporting its tools, so the step was stopped")
                    ev = msg.get("event") or {}
                    et = ev.get("type")
                    if et == "content_block_start" and (ev.get("content_block") or {}).get("type") in (
                        "tool_use",
                        "server_tool_use",
                    ):
                        raise ProviderError("Claude Code tried to use a tool, which Freefall does not allow; the step was stopped")
                    elif et == "content_block_delta":
                        delta = ev.get("delta") or {}
                        if delta.get("type") == "text_delta" and isinstance(delta.get("text"), str) and delta["text"]:
                            self.timing.mark_token()
                            yield delta["text"]
                    elif et == "message_start":
                        usage = (ev.get("message") or {}).get("usage") or {}
                        self.timing.input_tokens = usage.get("input_tokens")
                    elif et == "message_delta":
                        self.timing.output_tokens = (ev.get("usage") or {}).get("output_tokens")
                        if (ev.get("delta") or {}).get("stop_reason") == "max_tokens":
                            self.timing.truncated = True
                elif kind == "result":
                    if msg.get("is_error"):
                        raise ProviderError(error_text(str(msg.get("result") or msg.get("subtype") or "")))
                    break
        except TimeoutError as exc:
            raise ProviderError(f"the Claude Code turn took longer than {self.turn_timeout_s:.0f} s") from exc
        finally:
            # One turn per process: stopped (Esc, a new utterance, an error) or done.
            proc.close()
            self.timing.mark_done()


def create(model: str, config: Any) -> ClaudePlanProvider:
    data_dir = Path(getattr(config, "data_dir", "") or Path.home() / ".freefall").expanduser()
    return ClaudePlanProvider(
        model,
        claude_bin=find_claude(config),
        workdir=str(data_dir / "claude-plan-workdir"),
        effort=getattr(config, "claude_effort", ""),
    )
