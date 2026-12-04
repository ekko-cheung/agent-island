import AppKit
import SwiftUI
import Observation

@Observable
@MainActor
final class NotchUIState {
    var expanded = false
    var geometry = NotchGeometry.current()
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchWindowController {
    static let expandedSize = CGSize(width: 440, height: 210)
    static let sideExtension: CGFloat = 76

    private let store: SessionStore
    private let ui = NotchUIState()
    private let panel: NotchPanel
    private var collapseTask: Task<Void, Never>?

    init(store: SessionStore) {
        self.store = store
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false
        panel.contentView = NSHostingView(rootView: NotchView(store: store, ui: ui,
                                                              onHover: { [weak self] in self?.setExpanded($0) }))
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }
        reposition()
        if !store.sessions.isEmpty { panel.orderFrontRegardless() }
        startTracking()
    }

    private var collapsedSize: CGSize {
        let g = ui.geometry
        let extra = store.sessions.isEmpty ? 0 : Self.sideExtension * 2
        return CGSize(width: g.notchWidth + extra, height: g.notchHeight)
    }

    func reposition() {
        ui.geometry = NotchGeometry.current()
        applyFrame()
    }

    private func applyFrame() {
        let s = ui.expanded ? Self.expandedSize : collapsedSize
        panel.setFrame(ui.geometry.frame(width: s.width, height: s.height), display: true)
    }

    private var hovering = false
    private var collapsing = false

    private var shouldOpenForPrompt: Bool {
        if store.currentPrompt != nil { return true }
        guard store.autoSwitchOnWaiting, let session = store.current, session.state == .question else { return false }
        return Date().timeIntervalSince(session.updatedAt) < 8
    }

    private func setExpanded(_ v: Bool) {
        hovering = v
        v ? expand() : scheduleCollapse()
    }

    private func expand() {
        collapseTask?.cancel()
        collapsing = false
        guard !store.sessions.isEmpty else { return }  // nothing to show: stay collapsed
        ui.expanded = true
        applyFrame()
    }

    private func scheduleCollapse() {
        guard ui.expanded, !collapsing else { return }
        collapsing = true
        collapseTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            if hovering || shouldOpenForPrompt { collapsing = false; return }
            ui.expanded = false
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            applyFrame()
            collapsing = false
        }
    }

    /// Shows the panel while there are sessions and prunes sessions whose agents exited.
    private func startTracking() {
        var wasEmpty = store.sessions.isEmpty
        Task { @MainActor in
            var tick = 0
            while true {
                try? await Task.sleep(for: .milliseconds(150))
                tick += 1
                if tick % 13 == 0 { store.prune() }
                let isEmpty = store.sessions.isEmpty
                if isEmpty != wasEmpty {
                    wasEmpty = isEmpty
                    if isEmpty {
                        collapseTask?.cancel()
                        collapsing = false
                        hovering = false
                        ui.expanded = false
                        panel.orderOut(nil)
                    } else {
                        applyFrame()
                        panel.orderFrontRegardless()
                    }
                }
                guard !isEmpty else { continue }
                if shouldOpenForPrompt {
                    if !ui.expanded { expand() }
                } else if ui.expanded && !hovering {
                    scheduleCollapse()
                }
            }
        }
    }
}
