import SwiftUI

/// Small vector marks for known agents (simple stand-ins, not official logos).
/// Unknown agents fall back to a generic sparkle. Matching is by `agent` name.
struct AgentIcon: View {
    let agent: String
    var size: CGFloat = 14

    var body: some View {
        switch agent.lowercased() {
        case let a where a.contains("claude"):
            ClaudeBurst().stroke(Color(red: 0.85, green: 0.47, blue: 0.34),
                                 style: StrokeStyle(lineWidth: size * 0.14, lineCap: .round))
                .frame(width: size, height: size)
        case let a where a.contains("codex"):
            CodexMark().stroke(.white.opacity(0.9),
                               style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round, lineJoin: .round))
                .frame(width: size, height: size)
        default:
            Image(systemName: "sparkle").font(.system(size: size * 0.85)).foregroundStyle(.white.opacity(0.8))
                .frame(width: size, height: size)
        }
    }
}

private struct ClaudeBurst: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let rad = min(r.width, r.height) / 2
        let rays = 10
        for i in 0..<rays {
            let a = Double(i) / Double(rays) * 2 * .pi
            let len = rad * (i.isMultiple(of: 2) ? 1.0 : 0.72)
            p.move(to: CGPoint(x: c.x + cos(a) * rad * 0.22, y: c.y + sin(a) * rad * 0.22))
            p.addLine(to: CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len))
        }
        return p
    }
}

private struct CodexMark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRoundedRect(in: r.insetBy(dx: r.width * 0.06, dy: r.height * 0.06),
                         cornerSize: CGSize(width: r.width * 0.28, height: r.width * 0.28))
        // ">" prompt and "_" cursor
        p.move(to: CGPoint(x: r.minX + r.width * 0.30, y: r.minY + r.height * 0.34))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.46, y: r.minY + r.height * 0.50))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.30, y: r.minY + r.height * 0.66))
        p.move(to: CGPoint(x: r.minX + r.width * 0.54, y: r.minY + r.height * 0.68))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.72, y: r.minY + r.height * 0.68))
        return p
    }
}

/// Agent icon with a small state-colored dot at its bottom-right corner.
struct AgentBadge: View {
    let agent: String
    let state: AgentState
    var size: CGFloat = 16

    var body: some View {
        AgentIcon(agent: agent, size: size)
            .overlay(alignment: .bottomTrailing) {
                StatusDot(state: state, diameter: max(5, size * 0.4))
                    .id(state)
                    .overlay(Circle().stroke(.black, lineWidth: 1.5))
                    .offset(x: size * 0.22, y: size * 0.22)
            }
    }
}
