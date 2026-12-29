import AppKit
import Core

/// The window of a form of a text expansion: the lines of its layout, with a field for each `[[name]]`. Return sends it, Escape
/// cancels, and Tab goes to the next field. It takes the keyboard without making wm the active app, as the palette does.
@MainActor
public final class ExpandFormPanel: NSObject, NSTextFieldDelegate, NSTextViewDelegate, NSWindowDelegate {
    private final class KeyPanel: NSPanel {
        var onSubmit: (() -> Void)?
        var onCancel: (() -> Void)?

        override var canBecomeKey: Bool { true }

        override func cancelOperation(_ sender: Any?) { onCancel?() }

        /// wm has no Edit menu, which is what makes these keys work in other apps.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
            if flags == .command, event.keyCode == 36 {
                onSubmit?()
                return true
            }
            let actions: [String: Selector] = [
                "v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:)),
            ]
            if flags == .command, let action = actions[event.charactersIgnoringModifiers ?? ""], NSApp.sendAction(action, to: nil, from: self) { return true }
            return super.performKeyEquivalent(with: event)
        }
    }

    private static let width: CGFloat = 460
    private static let margin: CGFloat = 20

    private var panel: KeyPanel?
    private var controls: [(name: String, view: NSView)] = []
    private var answer: CheckedContinuation<[String: String]?, Never>?

    public var isOpen: Bool { answer != nil }

    public override init() { super.init() }

    /// Shows the form and waits. `nil`: the user cancelled.
    public func ask(title: String, layout: String, fields: [String: ExpandField], style: ResolvedStyle) async -> [String: String]? {
        finish(nil)
        let theme = Theme(style)
        controls = []
        let rows = ExpandTemplate.form(layout).map { row($0, fields: fields, theme: theme) }
        let heading = NSTextField(labelWithString: title)
        heading.font = theme.font(13, .semibold)
        heading.textColor = theme.secondary
        heading.lineBreakMode = .byTruncatingTail
        let hint = NSTextField(labelWithString: controls.contains { $0.view is NSScrollView } ? "⌘↩ insert   esc cancel" : "↩ insert   esc cancel")
        hint.font = theme.font(11)
        hint.textColor = theme.tertiary

        let stack = NSStackView(views: [heading] + rows + [hint])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: Self.margin, left: Self.margin, bottom: Self.margin, right: Self.margin)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let background = NSVisualEffectView()
        theme.configure(background)
        background.maskImage = Theme.roundedMask(radius: theme.cornerRadius)
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor), stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor), stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        for row in rows { row.widthAnchor.constraint(equalToConstant: Self.width - 2 * Self.margin).isActive = true }

        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = theme.forcedAppearance
        panel.contentView = background
        panel.setAccessibilityTitle(title)
        panel.onSubmit = { [unowned self] in submit() }
        panel.onCancel = { [unowned self] in finish(nil) }
        panel.delegate = self
        self.panel = panel

        let size = background.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let height = min(size.height, area.height - 80)
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - height / 2 + area.height * 0.1, width: size.width, height: height), display: true)

        // Tab follows the order of the fields.
        let targets = controls.map { ($0.view as? NSScrollView)?.documentView ?? $0.view }
        for (view, next) in zip(targets, targets.dropFirst() + targets.prefix(1)) { view.nextKeyView = next }
        return await withCheckedContinuation { continuation in
            answer = continuation
            panel.makeKeyAndOrderFront(nil)
            LayerSpaces.lift(panel)
            panel.makeFirstResponder(targets.first)
        }
    }

    public func cancel() { finish(nil) }

    private func row(_ parts: [ExpandTemplate.FormPart], fields: [String: ExpandField], theme: Theme) -> NSView {
        let views = parts.map { part -> NSView in
            switch part {
            case .text(let text):
                let label = NSTextField(wrappingLabelWithString: text)
                label.font = theme.font(13)
                label.textColor = theme.foreground
                label.isSelectable = false
                label.setContentHuggingPriority(.defaultHigh, for: .horizontal)
                return label
            case .field(let name):
                let view = control(name, fields[name] ?? ExpandField(), theme: theme)
                view.setAccessibilityLabel(fields[name]?.label ?? name)
                controls.append((name, view))
                return view
            }
        }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = views.contains { $0 is NSScrollView } ? .top : .firstBaseline
        row.spacing = 6
        return row
    }

    private func control(_ name: String, _ field: ExpandField, theme: Theme) -> NSView {
        switch field.kind {
        case .choice(let options):
            let popup = NSPopUpButton()
            // Not `addItems`: it drops an option that is there twice.
            for option in options { popup.menu?.addItem(NSMenuItem(title: option, action: nil, keyEquivalent: "")) }
            if let index = options.firstIndex(of: field.initial) { popup.selectItem(at: index) }
            return popup
        case .text(multiline: false):
            let text = NSTextField(string: field.initial)
            text.placeholderString = field.label ?? name
            text.font = theme.font(14)
            text.delegate = self
            text.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
            text.setContentHuggingPriority(.init(1), for: .horizontal)
            return text
        case .text(multiline: true):
            let scroll = NSTextView.scrollableTextView()
            scroll.borderType = .bezelBorder
            scroll.heightAnchor.constraint(equalToConstant: 110).isActive = true
            scroll.setContentHuggingPriority(.init(1), for: .horizontal)
            if let text = scroll.documentView as? NSTextView {
                text.isRichText = false
                text.isAutomaticQuoteSubstitutionEnabled = false
                text.isAutomaticDashSubstitutionEnabled = false
                text.font = theme.font(14)
                text.string = field.initial
                text.delegate = self
                text.setAccessibilityLabel(name)
            }
            return scroll
        }
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): finish(nil)
        default: return false
        }
        return true
    }

    /// Tab leaves a field with several lines too.
    public func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertTab(_:)): panel?.selectNextKeyView(nil)
        case #selector(NSResponder.insertBacktab(_:)): panel?.selectPreviousKeyView(nil)
        case #selector(NSResponder.cancelOperation(_:)): finish(nil)
        default: return false
        }
        return true
    }

    /// The user went to another window: the text would go there.
    public func windowDidResignKey(_ notification: Notification) { finish(nil) }

    private func submit() {
        var values: [String: String] = [:]
        for (name, view) in controls {
            switch view {
            case let popup as NSPopUpButton: values[name] = popup.titleOfSelectedItem ?? ""
            case let field as NSTextField: values[name] = field.currentEditor()?.string ?? field.stringValue
            case let scroll as NSScrollView: values[name] = (scroll.documentView as? NSTextView)?.string ?? ""
            default: break
            }
        }
        finish(values)
    }

    private func finish(_ values: [String: String]?) {
        guard let answer else { return }
        self.answer = nil
        let panel = panel
        self.panel = nil
        panel?.delegate = nil
        panel?.orderOut(nil)
        answer.resume(returning: values)
    }
}
