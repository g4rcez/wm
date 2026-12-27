import CoreGraphics

/// macOS does not move a window by its title bar while the window is in a Space of wm (`window layer`, `window private`), so wm does it.
public enum TitleBarSpace {
    /// The Accessibility roles of a title bar and a toolbar where nothing is to click. A press on a button, a tab or a text
    /// field belongs to the app.
    private static let empty: Set<String> = ["AXWindow", "AXToolbar", "AXGroup", "AXStaticText", "AXTabGroup", "AXSplitGroup", "AXImage"]
    private static let slack = 3.0

    /// `role` is what lies under the pointer; `nil` when the app names nothing there.
    public static func moves(role: String?) -> Bool { role.map(empty.contains) ?? true }

    /// Which sides a press at `point` takes hold of, as macOS has it: near an edge that one, near a corner both. `nil` further inside.
    public static func resizeAxes(at point: CGPoint, in frame: CGRect) -> (horizontal: Bool, vertical: Bool)? {
        let edge = 5.0, corner = 14.0
        let x = min(point.x - frame.minX, frame.maxX - point.x), y = min(point.y - frame.minY, frame.maxY - point.y)
        guard min(x, y) <= edge else { return nil }
        return (x <= corner, y <= corner)
    }

    /// A hand shakes in a click: only a longer way is a drag.
    public static func isDrag(dx: Double, dy: Double) -> Bool { dx * dx + dy * dy > slack * slack }
}
