import Foundation

/// A color theme: the colors that the bar, the overlays and the borders take when the config does not set them. `wm theme`
/// and the theme picker choose one; the colors that a config writes still win.
public struct ColorTheme: Sendable, Equatable {
    public var name: String
    public var isDark: Bool
    /// The bar and the panels.
    public var background: String
    /// What sits on the background: popups, cards, the selected row.
    public var surface: String
    public var foreground: String
    /// Text that matters less.
    public var muted: String
    /// The color of the theme: the focused window, the active workspace, the selection.
    public var accent: String
    public var red: String
    public var orange: String
    public var yellow: String
    public var green: String
    public var cyan: String
    public var blue: String
    public var purple: String

    /// The colors by role, as `wm.theme` gives them to Lua.
    public var roles: [(String, String)] {
        [
            ("background", background), ("surface", surface), ("foreground", foreground), ("muted", muted), ("accent", accent),
            ("red", red), ("orange", orange), ("yellow", yellow), ("green", green), ("cyan", cyan), ("blue", blue), ("purple", purple),
        ]
    }

    /// The six colors of the card of the picker.
    public var swatches: [String] { [red, green, yellow, blue, purple, cyan] }

    public static func named(_ name: String) -> ColorTheme? { builtIn.first { $0.name == name } }

    /// The themes that people search for most, with the colors of their own palettes.
    public static let builtIn: [ColorTheme] = [
        theme("catppuccin-mocha", dark: true, "#1e1e2e", "#313244", "#cdd6f4", "#7f849c", "#cba6f7", "#f38ba8", "#fab387", "#f9e2af", "#a6e3a1", "#94e2d5", "#89b4fa", "#cba6f7"),
        theme("catppuccin-macchiato", dark: true, "#24273a", "#363a4f", "#cad3f5", "#8087a2", "#c6a0f6", "#ed8796", "#f5a97f", "#eed49f", "#a6da95", "#8bd5ca", "#8aadf4", "#c6a0f6"),
        theme("catppuccin-frappe", dark: true, "#303446", "#414559", "#c6d0f5", "#838ba7", "#ca9ee6", "#e78284", "#ef9f76", "#e5c890", "#a6d189", "#81c8be", "#8caaee", "#ca9ee6"),
        theme("catppuccin-latte", dark: false, "#eff1f5", "#ccd0da", "#4c4f69", "#8c8fa1", "#8839ef", "#d20f39", "#fe640b", "#df8e1d", "#40a02b", "#179299", "#1e66f5", "#8839ef"),
        theme("tokyo-night", dark: true, "#1a1b26", "#292e42", "#c0caf5", "#565f89", "#7aa2f7", "#f7768e", "#ff9e64", "#e0af68", "#9ece6a", "#7dcfff", "#7aa2f7", "#bb9af7"),
        theme("tokyo-night-storm", dark: true, "#24283b", "#2f344d", "#c0caf5", "#565f89", "#7aa2f7", "#f7768e", "#ff9e64", "#e0af68", "#9ece6a", "#7dcfff", "#7aa2f7", "#bb9af7"),
        theme("tokyo-night-day", dark: false, "#e1e2e7", "#c4c8da", "#3760bf", "#848cb5", "#2e7de9", "#f52a65", "#b15c00", "#8c6c3e", "#587539", "#007197", "#2e7de9", "#9854f1"),
        theme("gruvbox-dark", dark: true, "#282828", "#3c3836", "#ebdbb2", "#928374", "#fabd2f", "#fb4934", "#fe8019", "#fabd2f", "#b8bb26", "#8ec07c", "#83a598", "#d3869b"),
        theme("gruvbox-light", dark: false, "#fbf1c7", "#ebdbb2", "#3c3836", "#928374", "#af3a03", "#9d0006", "#af3a03", "#b57614", "#79740e", "#427b58", "#076678", "#8f3f71"),
        theme("nord", dark: true, "#2e3440", "#3b4252", "#eceff4", "#7b88a1", "#88c0d0", "#bf616a", "#d08770", "#ebcb8b", "#a3be8c", "#8fbcbb", "#81a1c1", "#b48ead"),
        theme("dracula", dark: true, "#282a36", "#44475a", "#f8f8f2", "#6272a4", "#bd93f9", "#ff5555", "#ffb86c", "#f1fa8c", "#50fa7b", "#8be9fd", "#6272a4", "#bd93f9"),
        theme("rose-pine", dark: true, "#191724", "#26233a", "#e0def4", "#6e6a86", "#ebbcba", "#eb6f92", "#f6c177", "#f6c177", "#31748f", "#9ccfd8", "#31748f", "#c4a7e7"),
        theme("rose-pine-moon", dark: true, "#232136", "#393552", "#e0def4", "#6e6a86", "#ea9a97", "#eb6f92", "#f6c177", "#f6c177", "#3e8fb0", "#9ccfd8", "#3e8fb0", "#c4a7e7"),
        theme("rose-pine-dawn", dark: false, "#faf4ed", "#f2e9e1", "#575279", "#9893a5", "#d7827e", "#b4637a", "#ea9d34", "#ea9d34", "#286983", "#56949f", "#286983", "#907aa9"),
        theme("one-dark", dark: true, "#282c34", "#3e4451", "#abb2bf", "#5c6370", "#61afef", "#e06c75", "#d19a66", "#e5c07b", "#98c379", "#56b6c2", "#61afef", "#c678dd"),
        theme("solarized-dark", dark: true, "#002b36", "#073642", "#93a1a1", "#586e75", "#268bd2", "#dc322f", "#cb4b16", "#b58900", "#859900", "#2aa198", "#268bd2", "#6c71c4"),
        theme("solarized-light", dark: false, "#fdf6e3", "#eee8d5", "#586e75", "#93a1a1", "#268bd2", "#dc322f", "#cb4b16", "#b58900", "#859900", "#2aa198", "#268bd2", "#6c71c4"),
        theme("everforest", dark: true, "#2d353b", "#3d484d", "#d3c6aa", "#859289", "#a7c080", "#e67e80", "#e69875", "#dbbc7f", "#a7c080", "#83c092", "#7fbbb3", "#d699b6"),
        theme("kanagawa", dark: true, "#1f1f28", "#2a2a37", "#dcd7ba", "#727169", "#7e9cd8", "#e46876", "#ffa066", "#e6c384", "#98bb6c", "#7aa89f", "#7e9cd8", "#957fb8"),
        theme("monokai", dark: true, "#272822", "#3e3d32", "#f8f8f2", "#75715e", "#a6e22e", "#f92672", "#fd971f", "#e6db74", "#a6e22e", "#66d9ef", "#66d9ef", "#ae81ff"),
        theme("github-dark", dark: true, "#0d1117", "#21262d", "#e6edf3", "#8b949e", "#58a6ff", "#ff7b72", "#ffa657", "#d29922", "#3fb950", "#39c5cf", "#58a6ff", "#bc8cff"),
        theme("ayu-mirage", dark: true, "#1f2430", "#2d3443", "#cccac2", "#707a8c", "#ffcc66", "#f28779", "#ffad66", "#ffcc66", "#d5ff80", "#95e6cb", "#73d0ff", "#dfbfff"),
        theme("nightfox", dark: true, "#192330", "#29394f", "#cdcecf", "#738091", "#719cd6", "#c94f6d", "#f4a261", "#dbc074", "#81b29a", "#63cdcf", "#719cd6", "#9d79d6"),
        theme("everforest-light", dark: false, "#fdf6e3", "#efebd4", "#5c6a72", "#939f91", "#8da101", "#f85552", "#f57d26", "#dfa000", "#8da101", "#35a77c", "#3a94c5", "#df69ba"),
    ]

    private static func theme(
        _ name: String, dark: Bool, _ background: String, _ surface: String, _ foreground: String, _ muted: String, _ accent: String,
        _ red: String, _ orange: String, _ yellow: String, _ green: String, _ cyan: String, _ blue: String, _ purple: String
    ) -> ColorTheme {
        ColorTheme(
            name: name, isDark: dark, background: background, surface: surface, foreground: foreground, muted: muted, accent: accent,
            red: red, orange: orange, yellow: yellow, green: green, cyan: cyan, blue: blue, purple: purple)
    }
}

public extension Settings {
    /// The defaults that `theme` gives, before the config runs: the config sets the keys that it wants on top.
    mutating func apply(_ theme: ColorTheme) {
        func color(_ hex: String) -> Color { Color(hex: hex) ?? .clear }
        appearance.theme = theme.isDark ? .dark : .light
        appearance.accent = color(theme.accent)
        appearance.background = color(theme.background).with(alpha: 0.92)
        appearance.foreground = color(theme.foreground)
        appearance.secondary = color(theme.muted)
        appearance.selection = color(theme.surface)
        appearance.border = color(theme.surface)
        border.active = color(theme.accent)
        tabIndicator.active = color(theme.accent)
        tabIndicator.inactive = color(theme.muted).with(alpha: 0.6)
        hints.background = color(theme.accent)
        hints.text = color(theme.background)
        hints.focus = color(theme.green)
        hints.area = color(theme.blue)
    }
}
