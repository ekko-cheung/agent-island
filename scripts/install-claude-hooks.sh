#!/bin/bash
# Idempotently merge AgentIsland hooks into ~/.claude/settings.json (backup first).
set -e
HOOK="$(cd "$(dirname "$0")/.." && pwd)/hooks/claude-hook.sh"
SETTINGS="$HOME/.claude/settings.json"
mkdir -p "$HOME/.claude"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak.agent-island"
/usr/bin/python3 - "$SETTINGS" "$HOOK" <<'PY'
import json, sys
path, hook = sys.argv[1], sys.argv[2]
s = json.load(open(path))
hooks = s.setdefault("hooks", {})
for ev in ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]:
    groups = hooks.setdefault(ev, [])
    if any(h.get("command") == hook for g in groups for h in g.get("hooks", [])):
        continue
    groups.append({"hooks": [{"type": "command", "command": hook}]})
json.dump(s, open(path, "w"), indent=2, ensure_ascii=False)
print("Installed AgentIsland hooks ->", path)
PY
