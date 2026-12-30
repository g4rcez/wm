import AppKit
import Core

/// The window of the command palette: a text field above the filters and a list in sections, with a bar for the keys. It is always dark, with
/// the accent color of macOS. It can
/// take the keyboard without making wm the active app, so the app that you came from stays frontmost (the menu items of
/// the `/` list belong to it).
@MainActor
public final class PalettePanel: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    public struct Row {
        public var title: String
        /// Dimmer text after the title.
        public var subtitle: String
        /// Text at the right edge, for example `Application`.
        public var accessory: String
        /// Asked when the row is drawn: the list can have hundreds of apps.
        public var icon: () -> NSImage?
        /// A window under its app: the row moves to the right.
        public var indent: Bool
        /// What Return does on this row, for the footer, for example `Focus Window`.
        public var action: String
        /// The key of that action in the footer.
        public var key: String
        /// The name of the header above the row. Rows of one section follow each other.
        public var section: String

        public init(title: String, subtitle: String = "", accessory: String = "", icon: @autoclosure @escaping () -> NSImage? = nil, indent: Bool = false, action: String = "", key: String = "↩", section: String = "") {
            self.title = title
            self.subtitle = subtitle
            self.accessory = accessory
            self.icon = icon
            self.indent = indent
            self.action = action
            self.key = key
            self.section = section
        }
    }

    /// Something that the selected row can do, for the list of Cmd-K. The first one is what Return does.
    public struct Action {
        public var title: String
        public var key: String
        public var isDestructive: Bool
        public var run: () -> Void

        public init(_ title: String, key: String = "", isDestructive: Bool = false, run: @escaping () -> Void) {
            self.title = title
            self.key = key
            self.isDestructive = isDestructive
            self.run = run
        }
    }

    /// The list takes the clicks of its rows; the panel is dragged by the rest of its background.
    private final class ListTable: NSTableView {
        override var mouseDownCanMoveWindow: Bool { false }
    }

    private final class ListScroll: NSScrollView {
        override var mouseDownCanMoveWindow: Bool { false }
    }

    private final class KeyPanel: NSPanel {
        var onReset: (() -> Void)?
        /// A key that the text field must not see. `true`: it is used up.
        var onKey: ((NSEvent) -> Bool)?

        override func sendEvent(_ event: NSEvent) {
            if event.type == .keyDown, onKey?(event) == true { return }
            super.sendEvent(event)
        }

        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }

        /// Cmd-0 puts the panel back at its first place. No bind runs while the panel is open, so the panel takes this key.
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "0" {
                onReset?()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
    }

    /// The highlight of the selected row: a rounded, translucent rectangle, in the accent color of macOS.
    private final class RowView: NSTableRowView {
        var theme = Theme.placeholder

        override func drawSelection(in dirtyRect: NSRect) {
            guard isSelected else { return }
            let radius = min(10, max(4, theme.cornerRadius / 2))
            PalettePanel.selectionColor(theme).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: radius > 6 ? 7 : 6, dy: 0), xRadius: radius, yRadius: radius).fill()
        }
    }

    private final class RowCell: NSView {
        /// The key of the row, on the selected one.
        var key: NSView?

        func setSelected(_ selected: Bool) { key?.isHidden = !selected }
    }

    /// A key name in a small outlined box, like `↵`.
    private final class KeyCap: NSView {
        private let label: NSTextField

        init(_ text: String, theme: Theme) {
            label = NSTextField(labelWithString: text)
            label.font = theme.font(12, .medium)
            label.textColor = theme.secondary
            label.sizeToFit()
            let width = max(22, label.frame.width + 12)
            super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))
            wantsLayer = true
            layer?.cornerRadius = min(6, max(3, theme.cornerRadius / 3))
            layer?.borderWidth = 1
            layer?.borderColor = theme.cg(theme.separator)
            label.frame = NSRect(x: (width - label.frame.width) / 2, y: (22 - label.frame.height) / 2, width: label.frame.width, height: label.frame.height)
            addSubview(label)
        }

        required init?(coder: NSCoder) { fatalError("not from a nib") }
    }

    /// A name with its key, to click in the bottom bar.
    private final class KeyButton: NSButton {
        override var acceptsFirstResponder: Bool { false }
        override var mouseDownCanMoveWindow: Bool { false }
    }

    static func selectionColor(_ theme: Theme) -> NSColor { theme.accent.withAlphaComponent(0.32) }

    private static let plainWidth: CGFloat = 750
    /// With the preview, the list is at the left and the picture of the window at the right, in the same width.
    private static let previewListWidth: CGFloat = 400
    private static let headerHeight: CGFloat = 60
    private static let sectionHeight: CGFloat = 30
    private static let barHeight: CGFloat = 40
    /// With a list the panel has one height, however many rows there are, so it does not jump while you type.
    private static let listHeight: CGFloat = 385
    private static let filterHeight: CGFloat = 38

    /// The text changed.
    public var onChange: ((String) -> Void)?
    /// Return was pressed. The row is `nil` when the list is empty.
    public var onActivate: ((Int?) -> Void)?
    /// Tab was pressed on a row, and `cyclesWithTab` is off.
    public var onTab: ((Int) -> Void)?
    /// The selected row changed (arrow keys, Tab, or a new list).
    public var onSelect: ((Int) -> Void)?
    /// Tab goes to the next row and Shift-Tab to the previous one. Off: Tab goes to `onTab`.
    public var cyclesWithTab = true
    /// The panel has room for the picture of the selected window. Set it before `show`.
    public var previewsEnabled = false
    /// The names of the filters under the field, and the one that is on. Empty: there is no such row. Set it before `show`.
    public var filters: [String] = [] { didSet { if filters != oldValue { rebuildFilters() } } }
    public var filter = 0 { didSet { if filter != oldValue { rebuildFilters() } } }
    /// Another filter was chosen, with a click or the Left and Right arrows.
    public var onFilter: ((Int) -> Void)?
    /// What the row can do, for Cmd-K. Without it the panel has no actions.
    public var actions: ((Int) -> [Action])?
    /// A key with Cmd, by its character (`,` or `1`), and whether Shift is down. `true`: it is used up.
    public var onCommandKey: ((String, _ shift: Bool) -> Bool)?
    public var onCancel: (() -> Void)?

    private var panel: KeyPanel?
    private let field = NSTextField()
    private let table = ListTable()
    private let scroll = ListScroll()
    private let headerLine = NSBox()
    private let loading = NSView()
    private let loadingGlow = CAGradientLayer()
    private let empty = NSTextField(labelWithString: "")
    private let icon = NSImageView()
    private let filterBar = NSView()
    private var actionList: PaletteActions?
    private let bar = NSView()
    private let barLine = NSBox()
    private var barTitle = ""
    private let divider = NSBox()
    private let previewArea = NSView()
    private let previewPicture = NSImageView()
    private let previewIcon = NSImageView()
    private var rows: [Row] = []
    private var items: [PaletteListItem] = []
    /// The frame that the panel has, or moves to while it animates.
    private var resting = NSRect.zero
    /// True after `present`: from then on a change of height animates.
    private var presented = false
    private var closing = false
    /// Counts shows and hides, so that the end of an old fade does not close a panel that was shown again.
    private var generation = 0
    /// Frame animations in progress: their moves are not moves of the user.
    private var animations = 0
    private var showsPreview = false
    /// True while the panel puts itself in place, so `windowDidMove` knows that the user did not move it.
    private var placing = false
    private var listWidth = PalettePanel.plainWidth

    /// The look of the palette, asked at each show so that a reloaded config applies.
    public var style: @MainActor () -> ResolvedStyle = { AppearanceSettings().resolved() }
    private var theme = Theme.placeholder
    private let tintView = NSView()

    private var rowHeight: CGFloat { CGFloat(theme.style.paletteRowHeight) }
    private var plainWidth: CGFloat { CGFloat(theme.style.paletteWidth) }
    /// The width of Raycast, with or without the preview: the preview takes what the list leaves.
    private var panelWidth: CGFloat { plainWidth }

    public override init() { super.init() }

    public var isOpen: Bool { panel?.isVisible == true && !closing }

    private var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// A thin line that moves under the field while the rows are still on their way.
    public var isLoading = false {
        didSet { updateLoading() }
    }

    public func show(text: String, placeholder: String) {
        theme = Self.darkTheme(style())
        closeActions()
        generation += 1
        closing = false
        presented = false
        isLoading = false
        let panel = self.panel ?? makePanel()
        self.panel = panel
        applyTheme(to: panel)
        field.stringValue = text
        setPlaceholder(placeholder)
        // Where the user left it, as a fraction of the screen that has the mouse.
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let area = screen?.visibleFrame ?? .zero
        let top = paletteTopCenter(Self.savedPosition, in: area, width: panelWidth)
        resting = NSRect(x: top.x - panelWidth / 2, y: top.y - topHeight, width: panelWidth, height: topHeight)
        setRows([], title: "", preview: false)
        panel.alphaValue = theme.duration > 0 ? 0 : 1
        panel.onKey = { [unowned self] event in handleKey(event) }
        panel.onReset = { [unowned self] in resetPosition() }
        panel.makeKeyAndOrderFront(nil)
        LayerSpaces.lift(panel)
        panel.makeFirstResponder(field)
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: editor.string.count, length: 0) }
    }

    /// The palette is dark whatever `appearance` says, in the colors of macOS; the font, the sizes and the shadow are those of the config.
    private static func darkTheme(_ style: ResolvedStyle) -> Theme {
        var style = style
        style.style = .native
        style.theme = .dark
        style.material = .hud
        for color in [\ResolvedStyle.accent, \.background, \.foreground, \.secondary, \.selection, \.border] { style[keyPath: color] = nil }
        // The blur alone takes the brightness of a light window behind it.
        style.background = Color(red: 0.1, green: 0.1, blue: 0.11, alpha: 0.72)
        return Theme(style)
    }

    /// Fades the panel in and lets it grow to its size. Call it after `show`, once the first rows are set.
    public func present() {
        guard let panel, isOpen else { return }
        presented = true
        guard theme.duration > 0 else { return }
        let target = resting
        if !reducesMotion {
            placing = true
            panel.setFrame(target.insetBy(dx: 6, dy: 4), display: true)
            placing = false
        }
        animate(theme.duration) {
            panel.animator().alphaValue = 1
            panel.animator().setFrame(target, display: true)
        }
    }

    /// `animated`: a fade, for a close that runs nothing. A row that runs closes at once, so the panel has no keyboard
    /// when its action starts.
    public func hide(animated: Bool = false) {
        guard let panel, isOpen else { return }
        generation += 1
        presented = false
        closeActions()
        guard animated, theme.duration > 0 else { return panel.orderOut(nil) }
        closing = true
        let current = generation
        animate(theme.duration * 0.8) {
            panel.animator().alphaValue = 0
        } then: { [weak self] in
            guard let self, generation == current else { return }
            panel.orderOut(nil)
            closing = false
        }
    }

    private func animate(_ duration: TimeInterval, _ changes: () -> Void, then done: (@MainActor () -> Void)? = nil) {
        animations += 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            changes()
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.animations -= 1
                done?()
            }
        }
    }

    /// Forgets where the user left the panel. An open panel goes back to its first place on its screen at once.
    public func resetPosition() {
        Self.savedPosition = nil
        guard let panel, panel.isVisible else { return }
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let area = (NSScreen.screens.first { $0.frame.contains(center) } ?? panel.screen)?.visibleFrame ?? .zero
        let top = paletteTopCenter(nil, in: area, width: panel.frame.width)
        resting.origin = NSPoint(x: top.x - resting.width / 2, y: top.y - resting.height)
        placing = true
        panel.setFrame(resting, display: true)
        placing = false
    }

    public func setText(_ text: String, placeholder: String) {
        field.stringValue = text
        setPlaceholder(placeholder)
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: text.count, length: 0) }
    }

    private func setPlaceholder(_ text: String) {
        field.placeholderAttributedString = NSAttributedString(string: text, attributes: [.font: theme.font(20), .foregroundColor: theme.tertiary])
    }

    /// `title` names the list in the bottom bar. `preview`: the list has windows, so the right side shows the picture of the
    /// selected one (when `previewsEnabled`). `emptyText` shows in place of an empty list; without it the panel is the field
    /// alone.
    public func setRows(_ rows: [Row], title: String, preview: Bool, emptyText: String? = nil) {
        closeActions()
        self.rows = rows
        items = paletteListLayout(sections: rows.map(\.section))
        showsPreview = preview && previewsEnabled && !rows.isEmpty
        listWidth = showsPreview ? min(Self.previewListWidth, resting.width * 0.55) : resting.width
        barTitle = title
        empty.stringValue = emptyText ?? ""
        table.reloadData()
        layout(hasList: !rows.isEmpty || emptyText != nil)
        if !rows.isEmpty { select(0) }
        updateBar()
    }

    /// The picture of the selected window. Without one, `placeholder` (the icon of the app) shows in the middle.
    public func setPreview(_ image: CGImage?, placeholder: NSImage?) {
        previewPicture.image = image.map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
        previewIcon.image = placeholder
        layoutPreview()
    }

    // MARK: - Building

    /// What a style can change in a panel that already exists: the blur, the corners, the colors and the type.
    private func applyTheme(to panel: KeyPanel) {
        guard let background = panel.contentView as? NSVisualEffectView else { return }
        theme.configure(background)
        panel.hasShadow = theme.style.shadow
        background.layer?.cornerRadius = theme.cornerRadius
        background.layer?.borderWidth = CGFloat(theme.style.borderWidth)
        background.layer?.borderColor = theme.cg(theme.separator)
        tintView.layer?.backgroundColor = theme.tint?.cgColor
        tintView.isHidden = theme.tint == nil
        icon.contentTintColor = theme.secondary
        field.font = theme.font(20)
        field.textColor = theme.foreground
        empty.font = theme.font(14)
        empty.textColor = theme.tertiary
        loadingGlow.colors = [theme.cg(theme.accent, alpha: 0), theme.cg(theme.accent), theme.cg(theme.accent, alpha: 0)]
        table.rowHeight = rowHeight
        previewPicture.layer?.borderColor = theme.cg(theme.separator)
        previewPicture.layer?.cornerRadius = min(8, max(3, theme.cornerRadius / 3))
        rebuildFilters()
    }

    /// The field, with the filters under it.
    private var topHeight: CGFloat { Self.headerHeight + (filters.isEmpty ? 0 : Self.filterHeight) }

    private func rebuildFilters() {
        filterBar.subviews.forEach { $0.removeFromSuperview() }
        var x: CGFloat = 12
        for (index, name) in filters.enumerated() {
            let chip = KeyButton(title: "", target: self, action: #selector(clickedFilter))
            chip.attributedTitle = NSAttributedString(string: name, attributes: [.font: theme.font(12, .medium), .foregroundColor: index == filter ? theme.foreground : theme.secondary])
            chip.isBordered = false
            chip.tag = index
            chip.setButtonType(.momentaryChange)
            chip.wantsLayer = true
            chip.layer?.cornerRadius = 12
            chip.layer?.backgroundColor = index == filter ? theme.cg(Self.selectionColor(theme)) : theme.ink(0.06)
            chip.setAccessibilityLabel("\(name) filter" + (index == filter ? ", on" : ""))
            chip.frame = NSRect(x: x, y: 7, width: ceil(chip.attributedTitle.size().width) + 22, height: 24)
            filterBar.addSubview(chip)
            x = chip.frame.maxX + 6
        }
    }

    @objc private func clickedFilter(_ sender: NSButton) { onFilter?(sender.tag) }

    private func stepFilter(_ delta: Int) {
        guard !filters.isEmpty else { return }
        onFilter?((filter + delta + filters.count) % filters.count)
    }

    // MARK: - Keys and actions

    /// The keys that the text field has another use for, or none.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard !closing else { return true }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .control, key == "j" || key == "k" {
            let delta = key == "j" ? 1 : -1
            if let actionList { actionList.move(delta) } else { move(delta) }
            return true
        }
        guard flags == .command || flags == [.command, .shift] else { return false }
        if flags == .command, key == "k", actions != nil {
            toggleActions()
            return true
        }
        return onCommandKey?(key, flags.contains(.shift)) ?? false
    }

    @objc private func toggleActions() {
        if actionList != nil { return closeActions() }
        guard let panel, let content = panel.contentView, let row = selectedRow, let found = actions?(row), !found.isEmpty else { return }
        let list = PaletteActions(found, theme: theme)
        list.appearance = theme.forcedAppearance
        list.frame.origin = NSPoint(x: content.bounds.width - 10 - list.frame.width, y: Self.barHeight + 8)
        list.onClose = { [unowned self] in closeActions() }
        list.onRun = { [unowned self] action in
            closeActions()
            action.run()
        }
        content.addSubview(list)
        actionList = list
        panel.makeFirstResponder(list.field)
    }

    private func closeActions() {
        guard let list = actionList else { return }
        actionList = nil
        list.removeFromSuperview()
        focusField()
    }

    private func focusField() {
        panel?.makeFirstResponder(field)
        if let editor = field.currentEditor() { editor.selectedRange = NSRange(location: (editor.string as NSString).length, length: 0) }
    }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self

        let background = NSVisualEffectView()
        background.wantsLayer = true
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        panel.contentView = background
        // A tint over the blur, under everything else.
        tintView.wantsLayer = true
        tintView.autoresizingMask = [.width, .height]
        background.addSubview(tintView)

        icon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        icon.symbolConfiguration = .init(pointSize: 18, weight: .regular)
        background.addSubview(icon)

        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.delegate = self
        background.addSubview(field)

        background.addSubview(filterBar)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("row"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        // The default style adds its own padding at both sides; the rows draw their own insets.
        table.style = .plain
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.allowsEmptySelection = false
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        background.addSubview(scroll)

        empty.alignment = .center
        background.addSubview(empty)

        headerLine.boxType = .separator
        background.addSubview(headerLine)
        loading.wantsLayer = true
        loading.layer?.masksToBounds = true
        loadingGlow.startPoint = CGPoint(x: 0, y: 0.5)
        loadingGlow.endPoint = CGPoint(x: 1, y: 0.5)
        loading.layer?.addSublayer(loadingGlow)
        loading.isHidden = true
        background.addSubview(loading)

        divider.boxType = .separator
        background.addSubview(divider)
        previewPicture.wantsLayer = true
        previewPicture.imageScaling = .scaleProportionallyUpOrDown
        previewPicture.layer?.masksToBounds = true
        previewPicture.layer?.borderWidth = 1
        previewIcon.imageScaling = .scaleProportionallyUpOrDown
        previewArea.addSubview(previewPicture)
        previewArea.addSubview(previewIcon)
        background.addSubview(previewArea)

        barLine.boxType = .separator
        background.addSubview(bar)
        // The window grows and shrinks at its bottom edge: everything stays where it is under the top edge.
        for view in background.subviews where view !== tintView { view.autoresizingMask = .minYMargin }
        field.autoresizingMask = [.minYMargin, .width]
        for view in [scroll, filterBar, headerLine, loading, bar] as [NSView] { view.autoresizingMask = [.minYMargin, .width] }
        return panel
    }

    /// Without a list the panel is the header alone. From the bottom: the bar of the action, the list, the header.
    private func layout(hasList: Bool) {
        guard let panel, let content = panel.contentView else { return }
        let height = topHeight + (hasList ? Self.listHeight + Self.barHeight : 0)
        let old = panel.frame
        resting.origin.y += resting.height - height
        resting.size.height = height
        // The views are placed in the final frame; for an animation the window goes back and the masks move them.
        placing = true
        panel.setFrame(resting, display: true)
        placing = false
        let bounds = content.bounds
        tintView.frame = bounds
        let fieldBottom = bounds.height - Self.headerHeight
        let top = bounds.height - topHeight
        icon.frame = NSRect(x: 15, y: fieldBottom + (Self.headerHeight - 22) / 2, width: 22, height: 22)
        filterBar.frame = NSRect(x: 0, y: top, width: bounds.width, height: Self.filterHeight)
        filterBar.isHidden = filters.isEmpty
        // An editable field draws its text from the top of the frame, so the frame is one line high, and then it is centered.
        let font = field.font ?? .systemFont(ofSize: 20)
        let line = ceil(font.ascender - font.descender + font.leading)
        field.frame = NSRect(x: 49, y: fieldBottom + ((Self.headerHeight - line) / 2).rounded(), width: bounds.width - 49 - 16, height: line)
        headerLine.frame = NSRect(x: 0, y: top, width: bounds.width, height: 1)
        headerLine.isHidden = !hasList
        loading.frame = NSRect(x: 0, y: top, width: bounds.width, height: 2)
        scroll.frame = NSRect(x: 0, y: top - Self.listHeight, width: listWidth, height: Self.listHeight)
        scroll.isHidden = !hasList
        empty.frame = NSRect(x: 0, y: top - Self.listHeight / 2 - 10, width: bounds.width, height: 20)
        empty.isHidden = !rows.isEmpty || !hasList
        bar.frame = NSRect(x: 0, y: top - Self.listHeight - Self.barHeight, width: bounds.width, height: Self.barHeight)
        bar.isHidden = !hasList
        divider.frame = NSRect(x: listWidth, y: top - Self.listHeight, width: 1, height: Self.listHeight)
        previewArea.frame = NSRect(x: listWidth + 1, y: top - Self.listHeight, width: bounds.width - listWidth - 1, height: Self.listHeight)
        divider.isHidden = !showsPreview
        previewArea.isHidden = !showsPreview
        layoutPreview()
        updateLoading()
        if presented, theme.duration > 0, !reducesMotion, old.height != height {
            let target = resting
            placing = true
            panel.setFrame(old, display: false)
            placing = false
            animate(theme.duration) { panel.animator().setFrame(target, display: true) }
        }
    }

    private func updateLoading() {
        loading.isHidden = !isLoading
        loadingGlow.removeAllAnimations()
        guard isLoading else { return }
        let width = loading.bounds.width
        let glow = width / 3
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        loadingGlow.frame = CGRect(x: (width - glow) / 2, y: 0, width: glow, height: 2)
        CATransaction.commit()
        guard !reducesMotion else { return }
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.fromValue = -glow / 2
        slide.toValue = width + glow / 2
        slide.duration = 1.1
        slide.repeatCount = .infinity
        loadingGlow.add(slide, forKey: "slide")
    }

    /// The picture fits the area with a margin and keeps its shape.
    private func layoutPreview() {
        let area = previewArea.bounds.insetBy(dx: 20, dy: 20)
        guard area.width > 0, area.height > 0 else { return }
        if let image = previewPicture.image, image.size.width > 0, image.size.height > 0 {
            let scale = min(area.width / image.size.width, area.height / image.size.height)
            let size = NSSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
            previewPicture.frame = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height).integral
            previewPicture.isHidden = false
            previewIcon.isHidden = true
        } else {
            previewPicture.isHidden = true
            previewIcon.frame = NSRect(x: area.midX - 36, y: area.midY - 36, width: 72, height: 72)
            previewIcon.isHidden = previewIcon.image == nil
        }
    }

    /// The bottom bar: the name of the list at the left; the action of the selected row and its key at the right.
    private func updateBar() {
        bar.subviews.forEach { $0.removeFromSuperview() }
        barLine.frame = NSRect(x: 0, y: Self.barHeight - 1, width: bar.bounds.width, height: 1)
        barLine.autoresizingMask = .width
        bar.addSubview(barLine)
        let mark = NSImageView(frame: NSRect(x: 15, y: (Self.barHeight - 16) / 2, width: 16, height: 16))
        mark.image = icon.image
        mark.contentTintColor = theme.tertiary
        mark.imageScaling = .scaleProportionallyUpOrDown
        bar.addSubview(mark)
        let name = NSTextField(labelWithString: barTitle)
        name.font = theme.font(13)
        name.textColor = theme.secondary
        name.sizeToFit()
        name.frame.origin = NSPoint(x: mark.frame.maxX + 8, y: (Self.barHeight - name.frame.height) / 2)
        bar.addSubview(name)
        guard let index = selectedRow, !rows[index].action.isEmpty else { return }
        var right = bar.bounds.width - 12
        if actions != nil { right = addKey("Actions", "⌘K", #selector(toggleActions), right: right, isMain: false) - 14 }
        _ = addKey(rows[index].action, rows[index].key, #selector(doMain), right: right, isMain: true)
    }

    @objc private func doMain() { onActivate?(selectedRow) }

    /// Adds a name with its key to the bar, and returns where it starts.
    private func addKey(_ title: String, _ keyText: String, _ action: Selector, right: CGFloat, isMain: Bool) -> CGFloat {
        let key = KeyCap(keyText, theme: theme)
        let label = NSTextField(labelWithString: title)
        label.font = theme.font(13, isMain ? .medium : .regular)
        label.textColor = isMain ? theme.foreground : theme.secondary
        label.sizeToFit()
        let button = KeyButton(title: "", target: self, action: action)
        button.isBordered = false
        button.setAccessibilityLabel(title)
        let width = label.frame.width + 8 + key.frame.width
        button.frame = NSRect(x: right - width, y: (Self.barHeight - 22) / 2, width: width, height: 22)
        label.frame.origin = NSPoint(x: 0, y: (22 - label.frame.height) / 2)
        key.frame.origin = NSPoint(x: label.frame.width + 8, y: 0)
        button.addSubview(label)
        button.addSubview(key)
        button.autoresizingMask = .minXMargin
        bar.addSubview(button)
        return button.frame.minX
    }

    /// The selected row, `nil` when the list is empty. Headers are not rows: every index here counts the rows alone.
    public var selectedRow: Int? {
        guard items.indices.contains(table.selectedRow), case let .row(index) = items[table.selectedRow] else { return nil }
        return index
    }

    public func select(row: Int) { select(row) }

    private func select(_ row: Int, scrolls: Bool = true) {
        guard let line = items.firstIndex(of: .row(row)) else { return }
        table.selectRowIndexes([line], byExtendingSelection: false)
        if scrolls {
            // The first row of a section brings its header into view too.
            if line > 0, case .header = items[line - 1] { table.scrollRowToVisible(line - 1) }
            table.scrollRowToVisible(line)
        }
        onSelect?(row)
    }

    /// Moves the selection by `delta` rows, around at the ends.
    public func move(_ delta: Int) {
        guard !rows.isEmpty else { return }
        let current = selectedRow ?? 0
        select(((current + delta) % rows.count + rows.count) % rows.count)
    }

    /// One click selects, as the table does; two run the row.
    @objc private func doubleClicked() {
        if !closing, items.indices.contains(table.clickedRow), case let .row(index) = items[table.clickedRow] { onActivate?(index) }
    }

    // MARK: - Delegates

    public func controlTextDidChange(_ notification: Notification) {
        onChange?(field.stringValue)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if closing { return true }
        let isEmpty = field.stringValue.isEmpty
        switch selector {
        // With Option they change the filter with text too. Without filters they stay keys of the text.
        case #selector(NSResponder.moveLeft(_:)) where isEmpty && !filters.isEmpty, #selector(NSResponder.moveWordLeft(_:)) where !filters.isEmpty: stepFilter(-1)
        case #selector(NSResponder.moveRight(_:)) where isEmpty && !filters.isEmpty, #selector(NSResponder.moveWordRight(_:)) where !filters.isEmpty: stepFilter(1)
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.insertNewline(_:)): onActivate?(selectedRow)
        case #selector(NSResponder.insertTab(_:)):
            if cyclesWithTab { move(1) } else if let selectedRow { onTab?(selectedRow) }
        case #selector(NSResponder.insertBacktab(_:)): move(-1)
        case #selector(NSResponder.cancelOperation(_:)): onCancel?()
        default: return false
        }
        return true
    }

    /// The user dragged the panel: the new spot is kept, as a fraction of the screen that holds the panel.
    public func windowDidMove(_ notification: Notification) {
        guard !placing, animations == 0, let panel, panel.isVisible else { return }
        let frame = panel.frame
        resting = frame
        let center = NSPoint(x: frame.midX, y: frame.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? panel.screen else { return }
        Self.savedPosition = palettePosition(topCenter: NSPoint(x: frame.midX, y: frame.maxY), in: screen.visibleFrame)
    }

    private static let positionKey = "wm.palettePosition"

    private static var savedPosition: PalettePosition? {
        get { UserDefaults.standard.data(forKey: positionKey).flatMap { try? JSONDecoder().decode(PalettePosition.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: positionKey) }
    }

    public func windowDidResignKey(_ notification: Notification) {
        if isOpen { onCancel?() }
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    public func tableViewSelectionDidChange(_ notification: Notification) {
        closeActions()
        updateBar()
        // A click on a row takes the keyboard from the field.
        if let panel, panel.firstResponder === table { focusField() }
        for line in items.indices {
            (table.view(atColumn: 0, row: line, makeIfNecessary: false) as? RowCell)?.setSelected(line == table.selectedRow)
        }
    }

    public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .row = items[row] { true } else { false }
    }

    public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .row = items[row] { rowHeight } else { (Self.sectionHeight * CGFloat(theme.style.scale)).rounded() }
    }

    public func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = RowView()
        view.theme = theme
        return view
    }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row line: Int) -> NSView? {
        switch items[line] {
        case let .header(title, count): headerCell(title, count: count, height: self.tableView(tableView, heightOfRow: line))
        case let .row(index): rowCell(rows[index], selected: line == table.selectedRow)
        }
    }

    private func headerCell(_ title: String, count: Int, height: CGFloat) -> NSView {
        let cell = NSView(frame: NSRect(x: 0, y: 0, width: listWidth, height: height))
        let name = NSTextField(labelWithString: title)
        let number = NSTextField(labelWithString: String(count))
        for label in [name, number] {
            label.font = theme.font(12, .semibold)
            label.textColor = theme.secondary
            label.lineBreakMode = .byTruncatingTail
            label.sizeToFit()
        }
        number.frame.origin = NSPoint(x: listWidth - 16 - number.frame.width, y: 5)
        number.autoresizingMask = .minXMargin
        name.frame = NSRect(x: 15, y: 5, width: min(name.frame.width, number.frame.minX - 27), height: name.frame.height)
        cell.addSubview(name)
        cell.addSubview(number)
        return cell
    }

    private func rowCell(_ data: Row, selected: Bool) -> NSView {
        let cell = RowCell(frame: NSRect(x: 0, y: 0, width: listWidth, height: rowHeight))
        let left: CGFloat = data.indent ? 37 : 15
        // The list is narrow beside the preview: the type of the row is its icon and indent.
        let accessory = NSTextField(labelWithString: showsPreview ? "" : data.accessory)
        accessory.font = theme.font(14)
        accessory.textColor = theme.secondary
        accessory.lineBreakMode = .byTruncatingMiddle
        accessory.sizeToFit()
        let key = KeyCap(data.key, theme: theme)
        key.frame.origin = NSPoint(x: listWidth - 14 - key.frame.width, y: (rowHeight - 22) / 2)
        key.autoresizingMask = .minXMargin
        cell.addSubview(key)
        cell.key = key
        let accessoryWidth = min(accessory.frame.width, listWidth / 3)
        accessory.frame = NSRect(x: key.frame.minX - 10 - accessoryWidth, y: (rowHeight - accessory.frame.height) / 2, width: accessoryWidth, height: accessory.frame.height)
        accessory.autoresizingMask = .minXMargin
        let picture = NSImageView(frame: NSRect(x: left, y: (rowHeight - 22) / 2, width: 22, height: 22))
        picture.image = data.icon()
        picture.imageScaling = .scaleProportionallyUpOrDown
        let textX = left + 22 + 12
        let room = accessory.frame.minX - 12 - textX
        let title = NSTextField(labelWithString: data.title)
        title.font = theme.font(14, .medium)
        title.textColor = theme.foreground
        title.lineBreakMode = .byTruncatingTail
        title.sizeToFit()
        title.frame = NSRect(x: textX, y: (rowHeight - title.frame.height) / 2, width: min(title.frame.width, room), height: title.frame.height)
        cell.addSubview(picture)
        cell.addSubview(title)
        if !data.subtitle.isEmpty, room - title.frame.width > 100 {
            let subtitle = NSTextField(labelWithString: data.subtitle)
            subtitle.font = theme.font(14)
            subtitle.textColor = theme.secondary
            subtitle.lineBreakMode = .byTruncatingTail
            subtitle.sizeToFit()
            let x = title.frame.maxX + 12
            subtitle.frame = NSRect(x: x, y: (rowHeight - subtitle.frame.height) / 2, width: min(subtitle.frame.width, accessory.frame.minX - 12 - x), height: subtitle.frame.height)
            cell.addSubview(subtitle)
        }
        cell.addSubview(accessory)
        cell.setSelected(selected)
        return cell
    }
}
