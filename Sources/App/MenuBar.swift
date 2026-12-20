import AppKit
import Core
import Platform

/// Menu bar item: current workspace, config errors, reload and quit.
@MainActor
final class MenuBar: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let errorItem = NSMenuItem()
    private let secureItem = NSMenuItem()
    /// The app that holds Secure Event Input, while it is on: the icon gets a lock.
    private var secureHolder: String?
    private var errorMessage: String?
    private let workspaceItem = NSMenuItem()
    private let reload: () -> Void
    private let setup: () -> Void
    private let shortcuts: () -> Void
    private let settings: () -> Void
    private let doctor: () -> Void
    private let tile: (String) -> Void
    private let togglePause: () -> Void
    private let pauseItem = NSMenuItem()
    /// `wm pause`: the icon shows a pause sign.
    private var pausedShown = false
    /// The tile templates to list, as the config gives them for the layout in focus.
    private let templates: () -> [SplitTemplate]
    private let configFolder: URL
    /// The pieces of the icon: `T:1 2 5`, with the workspace in focus on a background.
    private var shown: [StatusSegment]?
    private var shownLayout: LayoutKind?
    private var pendingShown = false
    /// The active binding mode, or `nil` in `main`.
    private var modeShown: String?
    /// What the icon shows changed: the text, for the `indicator` widget of a bar.
    var onChange: @MainActor ([StatusSegment]) -> Void = { _ in }

    /// What the icon shows, as text, by the priority of `refreshIcon`.
    private var segments: [StatusSegment] {
        let main = pausedShown ? [StatusSegment("paused")] : pendingShown ? [StatusSegment("...")] : modeShown.map { [StatusSegment($0, isCurrent: true)] } ?? shown ?? []
        return secureHolder == nil ? main : main + [StatusSegment("🔒")]
    }

    init(configFolder: URL, reload: @escaping () -> Void, setup: @escaping () -> Void, shortcuts: @escaping () -> Void, settings: @escaping () -> Void, doctor: @escaping () -> Void, templates: @escaping () -> [SplitTemplate], tile: @escaping (String) -> Void, togglePause: @escaping () -> Void) {
        self.togglePause = togglePause
        self.reload = reload
        self.setup = setup
        self.shortcuts = shortcuts
        self.settings = settings
        self.doctor = doctor
        self.templates = templates
        self.tile = tile
        self.configFolder = configFolder
        super.init()
        let menu = NSMenu()
        workspaceItem.isEnabled = false
        menu.addItem(workspaceItem)
        errorItem.isHidden = true
        errorItem.isEnabled = false
        menu.addItem(errorItem)
        secureItem.isHidden = true
        secureItem.isEnabled = false
        menu.addItem(secureItem)
        menu.addItem(.separator())
        let tileMenu = NSMenu()
        tileMenu.delegate = self
        let tileItem = NSMenuItem(title: "Tile Windows", action: nil, keyEquivalent: "")
        tileItem.submenu = tileMenu
        menu.addItem(tileItem)
        menu.addItem(.separator())
        pauseItem.title = "Pause Tiling"
        pauseItem.target = self
        pauseItem.action = #selector(pauseOrResume)
        menu.addItem(pauseItem)
        let reloadItem = NSMenuItem(title: "Reload Config", action: #selector(reloadConfig), keyEquivalent: "r")
        reloadItem.target = self
        menu.addItem(reloadItem)
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let setupItem = NSMenuItem(title: "Setup…", action: #selector(openSetup), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)
        let shortcutsItem = NSMenuItem(title: "Shortcuts…", action: #selector(openShortcuts), keyEquivalent: "")
        shortcutsItem.target = self
        menu.addItem(shortcutsItem)
        let doctorItem = NSMenuItem(title: "Doctor…", action: #selector(openDoctor), keyEquivalent: "")
        doctorItem.target = self
        menu.addItem(doctorItem)
        let folderItem = NSMenuItem(title: "Open Config Folder", action: #selector(openFolder), keyEquivalent: "")
        folderItem.target = self
        menu.addItem(folderItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit wm", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        item.button?.title = "▦"
    }

    /// `false` when macOS keeps the item off the menu bar (the app is not allowed in System Settings > Menu Bar, or
    /// the bar has no room). The window server knows what is really on screen, so ask it: a shown status item
    /// is an on-screen window of this process at the status window level.
    var isVisible: Bool {
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        return windows.contains {
            ($0[kCGWindowOwnerPID as String] as? Int) == me && ($0[kCGWindowLayer as String] as? Int) == statusLevel
        }
    }

    /// The menu of the icon at the pointer, for when a bar covers the icon. It returns when the menu closes.
    func popUp() { item.menu?.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil) }

    /// The width of the icon; `nil` gives it its own width again. The icons left of it move with it, which is how a bar
    /// puts a real icon under its picture.
    func setLength(_ points: CGFloat?) { item.length = points ?? NSStatusItem.variableLength }

    var details: String {
        guard let window = item.button?.window else { return "no window" }
        return "frame=\(window.frame) shownByWindowServer=\(isVisible)"
    }

    /// What the icon shows, by priority: "..." while a key sequence waits, the binding mode, the workspaces (`T:1 2 5`). All are
    /// template images, so macOS tints them for light and dark menu bars.
    private func refreshIcon() {
        onChange(segments)
        guard let button = item.button else { return }
        defer { addLockIfSecure(to: button) }
        if pausedShown {
            button.title = ""
            button.image = WorkspaceIcon.image(for: "paused")
            button.setAccessibilityLabel("wm: paused")
        } else if pendingShown {
            button.title = ""
            button.image = WorkspaceIcon.image(for: "...")
        } else if let modeShown {
            button.title = ""
            button.image = WorkspaceIcon.modeImage(for: modeShown)
        } else if let shown, !shown.isEmpty {
            button.title = ""
            button.image = WorkspaceIcon.strip(shown)
            button.setAccessibilityLabel("wm: " + shown.map(\.text).joined())
        } else {
            button.image = nil
            button.title = "▦"
        }
    }

    /// While Secure Event Input is on the icon gets a lock next to it, and the menu says which app holds it.
    private func addLockIfSecure(to button: NSStatusBarButton) {
        guard secureHolder != nil else { return }
        let hadImage = button.image != nil
        button.image = WorkspaceIcon.withLock(hadImage ? button.image : nil)
        if !hadImage { button.title = "" }
    }

    /// `holder` is the app that holds Secure Event Input, or `nil` when it is off.
    func setSecureInput(_ holder: String?) {
        guard holder != secureHolder else { return }
        secureHolder = holder
        secureItem.isHidden = holder == nil
        secureItem.title = holder.map { "🔒 Secure Input is on (\($0)): wm cannot read keys" } ?? ""
        refreshIcon()
        updateToolTip()
    }

    private func updateToolTip() {
        item.button?.toolTip = errorMessage ?? secureHolder.map { "Secure Input is on (\($0)): macOS hides the keys from wm, so binds are paused" }
    }

    /// Shows `label` in the icon (`T:1 2 5`, see `StatusLabel`). `name` and `layout` are for the first line of the menu.
    func setWorkspace(_ name: String, layout: LayoutKind? = nil, label: [StatusSegment]) {
        workspaceItem.title = name.isEmpty ? "wm" : "Workspace \(name)" + (layout.map { " · \($0.rawValue)" } ?? "")
        shownLayout = layout
        guard shown != label else { return }
        shown = label
        refreshIcon()
    }

    /// `wm pause` and `wm resume`: the icon says "paused", and the menu item offers the other.
    func setPaused(_ paused: Bool) {
        guard paused != pausedShown else { return }
        pausedShown = paused
        pauseItem.title = paused ? "Resume Tiling" : "Pause Tiling"
        refreshIcon()
    }

    /// Shows "..." in the icon while a key sequence waits for its next key.
    func setPending(_ waiting: Bool) {
        guard waiting != pendingShown else { return }
        pendingShown = waiting
        refreshIcon()
    }

    /// Shows the name of a binding mode in an outlined square. `nil` (the `main` mode) shows the workspace again.
    func setMode(_ name: String?) {
        guard name != modeShown else { return }
        modeShown = name
        refreshIcon()
    }

    func setError(_ message: String?) {
        errorItem.isHidden = message == nil
        errorItem.title = message.map { "⚠ " + String($0.prefix(80)) } ?? ""
        errorMessage = message
        updateToolTip()
    }

    /// The tile submenu is filled each time it opens, so it follows the config and the layout in focus.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for template in TemplateGlyph.entries(templates()) {
            let entry = NSMenuItem(title: template?.title ?? "Back to the chain", action: #selector(applyTile(_:)), keyEquivalent: "")
            entry.target = self
            entry.image = TemplateGlyph.image(for: template)
            entry.representedObject = TemplateGlyph.label(template)
            menu.addItem(entry)
        }
    }

    @objc private func applyTile(_ sender: NSMenuItem) {
        if let name = sender.representedObject as? String { tile(name) }
    }

    @objc private func pauseOrResume() { togglePause() }
    @objc private func reloadConfig() { reload() }
    @objc private func openSetup() { setup() }
    @objc private func openShortcuts() { shortcuts() }
    @objc private func openSettings() { settings() }
    @objc private func openDoctor() { doctor() }
    @objc private func openFolder() { NSWorkspace.shared.open(configFolder) }
}
