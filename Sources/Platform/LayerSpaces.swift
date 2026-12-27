import AppKit
import Core
import PrivateApi

/// Keeps windows of other apps above all others (`window layer`). macOS does not let an app change the level of a window that is
/// not its own, but a Space that wm makes can have a level, and a window can be moved into it. There is one Space per layer.
/// A private window (`window private`) has a Space of its own at the level of the desktops, which is drawn out of sight.
/// When wm ends, also by a crash, macOS removes the Spaces and gives the windows back.
@MainActor
public enum LayerSpaces {
    private enum Place: Hashable {
        case layer(Int)
        case hidden(WindowID)
    }

    /// Further than any set of monitors is wide: where a private window waits until its place is known.
    private static let farAway: CGFloat = 100_000

    private static var spaces: [Place: UInt64] = [:]
    private static var held: [WindowID: Place] = [:]
    private static var shifts: [WindowID: CGVector] = [:]
    /// The desktop that each window came from.
    private static var desktops: [WindowID: UInt64] = [:]
    /// The Space for the panels of wm, above the layers.
    private static var panels: UInt64 = 0

    public static var isSupported: Bool { wm_spaces_support() & 8 != 0 }

    public static var canHide: Bool { wm_spaces_support() & 16 != 0 }

    public static func holds(_ id: WindowID) -> Bool { held[id] != nil }

    /// How far from its own place macOS has a private window, and so where it takes clicks. `nil` when it is not hidden.
    public static func shift(of id: WindowID) -> CGVector? { shifts[id] }

    public static func shift(_ id: WindowID, by distance: CGVector) {
        guard held[id] == .hidden(id), shifts[id] != distance, let space = spaces[.hidden(id)] else { return }
        shifts[id] = distance
        wm_layer_shift(space, distance.dx, distance.dy)
    }

    public static var isEmpty: Bool { held.isEmpty }

    /// macOS puts a window on the desktop too when its app comes to the front, and then draws it nowhere. Takes such windows back
    /// from the desktop and returns them.
    public static func takeBack() -> [WindowID] {
        held.compactMap { id, place in spaces[place].map { wm_layer_keep_only($0, id) } == true ? id : nil }
    }

    /// A menu, a popup or the sharing button of macOS, in the Space of a private window.
    public static func isPartOfHidden(_ id: WindowID) -> Bool {
        held.contains { $0.value == .hidden($0.key) && $0.key != id && isBeside($0.key, id) }
    }

    /// Whether macOS put `other` (a menu, a popup) in the Space of the private window `id`.
    public static func isBeside(_ id: WindowID, _ other: WindowID) -> Bool {
        spaces[.hidden(id)].map { wm_layer_holds($0, other) } ?? false
    }

    /// Puts exactly these windows in their layers, and exactly the windows of `hidden` out of sight. Returns the ones that left: they are on the desktop that they came from.
    @discardableResult
    public static func show(_ layers: [WindowID: Int], hidden: [WindowID] = []) -> [WindowID] {
        var places = layers.mapValues(Place.layer)
        if canHide { for id in hidden { places[id] = .hidden(id) } }
        guard isSupported, !places.isEmpty || !held.isEmpty else { return [] }
        for (id, place) in held where places[id] != place {
            if let space = spaces[place], let desktop = desktop(for: id) { wm_layer_remove(space, id, desktop) }
            shifts[id] = nil
            WindowList.setHidden(id, false)
        }
        // A Space that no window uses stays for the next time: when it goes, macOS can lose a window that is still on its way out.
        for (layer, level) in WindowLayer.levels(of: Set(layers.values)) {
            let space = spaces[.layer(layer)] ?? wm_layer_create()
            spaces[.layer(layer)] = space
            wm_layer_set_level(space, Int32(level))
        }
        for id in hidden where canHide && shifts[id] == nil {
            let space = spaces[.hidden(id)] ?? wm_layer_create()
            spaces[.hidden(id)] = space
            // Before the window is in it, so that the window never shows on its way.
            wm_layer_shift(space, farAway, farAway)
            shifts[id] = CGVector(dx: farAway, dy: farAway)
            WindowList.setHidden(id, true)
        }
        // Asked each time: macOS or another tool may have moved the window to a desktop.
        for (id, place) in places {
            guard let space = spaces[place], !wm_layer_holds(space, id) else { continue }
            if let desktop = NativeSpaces.space(of: id) { desktops[id] = desktop }
            wm_layer_add(space, id)
        }
        let left = held.keys.filter { places[$0] == nil }
        for id in left { desktops[id] = nil }
        held = places
        return left
    }

    /// The desktop that the window came from, or the first one when the user removed it.
    private static func desktop(for id: WindowID) -> UInt64? {
        let all = NativeSpaces.listings().flatMap(\.display.spaces)
        return desktops[id].flatMap { all.contains($0) ? $0 : nil } ?? all.first
    }

    /// Puts a panel of wm above the layers. Call it when the panel is on screen. It does nothing while no window has a layer.
    public static func lift(_ panel: NSWindow) {
        guard !held.isEmpty else { return }
        if panels == 0 {
            panels = wm_layer_create()
            wm_layer_set_level(panels, Int32(WindowLayer.panelLevel))
        }
        let id = WindowID(panel.windowNumber)
        if !wm_layer_holds(panels, id) { wm_layer_add(panels, id) }
    }
}
