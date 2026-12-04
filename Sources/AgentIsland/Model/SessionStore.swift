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

    @discardableResult
    func apply(_ e: IncomingEvent) -> Bool {
        let now = Date()
        if e.state == .ended { remove(e.session_id); return true }
        let pid = e.pid.flatMap { $0 > 0 ? $0 : nil }
        guard !processExited(pid) else { return false }
        if let i = sessions.firstIndex(where: { $0.id == e.session_id }) {
            var s = sessions[i]
            // Progress from a concurrent tool must not replace a question that's still pending.
            if let questionToolID = s.questionToolID, let toolID = e.tool_use_id,
               e.state == .running && toolID != questionToolID { return true }
            s.state = e.state
            s.questionToolID = e.state == .question ? e.tool_use_id : nil
            if let m = e.message { s.message = m }
            if let t = e.title, !t.isEmpty { s.title = t }
            if let a = e.agent { s.agent = a }
            s.cwd = e.cwd ?? s.cwd
            s.pid = pid ?? s.pid
            s.sharedBackend = e.shared_backend ?? s.sharedBackend
            s.updatedAt = now
            sessions[i] = s
        } else {
            let title = e.title ?? e.cwd.map { ($0 as NSString).lastPathComponent } ?? e.session_id
            sessions.append(Session(id: e.session_id, agent: e.agent ?? "agent", title: title,
                                    state: e.state, message: e.message ?? "", cwd: e.cwd, pid: pid,
                                    sharedBackend: e.shared_backend ?? false,
                                    questionToolID: e.state == .question ? e.tool_use_id : nil,
                                    startedAt: now, updatedAt: now))
            if selectedID == nil { selectedID = e.session_id }
        }
        if autoSwitchOnWaiting && (e.state == .waiting || e.state == .question) { selectedID = e.session_id }
        return true
    }

    func remove(_ id: String) {
        sessions.removeAll { $0.id == id }
        let removedPrompts = prompts.filter { $0.sessionID == id }
        prompts.removeAll { $0.sessionID == id }
        if selectedID == id { selectedID = prompts.first?.sessionID ?? sessions.first?.id }
        for prompt in removedPrompts { prompt.respond(.ask) }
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
            let age = now.timeIntervalSince(s.updatedAt)
            // A shared Codex backend can keep an inactive thread loaded after its terminal closes.
            let inactive = s.state == .idle || s.state == .done
            if processExited(s.pid) || age > 43200 || (s.sharedBackend && inactive && age > 5) {
                remove(s.id)
            }
        }
    }

    private func processExited(_ pid: Int32?) -> Bool {
        guard let pid, pid > 0 else { return false }
        return kill(pid, 0) != 0 && errno == ESRCH
    }

    func snapshot() -> [SessionDTO] {
        sessions.map { SessionDTO(session_id: $0.id, agent: $0.agent, title: $0.title, state: $0.state.rawValue,
                                  message: $0.message, cwd: $0.cwd, pid: $0.pid,
                                  updated_at: $0.updatedAt.timeIntervalSince1970) }
    }

    // MARK: Prompts

    func addPrompt(_ p: PermissionPrompt, cwd: String?, title: String?, pid: Int32?, sharedBackend: Bool?) {
        let event = IncomingEvent(agent: p.agent, session_id: p.sessionID, title: title, state: .waiting,
                                  message: p.summary, cwd: cwd, pid: pid, shared_backend: sharedBackend)
        guard apply(event) else { p.respond(.ask); return }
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
