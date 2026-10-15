import Foundation
import Observation

@Observable
@MainActor
final class SessionStore {
    private(set) var sessions: [Session] = []
    var selectedID: String?
    var autoSwitchOnWaiting = true

    var current: Session? {
        sessions.first { $0.id == selectedID } ?? sessions.first
    }
    var currentIndex: Int {
        guard let c = current, let i = sessions.firstIndex(of: c) else { return 0 }
        return i
    }

    func apply(_ e: IncomingEvent) {
        let now = Date()
        if e.state == .ended { remove(e.session_id); return }
        if let i = sessions.firstIndex(where: { $0.id == e.session_id }) {
            var s = sessions[i]
            s.state = e.state
            if let m = e.message { s.message = m }
            if let t = e.title, !t.isEmpty { s.title = t }
            if let a = e.agent { s.agent = a }
            s.cwd = e.cwd ?? s.cwd
            s.pid = e.pid ?? s.pid
            s.updatedAt = now
            sessions[i] = s
        } else {
            let title = e.title ?? e.cwd.map { ($0 as NSString).lastPathComponent } ?? e.session_id
            sessions.append(Session(id: e.session_id, agent: e.agent ?? "agent", title: title,
                                    state: e.state, message: e.message ?? "", cwd: e.cwd, pid: e.pid,
                                    startedAt: now, updatedAt: now))
            if selectedID == nil { selectedID = e.session_id }
        }
        if e.state == .waiting && autoSwitchOnWaiting { selectedID = e.session_id }
    }

    func remove(_ id: String) {
        sessions.removeAll { $0.id == id }
        if selectedID == id { selectedID = sessions.first?.id }
    }

    func select(_ id: String) { selectedID = id }

    func cycle(_ delta: Int) {
        guard !sessions.isEmpty else { return }
        let n = sessions.count
        selectedID = sessions[((currentIndex + delta) % n + n) % n].id
    }

    func prune() {
        let now = Date()
        for s in sessions {
            let dead = s.pid.map { kill($0, 0) != 0 && errno == ESRCH } ?? false
            if dead || now.timeIntervalSince(s.updatedAt) > 43200 { remove(s.id) }
        }
    }

    func snapshot() -> [SessionDTO] {
        sessions.map { SessionDTO(session_id: $0.id, agent: $0.agent, title: $0.title, state: $0.state.rawValue,
                                  message: $0.message, cwd: $0.cwd, pid: $0.pid,
                                  updated_at: $0.updatedAt.timeIntervalSince1970) }
    }
}
