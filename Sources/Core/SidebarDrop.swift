/// What a row of the sidebar stands for.
public enum SidebarItem: Hashable, Sendable {
    case workspace(String)
    case group(String)
    case ungrouped
    case window(WindowID)
    case newGroup
}

/// What a drop of a window on a row of the sidebar does. The feedback during a drag and the drop itself both read it, so they
/// cannot differ.
public enum SidebarDrop: Equatable, Sendable {
    case join(String)
    /// A new group of the window and the one it is dropped on.
    case pair(WindowID, group: String)
    /// A new group of the window alone.
    case start(String)
    case leave(String)
    /// The window goes to a workspace.
    case send(String)

    /// `shown` is the workspace whose windows and `groups` the sidebar lists; the window may be on another one (a window of
    /// another monitor that is dragged onto the sidebar), and then it moves there first. `nil` when nothing would change.
    public static func of(
        _ window: WindowID, from workspace: String, on item: SidebarItem, shown: String, groups: WindowGroups
    ) -> SidebarDrop? {
        let here = workspace == shown
        let current = here ? groups.group(of: window) : nil
        switch item {
        case .window(let other):
            guard other != window else { return nil }
            guard let group = groups.group(of: other) else { return .pair(other, group: groups.unusedName()) }
            return group == current ? nil : .join(group)
        case .group(let name): return name == current ? nil : .join(name)
        case .ungrouped:
            if let current { return .leave(current) }
            return here ? nil : .send(shown)
        case .workspace(let name): return name == workspace ? nil : .send(name)
        case .newGroup: return .start(groups.unusedName())
        }
    }

    /// The change of the groups of the shown workspace. `send` changes none: the window moves.
    public func apply(to groups: inout WindowGroups, window: WindowID) {
        switch self {
        case .join(let name), .start(let name): groups.add(window, to: name)
        case .pair(let other, _): groups.drop(window, onto: other)
        case .leave: groups.remove(window)
        case .send: break
        }
    }
}
