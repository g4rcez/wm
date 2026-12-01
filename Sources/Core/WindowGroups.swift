import CoreGraphics

/// Named groups of windows inside one workspace: what the sidebar sorts its list by. They change nothing in the layout. A
/// window is in at most one group, and a group stays when its last window leaves it.
public struct WindowGroups: Sendable, Equatable, Codable {
    public struct Group: Sendable, Equatable, Codable {
        public var name: String
        public var members: [WindowID]
    }

    /// `group focus` takes these two as words.
    public static let reservedNames = ["next", "prev"]

    public private(set) var groups: [Group] = []

    public init() {}

    public var isEmpty: Bool { groups.isEmpty }

    public func group(of window: WindowID) -> String? {
        groups.first { $0.members.contains(window) }?.name
    }

    public func members(of name: String) -> [WindowID]? {
        groups.first { $0.name == name }?.members
    }

    /// `false` for an empty or reserved name, and for one that is used.
    @discardableResult
    public mutating func create(_ name: String) -> Bool {
        guard isFree(name) else { return false }
        groups.append(Group(name: name, members: []))
        return true
    }

    @discardableResult
    public mutating func rename(_ old: String, to new: String) -> Bool {
        guard isFree(new), let index = groups.firstIndex(where: { $0.name == old }) else { return false }
        groups[index].name = new
        return true
    }

    @discardableResult
    public mutating func delete(_ name: String) -> Bool {
        guard let index = groups.firstIndex(where: { $0.name == name }) else { return false }
        groups.remove(at: index)
        return true
    }

    /// Puts the window at the end of the group, which is made when it is missing. `false` for a name that cannot be made.
    @discardableResult
    public mutating func add(_ window: WindowID, to name: String) -> Bool {
        guard members(of: name) != nil || isFree(name) else { return false }
        if group(of: window) == name { return true }
        remove(window)
        create(name)
        if let index = groups.firstIndex(where: { $0.name == name }) { groups[index].members.append(window) }
        return true
    }

    public mutating func remove(_ window: WindowID) {
        for index in groups.indices { groups[index].members.removeAll { $0 == window } }
    }

    /// A window dropped on another one joins its group; two windows without one make a new group.
    public mutating func drop(_ dragged: WindowID, onto target: WindowID) {
        guard dragged != target else { return }
        let name = group(of: target) ?? unusedName()
        add(target, to: name)
        add(dragged, to: name)
    }

    /// The first "Group N" that no group has.
    public func unusedName() -> String {
        var number = 1
        while !isFree("Group \(number)") { number += 1 }
        return "Group \(number)"
    }

    /// The group `step` places after `current` among those that `usable` accepts, wrapping around. Without a current one the
    /// first (forward) or the last (back).
    public func next(after current: String?, by step: Int, where usable: (Group) -> Bool = { !$0.members.isEmpty }) -> String? {
        let names = groups.filter { $0.name == current || usable($0) }.map(\.name)
        guard !names.isEmpty else { return nil }
        guard let current, let index = names.firstIndex(of: current) else { return step > 0 ? names.first : names.last }
        return names[((index + step) % names.count + names.count) % names.count]
    }

    public mutating func prune(keeping windows: Set<WindowID>) {
        for index in groups.indices { groups[index].members.removeAll { !windows.contains($0) } }
    }

    /// Gives windows new ids. A window that is not in `mapping` keeps its id.
    public mutating func relabel(_ mapping: [WindowID: WindowID]) {
        for index in groups.indices { groups[index].members = groups[index].members.map { mapping[$0] ?? $0 } }
    }

    /// Adds the groups of `other`; its windows leave the group that they were in here.
    public mutating func merge(_ other: WindowGroups) {
        for group in other.groups {
            create(group.name)
            for window in group.members { add(window, to: group.name) }
        }
    }

    private func isFree(_ name: String) -> Bool {
        !name.isEmpty && !Self.reservedNames.contains(name) && !groups.contains { $0.name == name }
    }
}

/// The strip that the sidebar takes at one edge of `area`, and what is left for the windows. It takes half the area at most.
public func sidebarFrames(in area: CGRect, width: CGFloat, onRight: Bool) -> (sidebar: CGRect, rest: CGRect) {
    let width = min(width, (area.width / 2).rounded(.down))
    let parts = area.divided(atDistance: width, from: onRight ? .maxXEdge : .minXEdge)
    return (parts.slice, parts.remainder)
}
