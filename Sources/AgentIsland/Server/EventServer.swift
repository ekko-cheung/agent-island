import Foundation
import Network

final class EventServer: @unchecked Sendable {
    let port: UInt16
    private let store: SessionStore
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "agent-island.server")

    init(port: UInt16 = AppSettings.port, store: SessionStore) {
        self.port = port
        self.store = store
    }

    func start() throws {
        let params = NWParameters.tcp
        params.requiredInterfaceType = .loopback
        let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
        l.newConnectionHandler = { [weak self] c in self?.handle(c) }
        l.start(queue: queue)
        listener = l
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        receive(conn, buffer: Data())
    }

    private func receive(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let req = Self.parse(buf) {
                self.route(req, conn)
            } else if done || err != nil || buf.count > 1_000_000 {
                conn.cancel()
            } else {
                self.receive(conn, buffer: buf)
            }
        }
    }

    struct Request { let method: String; let path: String; let body: Data }

    /// Returns nil until the full request (headers + Content-Length body) has arrived.
    static func parse(_ data: Data) -> Request? {
        guard let sep = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<sep.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var length = 0
        for l in lines.dropFirst() {
            let kv = l.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].lowercased() == "content-length" {
                length = Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        let body = data[sep.upperBound...]
        guard body.count >= length else { return nil }
        return Request(method: String(parts[0]), path: String(parts[1]), body: Data(body.prefix(length)))
    }

    private func route(_ req: Request, _ conn: NWConnection) {
        switch (req.method, req.path) {
        case ("GET", "/health"):
            respond(conn, 200, Data("{\"ok\":true}".utf8))
        case ("GET", "/v1/sessions"):
            Task { @MainActor in
                let data = (try? JSONEncoder().encode(self.store.snapshot())) ?? Data("[]".utf8)
                self.respond(conn, 200, data)
            }
        case ("POST", "/v1/events"):
            guard let ev = try? JSONDecoder().decode(IncomingEvent.self, from: req.body) else {
                respond(conn, 400, Data("{\"error\":\"invalid event\"}".utf8)); return
            }
            Task { @MainActor in
                self.store.apply(ev)
                self.respond(conn, 200, Data("{\"ok\":true}".utf8))
            }
        case ("POST", "/v1/permissions"):
            handlePermission(req, conn)
        case ("DELETE", let p) where p.hasPrefix("/v1/sessions/"):
            let id = String(p.dropFirst("/v1/sessions/".count)).removingPercentEncoding ?? ""
            Task { @MainActor in self.store.remove(id) }
            respond(conn, 200, Data("{\"ok\":true}".utf8))
        default:
            respond(conn, 404, Data("{\"error\":\"not found\"}".utf8))
        }
    }

    /// Long-poll: the connection stays open until the user decides in the island (or timeout / disconnect).
    private func handlePermission(_ req: Request, _ conn: NWConnection) {
        guard let obj = try? JSONSerialization.jsonObject(with: req.body) as? [String: Any],
              let sid = obj["session_id"] as? String, !sid.isEmpty else {
            respond(conn, 400, Data("{\"error\":\"invalid request\"}".utf8)); return
        }
        let tool = obj["tool_name"] as? String ?? "tool"
        let input = obj["tool_input"] as? [String: Any] ?? [:]
        let agent = obj["agent"] as? String ?? "agent"
        let id = UUID().uuidString

        let lock = NSLock()
        var done = false
        let reply: (PromptDecision) -> Void = { [weak self] d in
            lock.lock(); defer { lock.unlock() }
            guard !done else { return }
            done = true
            self?.sendDecision(conn, d)
        }

        var questions: [PromptQuestion] = []
        if tool == "AskUserQuestion" {
            let raw = input["questions"] as? [[String: Any]] ?? []
            questions = raw.compactMap { q in
                guard let text = q["question"] as? String,
                      let opts = (q["options"] as? [[String: Any]])?.compactMap({ $0["label"] as? String }), !opts.isEmpty,
                      (q["multiSelect"] as? Bool) != true else { return nil }
                return PromptQuestion(question: text, options: opts)
            }
            // Anything we can't render faithfully (multi-select, odd shapes) stays in the terminal.
            if questions.isEmpty || questions.count != raw.count { reply(.ask); return }
        }

        let prompt = PermissionPrompt(id: id, sessionID: sid, agent: agent, tool: tool,
                                      summary: Self.summary(tool: tool, input: input), input: input,
                                      questions: questions, respond: reply)
        let cwd = obj["cwd"] as? String
        let title = (obj["title"] as? String) ?? cwd.map { ($0 as NSString).lastPathComponent }
        let pid = (obj["pid"] as? Int).flatMap { Int32(exactly: $0) }
        let sharedBackend = obj["shared_backend"] as? Bool
        Task { @MainActor in
            self.store.addPrompt(prompt, cwd: cwd, title: title, pid: pid, sharedBackend: sharedBackend)
        }

        // Agent gave up (user answered in the terminal, hook killed): remove the prompt from the island.
        let gone: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.store.dropPrompt(id) } }
        conn.stateUpdateHandler = { st in
            switch st { case .failed, .cancelled: gone(); default: break }
        }
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, complete, err in
            if complete || err != nil { gone(); conn.cancel() }
        }
        queue.asyncAfter(deadline: .now() + 110) { reply(.ask) }
    }

    private static func summary(tool: String, input: [String: Any]) -> String {
        for k in ["command", "file_path", "path", "pattern", "url", "description", "prompt"] {
            if let v = input[k] as? String, !v.isEmpty { return String(v.prefix(400)) }
        }
        if let d = try? JSONSerialization.data(withJSONObject: input), let t = String(data: d, encoding: .utf8) {
            return String(t.prefix(400))
        }
        return ""
    }

    private func sendDecision(_ conn: NWConnection, _ d: PromptDecision) {
        var obj: [String: Any]
        switch d {
        case .allow: obj = ["decision": "allow"]
        case .deny: obj = ["decision": "deny"]
        case .ask: obj = ["decision": "ask"]
        case .allowUpdating(let input): obj = ["decision": "allow", "updated_input": input]
        }
        respond(conn, 200, (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{\"decision\":\"ask\"}".utf8))
    }

    private func respond(_ conn: NWConnection, _ code: Int, _ body: Data) {
        let text = code == 200 ? "OK" : (code == 400 ? "Bad Request" : "Not Found")
        var out = Data("HTTP/1.1 \(code) \(text)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }
}
