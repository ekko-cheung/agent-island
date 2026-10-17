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
    static let expandedSize = CGSize(width: 440, height: 190)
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
        panel.orderFrontRegardless()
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

    private func setExpanded(_ v: Bool) {
        collapseTask?.cancel()
        if v && store.sessions.isEmpty { return }  // nothing to show: stay collapsed
        if v {
            ui.expanded = true
            applyFrame()
        } else {
            collapseTask = Task {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                ui.expanded = false
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                applyFrame()
            }
        }
    }

    /// Keeps the collapsed panel width in sync with whether any sessions exist.
    private func startTracking() {
        Task { @MainActor in
            var last = store.sessions.isEmpty
            while true {
                try? await Task.sleep(for: .milliseconds(300))
                store.prune()
                if store.sessions.isEmpty != last {
                    last = store.sessions.isEmpty
                    if !ui.expanded { applyFrame() }
                }
                if store.sessions.isEmpty && ui.expanded { setExpanded(false) }
            }
        }
    }
}
