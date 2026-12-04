import Foundation

enum AgentState: String, Codable {
    case running, waiting, question, idle, done, error, ended
}

struct Session: Identifiable, Equatable {
    let id: String
    var agent: String
    var title: String
    var state: AgentState
    var message: String
    var cwd: String?
    var pid: Int32?
    var sharedBackend: Bool
    var questionToolID: String? = nil
    var startedAt: Date
    var updatedAt: Date
}

struct IncomingEvent: Codable {
    var agent: String?
    var session_id: String
    var title: String?
    var state: AgentState
    var message: String?
    var cwd: String?
    var pid: Int32?
    var shared_backend: Bool? = nil
    var tool_use_id: String? = nil
}

struct SessionDTO: Codable {
    let session_id: String
    let agent: String
    let title: String
    let state: String
    let message: String
    let cwd: String?
    let pid: Int32?
    let updated_at: Double
}

// MARK: - Interactive prompts (permission requests / questions answered from the island)

enum PromptDecision {
    case allow
    case deny
    case ask                         // fall back to the agent's own terminal dialog
    case allowUpdating([String: Any]) // allow with a rewritten tool input (e.g. question answers)
}

struct PromptQuestion {
    let question: String
    let options: [String]
}

struct PermissionPrompt: Identifiable {
    let id: String
    let sessionID: String
    let agent: String
    let tool: String
    let summary: String
    let input: [String: Any]
    var questions: [PromptQuestion] = []
    var step = 0
    var answers: [String: String] = [:]
    let respond: (PromptDecision) -> Void

    var currentQuestion: PromptQuestion? { step < questions.count ? questions[step] : nil }
    var isQuestion: Bool { !questions.isEmpty }
}
