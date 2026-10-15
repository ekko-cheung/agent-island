import Foundation

enum AgentState: String, Codable {
    case running, waiting, idle, done, error, ended
}

struct Session: Identifiable, Equatable {
    let id: String
    var agent: String
    var title: String
    var state: AgentState
    var message: String
    var cwd: String?
    var pid: Int32?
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
