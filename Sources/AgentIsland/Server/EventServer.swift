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
            Task { @MainActor in self.store.apply(ev) }
            respond(conn, 200, Data("{\"ok\":true}".utf8))
        case ("DELETE", let p) where p.hasPrefix("/v1/sessions/"):
            let id = String(p.dropFirst("/v1/sessions/".count)).removingPercentEncoding ?? ""
            Task { @MainActor in self.store.remove(id) }
            respond(conn, 200, Data("{\"ok\":true}".utf8))
        default:
            respond(conn, 404, Data("{\"error\":\"not found\"}".utf8))
        }
    }

    private func respond(_ conn: NWConnection, _ code: Int, _ body: Data) {
        let text = code == 200 ? "OK" : (code == 400 ? "Bad Request" : "Not Found")
        var out = Data("HTTP/1.1 \(code) \(text)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        out.append(body)
        conn.send(content: out, completion: .contentProcessed { _ in conn.cancel() })
    }
}
