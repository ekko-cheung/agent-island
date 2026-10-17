import SwiftUI

extension AgentState {
    var color: Color {
        switch self {
        case .running: return .green
        case .waiting: return .orange
        case .idle: return .gray
        case .done: return .blue
        case .error: return .red
        case .ended: return .gray
        }
    }
    var label: String {
        switch self {
        case .running: return "Running"
        case .waiting: return "Needs you"
        case .idle: return "Idle"
        case .done: return "Done"
        case .error: return "Error"
        case .ended: return "Ended"
        }
    }
}

struct StatusDot: View {
    let state: AgentState
    var diameter: CGFloat = 9
    @State private var pulse = false
    var body: some View {
        Circle()
            .fill(state.color)
            .frame(width: diameter, height: diameter)
            .opacity(state == .running || state == .waiting ? (pulse ? 0.35 : 1) : 1)
            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
    }
}

struct NotchView: View {
    let store: SessionStore
    let ui: NotchUIState
    let onHover: (Bool) -> Void

    private var collapsedWidth: CGFloat {
        ui.geometry.notchWidth + (store.sessions.isEmpty ? 0 : NotchWindowController.sideExtension * 2)
    }

    var body: some View {
        let width = ui.expanded ? NotchWindowController.expandedSize.width : collapsedWidth
        let height = ui.expanded ? NotchWindowController.expandedSize.height : ui.geometry.notchHeight

        ZStack(alignment: .top) {
            UnevenRoundedRectangle(bottomLeadingRadius: ui.expanded ? 24 : 12,
                                   bottomTrailingRadius: ui.expanded ? 24 : 12)
                .fill(.black)
            if ui.expanded { expanded } else { collapsed }
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .onScrollWheel { dx in if abs(dx) > 2 { store.cycle(dx > 0 ? -1 : 1) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: ui.expanded)
    }

    @ViewBuilder private var collapsed: some View {
        if let s = store.current {
            // Content lives only in the two side areas; the middle is the physical notch.
            let side = NotchWindowController.sideExtension
            HStack(spacing: 0) {
                AgentBadge(agent: s.agent, state: s.state)
                    .frame(width: side, alignment: .center)
                Spacer(minLength: 0).frame(width: ui.geometry.notchWidth)
                Text(store.sessions.count > 1 ? "\(store.currentIndex + 1)/\(store.sessions.count)" : s.state.label)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 8)
                    .frame(width: side, alignment: .center)
            }
        }
    }

    @ViewBuilder private var expanded: some View {
        VStack(alignment: .leading, spacing: 10) {
            Spacer().frame(height: ui.geometry.notchHeight)
            if let s = store.current {
                HStack(spacing: 8) {
                    AgentBadge(agent: s.agent, state: s.state, size: 18)
                    Text(s.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(s.agent).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                    Spacer()
                    Text(s.state.label).font(.system(size: 11, weight: .medium)).foregroundStyle(s.state.color)
                }
                Text(s.message.isEmpty ? " " : s.message)
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                Spacer(minLength: 0)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.sessions) { t in
                            Button { store.select(t.id) } label: {
                                HStack(spacing: 5) {
                                    AgentBadge(agent: t.agent, state: t.state, size: 12)
                                    Text(t.title).font(.system(size: 11)).lineLimit(1)
                                }
                                .padding(.horizontal, 9).padding(.vertical, 4)
                                .background(Capsule().fill(.white.opacity(t.id == s.id ? 0.22 : 0.08)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } else {
                Spacer()
                Text("No agent connected").font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22).padding(.bottom, 14)
    }
}

// Horizontal two-finger scroll → session switching.
private struct ScrollWheelModifier: ViewModifier {
    let handler: (CGFloat) -> Void
    func body(content: Content) -> some View {
        content.overlay(ScrollCatcher(handler: handler).allowsHitTesting(false))
    }
}

private struct ScrollCatcher: NSViewRepresentable {
    let handler: (CGFloat) -> Void
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        context.coordinator.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { e in
            if e.phase == .began || e.phase == [] { context.coordinator.acc = 0 }
            context.coordinator.acc += e.scrollingDeltaX
            if abs(context.coordinator.acc) > 30 {
                handler(context.coordinator.acc); context.coordinator.acc = 0
            }
            return e
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var monitor: Any?; var acc: CGFloat = 0 }
}

extension View {
    func onScrollWheel(_ handler: @escaping (CGFloat) -> Void) -> some View {
        modifier(ScrollWheelModifier(handler: handler))
    }
}
