import Foundation

/// Installs/removes AgentIsland hooks in an agent's hooks config (Claude: settings.json, Codex: hooks.json).
enum AgentHookInstaller {
    enum Target: CaseIterable {
        case claude, codex

        var name: String { self == .claude ? "claude" : "codex" }
        var title: String { self == .claude ? "Claude Code" : "Codex" }
        var configURL: URL {
            let home = FileManager.default.homeDirectoryForCurrentUser
            return self == .claude ? home.appendingPathComponent(".claude/settings.json")
                                   : home.appendingPathComponent(".codex/hooks.json")
        }
        var events: [String] {
            switch self {
            case .claude: return ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
            case .codex: return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest",
                                 "PostToolUse", "Stop", "SessionEnd"]
            }
        }
        /// Quoted: the path contains a space ("Application Support") and hooks run through a shell.
        /// Claude keeps the bare command (script defaults to "claude") so older installs stay valid.
        var command: String {
            let base = "\"\(AgentHookInstaller.scriptURL.path)\""
            return self == .claude ? base : base + " codex"
        }
        var configHint: String { self == .claude ? "~/.claude/settings.json" : "~/.codex/hooks.json" }
    }

    static let scriptName = "claude-hook.sh"
    static var scriptURL: URL { AppSettings.supportDir.appendingPathComponent(scriptName) }

    struct Failure: LocalizedError { let errorDescription: String? }

    private static func isOurs(_ h: [String: Any]) -> Bool {
        (h["command"] as? String)?.contains(scriptName) == true
    }

    private static func load(_ t: Target) throws -> [String: Any] {
        guard let data = try? Data(contentsOf: t.configURL), !data.isEmpty else { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(errorDescription: "\(t.configHint) 不是有效的 JSON 对象")
        }
        return obj
    }

    private static func save(_ s: [String: Any], _ t: Target) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: t.configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: t.configURL.path) {
            let bak = t.configURL.appendingPathExtension("bak.agent-island")
            try? fm.removeItem(at: bak)
            try fm.copyItem(at: t.configURL, to: bak)
        }
        let data = try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: t.configURL, options: .atomic)
    }

    static func isInstalled(_ t: Target) -> Bool {
        guard let s = try? load(t), let hooks = s["hooks"] as? [String: Any] else { return false }
        return t.events.allSatisfy { ev in
            ((hooks[ev] as? [[String: Any]]) ?? []).contains { g in
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String) == t.command }
            }
        }
    }

    static func install(_ t: Target) throws {
        try FileManager.default.createDirectory(at: AppSettings.supportDir, withIntermediateDirectories: true)
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        AppSettings.port = AppSettings.port  // make sure the port file exists

        var s = try load(t)
        var hooks = s["hooks"] as? [String: Any] ?? [:]
        for ev in t.events {
            var groups = hooks[ev] as? [[String: Any]] ?? []
            let present = groups.contains { g in
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String) == t.command }
            }
            if !present {
                groups = strip(groups)  // drop stale entries (e.g. old install path)
                groups.append(["hooks": [["type": "command", "command": t.command, "timeout": 5]]])
            }
            hooks[ev] = groups
        }
        s["hooks"] = hooks
        try save(s, t)
    }

    static func uninstall(_ t: Target) throws {
        var s = try load(t)
        if var hooks = s["hooks"] as? [String: Any] {
            for (ev, v) in hooks {  // sweep every event, in case the event list changed between versions
                guard let groups = v as? [[String: Any]] else { continue }
                let kept = strip(groups)
                if kept.isEmpty { hooks.removeValue(forKey: ev) } else { hooks[ev] = kept }
            }
            if hooks.isEmpty { s.removeValue(forKey: "hooks") } else { s["hooks"] = hooks }
            try save(s, t)
        }
        // The script is shared; delete it only when no agent uses it any more.
        if !Target.allCases.contains(where: { hasAnyHook($0) }) {
            try? FileManager.default.removeItem(at: scriptURL)
        }
    }

    private static func hasAnyHook(_ t: Target) -> Bool {
        guard let s = try? load(t), let hooks = s["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { v in
            ((v as? [[String: Any]]) ?? []).contains { g in
                ((g["hooks"] as? [[String: Any]]) ?? []).contains(where: isOurs)
            }
        }
    }

    /// Removes our hook entries from groups, dropping groups left empty.
    private static func strip(_ groups: [[String: Any]]) -> [[String: Any]] {
        groups.compactMap { g in
            var g = g
            let rest = ((g["hooks"] as? [[String: Any]]) ?? []).filter { !isOurs($0) }
            if rest.isEmpty { return nil }
            g["hooks"] = rest
            return g
        }
    }

    static let script = #"""
    #!/bin/bash
    # Claude Code / Codex hook -> AgentIsland. Usage: claude-hook.sh [claude|codex] Never blocks or fails Claude.
    AGENT="${1:-claude}"
    PORT="${AGENT_ISLAND_PORT:-$(cat "$HOME/Library/Application Support/AgentIsland/port" 2>/dev/null || echo 47800)}"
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
        "PermissionRequest": ("waiting", ("Approve " + tool + " " + str(target)).strip()[:120]),
        "PostToolUse": ("running", "Working…"),
        "Stop": ("done", "Finished"),
        "SessionEnd": ("ended", ""),
    }.get(ev, (None, None))
    if state is None:
        sys.exit(1)
    print(json.dumps({"agent": sys.argv[1], "session_id": d.get("session_id", ""),
                      "title": os.path.basename(cwd) or "claude", "cwd": cwd,
                      "state": state, "message": msg}))
    ' "$AGENT") || exit 0
    curl -s -m 1 -X POST "http://127.0.0.1:$PORT/v1/events" -d "$payload" >/dev/null 2>&1 || true
    exit 0
    """#
}
