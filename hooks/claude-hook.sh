#!/bin/bash
# Claude Code hook -> AgentIsland. Never blocks or fails Claude.
PORT="${AGENT_ISLAND_PORT:-47800}"
payload=$(/usr/bin/python3 -c '
import json, sys, os
try:
    d = json.load(sys.stdin)
except Exception:
    sys.exit(1)
ev = d.get("hook_event_name", "")
cwd = d.get("cwd", "")
tool = d.get("tool_name", "")
ti = d.get("tool_input") or {}
target = ti.get("file_path") or ti.get("command") or ti.get("pattern") or ti.get("url") or ""
state, msg = {
    "SessionStart": ("idle", "Session started"),
    "UserPromptSubmit": ("running", "Thinking…"),
    "PreToolUse": ("running", (tool + " " + str(target)).strip()[:120]),
    "Notification": ("waiting", d.get("message", "Needs your attention")),
    "Stop": ("done", "Finished"),
    "SessionEnd": ("ended", ""),
}.get(ev, (None, None))
if state is None:
    sys.exit(1)
print(json.dumps({"agent": "claude", "session_id": d.get("session_id", ""),
                  "title": os.path.basename(cwd) or "claude", "cwd": cwd,
                  "state": state, "message": msg}))
') || exit 0
curl -s -m 1 -X POST "http://127.0.0.1:$PORT/v1/events" -d "$payload" >/dev/null 2>&1 || true
exit 0
