import Foundation
import Observation

@Observable
@MainActor
final class SessionStore {
    private(set) var sessions: [Session] = []
    var selectedID: String?
    var autoSwitchOnWaiting = true
    private(set) var prompts: [PermissionPrompt] = []

    /// Pending prompt belonging to the session currently on display.
    var currentPrompt: PermissionPrompt? { prompts.first { $0.sessionID == current?.id } }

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

    // MARK: Prompts

    func addPrompt(_ p: PermissionPrompt, cwd: String?, title: String?, pid: Int32?) {
        apply(IncomingEvent(agent: p.agent, session_id: p.sessionID, title: title, state: .waiting,
                            message: p.summary, cwd: cwd, pid: pid))
        prompts.append(p)
        selectedID = p.sessionID  // a blocked agent always takes the display
    }

    /// The agent side went away (answered in terminal, timeout, killed): forget the prompt without responding.
    func dropPrompt(_ id: String) {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        let p = prompts.remove(at: i)
        finish(p)
    }

    func resolve(_ id: String, _ decision: PromptDecision) {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        let p = prompts.remove(at: i)
        p.respond(decision)
        finish(p)
    }

    /// Answer the current question of a question prompt; sends the decision after the last one.
    func answer(_ id: String, _ label: String) {
        guard let i = prompts.firstIndex(where: { $0.id == id }), let q = prompts[i].currentQuestion else { return }
        prompts[i].answers[q.question] = label
        prompts[i].step += 1
        if prompts[i].currentQuestion == nil {
            var input = prompts[i].input
            input["answers"] = prompts[i].answers
            resolve(id, .allowUpdating(input))
        }
    }

    private func finish(_ p: PermissionPrompt) {
        if let j = sessions.firstIndex(where: { $0.id == p.sessionID }), sessions[j].state == .waiting {
            sessions[j].state = .running
            sessions[j].message = ""
        }
        if let next = prompts.first { selectedID = next.sessionID }
    }
}
