import CoreGraphics
import Core

public struct WindowInfo: Sendable, Equatable {
    public var id: WindowID
    public var pid: Int32
    public var bundleID: String
    public var appName: String
    public var title: String
    public var role: String
    public var subrole: String
    /// `AXIdentifier`: tells apart windows that have the same title (a settings window and a document). Empty when the app sets none.
    public var identifier: String
    public var frame: CGRect
    public var isMinimized: Bool
    public var isFullscreen: Bool

    /// Standard windows are tiled; dialogs and palettes float; everything else (popups, helpers) is ignored. A system dialog
    /// without a title is a helper that no one sees (Rex keeps one off screen), not a dialog.
    public var kind: Kind {
        switch subrole {
        case "AXStandardWindow": .standard
        case "AXSystemDialog" where title.isEmpty: .ignored
        case "AXDialog", "AXSystemDialog", "AXFloatingWindow": .floating
        default: .ignored
        }
    }

    public enum Kind: Sendable { case standard, floating, ignored }
}
