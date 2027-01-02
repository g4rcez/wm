import AppKit
import Core
import Foundation
import Scripting

/// The pages of the Settings window: the settings of `wm.config` by topic, then the rules, the workspaces, the shortcuts and the text
/// expansions, then the setup and the doctor.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, layout, appearance, animations, mouse, rules, workspaces, shortcuts, expand, setup, doctor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .layout: "Layout"
        case .appearance: "Appearance"
        case .animations: "Animations"
        case .mouse: "Mouse & Trackpad"
        case .rules: "Rules"
        case .workspaces: "Workspaces"
        case .shortcuts: "Shortcuts"
        case .expand: "Text Expansion"
        case .setup: "Setup"
        case .doctor: "Doctor"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .layout: "rectangle.split.2x2"
        case .appearance: "paintpalette"
        case .animations: "wand.and.stars"
        case .mouse: "computermouse"
        case .rules: "list.bullet.rectangle"
        case .workspaces: "square.grid.3x3"
        case .shortcuts: "keyboard"
        case .expand: "text.cursor"
        case .setup: "checklist"
        case .doctor: "stethoscope"
        }
    }

    /// The line under the title of the page.
    var summary: String {
        switch self {
        case .general: "How wm starts, what takes the focus, and the cards."
        case .layout: "How the windows share the screen, and the space between them."
        case .appearance: "The look of the panels, the border and the dimming."
        case .animations: "How windows, workspaces and panels move."
        case .mouse: "Swipes, and windows that you move with the pointer."
        case .rules: "Where the windows of an app open, and which ones float."
        case .workspaces: "The monitor, the layout and the apps of each workspace."
        case .shortcuts: "The keys that run commands, and the layers that stay open."
        case .expand: "Short triggers that turn into text while you type."
        case .setup: "The permissions of macOS and the first config."
        case .doctor: "What does not work, and a button that repairs it."
        }
    }

    /// The color behind the symbol.
    var tint: NSColor {
        switch self {
        case .general: .systemGray
        case .layout: .systemBlue
        case .appearance: .systemPurple
        case .animations: .systemPink
        case .mouse: .systemTeal
        case .rules: .systemOrange
        case .workspaces: .systemGreen
        case .shortcuts: .systemIndigo
        case .expand: .systemBrown
        case .setup: .systemMint
        case .doctor: .systemRed
        }
    }

    /// The groups of the sidebar.
    static let groups: [[SettingsPage]] = [[.general, .layout, .appearance, .animations, .mouse], [.rules, .workspaces, .shortcuts, .expand], [.setup, .doctor]]

    /// The page of `wm settings <name>`, or `nil`.
    init?(name: String) { self.init(rawValue: name.lowercased()) }

    var schemaPane: SettingsPane? { SettingsPane(rawValue: rawValue) }
}

/// What the Settings window needs from the daemon.
@MainActor
struct SettingsContext {
    let configURL: URL
    let provenance: () -> ConfigProvenance
    let binds: () -> [BindRecord]
    /// Every match in effect, those of the files last, and the files.
    let expansions: () -> (all: [ExpandMatch], files: [MatchFile])
    /// Records the keys that the user presses.
    let input: InputRouter
    let tapRunning: () -> Bool
    /// The first Start: wm may manage windows from now on.
    let start: () -> Void
}

/// An app that runs, for the cards of the rules and the lists of apps.
struct RunningApp: Identifiable, Equatable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
    let icon: NSImage

    static func current() -> [RunningApp] {
        var seen: Set<String> = []
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> RunningApp? in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return RunningApp(bundleID: id, name: app.localizedName ?? id, icon: app.icon ?? NSImage())
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The icon and the name of an app that may not run: from its bundle id, or the id itself.
    static func lookup(_ bundleID: String) -> RunningApp {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return RunningApp(bundleID: bundleID, name: url.deletingPathExtension().lastPathComponent, icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        return RunningApp(bundleID: bundleID, name: bundleID, icon: NSWorkspace.shared.icon(for: .applicationBundle))
    }
}

/// What the Settings window knows and does: it reads `settings.toml`, knows which settings `init.lua` sets (they are locked: `init.lua`
/// wins), and writes every change to the file at once, with the same editor as `wm config`. The daemon loads the file again when
/// it changes, so a change shows on screen as soon as it is saved.
@MainActor
final class SettingsModel: ObservableObject {
    enum Source { case defaultValue, file, lua }

    let fileURL: URL
    private let context: SettingsContext
    let shortcuts: ShortcutsEditor
    let expand: ExpandEditor
    let setup: SetupModel
    let doctor = DoctorModel()

    @Published private(set) var page: SettingsPage = .general
    /// The pages before and after this one, for Back and Forward.
    @Published private(set) var before: [SettingsPage] = []
    @Published private(set) var after: [SettingsPage] = []
    /// The text of the search field: while it has words, the window shows the settings of every page that match.
    @Published var search = ""
    @Published private(set) var document = SettingsDocument()
    /// The error of the file: while it is there, nothing is written over the file.
    @Published private(set) var problem: String?
    /// The last change that could not be saved.
    @Published var failure: String?
    @Published private(set) var apps: [RunningApp] = []
    @Published private var luaConfig: [String: LuaValue] = [:]
    @Published private var luaWorkspaces: Set<String> = []

    init(_ context: SettingsContext) {
        self.context = context
        fileURL = settingsURL(for: context.configURL)
        shortcuts = ShortcutsEditor(context)
        expand = ExpandEditor(context)
        setup = SetupModel(context)
        reload()
    }

    var canEdit: Bool { problem == nil }

    /// Reads the file and what `init.lua` set, again.
    func reload() {
        apps = RunningApp.current()
        let loaded = context.provenance()
        luaConfig = loaded.lua
        luaWorkspaces = loaded.luaWorkspaces
        // An open form keeps its place in the list.
        if page == .shortcuts, shortcuts.form == nil { shortcuts.refresh() }
        if page == .expand, expand.form == nil { expand.refresh() }
        do {
            document = try readSettings(at: fileURL)
            problem = nil
        } catch let error as ConfigError {
            document = SettingsDocument()
            problem = error.message
        } catch {
            document = SettingsDocument()
            problem = "\(error)"
        }
    }

    // MARK: Pages

    var isSearching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    func open(_ page: SettingsPage) {
        search = ""
        guard page != self.page else { return }
        before.append(self.page)
        after = []
        self.page = page
    }

    func goBack() {
        guard let last = before.popLast() else { return }
        search = ""
        after.append(page)
        page = last
    }

    func goForward() {
        guard let next = after.popLast() else { return }
        search = ""
        before.append(page)
        page = next
    }

    /// The page after (1) or before (-1) this one in the sidebar. The ends join.
    func step(_ offset: Int) {
        let pages = SettingsPage.groups.flatMap { $0 }
        guard let index = pages.firstIndex(of: page) else { return }
        open(pages[(index + offset + pages.count) % pages.count])
    }

    /// The pages without settings of their own in the search that match it.
    var foundPages: [SettingsPage] {
        SettingsPage.allCases.filter { $0.schemaPane == nil && SettingsSchema.matches(search, [$0.title, $0.summary]) }
    }

    /// The settings that match the search, by page and heading.
    var foundGroups: [(title: String, settings: [SettingDescriptor])] {
        let found = Set(SettingsSchema.search(search).map(\.path))
        return SettingsPane.allCases.flatMap { pane in
            SettingsSchema.groups(in: pane).compactMap { group in
                let settings = group.settings.filter { found.contains($0.path) }
                return settings.isEmpty ? nil : ("\(pane.title) › \(group.title)", settings)
            }
        }
    }

    // MARK: Settings

    private func lookup(_ table: [String: LuaValue], _ keys: [String]) -> LuaValue? {
        var current: LuaValue = .table(table)
        for key in keys {
            guard case .table(let inner) = current, let next = inner[key] else { return nil }
            current = next
        }
        return current
    }

    func source(of descriptor: SettingDescriptor) -> Source {
        if lookup(luaConfig, descriptor.keys) != nil { return .lua }
        if lookup(document.config, descriptor.keys) != nil { return .file }
        return .defaultValue
    }

    /// What is in effect for a setting: `init.lua`, else the file, else the default (`nil` for "automatic").
    func value(of descriptor: SettingDescriptor) -> LuaValue? {
        lookup(luaConfig, descriptor.keys) ?? lookup(document.config, descriptor.keys) ?? descriptor.defaultValue?.luaValue
    }

    /// Saves `value` for the setting, or removes it from the file when it is `nil`.
    func set(_ descriptor: SettingDescriptor, _ value: SettingsValue?) {
        guard source(of: descriptor) != .lua else { return }
        edit { text in
            guard let value else { return try SettingsEditor.reset(text, path: descriptor.keys) }
            return try SettingsEditor.set(text, path: descriptor.keys, value: value)
        }
    }

    func reset(_ descriptor: SettingDescriptor) { set(descriptor, nil) }

    // MARK: Layers

    /// `wm.commands` in words.
    enum LayerBehavior: String, CaseIterable {
        case once = "Close after one command"
        case pause = "Close after a pause"
        case open = "Stay open until Esc"
    }

    /// The first keys of the sequences that are bound, like `hyper-w`.
    var layerPrefixes: [String] {
        Set(context.binds().compactMap { bind in
            guard let steps = try? parseChordSequence(bind.keys), steps.count > 1 else { return nil }
            return steps[0].description
        }).sorted()
    }

    /// Where the mode and the timeout are in `table`: of one layer, or of every layer for `nil`.
    private func layerKeys(_ prefix: String?, in table: [String: LuaValue]) -> [String] {
        guard let prefix else { return ["commands"] }
        guard case .table(let named)? = lookup(table, ["commands", "layers"]) else { return ["commands", "layers", prefix] }
        // The name of a layer can be written in more than one way: `shift-alt-x` is `alt-shift-x`.
        let name = named.keys.first { (try? parseChord($0, allowDoubleTap: true))?.description == prefix } ?? prefix
        return ["commands", "layers", name]
    }

    /// `nil`: the layer does what every layer does.
    func layerBehavior(_ prefix: String?) -> LayerBehavior? {
        func value(_ prefix: String?, _ key: String) -> LuaValue? {
            [luaConfig, document.config].lazy.compactMap { self.lookup($0, self.layerKeys(prefix, in: $0) + [key]) }.first
        }
        let mode = value(prefix, "mode"), timeout = value(prefix, "timeout")
        if prefix != nil, mode == nil, timeout == nil { return nil }
        guard (mode ?? value(nil, "mode")) == .string("persistent") else { return .once }
        return (timeout ?? value(nil, "timeout")) == .number(0) ? .open : .pause
    }

    /// A `layers` table in init.lua replaces the one of the file.
    func isLayerLocked(_ prefix: String?) -> Bool {
        if prefix != nil { return lookup(luaConfig, ["commands", "layers"]) != nil || !isBareKey(prefix!) }
        return ["mode", "timeout"].contains { lookup(luaConfig, ["commands", $0]) != nil }
    }

    func setLayer(_ prefix: String?, _ behavior: LayerBehavior?) {
        guard !isLayerLocked(prefix) else { return }
        let keys = layerKeys(prefix, in: document.config)
        edit { text in
            var text = try SettingsEditor.reset(SettingsEditor.reset(text, path: keys + ["mode"]), path: keys + ["timeout"])
            guard let behavior else { return text }
            text = try SettingsEditor.set(text, path: keys + ["mode"], value: .scalar(.string(behavior == .once ? "normal" : "persistent")))
            if behavior == .once { return text }
            let milliseconds = behavior == .open ? 0 : Int(CommandSettings().timeout * 1000)
            return try SettingsEditor.set(text, path: keys + ["timeout"], value: .scalar(.int(milliseconds)))
        }
    }

    // MARK: Rules

    /// A rule of the file: where it sends the app, or that it floats it.
    struct AppRule: Identifiable, Equatable {
        let id: Int
        let number: Int
        let app: RunningApp
        let workspace: String?
        let floats: Bool
        /// A rule with a title or another match is for the list below the cards.
        let simple: Bool
        let text: String
    }

    var rules: [AppRule] {
        document.rules.enumerated().map { index, rule in
            guard case .table(let table) = rule.spec else { return AppRule(id: index, number: index + 1, app: .lookup(""), workspace: nil, floats: false, simple: false, text: "") }
            let app = (table["app"].flatMap { v -> String? in if case .string(let s) = v { return s } else { return nil } }) ?? ""
            let workspace = table["workspace"].map(displayText)
            let floats: Bool = { if case .bool(true)? = table["float"] { return true } else { return false } }()
            let others = Set(table.keys).subtracting(["app", "workspace", "float"])
            let described = SettingsCommands.describe(rule: rule.spec)
            return AppRule(
                id: index, number: index + 1, app: app.isEmpty ? .lookup("") : .lookup(app), workspace: workspace, floats: floats,
                simple: !app.isEmpty && others.isEmpty, text: [described.match, described.actions].filter { !$0.isEmpty }.joined(separator: "  →  "))
        }
    }

    /// An app dropped on a workspace card (`workspace`) or on the floating card (`nil`).
    func route(_ bundleID: String, to workspace: String?) {
        edit { try SettingsCommands.routeApp($0, bundleID: bundleID, workspace: workspace) }
    }

    func removeRule(number: Int) {
        edit { try SettingsCommands.removeRule($0, number: number) }
    }

    // MARK: Workspaces

    struct WorkspaceRow: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let monitor: String
        let layout: String
        let persistent: Bool
        let launch: [String]
        /// `init.lua` defines it with `wm.workspace`: the file cannot change it.
        let locked: Bool
    }

    /// Workspaces 1 to 9 and every other one that the file defines.
    var workspaceRows: [WorkspaceRow] {
        var names = (1...9).map(String.init)
        for item in document.workspaces where !names.contains(item.name) { names.append(item.name) }
        return names.map { name in
            let spec: [String: LuaValue]
            if case .table(let table)? = document.workspaces.first(where: { $0.name == name })?.spec { spec = table } else { spec = [:] }
            let launch: [String] = { if case .array(let items)? = spec["launch"] { return items.map(displayText) } else { return [] } }()
            return WorkspaceRow(
                name: name, monitor: spec["monitor"].map(displayText) ?? "", layout: spec["layout"].map(displayText) ?? "",
                persistent: { if case .bool(true)? = spec["persistent"] { return true } else { return false } }(), launch: launch,
                locked: luaWorkspaces.contains(name))
        }
    }

    func setWorkspace(_ name: String, _ key: String, _ value: SettingsValue?) {
        guard !luaWorkspaces.contains(name) else { return }
        edit { try SettingsCommands.setWorkspace($0, name: name, key: key, value: value) }
    }

    func addLaunch(_ bundleID: String, to row: WorkspaceRow) {
        guard !row.launch.contains(bundleID) else { return }
        setWorkspace(row.name, "launch", .list((row.launch + [bundleID]).map { .string($0) }))
    }

    func removeLaunch(_ bundleID: String, from row: WorkspaceRow) {
        let rest = row.launch.filter { $0 != bundleID }
        setWorkspace(row.name, "launch", rest.isEmpty ? nil : .list(rest.map { .string($0) }))
    }

    // MARK: Writing

    private func edit(_ change: (String) throws -> String) {
        guard canEdit else { return }
        do {
            let current = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? settingsFileHeader
            try writeSettings(try change(current), to: fileURL)
            failure = nil
        } catch let error as ConfigError {
            failure = error.message
        } catch {
            failure = error.localizedDescription
        }
        reload()
    }
}

extension SettingsModel {
    /// `#rrggbb` or `#rrggbbaa` as a color, or `nil`.
    static func color(fromHex text: String) -> NSColor? {
        guard let value = Core.Color(hex: text) else { return nil }
        return NSColor(srgbRed: CGFloat(value.red), green: CGFloat(value.green), blue: CGFloat(value.blue), alpha: CGFloat(value.alpha))
    }

    static func hex(from color: NSColor) -> String {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        return SettingsSchema.hex(Core.Color(red: Double(rgb.redComponent), green: Double(rgb.greenComponent), blue: Double(rgb.blueComponent), alpha: Double(rgb.alphaComponent)))
    }
}
