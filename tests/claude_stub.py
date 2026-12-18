"""Stand-in for `claude -p --input-format stream-json --output-format stream-json`.

Never a model, never the network. Reads one user message from stdin, then
writes what the real CLI writes: an init message, streamed text, a result.
CLAUDE_STUB_MODE picks a failure; CLAUDE_STUB_LOG gets one line per start and
the argv and message it saw (as JSON), so tests can check both.
"""

import json
import os
import sys

mode = os.environ.get("CLAUDE_STUB_MODE", "ok")
log = os.environ.get("CLAUDE_STUB_LOG")


def out(msg):
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def ev(event):
    out({"type": "stream_event", "event": event})


if log:
    with open(log, "a") as f:
        f.write(json.dumps({"start": sys.argv[1:], "env_key": "ANTHROPIC_API_KEY" in os.environ}) + "\n")

line = sys.stdin.readline()
if not line:
    sys.exit(0)
msg = json.loads(line)
if log:
    with open(log, "a") as f:
        f.write(json.dumps({"message": msg}) + "\n")

if mode == "silent":
    sys.stdin.readline()
    sys.exit(0)
init = {"type": "system", "subtype": "init", "tools": [], "mcp_servers": [], "apiKeySource": "none"}
if mode == "tools":
    init["tools"] = ["Bash"]
if mode == "mcp":
    init["mcp_servers"] = [{"name": "x", "status": "connected"}]
if mode == "apikey":
    init["apiKeySource"] = "ANTHROPIC_API_KEY"
out(init)
if mode == "die":
    sys.exit(1)
ev({"type": "message_start", "message": {"usage": {"input_tokens": 1234}}})
if mode == "tool_use":
    ev({"type": "content_block_start", "index": 0, "content_block": {"type": "tool_use", "name": "Bash"}})
    sys.stdin.readline()
    sys.exit(0)
if mode == "limit":
    out({"type": "result", "subtype": "success", "is_error": True, "result": "You've hit your usage limit · resets 5pm"})
    sys.exit(0)
ev({"type": "content_block_start", "index": 0, "content_block": {"type": "text", "text": ""}})
for chunk in ["click 412 ", "230\npress cmd+t\n", 'done "opened"']:
    ev({"type": "content_block_delta", "index": 0, "delta": {"type": "text_delta", "text": chunk}})
ev({"type": "message_delta", "delta": {"stop_reason": "end_turn"}, "usage": {"output_tokens": 12}})
out({"type": "result", "subtype": "success", "is_error": False, "result": 'click 412 230\npress cmd+t\ndone "opened"'})
if mode == "hang":
    sys.stdin.readline()
