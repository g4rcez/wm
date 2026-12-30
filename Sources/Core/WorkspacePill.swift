/// A workspace in the menu bar of macOS with `menubar.style = "pills"`: its name and the apps of its windows.
public struct WorkspacePill: Sendable, Equatable {
    public struct App: Sendable, Equatable {
        public var pid: Int32
        /// It has the focused window.
        public var isFocused: Bool

        public init(pid: Int32, isFocused: Bool = false) {
            self.pid = pid
            self.isFocused = isFocused
        }
    }

    /// The menu bar has little room, and macOS hides an item that does not fit.
    public static let maxApps = 4

    public var name: String
    public var isCurrent: Bool
    /// Each app once, in the order of its windows, at most `maxApps`.
    public var apps: [App]
    /// The apps that are left out.
    public var hiddenApps: Int

    /// The workspaces that `StatusLabel` lists, in the same order. `windows` are those of every workspace, in the order to show.
    public static func list(
        _ workspaces: [WorkspaceStatus], current: String, windows: [(workspace: String, pid: Int32, isFocused: Bool)], settings: MenuBarSettings
    ) -> [WorkspacePill] {
        workspaces.filter { $0.name == current || (settings.workspaces == .occupied && ($0.count > 0 || $0.persistent)) }
            .sorted { StatusLabel.precedes($0.name, $1.name) }
            .map { status in
                var apps: [App] = []
                for window in windows where window.workspace == status.name {
                    if let index = apps.firstIndex(where: { $0.pid == window.pid }) {
                        apps[index].isFocused = apps[index].isFocused || window.isFocused
                    } else {
                        apps.append(App(pid: window.pid, isFocused: window.isFocused))
                    }
                }
                return WorkspacePill(
                    name: status.name, isCurrent: status.name == current, apps: Array(apps.prefix(maxApps)), hiddenApps: max(0, apps.count - maxApps))
            }
    }
}
