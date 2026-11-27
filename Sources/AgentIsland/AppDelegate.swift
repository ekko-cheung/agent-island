import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SessionStore()
    var server: EventServer?
    var notch: NotchWindowController?
    var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ n: Notification) {
        AgentHookInstaller.refreshScriptIfPresent()
        do { try AgentHookInstaller.migrateCodexSessionEndTimeout() }
        catch { NSLog("AgentIsland: cannot update the Codex SessionEnd timeout: \(error)") }
        store.autoSwitchOnWaiting = AppSettings.autoSwitchOnWaiting
        notch = NotchWindowController(store: store)
        let s = EventServer(store: store)
        do { try s.start() } catch { NSLog("AgentIsland: cannot listen on :\(s.port): \(error)") }
        server = s

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.tophalf.filled", accessibilityDescription: "Agent Island")
        let menu = NSMenu()
        menu.addItem(withTitle: "Listening on 127.0.0.1:\(s.port)", action: nil, keyEquivalent: "")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(runningPort: server?.port ?? AppSettings.port, store: store)))
            w.title = "Agent Island Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
