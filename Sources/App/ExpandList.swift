import Core
import Platform

/// A list with a filter, in the panel of the palette. It is for the choices of an expansion and for `wm expand search`.
@MainActor
final class ExpandList {
    struct Item {
        var title: String
        var subtitle = ""
        /// More words to find it.
        var terms: [String] = []
    }

    private static let title = "Text expansion"
    private let panel = PalettePanel()
    private var answer: CheckedContinuation<Int?, Never>?

    var isOpen: Bool { answer != nil }

    init(style: @escaping @MainActor () -> ResolvedStyle) { panel.style = style }

    /// Shows the items and waits. `nil`: the user cancelled.
    func choose(_ items: [Item], placeholder: String) async -> Int? {
        finish(nil)
        let rows = items.map { PalettePanel.Row(title: $0.title, subtitle: $0.subtitle, action: "Insert") }
        let names = items.map { ([$0.title, $0.subtitle] + $0.terms).joined(separator: " ") }
        var shown = Array(items.indices)
        panel.onChange = { [unowned self] text in
            shown = expandSearch(text, in: names)
            panel.setRows(shown.map { rows[$0] }, title: Self.title, preview: false, emptyText: "No Results")
        }
        panel.onActivate = { [unowned self] row in finish(row.map { shown[$0] }) }
        panel.onCancel = { [unowned self] in finish(nil) }
        return await withCheckedContinuation { continuation in
            answer = continuation
            panel.show(text: "", placeholder: placeholder)
            panel.setRows(rows, title: Self.title, preview: false)
            panel.present()
        }
    }

    private func finish(_ index: Int?) {
        guard let answer else { return }
        self.answer = nil
        panel.hide()
        answer.resume(returning: index)
    }
}
