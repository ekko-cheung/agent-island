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
            case .claude: return ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "PermissionRequest", "Stop", "SessionEnd"]
            case .codex: return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest",
                                 "PostToolUse", "Stop", "SessionEnd"]
            }
        }
        /// Quoted: the path contains a space ("Application Support") and hooks run through a shell.
        /// Plain events keep the bare command for Claude (script defaults to "claude"), so older installs stay valid.
        /// PermissionRequest runs in "ask" mode: it blocks until the user decides in the island.
        func command(for event: String) -> String {
            let base = "\"\(AgentHookInstaller.scriptURL.path)\""
            let agent = self == .claude ? "" : " codex"
            if event == "PermissionRequest" { return base + " \(name) ask" }
            return base + agent
        }
        func timeout(for event: String) -> Int {
            if self == .codex && event == "SessionEnd" { return 3 }
            return event == "PermissionRequest" ? 120 : 5
        }
        var configHint: String { self == .claude ? "~/.claude/settings.json" : "~/.codex/hooks.json" }
    }

    static let scriptName = "claude-hook.sh"
    static var scriptURL: URL { AppSettings.supportDir.appendingPathComponent(scriptName) }

    /// Keep an already-installed script in sync with this app version.
    static func refreshScriptIfPresent() {
        guard FileManager.default.fileExists(atPath: scriptURL.path) else { return }
        try? script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
    }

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
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String) == t.command(for: ev) }
            }
        }
    }

    static func migrateCodexSessionEndTimeout() throws {
        var config = try load(.codex)
        guard var hooks = config["hooks"] as? [String: Any], clampCodexSessionEndTimeout(in: &hooks) else { return }
        config["hooks"] = hooks
        try save(config, .codex)
    }

    @discardableResult
    private static func clampCodexSessionEndTimeout(in hooks: inout [String: Any]) -> Bool {
        let event = "SessionEnd"
        let command = Target.codex.command(for: event)
        let limit = Target.codex.timeout(for: event)
        guard var groups = hooks[event] as? [[String: Any]] else { return false }

        var changed = false
        for index in groups.indices {
            guard var handlers = groups[index]["hooks"] as? [[String: Any]] else { continue }
            for handler in handlers.indices where handlers[handler]["command"] as? String == command {
                guard let timeout = handlers[handler]["timeout"] as? Int, timeout > limit else { continue }
                handlers[handler]["timeout"] = limit
                groups[index]["hooks"] = handlers
                changed = true
            }
        }
        if changed { hooks[event] = groups }
        return changed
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
                ((g["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String) == t.command(for: ev) }
            }
            if !present {
                groups = strip(groups)  // drop stale entries (e.g. old install path)
                groups.append(["hooks": [["type": "command", "command": t.command(for: ev), "timeout": t.timeout(for: ev)]]])
            }
            hooks[ev] = groups
        }
        if t == .codex { clampCodexSessionEndTimeout(in: &hooks) }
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
    #!/usr/bin/python3
    # Claude Code / Codex hook -> AgentIsland.
    # Usage: claude-hook.sh [claude|codex] [ask]
    # Plain mode reports state (never blocks). "ask" mode (PermissionRequest) waits for the user's
    # decision in the island and prints a hook decision; on any problem it prints nothing so the agent
    # falls back to its normal terminal prompt.
    import json, os, sys, urllib.request

    agent = sys.argv[1] if len(sys.argv) > 1 else "claude"
    ask = len(sys.argv) > 2 and sys.argv[2] == "ask"

    def port():
        if os.environ.get("AGENT_ISLAND_PORT"):
            return os.environ["AGENT_ISLAND_PORT"]
        try:
            return open(os.path.expanduser("~/Library/Application Support/AgentIsland/port")).read().strip()
        except Exception:
            return "47800"

    def agent_process():
        # Nearest ancestor that is the agent itself, so the island can drop the session when it dies
        # even if the SessionEnd hook never gets to run (e.g. /exit kills hooks quickly).
        import subprocess
        pid = os.getppid()
        for _ in range(8):
            try:
                ppid, comm = subprocess.check_output(["/bin/ps", "-o", "ppid=,comm=", "-p", str(pid)],
                                                     text=True, timeout=1).strip().split(None, 1)
            except Exception:
                break
            if agent in os.path.basename(comm).lower():
                if agent != "codex":
                    return {"pid": pid}
                try:
                    args = subprocess.check_output(["/bin/ps", "-ww", "-o", "args=", "-p", str(pid)],
                                                   text=True, timeout=1).split()
                except Exception:
                    return {"pid": pid}
                return {"pid": pid, "shared_backend": args[1:2] == ["app-server"] and "--managed-daemon" in args[2:]}
            pid = int(ppid)
            if pid <= 1:
                break
        return {}

    def post(path, body, timeout):
        req = urllib.request.Request("http://127.0.0.1:%s%s" % (port(), path),
                                     data=json.dumps(body).encode(), method="POST")
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return json.loads(r.read() or b"{}")

    try:
        d = json.load(sys.stdin)
    except Exception:
        sys.exit(0)

    ev = d.get("hook_event_name", "")
    cwd = d.get("cwd", "")
    sid = d.get("session_id", "")
    tool = d.get("tool_name", "")
    ti = d.get("tool_input")
    if not isinstance(ti, dict):
        ti = {}
    target = ti.get("file_path") or ti.get("command") or ti.get("pattern") or ti.get("url") or ""
    title = os.path.basename(cwd) or agent
    process = {} if ev == "SessionEnd" else agent_process()

    try:
        if ask:
            res = post("/v1/permissions", {"agent": agent, "session_id": sid, "cwd": cwd, "title": title,
                                           "tool_name": tool, "tool_input": ti, **process}, 115)
            dec = res.get("decision")
            if dec == "allow":
                out = {"behavior": "allow"}
                if res.get("updated_input") is not None:
                    out["updatedInput"] = res["updated_input"]
            elif dec == "deny":
                out = {"behavior": "deny", "message": "Denied from Agent Island"}
            else:
                sys.exit(0)
            print(json.dumps({"hookSpecificOutput": {"hookEventName": "PermissionRequest", "decision": out}}))
        else:
            state, msg = {
                "SessionStart": ("idle", "Session started"),
                "UserPromptSubmit": ("running", "Thinking…"),
                "PreToolUse": ("running", (tool + " " + str(target)).strip()[:120]),
                "Notification": ("waiting", d.get("message", "Needs your attention")),
                "PostToolUse": ("running", "Working…"),
                "Stop": ("done", "Finished"),
                "SessionEnd": ("ended", ""),
            }.get(ev, (None, None))
            if agent == "codex" and ev == "PreToolUse" and tool == "request_user_input":
                questions = ti.get("questions")
                if isinstance(questions, list):
                    for question in questions:
                        text = question.get("question") if isinstance(question, dict) else None
                        if isinstance(text, str) and text.strip():
                            state, msg = "question", text.strip()[:500]
                            break
            if state:
                post("/v1/events", {"agent": agent, "session_id": sid, "title": title, "cwd": cwd,
                                    "state": state, "message": msg, "tool_use_id": d.get("tool_use_id"),
                                    **process}, 1)
    except Exception:
        pass
    sys.exit(0)
    """#
}
