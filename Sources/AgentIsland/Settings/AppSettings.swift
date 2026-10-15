import Foundation

enum AppSettings {
    static let defaultPort: UInt16 = 47800
    static let supportDir: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("AgentIsland")

    /// Configured port; takes effect on next launch.
    static var port: UInt16 {
        get {
            let v = UserDefaults.standard.integer(forKey: "port")
            return (1024...65535).contains(v) ? UInt16(v) : defaultPort
        }
        set {
            UserDefaults.standard.set(Int(newValue), forKey: "port")
            // The hook script reads this file at runtime, so hooks never need reinstalling.
            try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
            try? "\(newValue)".write(to: supportDir.appendingPathComponent("port"), atomically: true, encoding: .utf8)
        }
    }

    static var autoSwitchOnWaiting: Bool {
        get { UserDefaults.standard.object(forKey: "autoSwitch") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "autoSwitch") }
    }
}
