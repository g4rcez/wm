import AppKit

/// The list that Cmd-K opens over the palette: what else the selected row can do, with a field that filters it.
@MainActor
final class PaletteActions: NSView, NSTextFieldDelegate {
    private static let rowHeight: CGFloat = 34
    private static let fieldHeight: CGFloat = 38
    private static let inset: CGFloat = 6
    static let width: CGFloat = 300

    /// Return, or a click on a row.
    var onRun: ((PalettePanel.Action) -> Void)?
    var onClose: (() -> Void)?

    let field = NSTextField()
    private let actions: [PalettePanel.Action]
    private var shown: [PalettePanel.Action]
    private var selected = 0
    private let list = NSView()
    private let theme: Theme

    private final class RowButton: NSButton {
        override var acceptsFirstResponder: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }
    }

    init(_ actions: [PalettePanel.Action], theme: Theme) {
        self.actions = actions
        self.theme = theme
        shown = actions
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: CGFloat(actions.count) * Self.rowHeight + Self.fieldHeight + Self.inset * 2))
        wantsLayer = true
        layer?.backgroundColor = theme.cg(.windowBackgroundColor)
        layer?.cornerRadius = 10
        layer?.borderWidth = 1
        layer?.borderColor = theme.cg(theme.separator)
        layer?.masksToBounds = true
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = theme.font(13)
        field.textColor = theme.foreground
        field.placeholderAttributedString = NSAttributedString(string: "Filter actions", attributes: [.font: theme.font(13), .foregroundColor: theme.tertiary])
        field.delegate = self
        field.frame = NSRect(x: 14, y: bounds.height - Self.fieldHeight + 9, width: Self.width - 28, height: 20)
        addSubview(field)
        let line = NSBox(frame: NSRect(x: 0, y: bounds.height - Self.fieldHeight, width: Self.width, height: 1))
        line.boxType = .separator
        addSubview(line)
        list.frame = NSRect(x: 0, y: 0, width: Self.width, height: bounds.height - Self.fieldHeight)
        addSubview(list)
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        setAccessibilityLabel("Actions")
        rebuild()
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The palette under it does not get the clicks.
    override func mouseDown(with event: NSEvent) {}
    override var mouseDownCanMoveWindow: Bool { false }

    func move(_ delta: Int) {
        guard !shown.isEmpty else { return }
        selected = (selected + delta + shown.count) % shown.count
        rebuild()
    }

    private func rebuild() {
        list.subviews.forEach { $0.removeFromSuperview() }
        for (index, action) in shown.enumerated() {
            let row = RowButton(frame: NSRect(
                x: Self.inset, y: list.bounds.height - Self.inset - CGFloat(index + 1) * Self.rowHeight, width: Self.width - Self.inset * 2, height: Self.rowHeight))
            row.isBordered = false
            row.title = ""
            row.wantsLayer = true
            row.layer?.cornerRadius = 6
            row.layer?.backgroundColor = index == selected ? theme.cg(PalettePanel.selectionColor(theme)) : nil
            row.tag = index
            row.target = self
            row.action = #selector(clicked)
            row.setAccessibilityLabel(action.title)
            let title = NSTextField(labelWithString: action.title)
            title.font = theme.font(13)
            title.textColor = action.isDestructive ? .systemRed : theme.foreground
            title.sizeToFit()
            title.frame.origin = NSPoint(x: 10, y: (Self.rowHeight - title.frame.height) / 2)
            row.addSubview(title)
            if !action.key.isEmpty {
                let key = NSTextField(labelWithString: action.key)
                key.font = theme.font(12)
                key.textColor = theme.secondary
                key.sizeToFit()
                key.frame.origin = NSPoint(x: row.frame.width - 10 - key.frame.width, y: (Self.rowHeight - key.frame.height) / 2)
                row.addSubview(key)
            }
            list.addSubview(row)
        }
        if shown.indices.contains(selected) {
            NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: shown[selected].title])
        }
    }

    @objc private func clicked(_ sender: NSButton) { if shown.indices.contains(sender.tag) { onRun?(shown[sender.tag]) } }

    func controlTextDidChange(_ notification: Notification) {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        shown = text.isEmpty ? actions : actions.filter { $0.title.localizedCaseInsensitiveContains(text) }
        selected = 0
        rebuild()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): move(-1)
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)): move(1)
        case #selector(NSResponder.insertNewline(_:)): if shown.indices.contains(selected) { onRun?(shown[selected]) }
        case #selector(NSResponder.cancelOperation(_:)): onClose?()
        default: return false
        }
        return true
    }
}
