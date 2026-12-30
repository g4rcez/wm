import Core
import Foundation

/// The pages of the Settings window that list settings of `wm.config`.
public enum SettingsPane: String, CaseIterable, Sendable {
    case general, layout, appearance, animations, mouse

    public var title: String {
        switch self {
        case .general: "General"
        case .layout: "Layout"
        case .appearance: "Appearance"
        case .animations: "Animations"
        case .mouse: "Mouse & Trackpad"
        }
    }
}

/// One setting of `wm.config` that the Settings window shows: its key, its kind and range, and its default. The window builds
/// its controls from this list, and `wm config` reads the same keys. A default that comes from `Settings()` cannot drift from
/// the real one; a setting with no default (`nil`) is "automatic": wm decides.
public struct SettingDescriptor: Identifiable, Sendable {
    public enum Kind: Sendable {
        case bool
        case int(ClosedRange<Int>)
        case number(ClosedRange<Double>)
        case choice([String])
        case color
        case text
    }

    public var id: String { path }
    /// The dotted key, like `gaps.inner`.
    public let path: String
    public let pane: SettingsPane
    /// The heading inside the page.
    public let group: String
    public let title: String
    public let help: String
    public let kind: Kind
    public let defaultValue: SettingsValue?

    /// The path as the keys of the table: `["gaps", "inner"]`.
    public var keys: [String] { path.split(separator: ".").map(String.init) }
}

public enum SettingsSchema {
    private static let defaults = Settings()

    public static func descriptors(in pane: SettingsPane) -> [SettingDescriptor] { all.filter { $0.pane == pane } }

    public static func descriptor(for path: String) -> SettingDescriptor? { all.first { $0.path == path } }

    /// The groups of a page, in order, each with its settings.
    public static func groups(in pane: SettingsPane) -> [(title: String, settings: [SettingDescriptor])] {
        var order: [String] = []
        for item in descriptors(in: pane) where !order.contains(item.group) { order.append(item.group) }
        return order.map { name in (name, descriptors(in: pane).filter { $0.group == name }) }
    }

    /// The settings of every page that have all the words of `query` in their title, help, key, heading or page.
    public static func search(_ query: String) -> [SettingDescriptor] {
        all.filter { matches(query, [$0.title, $0.help, $0.path, $0.group, $0.pane.title]) }
    }

    /// Whether each word of `query` is in one of `texts`. An empty query matches nothing.
    public static func matches(_ query: String, _ texts: [String]) -> Bool {
        let words = query.split(separator: " ")
        return !words.isEmpty && words.allSatisfy { word in texts.contains { $0.localizedStandardContains(word) } }
    }

    // MARK: Builders

    private static func flag(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ value: Bool) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .bool, defaultValue: .scalar(.bool(value)))
    }

    private static func count(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ range: ClosedRange<Int>, _ value: Int) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .int(range), defaultValue: .scalar(.int(value)))
    }

    private static func number(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ range: ClosedRange<Double>, _ value: Double?) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .number(range), defaultValue: value.map { .scalar(.double($0)) })
    }

    private static func choice(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ options: [String], _ value: String?) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .choice(options), defaultValue: value.map { .scalar(.string($0)) })
    }

    private static func choice<E: CaseIterable & RawRepresentable>(
        _ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ value: E?
    ) -> SettingDescriptor where E.RawValue == String {
        choice(pane, group, path, title, help, E.allCases.map(\.rawValue), value?.rawValue)
    }

    private static func paint(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ value: Color) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .color, defaultValue: .scalar(.string(hex(value))))
    }

    private static func text(_ pane: SettingsPane, _ group: String, _ path: String, _ title: String, _ help: String, _ value: String?) -> SettingDescriptor {
        SettingDescriptor(path: path, pane: pane, group: group, title: title, help: help, kind: .text, defaultValue: value.map { .scalar(.string($0)) })
    }

    /// `#rrggbb`, or `#rrggbbaa` when the color is not opaque.
    public static func hex(_ color: Color) -> String {
        func byte(_ value: Double) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
        let base = String(format: "#%02x%02x%02x", byte(color.red), byte(color.green), byte(color.blue))
        return color.alpha < 1 ? base + String(format: "%02x", byte(color.alpha)) : base
    }

    // MARK: The list

    public static let all: [SettingDescriptor] = {
        let d = defaults
        let general = SettingsPane.general, layout = SettingsPane.layout, look = SettingsPane.appearance
        let motion = SettingsPane.animations, mouse = SettingsPane.mouse
        return [
            flag(general, "Startup", "start_at_login", "Start at login", "Only when wm runs as wm.app.", d.startAtLogin),
            flag(general, "Startup", "pause_on_builtin_display", "Pause on the laptop screen", "Stop tiling while only the built-in display is connected, and start again when an external display comes.", d.pauseOnBuiltinDisplay),
            flag(general, "Focus", "focus_follows_mouse.enabled", "Focus follows the mouse", "The window under the pointer takes the focus.", d.focusFollowsMouse.enabled),
            flag(general, "Focus", "focus_follows_mouse.only_fully_visible", "Only a window that is fully visible", "Focus follows the mouse only for a window that no other window covers.", d.focusFollowsMouse.onlyFullyVisible),
            flag(general, "Focus", "mouse_follows_focus", "Mouse follows focus", "The pointer moves to the center of the window that a command focuses.", d.mouseFollowsFocus),
            flag(general, "Focus", "wrap_focus", "Wrap focus", "Go around to the other side instead of stopping at the edge of the workspace.", d.wrapFocus),
            flag(general, "Workspaces", "workspace_back_and_forth", "Back and forth", "`workspace N` while N is shown goes back to the previous workspace.", d.workspaceBackAndForth),
            flag(general, "Workspace card", "hud.enabled", "Show a card when you switch", "A card with the workspace and its apps. Right-click an icon to make a rule for the app.", d.hud.enabled),
            choice(general, "Workspace card", "hud.style", "Style", "Icons of the apps, or a small picture of the layout.", d.hud.style),
            choice(general, "Workspace card", "hud.position", "Position", "Under the menu bar, or above the Dock.", d.hud.position),
            number(general, "Workspace card", "hud.duration", "Seconds on screen", "It stays while the pointer is over it.", HUDSettings.durationRange, d.hud.duration),
            text(general, "Window card", "card.hold", "Hold to open", "Modifiers that open the card of the window under the pointer when held alone, like alt-shift. Empty: only `wm window card`.", ""),
            count(general, "Window card", "card.delay", "Hold for (ms)", "How long the modifiers are held before the card opens.", CardSettings.delayRange, d.card.delay),

            choice(layout, "Layout", "layout", "Default layout", "The layout of a workspace that has no layout of its own.", d.layout),
            number(layout, "Gaps", "gaps.inner", "Between windows", "In points.", 0...100, Double(d.gaps.inner)),
            number(layout, "Gaps", "gaps.outer", "Around the screen", "In points. Each side can have its own value in init.lua.", 0...100, Double(d.gaps.top)),
            flag(layout, "Gaps", "gaps.smart", "Smart gaps", "A workspace with one tiled window has no gaps.", d.gaps.smart),
            number(layout, "Tiling", "tiling.split_ratio", "Split ratio", "The size of the first window of a split.", 0.1...0.9, d.tiling.splitRatio),
            choice(layout, "Tiling", "tiling.force_split", "New window goes", "Which side of the split a new window takes.", d.tiling.forceSplit),
            flag(layout, "Tiling", "tiling.preserve_split", "Keep the direction of a split", "A split keeps its direction when a window closes.", d.tiling.preserveSplit),
            flag(layout, "Tiling", "tiling.smart_split", "Smart split", "Split along the longer side of the window.", d.tiling.smartSplit),
            flag(layout, "Tiling", "tiling.split_under_pointer", "Split under the pointer", "A new window splits the window under the pointer, not the focused one.", d.tiling.splitUnderPointer),
            number(layout, "Scrolling", "scrolling.default_width", "Column width", "Of the work area, for a new column.", 0.05...1, d.scrolling.defaultWidth),
            choice(layout, "Scrolling", "scrolling.center", "Center the focused column", "Never, always, or only when the columns do not fit.", ["never", "always", "on-overflow"], d.scrolling.center.rawValue),
            flag(layout, "Scrolling", "scrolling.always_center_single_column", "Center a single column", "One column goes in the middle of the screen.", d.scrolling.alwaysCenterSingleColumn),
            choice(layout, "Scrolling", "scrolling.default_column_display", "Windows of a column", "One above another, or as tabs.", d.scrolling.defaultColumnDisplay),
            choice(layout, "Scrolling", "scrolling.single_window_fit", "A single window", "Keep its width, or fill the screen.", d.scrolling.singleWindowFit),

            choice(look, "Overlays", "appearance.style", "Style", "The look of the palette, the switcher and the other panels.", d.appearance.style),
            choice(look, "Overlays", "appearance.density", "Density", "How much room the panels take.", d.appearance.density),
            choice(look, "Overlays", "appearance.theme", "Light or dark", "Automatic follows the system.", d.appearance.theme),
            choice(look, "Overlays", "appearance.material", "Blur", "The material behind a panel; none is a flat color.", d.appearance.material),
            number(look, "Overlays", "appearance.radius", "Corner radius", "Automatic: the style decides.", AppearanceSettings.radiusRange, d.appearance.radius),
            number(look, "Overlays", "appearance.font_size", "Font size", "Automatic: the system size.", AppearanceSettings.fontSizeRange, d.appearance.fontSize),
            choice(look, "Menu bar", "menubar.style", "Workspaces", "The names as text, or a pill for each workspace with the icons of its apps. A click on a pill goes there.", d.menuBar.style),
            choice(look, "Menu bar", "menubar.workspaces", "Show", "Every workspace that has windows, or only the one in focus.", d.menuBar.workspaces),
            flag(look, "Focus border", "border.enabled", "Draw a border", "A ring around the focused window.", d.border.enabled),
            number(look, "Focus border", "border.width", "Width", "In points.", 0...20, Double(d.border.width)),
            number(look, "Focus border", "border.radius", "Corner radius", "In points.", 0...40, Double(d.border.radius)),
            paint(look, "Focus border", "border.active", "Focused color", "A hex color, like #89b4fa.", d.border.active),
            paint(look, "Focus border", "border.inactive", "Other windows", "A hex color; transparent draws nothing.", d.border.inactive),
            flag(look, "Dimming", "dim.enabled", "Dim the other windows", "A layer over the windows that do not have the focus.", d.dim.enabled),
            number(look, "Dimming", "dim.amount", "How dark", "0 is not at all.", 0...DimSettings.maxAmount, d.dim.amount),

            flag(motion, "Animations", "animations.enabled", "Animations", "The master switch: off, nothing animates.", d.animations.enabled),
            number(motion, "Animations", "animations.fps", "Frames per second", "30 to 240, capped by the display.", 30...240, d.animations.fps),
            number(motion, "Animations", "animations.rate", "Stiffness", "The spring of the moves of windows: higher is faster.", 1...60, d.animations.rate),
            flag(motion, "Windows", "animations.windows.enabled", "Animate moves and resizes", "", d.animations.windows.enabled),
            flag(motion, "Windows", "animations.windows.native", "Let each app draw the move", "The app animates, wm writes the new frame once.", d.animations.windows.native),
            flag(motion, "Windows", "animations.windows.pictures", "Slide pictures of the windows", "Needs Screen Recording.", d.animations.windows.pictures),
            choice(motion, "Workspaces", "animations.workspaces.style", "Switch effect", "How the windows of a workspace come in.", d.animations.workspaces.style),
            flag(motion, "Overlays", "animations.overlays.enabled", "Fade the panels", "", d.animations.overlays.enabled),
            number(motion, "Overlays", "animations.overlays.duration", "Fade seconds", "Automatic: the appearance decides.", AppearanceSettings.animationRange, d.animations.overlays.duration),

            flag(mouse, "Trackpad", "trackpad.enabled", "Trackpad gestures", "Swipes of three or four fingers.", d.trackpad.enabled),
            count(mouse, "Trackpad", "trackpad.fingers", "Fingers", "3 or 4.", 3...4, d.trackpad.fingers),
            number(mouse, "Trackpad", "trackpad.speed", "Scroll speed", "How far a swipe scrolls a strip.", 0.1...10, d.trackpad.speed),
            flag(mouse, "Trackpad", "trackpad.title_bar", "Swipes on a title bar", "", d.trackpad.titleBar),
            flag(mouse, "Trackpad", "trackpad.pinch", "Pinch", "", d.trackpad.pinch),
            text(mouse, "Mouse", "mouse.move_modifier", "Move with", "Modifiers that move a window by a drag anywhere on it, like alt.", d.mouse.moveModifier),
            text(mouse, "Mouse", "mouse.resize_modifier", "Resize with", "Modifiers that resize a window by a drag, like alt-shift.", d.mouse.resizeModifier),
            flag(mouse, "Mouse", "mouse.move_preview", "Show where the window lands", "A placeholder while a tiled window is dragged.", d.mouse.movePreview),
            flag(mouse, "Mouse", "mouse.drag_picture", "Shrink a dragged window", "A picture that follows the pointer.", d.mouse.dragPicture),
        ]
    }()
}
