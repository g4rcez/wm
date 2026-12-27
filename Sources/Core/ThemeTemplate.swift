import Foundation

/// The files that a theme writes for other apps (`theme` in `wm.config`).
public struct ThemeFileSettings: Sendable, Equatable {
    public var apps: [ThemeApp] = []
    public var templates: [ThemeTemplate] = []
    public init() {}
}

/// A file of the user that the colors of the theme go in. The paths are absolute.
public struct ThemeTemplate: Sendable, Equatable {
    public var input: String
    public var output: String
    /// A shell command that runs after the output changed.
    public var run: String?

    public init(input: String, output: String, run: String? = nil) {
        self.input = input
        self.output = output
        self.run = run
    }
}

public struct ThemeTemplateError: Error, Equatable, CustomStringConvertible {
    public var description: String
    public init(description: String) { self.description = description }
}

public extension ColorTheme {
    /// The colors 0 to 15 of a terminal. On a light theme, black is the text and white the surface, as those palettes have it.
    var terminalColors: [String] {
        let (black, white) = isDark ? (surface, foreground) : (foreground, surface)
        let hues = [red, green, yellow, blue, purple, cyan]
        return [black] + hues + [white, muted] + hues + [white]
    }

    /// What a placeholder stands for: a role (`accent`), `color0` to `color15`, `name` and `mode` (dark or light).
    var placeholders: [String: String] {
        var values = Dictionary(uniqueKeysWithValues: roles)
        for (index, color) in terminalColors.enumerated() { values["color\(index)"] = color }
        values["name"] = name
        values["mode"] = isDark ? "dark" : "light"
        return values
    }

    /// `text` with each `{{accent}}` replaced. `{{accent.strip}}` has no `#`. Other braces stay as they are.
    func fill(_ text: String) throws -> String {
        let values = placeholders
        var result = ""
        var rest = text[...]
        while let match = rest.firstMatch(of: /\{\{\s*([a-z0-9]+)(\.[a-z]+)?\s*\}\}/) {
            guard let value = values[String(match.1)], match.2 == nil || match.2 == ".strip" else {
                throw ThemeTemplateError(description: "unknown color \(match.0)")
            }
            result += rest[..<match.range.lowerBound] + (match.2 == nil ? value : value.replacing("#", with: ""))
            rest = rest[match.range.upperBound...]
        }
        return result + rest
    }
}

/// An app that wm has a template for.
public enum ThemeApp: String, CaseIterable, Sendable {
    case ghostty, kitty, tmux, neovim

    /// The name of the file in the `themes` folder of the state of wm. The app includes it.
    public var fileName: String {
        switch self {
        case .ghostty: "ghostty"
        case .kitty: "kitty.conf"
        case .tmux: "tmux.conf"
        case .neovim: "neovim.lua"
        }
    }

    public var template: String {
        let numbers = 0..<16
        switch self {
        case .ghostty:
            return """
            background = {{background}}
            foreground = {{foreground}}
            cursor-color = {{accent}}
            cursor-text = {{background}}
            selection-background = {{surface}}
            selection-foreground = {{foreground}}

            """ + numbers.map { "palette = \($0)={{color\($0)}}\n" }.joined()
        case .kitty:
            return """
            background {{background}}
            foreground {{foreground}}
            cursor {{accent}}
            cursor_text_color {{background}}
            selection_background {{surface}}
            selection_foreground {{foreground}}
            url_color {{blue}}
            active_border_color {{accent}}
            inactive_border_color {{surface}}
            active_tab_background {{accent}}
            active_tab_foreground {{background}}
            inactive_tab_background {{surface}}
            inactive_tab_foreground {{muted}}

            """ + numbers.map { "color\($0) {{color\($0)}}\n" }.joined()
        case .tmux:
            return """
            set -g status-style "bg={{surface}},fg={{foreground}}"
            set -g window-status-current-style "bg={{accent}},fg={{background}}"
            set -g window-status-activity-style "fg={{yellow}}"
            set -g pane-border-style "fg={{surface}}"
            set -g pane-active-border-style "fg={{accent}}"
            set -g message-style "bg={{surface}},fg={{foreground}}"
            set -g mode-style "bg={{accent}},fg={{background}}"

            """
        case .neovim:
            return """
            vim.o.termguicolors = true
            vim.o.background = "{{mode}}"
            vim.cmd("highlight clear")
            vim.g.colors_name = "wm"

            """ + numbers.map { "vim.g.terminal_color_\($0) = \"{{color\($0)}}\"\n" }.joined() + """
            for group, style in pairs({
              Normal = { fg = "{{foreground}}", bg = "{{background}}" },
              NormalFloat = { fg = "{{foreground}}", bg = "{{surface}}" },
              FloatBorder = { fg = "{{accent}}", bg = "{{surface}}" },
              Cursor = { fg = "{{background}}", bg = "{{accent}}" },
              CursorLine = { bg = "{{surface}}" },
              CursorLineNr = { fg = "{{accent}}", bold = true },
              LineNr = { fg = "{{muted}}" },
              WinSeparator = { fg = "{{surface}}" },
              StatusLine = { fg = "{{foreground}}", bg = "{{surface}}" },
              StatusLineNC = { fg = "{{muted}}", bg = "{{surface}}" },
              Visual = { bg = "{{surface}}" },
              Search = { fg = "{{background}}", bg = "{{yellow}}" },
              CurSearch = { fg = "{{background}}", bg = "{{orange}}" },
              Pmenu = { fg = "{{foreground}}", bg = "{{surface}}" },
              PmenuSel = { fg = "{{background}}", bg = "{{accent}}" },
              MatchParen = { fg = "{{orange}}", bold = true },
              NonText = { fg = "{{surface}}" },
              Directory = { fg = "{{blue}}" },
              Title = { fg = "{{accent}}", bold = true },
              Comment = { fg = "{{muted}}", italic = true },
              Constant = { fg = "{{orange}}" },
              String = { fg = "{{green}}" },
              Identifier = { fg = "{{foreground}}" },
              Function = { fg = "{{blue}}" },
              Statement = { fg = "{{purple}}" },
              Operator = { fg = "{{cyan}}" },
              PreProc = { fg = "{{cyan}}" },
              Type = { fg = "{{yellow}}" },
              Special = { fg = "{{cyan}}" },
              Error = { fg = "{{red}}" },
              Todo = { fg = "{{background}}", bg = "{{yellow}}" },
              Added = { fg = "{{green}}" },
              Changed = { fg = "{{yellow}}" },
              Removed = { fg = "{{red}}" },
              DiagnosticError = { fg = "{{red}}" },
              DiagnosticWarn = { fg = "{{yellow}}" },
              DiagnosticInfo = { fg = "{{blue}}" },
              DiagnosticHint = { fg = "{{cyan}}" },
            }) do
              vim.api.nvim_set_hl(0, group, style)
            end

            -- A new theme shows in the instances that are open: wm replaces this file, so its folder is watched.
            if not vim.g.wm_theme_watched then
              vim.g.wm_theme_watched = true
              local path = debug.getinfo(1, "S").source:sub(2)
              WmThemeWatch = vim.uv.new_fs_event()
              WmThemeWatch:start(vim.fs.dirname(path), {}, vim.schedule_wrap(function(_, name)
                if name == vim.fs.basename(path) then pcall(dofile, path) end
              end))
            end

            """
        }
    }
}
