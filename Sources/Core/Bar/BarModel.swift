import Foundation

/// A bar that `wm.bar` describes: where it is, and the nodes of its three groups.
public struct BarSpec: Sendable, Equatable {
    public enum Position: String, Sendable, CaseIterable {
        case top, bottom, left, right
        public var isVertical: Bool { self == .left || self == .right }
    }

    public var position = Position.top
    /// The thickness: the height of a horizontal bar, the width of a vertical one.
    public var size: Double = 32
    /// The space between the bar and the edges of the screen.
    public var margin: Double = 0
    /// `all`, or a monitor selector as in `wm.rule`.
    public var displays = "all"
    /// Tiled windows stay out of the bar.
    public var reserve = true
    /// The radius of the blur behind the see-through parts of the bar and its popups. 0: none.
    public var blur = 0
    /// The look of the bar itself; its text style goes to every node that does not set one.
    public var style = BarStyle(spacing: 4, padding: BarInsets(top: 0, right: 8, bottom: 0, left: 8))
    /// Left (or top).
    public var start: [BarNode] = []
    public var center: [BarNode] = []
    /// Right (or bottom).
    public var end: [BarNode] = []

    public init() {}

    /// The menu extras that the bar shows.
    public var aliases: Set<String> {
        func find(_ node: BarNode) -> [String] {
            node.style.hidden ? [] : (node.kind == .alias ? [node.content] : (node.children + node.popup).flatMap(find))
        }
        return Set((start + center + end).flatMap(find))
    }
}

public struct BarInsets: Sendable, Equatable {
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var left: Double

    public init(top: Double = 0, right: Double = 0, bottom: Double = 0, left: Double = 0) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }
}

/// The glass behind a bar or a node. `clear` is the more transparent one.
public enum BarMaterial: String, Sendable, CaseIterable { case glass, clear }

/// How a node looks. `nil` means "as the parent" for the text style, and "from the content" for the sizes.
public struct BarStyle: Sendable, Equatable {
    /// Where the children are across the direction of their container.
    public enum Align: String, Sendable, CaseIterable { case start, center, end, stretch }
    public enum Weight: String, Sendable, CaseIterable { case regular, medium, semibold, bold }

    public var spacing: Double
    public var padding: BarInsets
    public var align = Align.center
    /// The share of the free space of the container that the node takes.
    public var grow: Double?
    public var width: Double?
    public var height: Double?
    public var minWidth: Double?
    public var maxWidth: Double?
    public var minHeight: Double?
    public var maxHeight: Double?
    public var color: Color?
    /// With a `material`, the tint of the glass.
    public var background: Color?
    public var material: BarMaterial?
    public var radius: Double = 0
    public var borderColor: Color?
    public var borderWidth: Double = 0
    public var font: String?
    public var fontSize: Double?
    public var fontWeight: Weight?
    public var hidden = false

    public init(spacing: Double = 0, padding: BarInsets = BarInsets()) {
        self.spacing = spacing
        self.padding = padding
    }
}

public struct BarNode: Sendable, Equatable {
    /// A `box` is a row in a horizontal bar and a column in a vertical one.
    public enum Kind: String, Sendable, CaseIterable { case row, column, box, text, icon, image, spacer, alias, slider }
    public enum Event: String, Sendable, CaseIterable { case click, scroll, hover, drop, change }

    /// Names the node when an event goes back to Lua.
    public var key: Int
    public var kind: Kind
    public var style: BarStyle
    /// The text of a `text` or `icon`, the path of an `image`, the id of the menu extra of an `alias`, or the value (0 to 100)
    /// of a `slider`.
    public var content: String
    /// The name of an SF Symbol, for an `icon`.
    public var symbol: String?
    /// The bundle id of the app whose icon an `icon` shows.
    public var app: String?
    public var events: Set<Event>
    public var children: [BarNode]
    /// What the node gives to the node that it is dropped on. A node without it cannot be dragged.
    public var drag: String?
    /// The modifier keys (`cmd`, `alt`, `ctrl`, `shift`) of which one must be held to start the drag. Empty: none.
    public var dragModifiers: Set<String> = []
    /// A click on it closes the popup that it is in.
    public var closesPopup = false
    /// The tree of the panel that a click opens: none or one node.
    public var popup: [BarNode]

    public init(
        key: Int = 0, kind: Kind, style: BarStyle = BarStyle(), content: String = "", symbol: String? = nil, app: String? = nil,
        events: Set<Event> = [], children: [BarNode] = [], drag: String? = nil, popup: [BarNode] = []
    ) {
        self.key = key
        self.kind = kind
        self.style = style
        self.content = content
        self.symbol = symbol
        self.app = app
        self.events = events
        self.children = children
        self.drag = drag
        self.popup = popup
    }
}
