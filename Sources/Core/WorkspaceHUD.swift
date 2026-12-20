import CoreGraphics
import Foundation

/// `hud`: a short card that shows the workspace you switched to, with the apps that are on it.
public struct HUDSettings: Sendable, Equatable {
    public enum Style: String, CaseIterable, Sendable { case icons, layout }
    public enum Position: String, CaseIterable, Sendable { case top, bottom }

    public static let durationRange = 0.2...10.0

    public var enabled = false
    public var style = Style.icons
    public var position = Position.bottom
    /// Seconds that the card stays after a switch (and while the pointer is over it).
    public var duration = 1.2

    public init() {}
}

/// One app on the workspace, for the card.
public struct HUDIcon: Sendable, Equatable {
    public var bundleID: String
    public var name: String
    /// The first window of the app floats.
    public var floating: Bool

    public init(bundleID: String, name: String, floating: Bool = false) {
        self.bundleID = bundleID
        self.name = name
        self.floating = floating
    }
}

/// One window of the workspace, with the frame that the layout gives it.
public struct HUDWindow: Sendable, Equatable {
    public var bundleID: String
    public var appName: String
    public var frame: CGRect
    public var floating: Bool

    public init(bundleID: String, appName: String, frame: CGRect, floating: Bool = false) {
        self.bundleID = bundleID
        self.appName = appName
        self.frame = frame
        self.floating = floating
    }
}

/// What the card shows.
public struct HUDContent: Sendable, Equatable {
    public var workspace: String
    /// The apps in the order of their first window, each once.
    public var icons: [HUDIcon]
    /// The windows as rectangles of the unit square: the work area is `0...1` on both sides. Same order as `windows`.
    public var tiles: [HUDTile]
    /// The width of the work area divided by its height.
    public var aspect: CGFloat

    public struct HUDTile: Sendable, Equatable {
        public var icon: HUDIcon
        public var rect: CGRect
    }

    public init(workspace: String, icons: [HUDIcon], tiles: [HUDTile], aspect: CGFloat) {
        self.workspace = workspace
        self.icons = icons
        self.tiles = tiles
        self.aspect = aspect
    }

    /// The tiles of `size` points, with the coordinates of a view that has its origin at the bottom left, for drawing.
    public func rects(in size: CGSize) -> [CGRect] {
        tiles.map { tile in
            CGRect(
                x: tile.rect.minX * size.width, y: (1 - tile.rect.maxY) * size.height,
                width: tile.rect.width * size.width, height: tile.rect.height * size.height)
        }
    }
}

public enum HUDModel {
    /// The card of `workspace`: `windows` are its windows in the order of the layout, `area` the work area of the monitor.
    public static func content(workspace: String, windows: [HUDWindow], area: CGRect) -> HUDContent {
        var icons: [HUDIcon] = []
        var tiles: [HUDContent.HUDTile] = []
        for window in windows {
            let name = window.appName.isEmpty ? window.bundleID : window.appName
            if !icons.contains(where: { $0.bundleID == window.bundleID }) {
                icons.append(HUDIcon(bundleID: window.bundleID, name: name, floating: window.floating))
            }
            let icon = icons.first { $0.bundleID == window.bundleID } ?? HUDIcon(bundleID: window.bundleID, name: name)
            tiles.append(HUDContent.HUDTile(icon: icon, rect: unit(window.frame, in: area)))
        }
        let aspect = area.height > 0 ? area.width / area.height : 1.6
        return HUDContent(workspace: workspace, icons: icons, tiles: tiles, aspect: aspect)
    }

    /// `frame` in the unit square of `area`, cut to it. A frame that is outside (a window parked at a corner) has no size.
    static func unit(_ frame: CGRect, in area: CGRect) -> CGRect {
        guard area.width > 0, area.height > 0 else { return .zero }
        let clipped = frame.intersection(area)
        guard !clipped.isNull else { return .zero }
        return CGRect(
            x: (clipped.minX - area.minX) / area.width, y: (clipped.minY - area.minY) / area.height,
            width: clipped.width / area.width, height: clipped.height / area.height)
    }
}
