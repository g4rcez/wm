import Common
import Core
import Foundation
import Platform

/// `wm sidebar`: the workspaces, and the windows of the focused one sorted by their groups.
@MainActor
final class SidebarController {
    private static let events: Set<String> = [
        "window_open", "window_close", "window_focus", "window_title", "window_moved", "window_floating", "window_swallow",
        "window_unswallow", "workspace_changed", "special_changed", "monitor_changed", "displays_changed", "group_changed",
        "config_reloaded",
    ]

    private let manager: WindowManager
    private let bar: BarController
    private let panel = SidebarPanel()
    private var isOpen = false
    private var configured = false
    /// The display that had the focus when the sidebar opened.
    private var displayID: UInt32?
    private var redrawing = false

    init(manager: WindowManager, bar: BarController) {
        self.manager = manager
        self.bar = bar
        panel.onClick = { [unowned self] in click($0) }
        panel.onDrop = { [unowned self] in drop($0, on: $1) }
        panel.preview = { [unowned self] in preview($0, on: $1) }
        manager.sidebarHover = { [unowned self] in isOpen && panel.hover($0, at: $1) }
        manager.sidebarDrop = { [unowned self] in panel.drop($0, at: $1) }
        panel.onDeleteGroup = { [unowned manager] name in
            if let space = manager.focusedWorkspace { manager.editGroups(of: space) { _ = $0.delete(name) } }
        }
        manager.events.add { [unowned self] name, _ in
            if Self.events.contains(name) { redraw() }
        }
    }

    func toggle(_ mode: ToggleMode) {
        let open = mode == .toggle ? !isOpen : mode == .open
        guard open != isOpen else { return }
        isOpen = open
        displayID = open ? manager.focusedMonitor?.id : nil
        manager.sidebarIsOpen = open
        if open { draw() } else { panel.close() }
        manager.scheduleRefresh()
    }

    /// The settings changed. `sidebar.open` counts only when wm starts, so a reload keeps what the user toggled.
    func configure() {
        if !configured {
            configured = true
            if manager.settings.sidebar.open { return toggle(.open) }
        }
        guard isOpen else { return }
        manager.scheduleRefresh()
        redraw()
    }

    /// What is left of `area` of `display` for the windows.
    func room(of display: DisplayInfo, in area: CGRect) -> CGRect {
        guard isOpen, display.id == host(among: Displays.all())?.id else { return area }
        return frames(in: area).rest
    }

    /// Later and once, however many events come together.
    func redraw() {
        guard isOpen, !redrawing else { return }
        redrawing = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.redrawing = false
                self?.draw()
            }
        }
    }

    /// The chosen display, or the main one while that is not connected.
    private func host(among displays: [DisplayInfo]) -> DisplayInfo? {
        displays.first { $0.id == displayID } ?? displays.first(where: \.isMain) ?? displays.first
    }

    private func frames(in area: CGRect) -> (sidebar: CGRect, rest: CGRect) {
        let settings = manager.settings.sidebar
        return sidebarFrames(in: area, width: settings.width, onRight: settings.side == .right)
    }

    private func draw() {
        guard isOpen, let display = host(among: Displays.all()) else { return }
        panel.show(rows(), in: frames(in: bar.room(of: display)).sidebar, style: manager.settings.overlayStyle())
    }

    private func rows() -> [SidebarRow] {
        let current = manager.focusedMonitor.map { manager.activeWorkspace(of: $0) }
        let shown = manager.windows.filter { $0.value.swallowedBy == nil }
        let counts = Dictionary(grouping: shown.values, by: \.workspace).mapValues(\.count)
        var names = RelativeWorkspace.ordered(Set(counts.keys).union(manager.monitors.map(\.workspace)).union(manager.persistentWorkspaces))
        // The special workspaces are not in that order; the one in front comes last.
        if let current, !names.contains(current) { names.append(current) }
        // The focused window is the selected row, as the current tab is; without one, the workspace in front.
        let focused = manager.focused.flatMap { shown[$0]?.workspace == current ? $0 : nil }
        let workspaces = names.map { name in
            SidebarRow(
                .workspace(name), name, symbol: Self.symbol(of: name, current: name == current),
                badge: counts[name].map(String.init) ?? "", selected: name == current && focused == nil)
        }
        var rows = [SidebarRow(nil, "Workspaces", isHeader: true, children: workspaces)]
        guard let space = manager.focusedWorkspace else { return rows }
        let tiled = space.engine.windows
        var left = tiled.filter { shown[$0]?.workspace == space.name }
        left += shown.filter { $0.value.workspace == space.name && !tiled.contains($0.key) }.keys.sorted()
        func row(_ id: WindowID) -> SidebarRow? {
            shown[id].map { SidebarRow(.window(id), title(of: id), pid: $0.info.pid, selected: id == focused) }
        }
        var windows: [SidebarRow] = []
        for group in space.groups.groups {
            let members = group.members.filter(left.contains)
            left.removeAll(where: members.contains)
            windows.append(SidebarRow(
                .group(group.name), group.name, symbol: "folder", badge: String(members.count), children: members.compactMap(row)))
        }
        windows += left.compactMap(row)
        // The header of the windows takes the drop of a window that leaves its group.
        rows.append(SidebarRow(.ungrouped, "Windows", isHeader: true, children: windows))
        return rows
    }

    /// The numbers have symbols of their own.
    private static func symbol(of workspace: String, current: Bool) -> String {
        let base = Int(workspace).flatMap { (0...50).contains($0) ? "\($0).square" : nil } ?? "square.on.square"
        return current ? base + ".fill" : base
    }

    private func click(_ kind: SidebarItem) {
        switch kind {
        case .window(let id): manager.focus(id)
        case .workspace(let name):
            // The one in front stays: switching to it again could go back to the previous one.
            guard name != manager.focusedMonitor.map({ manager.activeWorkspace(of: $0) }) else { return }
            _ = manager.execute(["workspace", name])
        case .group(let name): _ = manager.execute(["group", "focus", name])
        case .newGroup:
            guard let space = manager.focusedWorkspace else { return }
            manager.editGroups(of: space) { _ = $0.create($0.unusedName()) }
        case .ungrouped: break
        }
    }

    /// What a drop of the window on the row does on the workspace that the sidebar shows. The rows may be older than the
    /// windows: a window can close or move during the drag.
    private func outcome(of id: WindowID, on item: SidebarItem) -> (space: Workspace, drop: SidebarDrop?)? {
        guard let space = manager.focusedWorkspace, let managed = manager.windows[id] else { return nil }
        if case .window(let other) = item, manager.windows[other]?.workspace != space.name { return nil }
        return (space, SidebarDrop.of(id, from: managed.workspace, on: item, shown: space.name, groups: space.groups))
    }

    private func title(of id: WindowID) -> String {
        guard let info = manager.windows[id]?.info else { return "" }
        return info.title.isEmpty ? info.appName : info.title
    }

    private func preview(_ id: WindowID, on item: SidebarItem) -> SidebarPreview? {
        guard let found = outcome(of: id, on: item), let pid = manager.windows[id]?.info.pid else { return nil }
        let (caption, target): (String, SidebarItem?) = switch found.drop {
        case .join(let name): ("Add to “\(name)”", .group(name))
        case .pair(let other, _): ("New Group with \(title(of: other))", .window(other))
        case .start(let name): ("New Group “\(name)”", .newGroup)
        case .leave(let name): ("Remove from “\(name)”", .ungrouped)
        case .send(let name): ("Move to Workspace \(name)", .workspace(name))
        case nil: ("No Change", nil)
        }
        return SidebarPreview(title: title(of: id), caption: caption, pid: pid, target: target)
    }

    private func drop(_ id: WindowID, on item: SidebarItem) {
        guard let (space, found) = outcome(of: id, on: item), let drop = found else { return redraw() }
        if case .send(let name) = drop { return manager.sendQuietly(id, to: name) }
        if manager.windows[id]?.workspace != space.name { manager.sendQuietly(id, to: space.name) }
        manager.editGroups(of: space) { drop.apply(to: &$0, window: id) }
    }
}
