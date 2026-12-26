import CoreGraphics

/// Where macOS draws a private window (`window private`): out of sight, moved by one distance, while the app and the
/// Accessibility API still see it at its own place. One pixel stays at the corner of a screen, because an app stops drawing a
/// window that is not visible at all.
public enum PrivateShift {
    /// The bottom right corner of the monitor that ends furthest to the right: what sticks out of it is on no other monitor.
    public static func corner(of monitors: [CGRect]) -> CGPoint {
        let last = monitors.max { $0.maxX < $1.maxX } ?? .zero
        return CGPoint(x: last.maxX - 1, y: last.maxY - 1)
    }

    /// How far to move a window that is at `origin`. On its way to `next` it must not come back into view, so the place that is
    /// further to the left and to the top counts.
    public static func distance(from origin: CGPoint, next: CGPoint?, corner: CGPoint) -> CGVector {
        let next = next ?? origin
        return CGVector(dx: corner.x - min(origin.x, next.x), dy: corner.y - min(origin.y, next.y))
    }

    /// Whether a mouse event over the picture goes to the place where macOS has the window. An open menu follows the real pointer
    /// for its highlight, so only its clicks are moved.
    public static func movesEvent(isPointerMove: Bool, menuIsOpen: Bool) -> Bool { !(isPointerMove && menuIsOpen) }
}
