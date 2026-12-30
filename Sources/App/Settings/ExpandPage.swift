import Core
import Scripting
import SwiftUI

/// Adds, changes and deletes the matches of `match/wm.yml`. The matches of `wm.expand` and of the other YAML files are listed only.
@MainActor
final class ExpandEditor: ObservableObject {
    struct Form: Identifiable {
        let id = UUID()
        var index: Int?
        var error = ""
    }

    struct Source: Identifiable {
        var id: String { name }
        let name: String
        let url: URL
        let matches: [ExpandMatch]
    }

    @Published private(set) var file = ExpandFile()
    /// The error of `wm.yml`: nothing is written while it is there.
    @Published private(set) var problem: String?
    @Published private(set) var others: [Source] = []
    @Published var form: Form?
    @Published var draft = ExpandDraft()

    private let context: SettingsContext
    var fileURL: URL { ExpandFile.url(for: context.configURL) }

    init(_ context: SettingsContext) { self.context = context }

    func refresh() {
        do {
            file = try ExpandFile.read(at: fileURL)
            problem = nil
        } catch {
            file = ExpandFile()
            problem = "\(error)"
        }
        let loaded = context.expansions()
        let own = fileURL.resolvingSymlinksInPath().path
        let fromLua = loaded.all.dropLast(loaded.files.reduce(0) { $0 + $1.matches.count })
        others = [Source(name: "init.lua", url: context.configURL, matches: Array(fromLua))].filter { !$0.matches.isEmpty }
            + loaded.files.filter { URL(fileURLWithPath: $0.path).resolvingSymlinksInPath().path != own }
                .map { Source(name: ($0.path as NSString).abbreviatingWithTildeInPath, url: URL(fileURLWithPath: $0.path), matches: $0.matches) }
    }

    func add() {
        guard problem == nil else { return }
        draft = ExpandDraft()
        form = Form()
    }

    func edit(_ index: Int) {
        guard file.matches.indices.contains(index), let known = ExpandDraft(file.matches[index]) else { return }
        draft = known
        form = Form(index: index)
    }

    func save() {
        guard let form else { return }
        do {
            var next = file
            if let index = form.index { next.matches[index] = try draft.match() } else { next.matches.append(try draft.match()) }
            try next.write(to: fileURL)
            self.form = nil
            refresh()
        } catch {
            self.form?.error = "\(error)"
        }
    }

    func remove(_ index: Int) {
        var next = file
        next.matches.remove(at: index)
        do {
            try next.write(to: fileURL)
            refresh()
        } catch {
            problem = "\(error)"
        }
    }
}

struct ExpandPage: View {
    @ObservedObject var editor: ExpandEditor
    @State private var words = ""

    private func fits(_ texts: [String]) -> Bool { words.trimmingCharacters(in: .whitespaces).isEmpty || SettingsSchema.matches(words, texts) }

    var body: some View {
        Form {
            Section { PageHeader(page: .expand) }
            Section {
                LabeledContent {
                    Button("Add Expansion…") { editor.add() }.disabled(editor.problem != nil)
                } label: {
                    Text("Your expansions")
                    Text("Saved in match/wm.yml, next to init.lua.")
                }
                if let problem = editor.problem {
                    Label("\(problem). Fix the file: nothing is changed while it has an error.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Button("Open File") { NSWorkspace.shared.open(editor.fileURL) }
                }
                TextField("Filter", text: $words, prompt: Text("Trigger, text or label"))
                ForEach(Array(editor.file.matches.enumerated()), id: \.offset) { index, match in own(index, match) }
            }
            ForEach(editor.others) { source in
                let shown = source.matches.filter { fits([$0.name, Self.text(of: $0), $0.label ?? ""] + $0.triggers) }
                if !shown.isEmpty {
                    Section {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, match in
                            ExpandRow(triggers: match.regex ?? match.triggers.joined(separator: "  "), text: Self.text(of: match), label: match.label) {}
                        }
                    } header: {
                        HStack {
                            Label(source.name, systemImage: "lock.fill")
                            Spacer()
                            Button("Open File") { NSWorkspace.shared.open(source.url) }.controlSize(.small)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { editor.refresh() }
        .sheet(item: $editor.form) { _ in ExpandForm(editor: editor) }
    }

    @ViewBuilder private func own(_ index: Int, _ match: LuaValue) -> some View {
        let draft = ExpandDraft(match)
        let table: [String: LuaValue] = { if case .table(let table) = match { return table } else { return [:] } }()
        let name = draft?.triggers ?? ["trigger", "regex", "triggers", "prefix"].lazy.compactMap { table[$0] }.first.map(displayText) ?? "match \(index + 1)"
        if fits([name, draft?.text ?? "", draft?.label ?? ""]) {
            ExpandRow(triggers: name, text: draft?.text ?? "Edit this one in the file", label: draft?.label) {
                if draft != nil {
                    Button { editor.edit(index) } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit").accessibilityLabel("Edit \(name)")
                } else {
                    Button("Open File") { NSWorkspace.shared.open(editor.fileURL) }.controlSize(.small)
                }
                DeleteButton(name: name) { editor.remove(index) }
            }
        }
    }

    private static func text(of match: ExpandMatch) -> String {
        switch match.content {
        case .text(let text), .html(let text), .markdown(let text): text
        case .image(let path): path
        case .function: "A Lua function"
        }
    }
}

private struct ExpandRow<Buttons: View>: View {
    let triggers: String
    let text: String
    let label: String?
    @ViewBuilder let buttons: Buttons

    var body: some View {
        LabeledContent {
            buttons
        } label: {
            HStack(spacing: 10) {
                KeyBadge(text: triggers)
                if let label, !label.isEmpty { Text(label) }
            }
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(2)
        }
    }
}

private struct ExpandForm: View {
    @ObservedObject var editor: ExpandEditor

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Trigger", text: $editor.draft.triggers, prompt: Text(";sig (more than one: a space between them)"))
                    Picker("Kind", selection: $editor.draft.kind) {
                        Text("Text").tag(ExpandDraft.Kind.text)
                        Text("Markdown").tag(ExpandDraft.Kind.markdown)
                        Text("HTML").tag(ExpandDraft.Kind.html)
                        Text("Image").tag(ExpandDraft.Kind.image)
                    }
                    if editor.draft.kind == .image {
                        TextField("File", text: $editor.draft.text, prompt: Text("/path/to/picture.png"))
                    } else {
                        TextEditor(text: $editor.draft.text).font(.body.monospaced()).frame(minHeight: 110).accessibilityLabel("Text")
                    }
                    TextField("Label", text: $editor.draft.label, prompt: Text("Optional: its name in the search"))
                    Toggle("Only as a whole word", isOn: $editor.draft.word)
                    Toggle("Follow the case of what was typed", isOn: $editor.draft.propagateCase)
                } header: {
                    Text(editor.form?.index == nil ? "New expansion" : "Edit expansion")
                } footer: {
                    Text("Placeholders work: {date}, {clipboard | trim}, {argument name=\"to\"}, and $|$ puts the cursor there.").font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            FormButtons(error: editor.form?.error ?? "", cancel: { editor.form = nil }, save: { editor.save() })
        }
        .frame(width: 540, height: 480)
    }
}
