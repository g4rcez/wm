import Common
import Scripting
import SwiftUI

/// Adds, changes and deletes the `[[shortcut]]` entries of `shortcuts.toml`. Each change is written to the file at once; the config
/// watcher then reloads the daemon, as for any edit of the config folder. A file with an error is never written over.
@MainActor
final class ShortcutsEditor: ObservableObject {
    enum Field { case keys, value }

    struct Form: Identifiable {
        let id = UUID()
        /// The shortcut that changes, or `nil` for a new one.
        var index: Int?
        var error = ""
    }

    @Published private(set) var shortcuts: [Shortcut] = []
    @Published private(set) var luaBinds: [BindRecord] = []
    @Published private(set) var writable = true
    @Published private(set) var note: String?
    @Published var form: Form?
    @Published var draft = ShortcutDraft()
    @Published private(set) var recordingField: Field?
    private var overrides: [BindOverride] = []

    private let context: SettingsContext
    private var recording: ChordRecording?
    private var textBefore = ""
    private var idleTimer: Timer?
    /// A recording ends when no key comes for this long (seconds) after its first key.
    private static let idle = 1.2

    var fileURL: URL { shortcutsURL(for: context.configURL) }
    /// `false` while the key tap is off (Accessibility is missing): recording cannot work then, typing still does.
    var canRecord: Bool { context.tapRunning() }

    init(_ context: SettingsContext) { self.context = context }

    func refresh() {
        luaBinds = context.binds().filter { $0.source == .lua }
        overrides = []
        note = nil
        do {
            shortcuts = try readShortcuts(at: fileURL)
            writable = true
            switch checkConfig(at: context.configURL) {
            case .failure(let error): note = "init.lua does not load: \(error.message)"
            case .success(let summary):
                overrides = summary.overrides
                if !summary.shortcutsImported {
                    note = "init.lua does not call wm.shortcuts(): the shortcuts are saved, but none is bound. Add `wm.shortcuts()` to init.lua."
                }
            }
        } catch {
            shortcuts = []
            writable = false
            note = "\(error)\nNothing is changed in this file until it is fixed."
        }
    }

    func isReplaced(_ shortcut: Shortcut) -> Bool { overrides.contains { $0.kept == .lua && $0.identity == shortcut.identity } }

    /// The keys that run a command now.
    func keys(for path: String) -> [String] {
        let runs = { (action: String) in action == path || action.hasPrefix(path + " ") }
        return shortcuts.filter { runs($0.action ?? "") }.map(\.keys) + luaBinds.filter { runs($0.action) }.map(\.keys)
    }

    // MARK: Form

    func add(action: String = "") {
        if !writable { return }
        draft = ShortcutDraft(action: action)
        form = Form()
    }

    func edit(_ index: Int) {
        guard writable, shortcuts.indices.contains(index) else { return }
        draft = ShortcutDraft(shortcuts[index])
        form = Form(index: index)
    }

    /// Writes the form. It stays open, with the reason, until the shortcut is valid (the same checks as the config load) and written.
    func save() {
        stopRecording()
        guard let form else { return }
        do {
            var list = shortcuts
            let shortcut = try draft.shortcut()
            if let index = form.index { list[index] = shortcut } else { list.append(shortcut) }
            try validateShortcuts(list)
            try writeShortcuts(list, to: fileURL)
            self.form = nil
            refresh()
        } catch {
            self.form?.error = "\(error)"
        }
    }

    func remove(_ index: Int) {
        guard writable, shortcuts.indices.contains(index) else { return }
        var list = shortcuts
        list.remove(at: index)
        do {
            try writeShortcuts(list, to: fileURL)
            refresh()
        } catch {
            note = "\(error)"
        }
    }

    func openFile() {
        // `open` needs a file: a file with only its header is what no shortcuts look like.
        if !FileManager.default.fileExists(atPath: fileURL.path) { try? writeShortcuts([], to: fileURL) }
        NSWorkspace.shared.open(fileURL)
    }

    // MARK: Recording

    /// The key tap gives the keys here before any bind or window sees them.
    func toggleRecording(_ field: Field) {
        let wasRecordingThis = recordingField == field
        stopRecording()
        if wasRecordingThis { return }
        context.input.cancelSequence()
        recording = ChordRecording(maxSteps: field == .keys ? 4 : 1)
        recordingField = field
        textBefore = text(of: field)
        setText("", of: field)
        context.input.capture = { [weak self] chord in self?.captured(chord) }
    }

    private func captured(_ chord: Chord) {
        guard var current = recording, let field = recordingField else { return }
        // wm cannot type a double tap.
        if field != .keys, chord.isDoubleTap { return }
        let outcome = current.add(chord)
        recording = current
        if outcome == .cancelled { return stopRecording() }
        setText(current.text, of: field)
        if outcome == .finished { return stopRecording() }
        // The user may press one more key of a sequence: wait a little, then end.
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: Self.idle, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopRecording() }
        }
    }

    /// Ends the recording and gives the keys back to the binds. Nothing recorded: the field keeps its old text.
    func stopRecording() {
        guard let field = recordingField else { return }
        context.input.capture = nil
        idleTimer?.invalidate()
        if recording?.chords.isEmpty ?? true { setText(textBefore, of: field) }
        recording = nil
        recordingField = nil
    }

    private func text(of field: Field) -> String { field == .keys ? draft.keys : draft.value }
    private func setText(_ text: String, of field: Field) { if field == .keys { draft.keys = text } else { draft.value = text } }
}

struct ShortcutsPage: View {
    private enum Filter: String, CaseIterable { case all = "All", file = "shortcuts.toml", lua = "init.lua", commands = "Commands" }

    @ObservedObject var model: SettingsModel
    @ObservedObject var editor: ShortcutsEditor
    @State private var filter = Filter.all
    @State private var words = ""

    private func fits(_ texts: String?...) -> Bool {
        words.trimmingCharacters(in: .whitespaces).isEmpty || SettingsSchema.matches(words, texts.compactMap(\.self))
    }

    var body: some View {
        Form {
            Section { PageHeader(page: .shortcuts) }
            layers
            Section {
                LabeledContent {
                    Button("Open File") { editor.openFile() }
                    Button("Add Shortcut…") { editor.add() }.disabled(!editor.writable)
                } label: {
                    Text("Shortcuts")
                    Text("Saved in shortcuts.toml, which wm.shortcuts() binds.")
                }
                if let note = editor.note { Label(note, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                TextField("Filter", text: $words, prompt: Text("Keys, command or description"))
                if filter == .all || filter == .file {
                    ForEach(Array(editor.shortcuts.enumerated()), id: \.offset) { index, shortcut in
                        if fits(shortcut.keys, shortcut.action, shortcut.remap, shortcut.description) { row(index, shortcut) }
                    }
                }
                if filter == .all || filter == .lua {
                    ForEach(Array(editor.luaBinds.enumerated()), id: \.offset) { _, bind in
                        if fits(bind.keys, bind.action, bind.options.description) {
                            ShortcutRow(keys: bind.keys, action: bind.action, note: bind.options.description, mode: bind.mode) {
                                Image(systemName: "lock.fill").foregroundStyle(.secondary).help("Set in init.lua").accessibilityLabel("Set in init.lua")
                            }
                        }
                    }
                }
                if filter == .commands { commands }
            }
        }
        .formStyle(.grouped)
        .onAppear { editor.refresh() }
        .sheet(item: $editor.form, onDismiss: { editor.stopRecording() }) { _ in ShortcutForm(editor: editor) }
    }

    private func row(_ index: Int, _ shortcut: Shortcut) -> some View {
        ShortcutRow(
            keys: shortcut.keys + (shortcut.trigger == .press ? "" : " · \(shortcut.trigger.rawValue)"), action: shortcut.action ?? "types \(shortcut.remap ?? "")",
            note: shortcut.description, mode: shortcut.universal ? universalMode : shortcut.mode
        ) {
            if editor.isReplaced(shortcut) { Text("replaced by init.lua").font(.caption).foregroundStyle(.orange) }
            Button { editor.edit(index) } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit").accessibilityLabel("Edit \(shortcut.keys)")
            DeleteButton(name: shortcut.keys) { editor.remove(index) }
        }
    }

    private var commands: some View {
        ForEach(commandSpecs.filter { fits($0.path, $0.summary) }, id: \.path) { spec in
            LabeledContent {
                ForEach(Array(editor.keys(for: spec.path).prefix(3).enumerated()), id: \.offset) { KeyBadge(text: $1) }
                Button("Add Shortcut…") { editor.add(action: spec.path) }.disabled(!editor.writable)
            } label: {
                Text(spec.signature)
                Text(spec.summary)
            }
        }
    }

    /// What the keys after a first key such as `hyper-w` do.
    @ViewBuilder private var layers: some View {
        Section {
            LayerPicker(model: model, prefix: nil)
            ForEach(model.layerPrefixes, id: \.self) { LayerPicker(model: model, prefix: $0) }
        } header: {
            Text("Layers")
        } footer: {
            Text("A layer is the keys that follow a first key, like hyper-w>1. One that stays open runs a command for each key, until Esc or its first key closes it.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct LayerPicker: View {
    @ObservedObject var model: SettingsModel
    let prefix: String?

    var body: some View {
        let locked = model.isLayerLocked(prefix)
        Picker(selection: Binding(get: { model.layerBehavior(prefix) }, set: { model.setLayer(prefix, $0) })) {
            if prefix != nil { Text("As every layer").tag(SettingsModel.LayerBehavior?.none) }
            ForEach(SettingsModel.LayerBehavior.allCases, id: \.self) { Text($0.rawValue).tag(SettingsModel.LayerBehavior?.some($0)) }
        } label: {
            Text(prefix ?? "Every layer")
            if locked { Label("Set in init.lua", systemImage: "lock.fill").foregroundStyle(.orange) }
        }
        .disabled(locked || !model.canEdit)
    }
}

struct KeyBadge: View {
    let text: String

    var body: some View {
        Text(text).font(.callout.monospaced()).foregroundStyle(.primary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// A trash button that asks first.
struct DeleteButton: View {
    let name: String
    let delete: () -> Void
    @State private var asks = false

    var body: some View {
        Button { asks = true } label: { Image(systemName: "trash") }
            .buttonStyle(.borderless).help("Delete").accessibilityLabel("Delete \(name)")
            .confirmationDialog("Delete \(name)?", isPresented: $asks) { Button("Delete", role: .destructive, action: delete) }
    }
}

private struct ShortcutRow<Buttons: View>: View {
    let keys: String
    let action: String
    let note: String?
    let mode: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        LabeledContent {
            KeyBadge(text: keys)
            buttons
        } label: {
            Text(note ?? action)
            let details = [note == nil ? "" : action, mode == "main" ? "" : mode == universalMode ? "every mode" : "mode \(mode)"].filter { !$0.isEmpty }
            if !details.isEmpty { Text(details.joined(separator: " · ")) }
        }
    }
}

private struct ShortcutForm: View {
    @ObservedObject var editor: ShortcutsEditor
    @State private var more = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section(editor.form?.index == nil ? "New shortcut" : "Edit shortcut") {
                    HStack {
                        TextField("Keys", text: $editor.draft.keys, prompt: Text(editor.recordingField == .keys ? "Press the keys…" : "alt-h, a sequence: ctrl-p>h, or a double tap: alt-alt"))
                        record(.keys)
                    }
                    Picker("Does", selection: $editor.draft.typesKey) {
                        Text("Runs a command").tag(false)
                        Text("Types a key").tag(true)
                    }
                    HStack {
                        TextField(
                            editor.draft.typesKey ? "Key" : "Command", text: $editor.draft.value,
                            prompt: Text(editor.recordingField == .value ? "Press the key…" : editor.draft.typesKey ? "left, cmd-right" : "focus left"))
                        if editor.draft.typesKey { record(.value) }
                    }
                    if !editor.draft.typesKey { suggestions }
                    TextField("Description", text: $editor.draft.note, prompt: Text("Optional"))
                }
                Section {
                    DisclosureGroup("More options", isExpanded: $more) {
                        Picker("When", selection: $editor.draft.when) { ForEach(ShortcutDraft.When.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                        if editor.draft.when == .longPress { TextField("Seconds", text: $editor.draft.seconds, prompt: Text("As in the config")) }
                        TextField("Mode", text: $editor.draft.mode, prompt: Text("main")).disabled(editor.draft.universal)
                        Toggle("Works in every mode", isOn: $editor.draft.universal)
                        Toggle("Leave it out of the key label", isOn: $editor.draft.hidden)
                    }
                }
            }
            .formStyle(.grouped)
            FormButtons(error: editor.form?.error ?? "", cancel: { editor.form = nil }, save: { editor.save() })
        }
        .frame(width: 520, height: 460)
        .onAppear { more = editor.draft.usesMoreOptions }
    }

    private func record(_ field: ShortcutsEditor.Field) -> some View {
        Button(editor.recordingField == field ? "Stop" : "Record") { editor.toggleRecording(field) }
            .disabled(!editor.canRecord)
            .help(editor.canRecord ? "Press the keys of the shortcut. Esc stops." : "Recording needs Accessibility: the key tap of wm is off. Type the keys.")
    }

    /// The words that can come next in the command.
    @ViewBuilder private var suggestions: some View {
        let found = commandSuggestions(for: editor.draft.value)
        if !found.words.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(found.words.prefix(30), id: \.self) { word in
                        Button(word) { editor.draft.value = String(editor.draft.value.dropLast(found.partial.count)) + word + " " }.controlSize(.small)
                    }
                }
            }
        }
    }
}

/// The reason why a form cannot be saved, and its buttons.
struct FormButtons: View {
    let error: String
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            Button("Cancel", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
            Button("Save", action: save).keyboardShortcut(.defaultAction)
        }
        .padding(16)
    }
}
