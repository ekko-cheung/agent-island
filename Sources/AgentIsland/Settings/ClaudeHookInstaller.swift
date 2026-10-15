import Foundation

/// Installs/removes AgentIsland hooks in ~/.claude/settings.json.
enum ClaudeHookInstaller {
    static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]
    static let scriptName = "claude-hook.sh"

    static var scriptURL: URL { AppSettings.supportDir.appendingPathComponent(scriptName) }
    /// Quoted: the path contains a space ("Application Support") and hooks run through a shell.
    static var command: String { "\"\(scriptURL.path)\"" }
    static var settingsURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }

    struct Failure: LocalizedError { let errorDescription: String? }

    private static func isOurs(_ h: [String: Any]) -> Bool {
        (h["command"] as? String)?.contains(scriptName) == true
    }

    private static func load() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: settingsURL), !data.isEmpty else { return [:] }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(errorDescription: "~/.claude/settings.json 不是有效的 JSON 对象")
        }
        return obj
    }

    private static func save(_ s: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settingsURL.path) {
            let bak = settingsURL.appendingPathExtension("bak.agent-island")
            try? fm.removeItem(at: bak)
            try fm.copyItem(at: settingsURL, to: bak)
        }
        let data = try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settingsURL, options: .atomic)
    }

    static func isInstalled() -> Bool {
        guard let s = try? load(), let hooks = s["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { ev in
            ((hooks[ev] as? [[String: Any]]) ?? []).contains { g in
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String) == command }
            }
        }
    }

    static func install() throws {
        try FileManager.default.createDirectory(at: AppSettings.supportDir, withIntermediateDirectories: true)
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        AppSettings.port = AppSettings.port  // make sure the port file exists

        var s = try load()
        var hooks = s["hooks"] as? [String: Any] ?? [:]
        for ev in events {
            var groups = hooks[ev] as? [[String: Any]] ?? []
            let present = groups.contains { g in
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { isOurs($0) && ($0["command"] as? String) == command }
            }
            if !present {
                groups = strip(groups)  // drop stale entries (e.g. old install path)
                groups.append(["hooks": [["type": "command", "command": command]]])
            }
            hooks[ev] = groups
        }
        s["hooks"] = hooks
        try save(s)
    }

    static func uninstall() throws {
        var s = try load()
        guard var hooks = s["hooks"] as? [String: Any] else { return }
        for ev in events {
            guard let groups = hooks[ev] as? [[String: Any]] else { continue }
            let kept = strip(groups)
            if kept.isEmpty { hooks.removeValue(forKey: ev) } else { hooks[ev] = kept }
        }
        if hooks.isEmpty { s.removeValue(forKey: "hooks") } else { s["hooks"] = hooks }
        try save(s)
        try? FileManager.default.removeItem(at: scriptURL)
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
    # Claude Code hook -> AgentIsland. Never blocks or fails Claude.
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
    """#
}
