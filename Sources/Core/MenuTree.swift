import Foundation

/// One entry of the menu bar of an app, as the Accessibility API shows it.
public struct MenuNode: Sendable, Equatable {
    public var title: String
    public var enabled: Bool
    /// The key equivalent as text, for example `⌘S`.
    public var shortcut: String?
    /// Names the item to press. Only items that can be pressed have one (a menu with sub-items does not).
    public var token: Int?
    public var children: [MenuNode]

    public init(title: String, enabled: Bool = true, shortcut: String? = nil, token: Int? = nil, children: [MenuNode] = []) {
        self.title = title
        self.enabled = enabled
        self.shortcut = shortcut
        self.token = token
        self.children = children
    }

    public struct Entry: Sendable, Equatable {
        /// The titles from the menu bar down, for example `File > Open Recent > Notes`.
        public var path: String
        public var token: Int
        public var shortcut: String?
    }

    /// Every item that can be pressed and is enabled, with its path. The node itself (the menu bar) is not in the path.
    public func flattened() -> [Entry] {
        var entries: [Entry] = []
        func walk(_ node: MenuNode, _ trail: [String]) {
            for child in node.children {
                let next = trail + [child.title]
                if child.children.isEmpty {
                    if child.enabled, let token = child.token {
                        entries.append(Entry(path: next.joined(separator: " > "), token: token, shortcut: child.shortcut))
                    }
                } else if child.enabled {
                    walk(child, next)
                }
            }
        }
        walk(self, [])
        return entries
    }
}

/// The titles of the menu item that detaches the active tab of a window into a window of its own, in the languages of macOS that
/// the apps with native tabs (Safari, Finder, Terminal, Ghostty, Chrome) are likely to run in. Compared with `menuTitle(_:matches:)`.
public let moveTabMenuTitles = [
    "Move Tab to New Window", "Mover aba para nova janela", "Mover pestaña a nueva ventana", "Mover pestaña a una nueva ventana",
    "Déplacer l'onglet vers une nouvelle fenêtre", "Tab in neues Fenster bewegen", "Sposta scheda in nuova finestra",
]

/// Whether the title of a menu item is one of `titles`: the case, the kind of apostrophe and a trailing … do not matter.
public func menuTitle(_ title: String, matches titles: [String]) -> Bool {
    func normal(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "…", with: "")
            .trimmingCharacters(in: .whitespaces).lowercased()
    }
    let wanted = normal(title)
    return titles.contains { normal($0) == wanted }
}

public extension MenuNode {
    /// The first item, in the order of the menus, that can be pressed and whose title is one of `titles`. A disabled item is not
    /// returned: the app has no tab to move then.
    func firstItem(titled titles: [String]) -> MenuNode? {
        for child in children {
            if child.children.isEmpty {
                if child.enabled, child.token != nil, menuTitle(child.title, matches: titles) { return child }
            } else if let found = child.firstItem(titled: titles) {
                return found
            }
        }
        return nil
    }
}

/// Whether `query` names an app: its bundle id or its name, in any case. `wm app send` and `wm focus app` use the same words.
public func appMatches(_ query: String, bundleID: String, appName: String) -> Bool {
    query.caseInsensitiveCompare(bundleID) == .orderedSame || query.caseInsensitiveCompare(appName) == .orderedSame
}

/// Whether a menu item is the form of the item before it that a held modifier shows, as "Restart" is of "Restart…": the
/// same key, with more modifiers. A menu that is not open lists both.
public func isMenuAlternate(key: String, modifiers: Int, after previous: (key: String, modifiers: Int)) -> Bool {
    key == previous.key && modifiers != previous.modifiers && modifiers & previous.modifiers == previous.modifiers
}

/// How the modifier bits of `AXMenuItemCmdModifiers` and the key of a menu item read as one text. Bit 0 is shift, bit 1
/// option, bit 2 control, and bit 3 says that the command key is NOT part of the shortcut.
public func menuShortcut(key: String, modifiers: Int) -> String {
    var text = ""
    if modifiers & 4 != 0 { text += "⌃" }
    if modifiers & 2 != 0 { text += "⌥" }
    if modifiers & 1 != 0 { text += "⇧" }
    if modifiers & 8 == 0 { text += "⌘" }
    return text + key.uppercased()
}
