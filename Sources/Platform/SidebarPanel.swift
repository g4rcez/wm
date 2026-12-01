import AppKit
import Core

/// A row of the sidebar, or a section header with its rows.
public struct SidebarRow: Equatable {
    /// What a click or a drop on the row means; `nil` for a header that takes neither.
    public var item: SidebarItem?
    public var title: String
    /// An SF Symbol; a window row shows the icon of the app of `pid` instead.
    public var symbol: String?
    public var pid: pid_t?
    public var badge: String
    public var selected: Bool
    public var isHeader: Bool
    public var children: [SidebarRow]

    public init(
        _ item: SidebarItem?, _ title: String, symbol: String? = nil, pid: pid_t? = nil, badge: String = "", selected: Bool = false,
        isHeader: Bool = false, children: [SidebarRow] = []
    ) {
        self.item = item
        self.title = title
        self.symbol = symbol
        self.pid = pid
        self.badge = badge
        self.selected = selected
        self.isHeader = isHeader
        self.children = children
    }
}

/// What a drag over the sidebar shows.
public struct SidebarPreview {
    public var title: String
    /// What a release here does.
    public var caption: String
    public var pid: pid_t
    /// The row that takes the drop, highlighted; `nil` when a release changes nothing.
    public var target: SidebarItem?

    public init(title: String, caption: String, pid: pid_t, target: SidebarItem?) {
        self.title = title
        self.caption = caption
        self.pid = pid
        self.target = target
    }
}

/// The sidebar at one edge of a screen: a source list, as in Finder, on the material of the system. It never takes the
/// keyboard. A click on a row, a drag of a window onto a row and "Delete Group" of the right click go to the closures. The
/// drag is one of a row, or of a window of the screen (`hover`), which macOS does not report to views.
@MainActor
public final class SidebarPanel: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    private final class Node: NSObject {
        let row: SidebarRow
        let children: [Node]

        init(_ row: SidebarRow) {
            self.row = row
            children = row.children.map(Node.init)
        }

        /// Stays the same over reloads, so a collapsed row stays collapsed.
        var key: String { row.item.map { "\($0)" } ?? row.title }
    }

    private static let dragType = NSPasteboard.PasteboardType("dev.garcez.wm.sidebar-window")
    /// The room around the panel, as around the sidebar of a window.
    private static let margin: CGFloat = 8
    private static let footerHeight: CGFloat = 36

    public var onClick: (SidebarItem) -> Void = { _ in }
    public var onDrop: (WindowID, SidebarItem) -> Void = { _, _ in }
    /// What a drop of the window on the row would do; `nil` shows nothing.
    public var preview: (WindowID, SidebarItem) -> SidebarPreview? = { _, _ in nil }
    public var onDeleteGroup: (String) -> Void = { _ in }

    private var panel: Panel?
    private let content = NSView()
    private let tint = NSView()
    private let scroll = NSScrollView()
    private let outline = SidebarOutline()
    private let footer = SidebarFooter()
    private let ghost = SidebarGhost()

    private var rows: [SidebarRow] = []
    private var roots: [Node] = []
    private var collapsed: Set<String> = []
    private var tracked: (window: WindowID, item: SidebarItem)?
    private var highlighted: Node?
    /// A row of the sidebar is being dragged. The rows wait: a reload would take the drag away from under AppKit.
    private var draggingRow = false
    private var waiting: [SidebarRow]?

    override public init() {
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("sidebar"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        outline.backgroundColor = .clear
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.registerForDraggedTypes([Self.dragType])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        outline.onExit = { [unowned self] in endTracking() }
        outline.menuFor = { [unowned self] in menu(forRow: $0) }
        scroll.documentView = outline
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        footer.target = self
        footer.action = #selector(newGroup)
        footer.registerForDraggedTypes([Self.dragType])
        footer.onDrag = { [unowned self] info in
            guard let window = window(of: info) else { return false }
            track(window, over: .newGroup)
            return true
        }
        footer.onExit = { [unowned self] in endTracking() }
        footer.onPerform = { [unowned self] in performDrop() }
    }

    /// Shows `rows` in the strip `frame` (screen, origin at the top left).
    public func show(_ rows: [SidebarRow], in frame: CGRect, style: ResolvedStyle) {
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let theme = Theme(style)
        panel.appearance = theme.forcedAppearance
        tint.layer?.backgroundColor = theme.tint?.cgColor
        tint.isHidden = theme.tint == nil
        let inside = Displays.cocoaRect(frame.insetBy(dx: Self.margin, dy: Self.margin))
        if panel.frame != inside {
            panel.setFrame(inside, display: false)
            layout(in: inside.size)
        }
        if draggingRow { waiting = rows } else { reload(rows) }
        panel.orderFrontRegardless()
    }

    public func close() {
        endTracking()
        panel?.orderOut(nil)
    }

    // MARK: A window of the screen, dragged

    /// A window of the screen is dragged and the pointer is at `point` (screen, origin at the top left). Shows what a drop
    /// would do. `false` when the point is not on the sidebar; then nothing shows.
    public func hover(_ window: WindowID, at point: CGPoint) -> Bool {
        guard let local = local(point) else {
            endTracking()
            return false
        }
        if let item = item(at: local) { track(window, over: item) } else { endTracking() }
        highlight(tracked.flatMap { preview($0.window, $0.item) }?.target)
        showGhost(at: local)
        let inList = outline.convert(local, from: content)
        if scroll.frame.contains(local) { outline.scrollToVisible(NSRect(x: 0, y: inList.y - 24, width: 1, height: 48)) }
        return true
    }

    /// The window of the last `hover` is released at `point`.
    public func drop(_ window: WindowID, at point: CGPoint) {
        let item = local(point).flatMap(item(at:))
        endTracking()
        if let item { onDrop(window, item) }
    }

    /// `point` in the coordinates of the content, or `nil` when it is not on the sidebar.
    private func local(_ point: CGPoint) -> NSPoint? {
        guard let panel, panel.isVisible, panel.isOnActiveSpace else { return nil }
        let screen = Displays.cocoaRect(CGRect(origin: point, size: .zero)).origin
        guard panel.frame.contains(screen) else { return nil }
        return content.convert(panel.convertPoint(fromScreen: screen), from: nil)
    }

    /// What is at `point`: a row, or a new group for the footer and the empty room under the rows.
    private func item(at point: NSPoint) -> SidebarItem? {
        guard scroll.frame.contains(point) else { return .newGroup }
        let row = outline.row(at: outline.convert(point, from: content))
        return row < 0 ? .newGroup : (outline.item(atRow: row) as? Node)?.row.item
    }

    private func showGhost(at point: NSPoint) {
        guard let tracked, let preview = preview(tracked.window, tracked.item) else { return ghost.removeFromSuperview() }
        ghost.show(title: preview.title, pid: preview.pid)
        let size = NSSize(width: max(0, content.bounds.width - 32), height: 32)
        // Under the pointer, so the row it is on can be read; above it at the bottom.
        let below = point.y - size.height - 12
        ghost.frame = NSRect(x: 16, y: below >= Self.footerHeight ? below : point.y + 12, width: size.width, height: size.height)
        if ghost.superview == nil { content.addSubview(ghost) }
    }

    // MARK: Both drags

    private func track(_ window: WindowID, over item: SidebarItem) {
        tracked = (window, item)
        let shown = preview(window, item)
        footer.show(caption: shown?.caption, highlighted: shown?.target == .newGroup)
    }

    private func endTracking() {
        tracked = nil
        highlight(nil)
        ghost.removeFromSuperview()
        footer.show(caption: nil, highlighted: false)
    }

    private func performDrop() -> Bool {
        guard let tracked else { return false }
        endTracking()
        onDrop(tracked.window, tracked.item)
        return true
    }

    /// Draws the drop highlight of the system on a row, for a drag that AppKit does not know of.
    private func highlight(_ item: SidebarItem?) {
        func set(_ node: Node?, _ on: Bool) {
            guard let node else { return }
            let row = outline.row(forItem: node)
            guard row >= 0, let view = outline.rowView(atRow: row, makeIfNecessary: false) else { return }
            view.draggingDestinationFeedbackStyle = .sourceList
            view.isTargetForDropOperation = on
        }
        set(highlighted, false)
        highlighted = item.flatMap { node(of: $0, in: roots) }
        set(highlighted, true)
    }

    private func node(of item: SidebarItem, in nodes: [Node]) -> Node? {
        for node in nodes {
            if node.row.item == item { return node }
            if let found = self.node(of: item, in: node.children) { return found }
        }
        return nil
    }

    // MARK: Rows

    private func reload(_ next: [SidebarRow]) {
        guard next != rows else { return }
        rows = next
        roots = next.map(Node.init)
        highlighted = nil
        let offset = scroll.contentView.bounds.origin
        outline.reloadData()
        expand(roots)
        select()
        scroll.contentView.scroll(to: offset)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    private func expand(_ nodes: [Node]) {
        for node in nodes where !node.children.isEmpty && !collapsed.contains(node.key) {
            outline.expandItem(node)
            expand(node.children)
        }
    }

    @objc private func clicked() {
        guard outline.clickedRow >= 0, let node = outline.item(atRow: outline.clickedRow) as? Node, !node.row.isHeader,
              let item = node.row.item else { return }
        // The selection shows the focus, not the click: a click that changes nothing must not move it.
        select()
        onClick(item)
    }

    private func select() {
        var selection = IndexSet()
        for row in 0..<outline.numberOfRows where (outline.item(atRow: row) as? Node)?.row.selected == true { selection.insert(row) }
        outline.selectRowIndexes(selection, byExtendingSelection: false)
    }

    @objc private func newGroup() { onClick(.newGroup) }

    private func menu(forRow row: Int) -> NSMenu? {
        guard row >= 0, case .group(let name) = (outline.item(atRow: row) as? Node)?.row.item else { return nil }
        let menu = NSMenu()
        let item = NSMenuItem(title: "Delete Group", action: #selector(deleteGroup(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = name
        item.image = NSImage(systemSymbolName: "trash", accessibilityDescription: nil)
        menu.addItem(item)
        return menu
    }

    @objc private func deleteGroup(_ item: NSMenuItem) {
        if let name = item.representedObject as? String { onDeleteGroup(name) }
    }

    // MARK: NSOutlineView

    public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Node)?.children.count ?? roots.count
    }

    public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Node)?.children[index] ?? roots[index]
    }

    public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? Node)?.children.isEmpty == false
    }

    public func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        (item as? Node)?.row.isHeader == true
    }

    public func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        (item as? Node)?.row.isHeader == false
    }

    public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let row = (item as? Node)?.row else { return nil }
        let identifier = NSUserInterfaceItemIdentifier(row.isHeader ? "header" : "row")
        let cell = outlineView.makeView(withIdentifier: identifier, owner: nil) as? SidebarCell
            ?? SidebarCell(identifier: identifier, header: row.isHeader)
        cell.show(row)
        return cell
    }

    public func outlineViewItemDidCollapse(_ notification: Notification) {
        if let node = notification.userInfo?["NSObject"] as? Node { collapsed.insert(node.key) }
    }

    public func outlineViewItemDidExpand(_ notification: Notification) {
        if let node = notification.userInfo?["NSObject"] as? Node { collapsed.remove(node.key) }
    }

    // MARK: A row, dragged

    public func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (any NSPasteboardWriting)? {
        guard case .window(let id) = (item as? Node)?.row.item else { return nil }
        let writer = NSPasteboardItem()
        writer.setString(String(id), forType: Self.dragType)
        return writer
    }

    private func window(of info: any NSDraggingInfo) -> WindowID? {
        info.draggingPasteboard.string(forType: Self.dragType).flatMap { WindowID($0) }
    }

    public func outlineView(
        _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem: Any?, proposedChildIndex: Int
    ) -> NSDragOperation {
        guard let window = window(of: info), let item = item(at: content.convert(info.draggingLocation, from: nil)) else {
            endTracking()
            return []
        }
        track(window, over: item)
        guard let target = preview(window, item)?.target else { return [] }
        // The row that takes the drop lights up; a new group shows the insertion line under the last row.
        if let node = node(of: target, in: roots) {
            outline.setDropItem(node, dropChildIndex: NSOutlineViewDropOnItemIndex)
        } else {
            outline.setDropItem(nil, dropChildIndex: roots.count)
        }
        return .move
    }

    public func outlineView(
        _ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int
    ) -> Bool {
        performDrop()
    }

    public func outlineView(
        _ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint,
        forItems draggedItems: [Any]
    ) {
        draggingRow = true
    }

    public func outlineView(
        _ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        draggingRow = false
        endTracking()
        if let next = waiting {
            waiting = nil
            reload(next)
        }
    }

    // MARK: Views

    private func makePanel() -> Panel {
        let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Over the windows and under the bars and the menus.
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        tint.wantsLayer = true
        for view in [tint, scroll, footer] as [NSView] { content.addSubview(view) }
        // Liquid Glass on macOS 26, the sidebar material before it.
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = 16
            glass.contentView = content
            content.wantsLayer = true
            content.layer?.cornerRadius = 16
            content.layer?.masksToBounds = true
            panel.contentView = glass
        } else {
            let background = NSVisualEffectView()
            background.material = .sidebar
            background.blendingMode = .behindWindow
            background.state = .active
            background.wantsLayer = true
            background.layer?.cornerRadius = 12
            background.layer?.cornerCurve = .continuous
            background.layer?.masksToBounds = true
            content.autoresizingMask = [.width, .height]
            background.addSubview(content)
            panel.contentView = background
        }
        return panel
    }

    private func layout(in size: NSSize) {
        content.frame = NSRect(origin: .zero, size: size)
        tint.frame = content.bounds
        footer.frame = NSRect(x: 10, y: 6, width: max(0, size.width - 20), height: Self.footerHeight - 12)
        scroll.frame = NSRect(x: 0, y: Self.footerHeight, width: size.width, height: max(0, size.height - Self.footerHeight - 6))
        outline.sizeLastColumnToFit()
    }
}

@MainActor
private final class SidebarOutline: NSOutlineView {
    var onExit: () -> Void = {}
    var menuFor: (Int) -> NSMenu? = { _ in nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func menu(for event: NSEvent) -> NSMenu? { menuFor(row(at: convert(event.locationInWindow, from: nil))) }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onExit()
    }
}

/// An icon, a title and a count; a header has the title only. AppKit gives them the fonts and sizes of a source list, which
/// follow "Sidebar icon size" of System Settings.
@MainActor
private final class SidebarCell: NSTableCellView {
    private let badge = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier, header: Bool) {
        super.init(frame: .zero)
        self.identifier = identifier
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.translatesAutoresizingMaskIntoConstraints = false
        addSubview(title)
        textField = title
        if header {
            NSLayoutConstraint.activate([
                title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
                title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
                title.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            return
        }
        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        imageView = icon
        badge.textColor = .secondaryLabelColor
        badge.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        badge.translatesAutoresizingMaskIntoConstraints = false
        addSubview(badge)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -6),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ row: SidebarRow) {
        textField?.stringValue = row.title
        toolTip = row.isHeader ? nil : row.title
        badge.stringValue = row.badge
        imageView?.image = row.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.icon }
            ?? row.symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
    }
}

/// "New Group" under the list. During a drag it says what a release does, and it takes drops as the room for a new group.
@MainActor
private final class SidebarFooter: NSButton {
    var onDrag: (any NSDraggingInfo) -> Bool = { _ in false }
    var onExit: () -> Void = {}
    var onPerform: () -> Bool = { false }

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageLeading
        alignment = .left
        lineBreakMode = .byTruncatingTail
        show(caption: nil, highlighted: false)
    }

    required init?(coder: NSCoder) { nil }

    func show(caption: String?, highlighted: Bool) {
        title = caption ?? "New Group"
        image = NSImage(systemSymbolName: caption == nil || highlighted ? "plus.circle" : "arrow.turn.down.right", accessibilityDescription: nil)
        contentTintColor = highlighted ? .controlAccentColor : .secondaryLabelColor
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { onDrag(sender) ? .move : [] }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { onDrag(sender) ? .move : [] }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { onExit() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { onPerform() }
}

/// The shadow of a window of the screen that is dragged over the sidebar: the row that it would be. It lets the mouse through.
@MainActor
private final class SidebarGhost: NSVisualEffectView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private var pid: pid_t?

    init() {
        super.init(frame: .zero)
        material = .menu
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor
        let drop = NSShadow()
        drop.shadowColor = NSColor.black.withAlphaComponent(0.35)
        drop.shadowBlurRadius = 10
        drop.shadowOffset = NSSize(width: 0, height: -4)
        shadow = drop
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [icon, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(title: String, pid: pid_t) {
        label.stringValue = title
        if self.pid != pid { icon.image = NSRunningApplication(processIdentifier: pid)?.icon }
        self.pid = pid
    }
}
