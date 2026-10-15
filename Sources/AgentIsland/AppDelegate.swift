import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SessionStore()
    var server: EventServer?
    var notch: NotchWindowController?
    var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ n: Notification) {
        notch = NotchWindowController(store: store)
        let s = EventServer(store: store)
        do { try s.start() } catch { NSLog("AgentIsland: cannot listen on :\(s.port): \(error)") }
        server = s

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Agent Island")
        let menu = NSMenu()
        menu.addItem(withTitle: "Listening on 127.0.0.1:\(s.port)", action: nil, keyEquivalent: "")
        let auto = NSMenuItem(title: "Auto-switch when agent needs you", action: #selector(toggleAuto(_:)), keyEquivalent: "")
        auto.target = self; auto.state = .on
        menu.addItem(auto)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc func toggleAuto(_ sender: NSMenuItem) {
        store.autoSwitchOnWaiting.toggle()
        sender.state = store.autoSwitchOnWaiting ? .on : .off
    }
}
