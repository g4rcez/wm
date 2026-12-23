import AppKit
import Scripting
import SwiftUI

/// The Settings window: a list of pages on the left, the page on the right. Every control saves at once.
struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, selection: Binding(get: { Optional(model.page) }, set: { if let page = $0 { model.page = page } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190, max: 240)
        } detail: {
            VStack(spacing: 0) {
                if let problem = model.problem {
                    Banner(text: "\(problem). Fix the file, then save it: nothing is changed while it has an error.", tint: .orange)
                } else if let failure = model.failure {
                    Banner(text: failure, tint: .red)
                }
                page
            }
            .navigationTitle(model.page.title)
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    @ViewBuilder private var page: some View {
        if let pane = model.page.schemaPane {
            SettingsForm(model: model, pane: pane)
        } else if model.page == .rules {
            RulesPage(model: model)
        } else if model.page == .workspaces {
            WorkspacesPage(model: model)
        } else {
            ShortcutsPage(model: model)
        }
    }
}

private struct Banner: View {
    let text: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(tint.opacity(0.18))
    }
}

// MARK: Settings of wm.config

private struct SettingsForm: View {
    @ObservedObject var model: SettingsModel
    let pane: SettingsPane

    var body: some View {
        Form {
            ForEach(SettingsSchema.groups(in: pane), id: \.title) { group in
                Section(group.title) {
                    ForEach(group.settings) { SettingRow(model: model, descriptor: $0) }
                }
            }
            Section {
                Text("A setting with a lock comes from init.lua, which wins over this window. Everything else is saved in \(model.fileURL.path).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SettingRow: View {
    @ObservedObject var model: SettingsModel
    let descriptor: SettingDescriptor

    var body: some View {
        let source = model.source(of: descriptor)
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(descriptor.title)
                if !descriptor.help.isEmpty { Text(descriptor.help).font(.caption).foregroundStyle(.secondary) }
                if source == .lua { Label("Set in init.lua", systemImage: "lock.fill").font(.caption).foregroundStyle(.orange) }
            }
            Spacer(minLength: 12)
            control.disabled(source == .lua || !model.canEdit)
            Button { model.reset(descriptor) } label: { Image(systemName: "arrow.uturn.backward") }
                .buttonStyle(.borderless)
                .help("Back to the default")
                .opacity(source == .file ? 1 : 0)
                .disabled(source != .file || !model.canEdit)
        }
    }

    @ViewBuilder private var control: some View {
        let current = model.value(of: descriptor)
        switch descriptor.kind {
        case .bool:
            Toggle("", isOn: Binding(
                get: { if case .bool(let flag)? = current { return flag } else { return false } },
                set: { model.set(descriptor, .scalar(.bool($0))) })).labelsHidden()
        case .int(let range):
            let value: Int = { if case .number(let number)? = current { return Int(number) } else { return range.lowerBound } }()
            Stepper(value: Binding(get: { value }, set: { model.set(descriptor, .scalar(.int($0))) }), in: range) {
                Text("\(value)").monospacedDigit().frame(minWidth: 44, alignment: .trailing)
            }
        case .number(let range):
            NumberControl(range: range, current: { if case .number(let number)? = current { return number } else { return nil } }()) {
                model.set(descriptor, $0.map { .scalar(.double($0)) })
            }
        case .choice(let options):
            let selected: String = { if case .string(let text)? = current { return text } else { return "" } }()
            Picker("", selection: Binding(get: { selected }, set: { model.set(descriptor, $0.isEmpty ? nil : .scalar(.string($0))) })) {
                if descriptor.defaultValue == nil { Text("Automatic").tag("") }
                ForEach(options, id: \.self) { Text($0).tag($0) }
                if !selected.isEmpty, !options.contains(selected) { Text(selected).tag(selected) }
            }
            .labelsHidden().frame(width: 170)
        case .color:
            ColorControl(hex: { if case .string(let text)? = current { return text } else { return "#000000" } }()) {
                model.set(descriptor, .scalar(.string($0)))
            }
        case .text:
            TextControl(text: { if case .string(let text)? = current { return text } else { return "" } }()) {
                model.set(descriptor, $0.isEmpty ? nil : .scalar(.string($0)))
            }
        }
    }
}

/// A slider that saves when you let go, not at every step of the drag: each save loads the config again.
private struct NumberControl: View {
    let range: ClosedRange<Double>
    let current: Double?
    let commit: (Double?) -> Void
    @State private var draft = 0.0
    @State private var dragging = false

    private var step: Double {
        let width = range.upperBound - range.lowerBound
        return width >= 50 ? 1 : width >= 5 ? 0.5 : width >= 1 ? 0.05 : 0.01
    }

    var body: some View {
        HStack(spacing: 8) {
            Slider(value: $draft, in: range, step: step) { editing in
                dragging = editing
                if !editing { commit(draft) }
            }
            .frame(width: 170)
            Text(current == nil && !dragging ? "auto" : format(draft)).monospacedDigit().frame(width: 50, alignment: .trailing)
        }
        .onAppear { draft = current ?? range.lowerBound }
        .onChange(of: current) { _, new in if !dragging { draft = new ?? range.lowerBound } }
    }

    private func format(_ value: Double) -> String {
        step >= 1 ? String(Int(value.rounded())) : String(format: step >= 0.05 ? "%.2f" : "%.2f", value)
    }
}

/// A color well that saves a moment after the last change: the panel of colors changes the color all the time while you drag.
private struct ColorControl: View {
    let hex: String
    let commit: (String) -> Void
    @State private var pending: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 8) {
            Text(hex).font(.caption.monospaced()).foregroundStyle(.secondary)
            ColorPicker("", selection: Binding(
                get: { Color(nsColor: SettingsModel.color(fromHex: hex) ?? .black) },
                set: { picked in
                    let text = SettingsModel.hex(from: NSColor(picked))
                    pending?.cancel()
                    pending = Task {
                        try? await Task.sleep(nanoseconds: 400_000_000)
                        if !Task.isCancelled { commit(text) }
                    }
                }), supportsOpacity: true)
                .labelsHidden()
        }
    }
}

private struct TextControl: View {
    let text: String
    let commit: (String) -> Void
    @State private var draft = ""

    var body: some View {
        TextField("", text: $draft)
            .textFieldStyle(.roundedBorder)
            .frame(width: 170)
            .onSubmit { commit(draft.trimmingCharacters(in: .whitespaces)) }
            .onAppear { draft = text }
            .onChange(of: text) { _, new in draft = new }
    }
}

// MARK: Rules

/// The rules of settings.toml as cards: drag an app onto a workspace to open it there, or onto Floating.
private struct RulesPage: View {
    @ObservedObject var model: SettingsModel

    private let workspaces = (1...9).map(String.init)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Drag an app onto a workspace, and its windows open there. Drag it onto Floating, and they float.")
                    .foregroundStyle(.secondary)
                appShelf
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    ForEach(workspaces, id: \.self) { name in
                        RuleCard(model: model, title: "Workspace \(name)", workspace: name)
                    }
                    RuleCard(model: model, title: "Floating", workspace: nil)
                }
                allRules
                Text("Rules of init.lua are checked first and are not listed here. The default floating rules (dialogs, System Settings…) come last.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    private var appShelf: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(model.apps) { app in
                    VStack(spacing: 4) {
                        Image(nsImage: app.icon).resizable().frame(width: 36, height: 36)
                        Text(app.name).font(.caption2).lineLimit(1).frame(width: 64)
                    }
                    .draggable(app.bundleID)
                    .help("Drag \(app.name) onto a card")
                }
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder private var allRules: some View {
        let others = model.rules.filter { !$0.simple }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Other rules").font(.headline)
                ForEach(others) { rule in
                    HStack {
                        Text("\(rule.number)").foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
                        Text(rule.text).font(.callout.monospaced()).textSelection(.enabled)
                        Spacer()
                        Button(role: .destructive) { model.removeRule(number: rule.number) } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless).disabled(!model.canEdit)
                    }
                }
            }
        }
    }
}

private struct RuleCard: View {
    @ObservedObject var model: SettingsModel
    let title: String
    /// `nil` is the card of the windows that float.
    let workspace: String?
    @State private var targeted = false

    private var rules: [SettingsModel.AppRule] {
        model.rules.filter { $0.simple && (workspace == nil ? ($0.floats && $0.workspace == nil) : $0.workspace == workspace) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            if rules.isEmpty {
                Text("Drop an app here").font(.caption).foregroundStyle(.tertiary).frame(maxWidth: .infinity, minHeight: 36)
            }
            ForEach(rules) { rule in
                HStack(spacing: 6) {
                    Image(nsImage: rule.app.icon).resizable().frame(width: 20, height: 20)
                    Text(rule.app.name).font(.callout).lineLimit(1)
                    Spacer()
                }
                .contextMenu {
                    Button("Remove the rule", role: .destructive) { model.removeRule(number: rule.number) }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(targeted ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(targeted ? Color.accentColor : .clear, lineWidth: 2))
        .dropDestination(for: String.self) { items, _ in
            guard model.canEdit else { return false }
            for bundleID in items { model.route(bundleID, to: workspace) }
            return !items.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

// MARK: Workspaces

private struct WorkspacesPage: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Text("Which monitor shows a workspace, its layout, and the apps that start with wm and open there. Workspaces that init.lua defines are locked.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.workspaceRows) { row in
                Section("Workspace \(row.name)") { WorkspaceRowView(model: model, row: row) }
            }
        }
        .formStyle(.grouped)
    }
}

private struct WorkspaceRowView: View {
    @ObservedObject var model: SettingsModel
    let row: SettingsModel.WorkspaceRow

    private let monitors = ["main", "secondary", "tertiary"]
    private let layouts = ["tiling", "scrolling", "master", "monocle", "grid", "floating"]

    var body: some View {
        let disabled = row.locked || !model.canEdit
        VStack(alignment: .leading, spacing: 10) {
            if row.locked { Label("Defined in init.lua", systemImage: "lock.fill").font(.caption).foregroundStyle(.orange) }
            LabeledContent("Monitor") {
                Picker("", selection: Binding(
                    get: { row.monitor },
                    set: { model.setWorkspace(row.name, "monitor", $0.isEmpty ? nil : .scalar(.string($0))) })) {
                    Text("Any").tag("")
                    ForEach(monitors, id: \.self) { Text($0).tag($0) }
                    if !row.monitor.isEmpty, !monitors.contains(row.monitor) { Text(row.monitor).tag(row.monitor) }
                }
                .labelsHidden().frame(width: 170)
            }
            LabeledContent("Layout") {
                Picker("", selection: Binding(
                    get: { row.layout },
                    set: { model.setWorkspace(row.name, "layout", $0.isEmpty ? nil : .scalar(.string($0))) })) {
                    Text("Default").tag("")
                    ForEach(layouts, id: \.self) { Text($0).tag($0) }
                    if !row.layout.isEmpty, !layouts.contains(row.layout) { Text(row.layout).tag(row.layout) }
                }
                .labelsHidden().frame(width: 170)
            }
            Toggle("Keep it with no window", isOn: Binding(
                get: { row.persistent }, set: { model.setWorkspace(row.name, "persistent", $0 ? .scalar(.bool(true)) : nil) }))
            LabeledContent("Starts with wm") {
                HStack {
                    ForEach(row.launch, id: \.self) { id in
                        let app = RunningApp.lookup(id)
                        Button { model.removeLaunch(id, from: row) } label: {
                            HStack(spacing: 4) {
                                Image(nsImage: app.icon).resizable().frame(width: 16, height: 16)
                                Text(app.name)
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.bordered).controlSize(.small).help("Do not start \(app.name) with wm")
                    }
                    Menu("Add app") {
                        ForEach(model.apps) { app in Button(app.name) { model.addLaunch(app.bundleID, to: row) } }
                    }
                    .fixedSize()
                }
            }
        }
        .disabled(disabled)
    }
}

// MARK: Shortcuts

private struct ShortcutsPage: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Key binds are in shortcuts.toml. The Shortcuts window adds, edits and deletes them, and records the keys.")
                .foregroundStyle(.secondary)
            Button("Open Shortcuts…") { model.showShortcuts() }
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
