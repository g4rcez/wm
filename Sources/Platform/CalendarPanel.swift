import AppKit
import Core
import EventKit

/// A month calendar under the clock of the bar, with the events of Calendar: dots in the colors of their calendars under
/// the days that have events, holidays in red, today in the accent, and the events of the selected day below. A click on a
/// day selects it, the arrows move the day, Page Up and Page Down the month, T goes to today and Esc closes.
@MainActor
public final class CalendarPanel: NSObject, NSWindowDelegate {
    struct Entry {
        var title: String
        var start: Date
        var allDay: Bool
        var color: NSColor
        var holiday: Bool
    }

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    private let store = EKEventStore()
    private var panel: KeyPanel?
    private let tint = NSView()
    private let view = MonthView()
    private var anchor: CGRect?
    private var closedAt = Date.distantPast
    private var observer: NSObjectProtocol?

    override public init() {
        super.init()
        view.onMonthChange = { [unowned self] in reload() }
        view.onResize = { [unowned self] in place() }
        view.onClose = { [unowned self] in close() }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.panel?.isVisible == true { self?.reload() } }
        }
    }

    /// Opens the calendar under `anchor` (screen, origin at the top left), or closes it when it is open.
    public func toggle(under anchor: CGRect?, style: ResolvedStyle) {
        // A click on the clock can take the keyboard from the panel, which closes it, before the click asks for it again.
        if panel?.isVisible == true || Date().timeIntervalSince(closedAt) < 0.3 { return close() }
        self.anchor = anchor
        let panel = self.panel ?? makePanel()
        self.panel = panel
        apply(Theme(style), to: panel)
        view.today = Date()
        view.selected = view.calendar.startOfDay(for: view.today)
        view.month = view.selected
        reload()
        panel.makeKeyAndOrderFront(nil)
        LayerSpaces.lift(panel)
        panel.makeFirstResponder(view)
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            store.requestFullAccessToEvents { [weak self] _, _ in
                Task { @MainActor in
                    self?.store.reset()
                    self?.reload()
                }
            }
        }
    }

    public func close() {
        guard panel?.isVisible == true else { return }
        panel?.orderOut(nil)
        closedAt = Date()
    }

    public func windowDidResignKey(_ notification: Notification) { close() }

    private func makePanel() -> KeyPanel {
        let panel = KeyPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let background = NSVisualEffectView()
        background.wantsLayer = true
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true
        panel.contentView = background
        for subview in [tint, view] {
            subview.frame = background.bounds
            subview.autoresizingMask = [.width, .height]
            background.addSubview(subview)
        }
        tint.wantsLayer = true
        return panel
    }

    private func apply(_ theme: Theme, to panel: KeyPanel) {
        guard let background = panel.contentView as? NSVisualEffectView else { return }
        theme.configure(background)
        panel.hasShadow = theme.style.shadow
        background.layer?.cornerRadius = max(theme.cornerRadius, 12)
        background.layer?.borderWidth = CGFloat(theme.style.borderWidth)
        background.layer?.borderColor = theme.cg(theme.separator)
        tint.layer?.backgroundColor = theme.tint?.cgColor
        tint.isHidden = theme.tint == nil
        view.theme = theme
    }

    /// Reads the events of the days that the month shows.
    private func reload() {
        let calendar = view.calendar
        let days = MonthGrid.days(of: view.month, calendar: calendar)
        view.access = EKEventStore.authorizationStatus(for: .event)
        var byDay: [Date: [Entry]] = [:]
        if view.access == .fullAccess, let first = days.first, let last = days.last,
           let end = calendar.date(byAdding: .day, value: 1, to: last) {
            for event in store.events(matching: store.predicateForEvents(withStart: first, end: end, calendars: nil)) {
                let owner: EKCalendar? = event.calendar
                let entry = Entry(
                    title: event.title ?? "", start: event.startDate, allDay: event.isAllDay,
                    color: owner.flatMap { NSColor(cgColor: $0.cgColor) } ?? .systemBlue,
                    holiday: owner.map { MonthGrid.isHoliday(calendarTitle: $0.title) } ?? false)
                // An event shows on each day that it covers; one that ends at midnight does not cover the next day.
                var day = calendar.startOfDay(for: max(event.startDate, first))
                repeat {
                    byDay[day, default: []].append(entry)
                    guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                    day = next
                } while day < min(event.endDate, end)
            }
        }
        view.days = days
        view.events = byDay.mapValues { entries in
            entries.sorted { ($0.holiday ? 0 : 1, $0.allDay ? 0 : 1, $0.start) < ($1.holiday ? 0 : 1, $1.allDay ? 0 : 1, $1.start) }
        }
        view.needsDisplay = true
        place()
    }

    /// Under the anchor, in its middle, inside the screen; else under the menu bar at the pointer.
    private func place() {
        guard let panel else { return }
        let size = NSSize(width: MonthView.width, height: view.height)
        let mouse = NSEvent.mouseLocation
        let below = anchor.map(Displays.cocoaRect)
        let midX = below?.midX ?? mouse.x
        let screen = NSScreen.screens.first { $0.frame.minX <= midX && midX < $0.frame.maxX } ?? NSScreen.main
        let area = screen?.frame ?? .zero
        let top = (below?.minY ?? screen?.visibleFrame.maxY ?? area.maxY) - 6
        let x = min(max(midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
    }
}

/// The calendar itself, drawn in one view.
@MainActor
final class MonthView: NSView {
    static let width: CGFloat = 300
    private struct Line {
        var time = ""
        var title: String
        var color: NSColor?
        var dim = false
        var url: URL?
    }

    var theme = Theme.placeholder
    let calendar = Calendar.autoupdatingCurrent
    var month = Date()
    var selected = Date()
    var today = Date()
    var days: [Date] = []
    var events: [Date: [CalendarPanel.Entry]] = [:]
    var access = EKAuthorizationStatus.notDetermined
    var onMonthChange: () -> Void = {}
    var onResize: () -> Void = {}
    var onClose: () -> Void = {}

    private let pad: CGFloat = 14
    private let gridTop: CGFloat = 64
    private let cellHeight: CGFloat = 34
    private let rowHeight: CGFloat = 22
    private var listTop: CGFloat { gridTop + cellHeight * 6 + 34 }
    var height: CGFloat { listTop + CGFloat(lines.count) * rowHeight + 10 }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var cellWidth: CGFloat { (Self.width - pad * 2) / 7 }
    private var nextButton: NSRect { NSRect(x: Self.width - pad - 24, y: pad, width: 24, height: 24) }
    private var todayButton: NSRect { nextButton.offsetBy(dx: -24, dy: 0) }
    private var previousButton: NSRect { todayButton.offsetBy(dx: -24, dy: 0) }

    private func cell(_ index: Int) -> NSRect {
        NSRect(x: pad + CGFloat(index % 7) * cellWidth, y: gridTop + CGFloat(index / 7) * cellHeight, width: cellWidth, height: cellHeight)
    }

    private static let calendarApp = URL(fileURLWithPath: "/System/Applications/Calendar.app")

    /// What the list under the month shows: the events of the selected day, or why there are none.
    private var lines: [Line] {
        switch access {
        case .fullAccess: break
        case .notDetermined: return [Line(title: "Asking for access to Calendar…", dim: true)]
        default:
            return [
                Line(title: "wm cannot read your calendars.", dim: true),
                Line(title: "Open Privacy Settings…", url: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")),
            ]
        }
        let entries = events[calendar.startOfDay(for: selected)] ?? []
        if entries.isEmpty { return [Line(title: "No events", dim: true)] }
        let time = DateFormatter()
        time.timeStyle = .short
        time.dateStyle = .none
        var lines = entries.map { entry in
            Line(
                time: entry.holiday ? "holiday" : entry.allDay ? "all-day" : time.string(from: entry.start), title: entry.title,
                color: entry.holiday ? .systemRed : entry.color, url: Self.calendarApp)
        }
        if lines.count > 6 {
            let more = lines.count - 5
            lines = Array(lines.prefix(5)) + [Line(title: "+\(more) more in Calendar", dim: true, url: Self.calendarApp)]
        }
        return lines
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let title = DateFormatter()
        title.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        text(title.string(from: month), at: NSPoint(x: pad, y: pad + 2), font: theme.font(15, .semibold), color: theme.foreground)
        symbol("chevron.left", in: previousButton, size: 12)
        symbol("circle.fill", in: todayButton, size: 6)
        symbol("chevron.right", in: nextButton, size: 12)

        let names = calendar.veryShortStandaloneWeekdaySymbols
        for column in 0..<7 {
            let name = names[(column + calendar.firstWeekday - 1) % 7]
            centered(name, in: NSRect(x: pad + CGFloat(column) * cellWidth, y: gridTop - 20, width: cellWidth, height: 16),
                     font: theme.font(11, .semibold), color: theme.tertiary)
        }
        for (index, day) in days.enumerated() { drawDay(day, in: cell(index)) }

        theme.separator.setFill()
        NSRect(x: pad, y: listTop - 26, width: Self.width - pad * 2, height: 1).fill()
        let heading = DateFormatter()
        heading.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        text(heading.string(from: selected), at: NSPoint(x: pad, y: listTop - 20), font: theme.font(12, .semibold), color: theme.secondary)
        for (index, line) in lines.enumerated() { drawLine(line, top: listTop + CGFloat(index) * rowHeight) }
    }

    private func drawDay(_ day: Date, in rect: NSRect) {
        let isToday = calendar.isDate(day, inSameDayAs: today)
        let inMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let entries = events[calendar.startOfDay(for: day)] ?? []
        let circle = NSRect(x: rect.midX - 13, y: rect.minY + 2, width: 26, height: 26)
        if isToday {
            theme.accent.setFill()
            NSBezierPath(ovalIn: circle).fill()
        } else if calendar.isDate(day, inSameDayAs: selected) {
            theme.accent.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: circle).fill()
        }
        var color = entries.contains(where: \.holiday) ? .systemRed : calendar.isDateInWeekend(day) ? theme.secondary : theme.foreground
        if !inMonth { color = color.withAlphaComponent(0.35) }
        if isToday { color = Self.contrast(theme.accent) }
        centered("\(calendar.component(.day, from: day))", in: circle, font: theme.font(13, isToday ? .semibold : .regular), color: color)
        // A dot for each of the first 3 events, in the color of its calendar.
        let dots = entries.prefix(3).map { $0.holiday ? NSColor.systemRed : $0.color }
        let start = rect.midX - (CGFloat(dots.count) * 6 - 2) / 2
        for (index, dot) in dots.enumerated() {
            (inMonth ? dot : dot.withAlphaComponent(0.35)).setFill()
            NSBezierPath(ovalIn: NSRect(x: start + CGFloat(index) * 6, y: circle.maxY + 1, width: 4, height: 4)).fill()
        }
    }

    private func drawLine(_ line: Line, top: CGFloat) {
        var x = pad
        if let color = line.color {
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: top + 4, width: 3, height: 14), xRadius: 1.5, yRadius: 1.5).fill()
            x += 10
        }
        if !line.time.isEmpty {
            text(line.time, at: NSPoint(x: x, y: top + 4), font: theme.monoFont(11), color: theme.secondary, width: 58)
            x += 62
        }
        let color = line.dim ? theme.tertiary : line.color == nil && line.url != nil ? theme.accent : theme.foreground
        text(line.title, at: NSPoint(x: x, y: top + 3), font: theme.font(12), color: color, width: Self.width - pad - x)
    }

    private func text(_ string: String, at point: NSPoint, font: NSFont, color: NSColor, width: CGFloat? = nil) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        attributed.draw(with: NSRect(x: point.x, y: point.y, width: width ?? Self.width - point.x - pad, height: font.pointSize * 1.4),
                        options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    private func centered(_ string: String, in rect: NSRect, font: NSFont, color: NSColor) {
        let attributed = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        let size = attributed.size()
        attributed.draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    private func symbol(_ name: String, in rect: NSRect, size: CGFloat) {
        let configuration = NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)
            .applying(.init(paletteColors: [theme.secondary]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) else { return }
        let box = NSRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height)
        image.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// Black or white, whichever reads better on `color`.
    static func contrast(_ color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return .white }
        let light = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return light > 0.6 ? NSColor(white: 0.1, alpha: 1) : .white
    }

    // MARK: Mouse and keys

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if previousButton.contains(point) { return moveMonth(-1) }
        if nextButton.contains(point) { return moveMonth(1) }
        if todayButton.contains(point) { return select(today) }
        if let index = days.indices.first(where: { cell($0).contains(point) }) { return select(days[index]) }
        let row = Int(((point.y - listTop) / rowHeight).rounded(.down))
        let shown = lines
        if point.y >= listTop, shown.indices.contains(row), let url = shown[row].url {
            NSWorkspace.shared.open(url)
            onClose()
        }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onClose()
        case 123: shift(-1)
        case 124: shift(1)
        case 125: shift(7)
        case 126: shift(-7)
        case 116: moveMonth(-1)
        case 121: moveMonth(1)
        default:
            if event.charactersIgnoringModifiers?.lowercased() == "t" { select(today) } else { super.keyDown(with: event) }
        }
    }

    private func shift(_ days: Int) {
        if let day = calendar.date(byAdding: .day, value: days, to: selected) { select(day) }
    }

    private func select(_ day: Date) {
        let otherMonth = !calendar.isDate(day, equalTo: month, toGranularity: .month)
        selected = calendar.startOfDay(for: day)
        if otherMonth {
            month = selected
            onMonthChange()
        } else {
            onResize()
        }
        needsDisplay = true
    }

    /// The month before or after; the day selected is today in the month of today, else the 1st.
    private func moveMonth(_ count: Int) {
        guard let moved = calendar.date(byAdding: .month, value: count, to: month),
              let first = calendar.dateInterval(of: .month, for: moved)?.start else { return }
        select(calendar.isDate(first, equalTo: today, toGranularity: .month) ? today : first)
    }
}
