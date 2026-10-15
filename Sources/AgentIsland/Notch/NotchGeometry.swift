import AppKit

struct NotchGeometry {
    let screen: NSScreen
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let hasNotch: Bool

    static func current() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        if screen.safeAreaInsets.top > 0,
           let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NotchGeometry(screen: screen, notchWidth: screen.frame.width - l.width - r.width,
                                 notchHeight: screen.safeAreaInsets.top, hasNotch: true)
        }
        return NotchGeometry(screen: screen, notchWidth: 180, notchHeight: 28, hasNotch: false)
    }

    /// Window frame (top-centered on the notch) for a given content size.
    func frame(width: CGFloat, height: CGFloat) -> NSRect {
        NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height, width: width, height: height)
    }
}
