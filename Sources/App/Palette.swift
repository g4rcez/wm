import AppKit
import Common
import Core
import Platform

/// The command palette: one text field that finds running apps with their windows, the tabs of browsers and terminals, wm
/// commands, the menu items of the frontmost app and the texts copied before. Every row has an icon: the icon of the app, or a small window drawn for the command.
///
/// `palette` opens it. It starts with the favorites, what ran last, and the running apps, each followed by its windows. Typing finds
/// tabs, commands and the other apps of the Mac too, and gives the result of a sum. The filters under the field show one kind; `>` is
/// the filter of the commands, `/` of the menu items of the app that was in front and `;` of the copied texts. Up and down move,
/// Return runs the row, Cmd-K lists what else it can do, Tab completes a command, Escape closes.
@MainActor
final class PaletteController {
    private let manager: WindowManager
    private let panel = PalettePanel()
    private let reader: MenuReader
    private let cachedImage: (WindowID) -> CGImage?
    private let thumbnails = ThumbnailService()
    let clipboard = ClipboardWatcher()
    private let run: ([String], WindowID?) -> ServerAnswer
    /// Opens the Settings window, or its form for a new shortcut that runs a command.
    private let openSettings: (_ shortcutFor: String?) -> Void
    private let notify: (String) -> Void

    /// The modifiers that keep the `--cmdtab` palette open. `nil`: the palette is the normal one.
    private var holding: CGEventFlags?
    /// The lines of `wm choose`, and who waits for the answer. `nil`: the palette shows its own lists.
    private var choice: (lines: [String], entries: [PaletteEntry], done: (String?) -> Void)?
    private var defaultMode: PaletteMode = .all
    private var input = ""
    private var entries: [PaletteEntry] = []
    /// The apps of the Mac that do not run. The key of such an entry is the path of the app. They stay between openings, like the tabs.
    private var installed: [PaletteEntry] = []
    private var appIcons: [String: NSImage] = [:]
    /// The section of each row of `shown`.
    private var sections: [String] = []
    private var memory = UserDefaults.standard.data(forKey: PaletteController.memoryKey).flatMap { try? JSONDecoder().decode(PaletteMemory.self, from: $0) } ?? PaletteMemory() {
        didSet { if memory != oldValue { UserDefaults.standard.set(try? JSONEncoder().encode(memory), forKey: Self.memoryKey) } }
    }
    private static let memoryKey = "wm.paletteMemory"
    private var flatWindows: [PaletteEntry] = []
    private var shown: [PaletteEntry] = []
    private var icons: [pid_t: NSImage] = [:]
    private var menuPID: pid_t?
    private var menuEntries: [PaletteEntry] = []
    private let tabReader = TabReader()
    /// The tabs of the last time the palette read them. They stay between openings, so the list is there at once; each
    /// opening reads them again. The key of a tab entry is its index here.
    private var tabs: [PaletteTab] = []
    private var webTabs: [PaletteTab] = []
    private var rexTabList: [PaletteTab] = []
    private var tmuxTabList: [PaletteTab] = []
    private var tabEntries: [PaletteEntry] = []
    /// The list of `palette tabs`: the tabs, and the windows of the apps that have no tabs, grouped by app, the app of the
    /// most recent window first.
    private var tabsList: [PaletteEntry] = []
    /// The header of each entry of `tabsList`: the name of the app that shows it.
    private var tabSections: [String: String] = [:]
    /// Counts the reads of the tabs, so that an old one does not stop the loading line of a new one.
    private var tabReads = 0
    /// The terminals that show tmux, for the icon of a tmux window.
    private var tmuxClients: [TmuxClient] = []
    /// The preview shows the picture of the selected window. It needs the setting and the Screen Recording permission, like
    /// the window switcher.
    private var previewsOn = false
    private var previewTask: Task<Void, Never>?
    /// Pictures taken while the palette is open: larger than the ones of the switcher.
    private var previews: [WindowID: CGImage] = [:]

    var isOpen: Bool { panel.isOpen }

    init(manager: WindowManager, reader: MenuReader, cachedImage: @escaping (WindowID) -> CGImage?, run: @escaping ([String], WindowID?) -> ServerAnswer, openSettings: @escaping (String?) -> Void, notify: @escaping (String) -> Void) {
        self.manager = manager
        self.reader = reader
        self.cachedImage = cachedImage
        self.run = run
        self.notify = notify
        self.openSettings = openSettings
        panel.style = { manager.settings.overlayStyle() }
        panel.onChange = { [unowned self] text in changed(text) }
        panel.onActivate = { [unowned self] row in activate(row) }
        panel.onTab = { [unowned self] row in complete(row) }
        panel.onSelect = { [unowned self] row in selected(row) }
        panel.onFilter = { [unowned self] index in setFilter(paletteFilters[index].mode) }
        panel.onCommandKey = { [unowned self] key, shift in commandKey(key, shift: shift) }
        panel.onCancel = { [unowned self] in close(animated: true) }
    }

    /// `palette [windows|apps|tabs|commands|menu|clipboard] [--cmdtab [--reverse]]`. Returns an error message for a word that is not a list.
    func command(_ arguments: [String]) -> String? {
        let usage = "usage: palette [windows|apps|tabs|commands|menu|clipboard|reset|clear|forget] [--cmdtab [--reverse]]"
        // Like the command of Raycast that resets its window position: bind it, or run it from the `>` list.
        if arguments == ["reset"] {
            panel.resetPosition()
            return nil
        }
        if arguments == ["clear"] {
            clipboard.clear()
            if isOpen { refresh() }
            return nil
        }
        if arguments == ["forget"] {
            memory.forget()
            if isOpen { refresh() }
            return nil
        }
        let words = arguments.filter { !$0.hasPrefix("--") }
        let cmdTab = arguments.contains("--cmdtab"), reverse = arguments.contains("--reverse")
        guard Set(arguments.filter { $0.hasPrefix("--") }).isSubset(of: ["--cmdtab", "--reverse"]), words.count <= 1, !reverse || cmdTab else { return usage }
        if isOpen {
            // A second press of the same keys goes to the next app.
            if cmdTab, holding != nil { move(reverse ? -1 : 1) } else { close(animated: true) }
            return nil
        }
        let mode: PaletteMode
        if cmdTab {
            guard words.isEmpty else { return usage }
            mode = .apps
        } else if let word = words.first {
            guard let named = PaletteMode(rawValue: word), ![.all, .answer, .choice].contains(named) else { return usage }
            mode = named
        } else {
            mode = .all
        }
        open(mode, cmdTab: cmdTab, reverse: reverse)
        return nil
    }

    /// `wm choose`: lists `lines` and calls `done` once, with the line that the user chose, or the typed text when no line matches, or
    /// `nil` when the palette closes without a choice. An open palette, also of another `wm choose`, closes first.
    func choose(_ lines: [String], prompt: String, done: @escaping (String?) -> Void) {
        if isOpen { close() }
        choice = (lines, choiceEntries(lines), done)
        defaultMode = .choice
        input = ""
        previewsOn = false
        panel.previewsEnabled = false
        panel.filters = []
        panel.actions = nil
        panel.show(text: "", placeholder: prompt)
        refresh()
        panel.present()
    }

    // MARK: - Cmd+Tab

    /// The keys of the `--cmdtab` palette. Tab and the arrow keys move, Return switches, Escape cancels. The keys are used up,
    /// so the Cmd+Tab of macOS does not see them. Any other key closes the palette and goes on to the app.
    func handleKey(_ key: String, flags: CGEventFlags) -> Bool {
        guard isOpen, holding != nil else { return false }
        switch key {
        case "tab": move(flags.contains(.maskShift) ? -1 : 1)
        case "left", "up": move(-1)
        case "right", "down": move(1)
        case "enter", "space": commit()
        case "esc": close(animated: true)
        default:
            close()
            return false
        }
        return true
    }

    /// Letting go of the modifier of the `--cmdtab` palette switches to the selected app.
    func flagsChanged(_ flags: CGEventFlags) {
        guard isOpen, let hold = holding, flags.intersection(hold).isEmpty else { return }
        commit()
    }

    private func move(_ delta: Int) {
        panel.move(delta)
    }

    private func commit() {
        let row = panel.selectedRow
        activate(row)
        close()
    }

    // MARK: - Opening

    private func open(_ mode: PaletteMode, cmdTab: Bool = false, reverse: Bool = false) {
        defaultMode = mode
        holding = cmdTab ? EventTap.currentFlags().intersection([.maskCommand, .maskAlternate, .maskControl]) : nil
        icons = [:]
        previews = [:]
        if manager.settings.switcher.thumbnails, !ThumbnailService.hasPermission { ThumbnailService.requestOnce() }
        previewsOn = manager.settings.switcher.thumbnails && ThumbnailService.hasPermission
        panel.previewsEnabled = previewsOn
        panel.filters = cmdTab ? [] : paletteFilters.map(\.title)
        panel.actions = cmdTab ? nil : { [unowned self] row in shown.indices.contains(row) ? actions(of: shown[row]) : [] }
        menuPID = manager.focused.flatMap { manager.windows[$0]?.info.pid } ?? NSWorkspace.shared.frontmostApplication?.processIdentifier
        menuEntries = []
        entries = appEntries() + commandEntries()
        flatWindows = windowEntries()
        rebuildTabsList()
        input = ""
        panel.show(text: "", placeholder: cmdTab ? "Switch to an app" : Self.placeholder(mode))
        refresh()
        panel.present()
        if cmdTab {
            // Like Cmd+Tab: the first press selects the previous app, and a reverse press the last one.
            panel.select(row: reverse ? max(shown.count - 1, 0) : min(1, max(shown.count - 1, 0)))
            // A tap that is over before the palette opens (the modifier is already up) switches at once.
            if holding?.isEmpty == true { commit() }
            return
        }
        if let pid = menuPID {
            let reader = reader
            Task { @MainActor in
                guard let tree = await reader.read(pid: pid), isOpen, choice == nil else { return }
                menuEntries = tree.flattened().map { PaletteEntry(kind: .menu, title: $0.path, detail: $0.shortcut ?? "", key: String($0.token)) }
                refresh()
            }
        }
        loadTabs()
        loadInstalledApps()
    }

    private static func placeholder(_ mode: PaletteMode) -> String {
        switch mode {
        case .all: "Search apps, windows, tabs and commands…"
        case .menu: "Search menu items…"
        case .clipboard: "Search copied texts…"
        default: "Search \(mode.rawValue)…"
        }
    }

    private func loadInstalledApps() {
        Task { @MainActor in
            // The folders of the apps can be on a slow disk.
            let found = await Task.detached { AppLauncher.installed().map { (name: $0.name, path: $0.url.resolvingSymlinksInPath().path) } }.value
            let next = found.map { PaletteEntry(kind: .apps, title: $0.name, key: $0.path, id: $0.path) }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            guard next != installed else { return }
            installed = next
            if isOpen, choice == nil, holding == nil { refresh() }
        }
    }

    // MARK: - Filters and keys

    /// Shows one kind of rows. A prefix such as `>` goes away: the filter takes its place.
    private func setFilter(_ mode: PaletteMode) {
        input = PaletteQuery.parse(input, default: mode).text
        defaultMode = mode
        panel.setText(input, placeholder: Self.placeholder(mode))
        refresh()
    }

    private func commandKey(_ key: String, shift: Bool) -> Bool {
        guard choice == nil, holding == nil else { return false }
        if key == ",", !shift {
            close()
            openSettings(nil)
            return true
        }
        if key == "f", shift {
            if let row = panel.selectedRow, shown.indices.contains(row) { toggleFavorite(shown[row]) }
            return true
        }
        guard !shift, let number = Int(key), number > 0 else { return false }
        // The keys work with text too: a favorite is one press away in any list.
        if memory.favorites.indices.contains(number - 1), let entry = (entries + others).first(where: { $0.id == memory.favorites[number - 1] }) {
            input = ""
            activate(entry)
        }
        return true
    }

    /// What runs, for the favorites and the last used, but is not in the list without text.
    private var others: [PaletteEntry] {
        let running = Set(entries.filter { $0.kind == .apps }.map(\.id))
        return installed.filter { !running.contains($0.id) } + entries.filter { $0.kind == .commands }
    }

    private func toggleFavorite(_ entry: PaletteEntry) {
        guard !entry.id.isEmpty else { return notify("Only apps and commands can be favorites") }
        guard memory.toggleFavorite(entry.id) else { return notify("There are \(PaletteMemory.maxFavorites) favorites already: remove one first") }
        refresh()
        if let row = shown.firstIndex(of: entry) { panel.select(row: row) }
    }

    /// What Cmd-K lists for a row. The first action is what Return does.
    private func actions(of entry: PaletteEntry) -> [PalettePanel.Action] {
        let copy = { [unowned self] (title: String, text: String) in
            PalettePanel.Action(title) { [unowned self] in
                close()
                copyText(text)
            }
        }
        let command = { [unowned self] (title: String, words: [String], id: WindowID, destructive: Bool) in
            PalettePanel.Action(title, isDestructive: destructive) { [unowned self] in execute(words, target: id) }
        }
        var list = [PalettePanel.Action(row(for: entry, indent: false).action, key: "↩") { [unowned self] in activate(entry) }]
        switch entry.kind {
        case .apps:
            let app = pid_t(entry.key).flatMap(NSRunningApplication.init(processIdentifier:))
            if !entry.id.isEmpty {
                list.append(.init("Show in Finder") { [unowned self] in
                    close()
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.id)])
                })
                list.append(copy("Copy Path", entry.id))
            }
            if let id = app?.processIdentifier, let window = recentWindow(of: id) { list.append(command("Close Window", ["window", "close"], window, true)) }
            if let app {
                list.append(.init("Quit \(entry.title)", isDestructive: true) { [unowned self] in
                    close()
                    app.terminate()
                })
            }
        case .windows:
            if let id = WindowID(entry.key) {
                list.append(command("Minimize Window", ["window", "minimize"], id, false))
                list.append(command("Close Window", ["window", "close"], id, true))
            }
            list.append(copy("Copy Title", entry.title))
        case .tabs:
            if let index = Int(entry.key), tabs.indices.contains(index), case .browser = tabs[index].source { list.append(copy("Copy Address", tabs[index].detail)) }
            list.append(copy("Copy Title", entry.title))
        case .commands:
            list.append(copy("Copy Command", "wm " + entry.key.drop { $0 != ":" }.dropFirst()))
        case .clipboard:
            if let index = Int(entry.key), clipboard.history.items.indices.contains(index) { list.append(copy("Copy", clipboard.history.items[index])) }
        case .menu, .answer, .choice, .all: break
        }
        if !entry.id.isEmpty {
            list.append(.init(memory.favorites.contains(entry.id) ? "Remove from Favorites" : "Add to Favorites", key: "⇧⌘F") { [unowned self] in toggleFavorite(entry) })
            let words = entry.kind == .apps ? "focus app \"\(entry.title)\" --launch" : String(entry.key.drop { $0 != ":" }.dropFirst())
            list.append(.init("Record Shortcut…") { [unowned self] in
                close()
                openSettings(words)
            })
        }
        return list
    }

    private func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        notify("Copied \(text.prefix(60))")
    }

    /// What one source gave. Each source is shown as soon as it is there: tmux and Rex answer at once, and a browser can
    /// take seconds.
    private enum TabSource: Sendable {
        case web([PaletteTab]), rex([PaletteTab]), tmux([PaletteTab], [TmuxClient])
    }

    private func loadTabs() {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let browsers = TabReader.browsers.filter(running.contains)
        let rexRuns = running.contains(TabReader.rexBundleID)
        if !rexRuns { apply(.rex([])) }
        tabReads += 1
        let read = tabReads
        panel.isLoading = (defaultMode == .all || defaultMode == .tabs) && (rexRuns || !browsers.isEmpty)
        Task { @MainActor [tabReader] in
            await withTaskGroup(of: TabSource.self) { group in
                group.addTask { .web(await tabReader.browserTabs(browsers)) }
                if rexRuns { group.addTask { .rex(await tabReader.rexTabs()) } }
                group.addTask { .tmux(await tabReader.tmuxTabs(), await tabReader.clients()) }
                for await source in group { apply(source) }
            }
            if read == tabReads { panel.isLoading = false }
        }
    }

    /// Keeps what a source gave. A source that gave the same as the last time changes nothing, so the selection of the
    /// user stays where it is.
    private func apply(_ source: TabSource) {
        switch source {
        case let .web(found):
            guard found != webTabs else { return }
            webTabs = found
        case let .rex(found):
            guard found != rexTabList else { return }
            rexTabList = found
        case let .tmux(found, clients):
            guard found != tmuxTabList || clients != tmuxClients else { return }
            tmuxTabList = found
            tmuxClients = clients
        }
        tabs = webTabs + rexTabList + tmuxTabList
        rebuildTabsList()
        if isOpen, choice == nil { refresh() }
        Log.write(.debug, "palette tabs: " + tabCounts(tabs), source: "palette")
    }

    /// How many tabs each source gave, for the log: a source that gives none is the first thing to look at.
    private func tabCounts(_ read: [PaletteTab]) -> String {
        var counts: [String: Int] = ["browsers": 0, "rex": 0, "tmux": 0]
        for tab in read {
            switch tab.source {
            case .browser: counts["browsers", default: 0] += 1
            case .rex: counts["rex", default: 0] += 1
            case .tmux: counts["tmux", default: 0] += 1
            }
        }
        return counts.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: " ")
    }

    /// The tabs of `palette tabs`, with the windows of the apps that give no tabs: the window is the tab of such an app. An
    /// app whose tabs were read (a browser, Rex) shows its tabs and not its windows. The apps go by the recency of their
    /// windows, so the app that you used last is at the top.
    private func rebuildTabsList() {
        tabEntries = tabs.enumerated().map { PaletteEntry(kind: .tabs, title: $1.title, detail: $1.detail, key: String($0)) }
        let windows = paletteWindows()
        let recent = manager.recent
        func recency(_ id: WindowID) -> Int { recent.firstIndex(of: id) ?? Int.max }
        var owners: [String: pid_t?] = [:]
        let ownerOf = { (tab: PaletteTab) -> pid_t? in
            let name: String
            switch tab.source {
            case let .browser(id, _, _): name = id
            case .rex: name = TabReader.rexBundleID
            case let .tmux(session, _): name = "tmux " + session
            }
            if let known = owners[name] { return known }
            let pid = self.owner(of: tab)
            owners[name] = .some(pid)
            return pid
        }
        var tabbed = Set<pid_t>()
        for tab in tabs {
            if case .tmux = tab.source { continue }
            if let pid = ownerOf(tab) { tabbed.insert(pid) }
        }
        tabSections = [:]
        var groups: [(rank: Int, entries: [PaletteEntry])] = []
        var index: [pid_t: Int] = [:]
        var names: [pid_t: String] = [:]
        func add(_ pid: pid_t?, _ entry: PaletteEntry) {
            let key = pid ?? -1
            if names[key] == nil {
                names[key] = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName ?? manager.windows.values.first { $0.info.pid == pid }?.info.appName } ?? "tmux"
            }
            tabSections[sectionKey(entry)] = names[key]
            if let found = index[key] { return groups[found].entries.append(entry) }
            index[key] = groups.count
            groups.append((pid.map { pid in windows.filter { $0.pid == pid }.map { recency($0.id) }.min() ?? Int.max } ?? Int.max, [entry]))
        }
        for (position, tab) in tabs.enumerated() { add(ownerOf(tab), tabEntries[position]) }
        for window in windows.sorted(by: { (recency($0.id), $0.id) < (recency($1.id), $1.id) }) where !tabbed.contains(window.pid) {
            let app = manager.windows[window.id]?.info.appName ?? ""
            add(window.pid, PaletteEntry(kind: .windows, title: window.title, detail: app + " · " + window.place, key: String(window.id)))
        }
        tabsList = groups.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.flatMap(\.element.entries)
    }

    private func sectionKey(_ entry: PaletteEntry) -> String { entry.kind.rawValue + " " + entry.key }

    private func close(animated: Bool = false) {
        holding = nil
        previewTask?.cancel()
        panel.hide(animated: animated)
        let waiting = choice
        choice = nil
        waiting?.done(nil)
    }

    private func paletteWindows() -> [PaletteWindow] {
        manager.windows.compactMap { id, window in
            guard !window.isOutOfLayout else { return nil }
            let marks = manager.marks(of: id).map { "mark:" + $0 }
            let place = (["workspace " + window.workspace] + marks).joined(separator: " · ")
            return PaletteWindow(id: id, pid: window.info.pid, title: window.info.title.isEmpty ? window.info.appName : window.info.title, place: place)
        }
    }

    /// The running apps, each followed by its windows. An app with a window that wm manages, but that is not a regular app
    /// (a menu bar app, for example), is listed too.
    private func appEntries() -> [PaletteEntry] {
        var apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
            .map { PaletteApp(pid: $0.processIdentifier, name: $0.localizedName ?? "App", path: $0.bundleURL?.resolvingSymlinksInPath().path ?? "") }
        for window in manager.windows.values where !apps.contains(where: { $0.pid == window.info.pid }) {
            apps.append(PaletteApp(pid: window.info.pid, name: window.info.appName))
        }
        return paletteAppGroups(apps: apps, windows: paletteWindows(), recent: manager.recent)
    }

    /// Every window, the most recent first, for `palette windows`.
    private func windowEntries() -> [PaletteEntry] {
        let recent = manager.recent
        return paletteWindows().sorted { (recent.firstIndex(of: $0.id) ?? Int.max, $0.id) < (recent.firstIndex(of: $1.id) ?? Int.max, $1.id) }
            .map { PaletteEntry(kind: .windows, title: $0.title, detail: (manager.windows[$0.id]?.info.appName ?? "") + " · " + $0.place, key: String($0.id)) }
    }

    /// A command that needs arguments completes into the field (`fill:`); one that needs none runs (`run:`).
    private func commandEntries() -> [PaletteEntry] {
        commandSpecs.map {
            PaletteEntry(kind: .commands, title: $0.signature, detail: $0.summary, key: ($0.args.isEmpty ? "run:" : "fill:") + $0.path, id: "command:" + $0.path)
        }
    }

    // MARK: - Searching

    private func changed(_ text: String) {
        input = text
        refresh()
    }

    private func refresh() {
        let query = PaletteQuery.parse(input, default: defaultMode)
        let typed = !query.text.trimmingCharacters(in: .whitespaces).isEmpty
        panel.filter = paletteFilters.firstIndex { $0.mode == query.mode } ?? 0
        let title = sectionTitle(query)
        sections = []
        if query.mode == .commands, let suggestions = argumentEntries(for: query.text) {
            shown = suggestions
        } else if !typed, query.mode == .all, holding == nil {
            let home = paletteHome(rank(entries, query: query), others: others, memory: memory)
            shown = home.map(\.entry)
            sections = home.map(\.section)
        } else {
            let running = Set(entries.filter { $0.kind == .apps }.map(\.id))
            let resting = holding == nil && (typed || query.mode == .apps) ? installed.filter { !running.contains($0.id) } : []
            let source = switch query.mode {
            case .windows: flatWindows
            case .tabs: tabsList
            case .clipboard: clipboard.history.entries
            case .choice: choice?.entries ?? []
            default: entries + resting + tabEntries + menuEntries
            }
            shown = rank(source, query: query, memory: memory)
            // The Cmd+Tab list is the apps only, as in macOS.
            if holding != nil { shown = shown.filter { $0.kind == .apps } }
            if query.mode == .all, typed {
                shown = paletteSections(shown, limit: 8)
                sections = shown.map { Self.kindTitle($0.kind) }
                if let result = calculate(query.text, decimalComma: Locale.current.decimalSeparator == ",") {
                    shown.insert(PaletteEntry(kind: .answer, title: result, detail: query.text, key: result), at: 0)
                    sections.insert("Calculator", at: 0)
                }
            } else if query.mode == .apps, !typed {
                sections = shown.map { $0.kind == .apps && pid_t($0.key) == nil ? "Not Running" : title }
            }
        }
        shown = Array(shown.prefix(1000))
        let grouped = !typed && (query.mode == .all || query.mode == .apps)
        // Tab completes a command in the commands list; in the other lists Tab and Shift-Tab cycle the rows.
        panel.cyclesWithTab = query.mode != .commands
        let ofWindows = query.mode == .all || query.mode == .apps || query.mode == .windows
        let rows = shown.enumerated().map { index, entry in
            var row = row(for: entry, indent: grouped && entry.kind == .windows)
            row.section = sections.indices.contains(index) ? sections[index] : typed ? "Results" : query.mode == .tabs ? tabSections[sectionKey(entry)] ?? title : title
            if row.section == "Favorites" { row.accessory = "⌘\((memory.favorites.firstIndex(of: entry.id) ?? 0) + 1)" }
            // In the list of tabs a page shows the host of its address, at the right.
            if query.mode == .tabs, entry.kind == .tabs, let index = Int(entry.key), case .browser = tabs[index].source,
               let host = URL(string: tabs[index].detail)?.host() {
                row.subtitle = ""
                row.accessory = host
            }
            return row
        }
        panel.setRows(rows, title: barTitle(query), preview: ofWindows, emptyText: typed ? (query.mode == .choice ? "Return uses the typed text" : "No Results") : query.mode == .clipboard ? clipboardHint : nil)
    }

    private static func kindTitle(_ kind: PaletteMode) -> String { paletteFilters.first { $0.mode == kind }?.title ?? "" }

    private var clipboardHint: String {
        clipboard.isOn ? "Nothing Copied Yet" : "Off: set palette.clipboard_history in the config"
    }

    /// The name of the list, for the bottom bar.
    private func barTitle(_ query: PaletteQuery) -> String {
        switch query.mode {
        case .commands, .menu, .clipboard, .choice: sectionTitle(query)
        case .windows: "Search Windows"
        case .tabs: "Search Tabs"
        default: holding != nil ? "Switch Apps" : "Search"
        }
    }

    /// The window that a row stands for: the window itself, or the most recent window of the app.
    private func previewWindow(of entry: PaletteEntry) -> WindowID? {
        switch entry.kind {
        case .windows: return WindowID(entry.key)
        case .apps: return pid_t(entry.key).flatMap(recentWindow(of:))
        default: return nil
        }
    }

    private func recentWindow(of pid: pid_t) -> WindowID? {
        let own = manager.windows.filter { $0.value.info.pid == pid && !$0.value.isOutOfLayout }
        return manager.recent.first { own[$0] != nil } ?? own.keys.sorted().first
    }

    /// Shows the last picture of the window at once, then takes a sharper one. A window of another workspace is parked off
    /// screen; `ThumbnailService` takes its picture there too.
    private func selected(_ row: Int) {
        previewTask?.cancel()
        guard previewsOn, shown.indices.contains(row) else { return }
        guard let id = previewWindow(of: shown[row]), let window = manager.windows[id] else {
            let tab = shown[row].kind == .tabs ? Int(shown[row].key).map { tabs[$0] } : nil
            panel.setPreview(nil, placeholder: shown[row].kind == .apps ? icon(of: shown[row]) : tab.flatMap(tabIcon))
            return
        }
        let app = icon(pid: window.info.pid)
        panel.setPreview(window.isPrivate ? nil : previews[id] ?? cachedImage(id), placeholder: app)
        guard !window.isOutOfLayout, !window.isPrivate else { return }
        previewTask = Task { [thumbnails] in
            let captured = await thumbnails.capture([id], maxPixel: 1000)
            guard !Task.isCancelled, isOpen, let image = captured[id] else { return }
            previews[id] = image
            panel.setPreview(image, placeholder: app)
        }
    }

    private func sectionTitle(_ query: PaletteQuery) -> String {
        switch query.mode {
        case .commands: "Commands"
        case .menu: "Menu" + (menuPID.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName }.map { " · " + $0 } ?? "")
        case .windows: "Windows"
        case .tabs: "Tabs"
        case .clipboard: "Clipboard"
        case .choice: "Choose"
        default: holding != nil ? "Apps" : "Apps & Windows"
        }
    }

    private func icon(pid: pid_t?) -> NSImage? {
        guard let pid else { return nil }
        if let hit = icons[pid] { return hit }
        let image = NSRunningApplication(processIdentifier: pid)?.icon
        icons[pid] = image
        return image
    }

    /// The icon of an app entry, that runs or not.
    private func icon(of entry: PaletteEntry) -> NSImage? {
        if let pid = pid_t(entry.key) { return icon(pid: pid) }
        if let known = appIcons[entry.key] { return known }
        let image = NSWorkspace.shared.icon(forFile: entry.key)
        appIcons[entry.key] = image
        return image
    }

    private func row(for entry: PaletteEntry, indent: Bool) -> PalettePanel.Row {
        switch entry.kind {
        case .apps:
            return .init(title: entry.title, subtitle: entry.detail, accessory: "Application", icon: self.icon(of: entry), action: pid_t(entry.key) == nil ? "Open App" : "Switch to App")
        case .windows:
            let window = WindowID(entry.key).flatMap { manager.windows[$0] }
            // Under its app the name of the app is not repeated.
            let subtitle = indent ? entry.detail.split(separator: "·").dropFirst().joined(separator: "·").trimmingCharacters(in: .whitespaces) : entry.detail
            return .init(title: entry.title, subtitle: subtitle, accessory: "Window", icon: self.icon(pid: window?.info.pid), indent: indent, action: "Focus Window")
        case .tabs:
            return .init(title: entry.title, subtitle: entry.detail, accessory: "Tab", icon: Int(entry.key).flatMap { self.tabs.indices.contains($0) ? self.tabIcon(self.tabs[$0]) : nil }, action: "Switch to Tab")
        case .menu:
            let parts = entry.title.components(separatedBy: " > ")
            return .init(
                title: parts.last ?? entry.title, subtitle: parts.dropLast().joined(separator: " › "), accessory: entry.detail.isEmpty ? "Menu Item" : entry.detail,
                icon: self.icon(pid: self.menuPID), action: "Press Menu Item")
        case .commands:
            let words = entry.key.drop { $0 != ":" }.dropFirst().split(separator: " ").map(String.init)
            let fills = entry.key.hasPrefix("fill:")
            return .init(
                title: entry.title, subtitle: entry.detail, accessory: "Command", icon: CommandIcon.image(commandGlyph(for: words)),
                action: fills ? "Complete" : "Run Command", key: fills ? "⇥" : "↩")
        case .clipboard:
            return .init(title: entry.title, subtitle: entry.detail, accessory: "Text", icon: self.symbol("doc.on.clipboard"), action: "Paste")
        case .answer:
            return .init(title: entry.title, subtitle: entry.detail, accessory: "Result", icon: self.symbol("equal.square"), action: "Copy Result")
        case .choice:
            return .init(title: entry.title, subtitle: entry.detail, icon: self.symbol("text.alignleft"), action: "Choose")
        case .all:
            return .init(title: entry.title)
        }
    }

    private func symbol(_ name: String) -> NSImage? { NSImage(systemSymbolName: name, accessibilityDescription: nil) }

    /// Once the words name a command and a space follows, the palette lists what can come next (workspaces, modes, the
    /// values that the command takes), found the way the shell completion finds them.
    private func argumentEntries(for text: String) -> [PaletteEntry]? {
        let words = text.split(separator: " ").map(String.init)
        guard let first = words.first, commandNames.contains(first), text.contains(" ") else { return nil }
        let typing = text.hasSuffix(" ") ? "" : words.last ?? ""
        let before = text.hasSuffix(" ") ? text : String(text.dropLast(typing.count))
        var source = CompletionSource()
        source.windows = { [manager] in manager.windows.map { LiveWindow(id: $0.key, app: $0.value.info.appName, title: $0.value.info.title) } }
        source.workspaces = { [manager] in manager.workspaces.keys.sorted() }
        source.modes = { [manager] in Array(manager.modeNames).sorted() }
        source.marks = { [manager] in manager.marks.keys.sorted() }
        let query = (text.hasSuffix(" ") ? words : Array(words.dropLast())) + [typing]
        guard case let .candidates(list) = Common.complete(query, source: source) else { return [] }
        return list.filter { $0.word.hasPrefix(typing) && !$0.word.hasPrefix("-") }.map {
            PaletteEntry(kind: .commands, title: before + $0.word, detail: $0.summary ?? "", key: "run:" + before + $0.word)
        }
    }

    // MARK: - Running

    /// Tab: the row goes into the field.
    private func complete(_ row: Int) {
        if shown.indices.contains(row), shown[row].kind == .commands { complete(shown[row]) }
    }

    private func complete(_ entry: PaletteEntry) {
        let key = entry.key
        let text = key.hasPrefix("fill:") ? String(key.dropFirst(5)) + " " : String(key.dropFirst(4))
        input = text
        defaultMode = .commands
        panel.setText(input, placeholder: Self.placeholder(.commands))
        refresh()
    }

    private func activate(_ row: Int?) {
        let query = PaletteQuery.parse(input, default: defaultMode)
        guard let row, shown.indices.contains(row) else {
            // Nothing in the list: in the commands list, what was typed is the command.
            if query.mode == .choice, !query.text.isEmpty { answer(query.text) }
            if query.mode == .commands, !query.text.isEmpty { execute(query.text.split(separator: " ").map(String.init)) }
            return
        }
        activate(shown[row])
    }

    private func activate(_ entry: PaletteEntry) {
        if choice == nil { memory.record(entry.id, search: PaletteQuery.parse(input, default: defaultMode).text) }
        switch entry.kind {
        case .windows:
            close()
            if let id = WindowID(entry.key) { manager.focus(id) }
        case .apps:
            close()
            guard let pid = pid_t(entry.key) else {
                Task { @MainActor in
                    do {
                        _ = try await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: entry.key), configuration: NSWorkspace.OpenConfiguration())
                    } catch {
                        notify("Cannot open \(entry.title): \(error.localizedDescription)")
                    }
                }
                return
            }
            if let id = recentWindow(of: pid) {
                manager.focus(id)
            } else {
                NSRunningApplication(processIdentifier: pid)?.activate()
            }
        case .tabs:
            close()
            if let index = Int(entry.key), tabs.indices.contains(index) { switchTo(tabs[index]) }
        case .menu:
            close()
            guard let token = Int(entry.key) else { return }
            if let pid = menuPID { NSRunningApplication(processIdentifier: pid)?.activate() }
            let reader = reader
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { reader.press(token: token) }
        case .commands:
            if entry.key.hasPrefix("fill:") { return complete(entry) }
            execute(String(entry.key.dropFirst(4)).split(separator: " ").map(String.init))
        case .clipboard:
            let items = clipboard.history.items
            guard let index = Int(entry.key), items.indices.contains(index) else { return }
            close()
            let options = manager.settings.expand.options
            Task { @MainActor in
                // The app in front has the keyboard again a moment after the panel is gone.
                await TextInjector.wait(0.05)
                await TextInjector.copyAndPaste(items[index], options: options)
            }
        case .choice:
            if let index = Int(entry.key), let line = choice?.lines[index] { answer(line) }
        case .answer:
            close()
            copyText(entry.key)
        case .all:
            break
        }
    }

    /// Ends `wm choose` with this text.
    private func answer(_ text: String) {
        let waiting = choice
        choice = nil
        close()
        waiting?.done(text)
    }

    // MARK: - Tabs

    /// The icon of the app that shows the tab. A tmux window that no terminal shows gets the drawing of a terminal.
    private func tabIcon(_ tab: PaletteTab) -> NSImage? {
        icon(pid: owner(of: tab)) ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
    }

    /// The app that shows the tab: the browser, Rex, or the terminal of the tmux client that shows the session (else of the
    /// first client). `nil` for tmux without a client.
    private func owner(of tab: PaletteTab) -> pid_t? {
        let bundleID: String
        switch tab.source {
        case let .browser(id, _, _): bundleID = id
        case .rex: bundleID = TabReader.rexBundleID
        case let .tmux(session, _): return tmuxClient(for: session, among: tmuxClients).flatMap { terminal(of: $0.pid) }
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }

    /// The program selects the tab, then wm focuses the window that shows it, which also shows the workspace of the window.
    private func switchTo(_ tab: PaletteTab) {
        Task { @MainActor [tabReader] in
            var pid = owner(of: tab)
            switch await tabReader.activate(tab) {
            case .done: break
            case let .client(client): pid = terminal(of: client)
            case let .failed(message): return notify(message)
            }
            guard let pid else { return }
            // The window of a browser has the title of its selected tab, with the name of the browser after it.
            let titled = manager.windows.first { $0.value.info.pid == pid && !tab.title.isEmpty && $0.value.info.title.hasPrefix(tab.title) }?.key
            if let id = titled ?? recentWindow(of: pid) {
                manager.focus(id)
            } else {
                NSRunningApplication(processIdentifier: pid)?.activate()
            }
        }
    }

    /// The app with the terminal of a tmux client: the nearest parent of the client that has a window. The shells of Rex
    /// are children of its server, not of the app, so a parent that is the server stands for Rex.
    private func terminal(of client: pid_t) -> pid_t? {
        for parent in ProcessTree.ancestors(of: client) {
            if manager.windows.values.contains(where: { $0.info.pid == parent }) { return parent }
            if NSRunningApplication(processIdentifier: parent)?.bundleIdentifier?.hasPrefix(TabReader.rexBundleID) == true {
                return NSRunningApplication.runningApplications(withBundleIdentifier: TabReader.rexBundleID).first?.processIdentifier
            }
        }
        return nil
    }

    private func execute(_ words: [String], target: WindowID? = nil) {
        close()
        guard !words.isEmpty else { return }
        let answer = run(words, target)
        if answer.exitCode != 0 { notify(answer.stderr.isEmpty ? "wm: the command failed" : answer.stderr) }
    }
}
