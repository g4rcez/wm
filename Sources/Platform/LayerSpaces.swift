import AppKit
import Core
import PrivateApi

/// Keeps windows of other apps above all others (`window layer`). macOS does not let an app change the level of a window that is
/// not its own, but a Space that wm makes can have a level, and a window can be moved into it. There is one Space per layer.
/// When wm ends, also by a crash, macOS removes the Spaces and gives the windows back.
@MainActor
public enum LayerSpaces {
    private static var spaces: [Int: UInt64] = [:]
    private static var held: [WindowID: Int] = [:]
    /// The desktop that each window came from.
    private static var desktops: [WindowID: UInt64] = [:]
    /// The Space for the panels of wm, above the layers.
    private static var panels: UInt64 = 0

    public static var isSupported: Bool { wm_spaces_support() & 8 != 0 }

    public static func holds(_ id: WindowID) -> Bool { held[id] != nil }

    /// Puts exactly these windows in their layers. Returns the ones that left: they are on the desktop that they came from.
    @discardableResult
    public static func show(_ layers: [WindowID: Int]) -> [WindowID] {
        guard isSupported, !layers.isEmpty || !held.isEmpty else { return [] }
        for (id, layer) in held where layers[id] != layer {
            if let space = spaces[layer], let desktop = desktop(for: id) { wm_layer_remove(space, id, desktop) }
        }
        // A Space that no window uses stays for the next time: when it goes, macOS can lose a window that is still on its way out.
        for (layer, level) in WindowLayer.levels(of: Set(layers.values)) {
            let space = spaces[layer] ?? wm_layer_create()
            spaces[layer] = space
            wm_layer_set_level(space, Int32(level))
        }
        // Asked each time: macOS or another tool may have moved the window to a desktop.
        for (id, layer) in layers {
            guard let space = spaces[layer], !wm_layer_holds(space, id) else { continue }
            if let desktop = NativeSpaces.space(of: id) { desktops[id] = desktop }
            wm_layer_add(space, id)
        }
        let left = held.keys.filter { layers[$0] == nil }
        for id in left { desktops[id] = nil }
        held = layers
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
