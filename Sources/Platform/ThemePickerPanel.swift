import AppKit
import Core

/// The theme picker: a search field over a row of cards, one for each theme, each in the colors of its theme. Typing
/// filters, the arrows (or Tab) move, Enter applies and Esc closes.
@MainActor
public final class ThemePickerPanel: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    public struct Card: Sendable, Equatable {
        public var name: String
        public var background: Color
        public var foreground: Color
        public var swatches: [Color]

        public init(name: String, background: Color, foreground: Color, swatches: [Color]) {
            self.name = name
            self.background = background
            self.foreground = foreground
            self.swatches = swatches
        }
    }

    public var onApply: ((String) -> Void)?

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    private static let size = NSSize(width: 760, height: 210)
    private var panel: KeyPanel?
    private let field = NSTextField()
    private let icon = NSImageView()
    private let counter = NSTextField(labelWithString: "")
    private let footer = NSTextField(labelWithString: "Enter to apply")
    private let tint = NSView()
    private let cards = CardsView()
    private var all: [Card] = []
    private var theme = Theme.placeholder

    public var isOpen: Bool { panel?.isVisible == true }

    /// Opens the picker on the screen with the mouse, under the top of its free area, with `current` selected.
    public func show(_ list: [Card], current: String?, style: ResolvedStyle) {
        all = list
        theme = Theme(style)
        let panel = self.panel ?? makePanel()
        self.panel = panel
        applyTheme(to: panel)
        field.stringValue = ""
        cards.current = current
        filter(select: current)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        panel.setFrame(
            NSRect(x: area.midX - Self.size.width / 2, y: area.maxY - Self.size.height - 12, width: Self.size.width, height: Self.size.height),
            display: true)
        panel.makeKeyAndOrderFront(nil)
        LayerSpaces.lift(panel)
        panel.makeFirstResponder(field)
    }

    public func close() {
        panel?.orderOut(nil)
    }

    // MARK: Building

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.delegate = self

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
        background.wantsLayer = true
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        panel.contentView = background
        tint.wantsLayer = true
        tint.frame = background.bounds
        tint.autoresizingMask = [.width, .height]
        background.addSubview(tint)

        let width = Self.size.width, height = Self.size.height
        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 15, weight: .regular)
        icon.frame = NSRect(x: 20, y: height - 46, width: 20, height: 20)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        field.frame = NSRect(x: 48, y: height - 48, width: width - 150, height: 24)
        counter.alignment = .right
        counter.frame = NSRect(x: width - 100, y: height - 45, width: 80, height: 18)
        cards.frame = NSRect(x: 16, y: 42, width: width - 32, height: 118)
        cards.onPick = { [unowned self] index, apply in
            cards.select(index)
            updateCounter()
            if apply { applySelected() }
        }
        footer.alignment = .right
        footer.frame = NSRect(x: width - 220, y: 14, width: 200, height: 18)
        for view in [icon, field, counter, cards, footer] as [NSView] { background.addSubview(view) }
        return panel
    }

    private func applyTheme(to panel: KeyPanel) {
        guard let background = panel.contentView as? NSVisualEffectView else { return }
        theme.configure(background)
        panel.hasShadow = theme.style.shadow
        background.layer?.cornerRadius = max(theme.cornerRadius, 16)
        background.layer?.borderWidth = CGFloat(theme.style.borderWidth)
        background.layer?.borderColor = theme.cg(theme.separator)
        tint.layer?.backgroundColor = theme.tint?.cgColor
        tint.isHidden = theme.tint == nil
        icon.contentTintColor = theme.secondary
        field.font = theme.font(16)
        field.textColor = theme.foreground
        field.placeholderAttributedString = NSAttributedString(
            string: "Search themes…", attributes: [.font: theme.font(16), .foregroundColor: theme.tertiary])
        counter.font = theme.font(12)
        counter.textColor = theme.tertiary
        footer.font = theme.font(12)
        footer.textColor = theme.tertiary
        cards.accent = theme.accent
        cards.reducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || theme.duration == 0
    }

    // MARK: Filtering and keys

    /// The cards whose name has the letters of the search in order; the selection stays on `select` when it is still there.
    private func filter(select name: String?) {
        let query = field.stringValue.lowercased().filter { !$0.isWhitespace }
        let shown = all.filter { card in
            var rest = query[...]
            for letter in card.name.lowercased() where rest.first == letter { rest = rest.dropFirst() }
            return rest.isEmpty
        }
        cards.set(shown, selected: shown.firstIndex { $0.name == name } ?? 0)
        updateCounter()
    }

    private func updateCounter() {
        counter.stringValue = cards.cards.isEmpty ? "0/0" : "\(cards.selected + 1)/\(cards.cards.count)"
    }

    private func applySelected() {
        guard cards.cards.indices.contains(cards.selected) else { return }
        let name = cards.cards[cards.selected].name
        close()
        onApply?(name)
    }

    private func move(_ step: Int) {
        guard !cards.cards.isEmpty else { return }
        cards.select(min(max(cards.selected + step, 0), cards.cards.count - 1))
        updateCounter()
    }

    public func controlTextDidChange(_ notification: Notification) {
        filter(select: cards.cards.indices.contains(cards.selected) ? cards.cards[cards.selected].name : nil)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveLeft(_:)), #selector(NSResponder.moveUp(_:)), #selector(NSResponder.insertBacktab(_:)): move(-1)
        case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveDown(_:)), #selector(NSResponder.insertTab(_:)): move(1)
        case #selector(NSResponder.insertNewline(_:)): applySelected()
        case #selector(NSResponder.cancelOperation(_:)): close()
        default: return false
        }
        return true
    }

    public func windowDidResignKey(_ notification: Notification) { close() }
}

/// The row of cards. The selected one is in the middle, full size, with a border in the accent; a dot marks the theme in use.
@MainActor
private final class CardsView: NSView {
    private(set) var cards: [ThemePickerPanel.Card] = []
    private(set) var selected = 0
    var current: String?
    var accent: NSColor = .controlAccentColor
    var reducesMotion = false
    /// A click picks a card; a second click on the selected one applies it.
    var onPick: ((Int, Bool) -> Void)?
    /// The index at the middle, between cards while it slides.
    private var position: CGFloat = 0
    private var timer: Timer?
    private var scrolled: CGFloat = 0

    private static let card = NSSize(width: 176, height: 100)
    private static let gap: CGFloat = 14

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // The cards fade out at both sides.
        let mask = CAGradientLayer()
        mask.startPoint = CGPoint(x: 0, y: 0.5)
        mask.endPoint = CGPoint(x: 1, y: 0.5)
        mask.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
        mask.locations = [0, 0.1, 0.9, 1]
        layer?.mask = mask
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        layer?.mask?.frame = bounds
    }

    func set(_ list: [ThemePickerPanel.Card], selected index: Int) {
        cards = list
        selected = index
        position = CGFloat(index)
        timer?.invalidate()
        needsDisplay = true
    }

    func select(_ index: Int) {
        guard cards.indices.contains(index) else { return }
        selected = index
        guard !reducesMotion else {
            position = CGFloat(index)
            needsDisplay = true
            return
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
    }

    /// One frame of the slide to the selected card.
    private func step() {
        let target = CGFloat(selected)
        position += (target - position) * 0.3
        if abs(target - position) < 0.01 {
            position = target
            timer?.invalidate()
        }
        needsDisplay = true
    }

    private func rect(of index: Int) -> CGRect {
        let size = Self.card
        let center = bounds.midX + (CGFloat(index) - position) * (size.width + Self.gap)
        let full = CGRect(x: center - size.width / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        return index == selected ? full : full.insetBy(dx: 6, dy: 6)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        for (index, card) in cards.enumerated() {
            let frame = rect(of: index)
            guard frame.maxX > 0, frame.minX < bounds.width else { continue }
            let isSelected = index == selected
            context.saveGState()
            context.setAlpha(isSelected ? 1 : 0.7)
            let shape = NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12)
            Theme.nsColor(card.background).setFill()
            shape.fill()
            if isSelected {
                shape.lineWidth = 2
                accent.setStroke()
            } else {
                shape.lineWidth = 1
                Theme.nsColor(card.foreground).withAlphaComponent(0.12).setStroke()
            }
            shape.stroke()
            drawSwatches(card.swatches, in: frame)
            drawName(card, in: frame, selected: isSelected)
            if card.name == current {
                accent.setFill()
                NSBezierPath(ovalIn: CGRect(x: frame.maxX - 13, y: frame.minY + 7, width: 6, height: 6)).fill()
            }
            context.restoreGState()
        }
    }

    private func drawSwatches(_ colors: [Color], in frame: CGRect) {
        let side: CGFloat = 14, gap: CGFloat = 5
        let width = CGFloat(colors.count) * side + CGFloat(max(colors.count - 1, 0)) * gap
        var x = frame.midX - width / 2
        let y = frame.minY + frame.height * 0.36 - side / 2
        for color in colors {
            Theme.nsColor(color).setFill()
            NSBezierPath(ovalIn: CGRect(x: x, y: y, width: side, height: side)).fill()
            x += side + gap
        }
    }

    private func drawName(_ card: ThemePickerPanel.Card, in frame: CGRect, selected: Bool) {
        let text = NSAttributedString(string: card.name, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: selected ? .semibold : .regular),
            .foregroundColor: Theme.nsColor(card.foreground),
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.minY + frame.height * 0.66 - size.height / 2))
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let index = cards.indices.first(where: { rect(of: $0).contains(point) }) else { return }
        onPick?(index, index == selected && event.clickCount >= 2)
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? -event.scrollingDeltaX : -event.scrollingDeltaY
        scrolled += event.hasPreciseScrollingDeltas ? delta : delta * 10
        guard abs(scrolled) >= 40 else { return }
        let step = scrolled > 0 ? 1 : -1
        scrolled = 0
        let next = min(max(selected + step, 0), cards.count - 1)
        if next != selected { onPick?(next, false) }
    }
}
