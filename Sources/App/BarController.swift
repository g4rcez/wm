import AppKit
import Common
import Core
import Platform

/// Keeps the bars of the config on the displays, and says what room they leave to the windows.
@MainActor
final class BarController {
    private var bars: [BarSpec] = []
    private var generation = 0
    private lazy var overlay = BarOverlay { [unowned self] key, event, detail in onEvent(generation, key, event, detail) }
    private let onEvent: @MainActor (_ generation: Int, _ key: Int, _ event: BarNode.Event, _ detail: BarEventDetail) -> Void
    /// While true, the pictures of the menu extras stay as they are: icons that move give pictures of the wrong icon.
    var holdsPictures: @MainActor () -> Bool = { false }
    /// The room left to the windows changed.
    var onRoomChange: @MainActor () -> Void = {}
    private var token: NSObjectProtocol?
    /// The pictures of the menu extras of the bars, by id.
    private var pictures: [String: BarPicture] = [:]
    private var capture: Task<Void, Never>?
    private var warned = false
    private let screen = ThumbnailService()
    private let cover = MenuBarCover()
    /// `bar.enabled`.
    private var isOn = true
    /// The menu bar of macOS is covered, and the bars may take its place.
    var hidesNativeBar: Bool { cover.isOn }
    /// The bars on screen: none while `bar.enabled` is off.
    private var live: [BarSpec] { isOn ? bars : [] }

    /// `bar.enabled` and `menubar.hide_native`. With the bars off, the menu bar of macOS is not covered, whatever
    /// `hide_native` says: nothing would take its place.
    func configure(enabled: Bool, hideNative: Bool) {
        let covers = enabled && hideNative
        guard enabled != isOn || covers != cover.isOn else { return }
        isOn = enabled
        cover.isOn = covers
        draw()
        onRoomChange()
        watchMenuExtras()
    }

    /// While on, clicks go through the bars and the cover to the menu bar of macOS.
    func passThrough(_ on: Bool) {
        overlay.passThrough(on)
        cover.passThrough(on)
    }

    init(onEvent: @escaping @MainActor (_ generation: Int, _ key: Int, _ event: BarNode.Event, _ detail: BarEventDetail) -> Void) {
        self.onEvent = onEvent
        // A display, the menu bar or the Dock changed.
        token = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.draw() }
        }
    }

    func apply(_ next: [BarSpec], generation: Int) {
        // A timer that sets the same text again does not draw.
        guard next != bars || generation != self.generation else { return }
        let room = { (bars: [BarSpec]) in bars.filter(\.reserve).map { [$0.position.rawValue, "\($0.size)", "\($0.margin)", $0.displays] } }
        let changed = room(bars) != room(next)
        bars = next
        self.generation = generation
        draw()
        if changed { onRoomChange() }
        watchMenuExtras()
    }

    /// Takes new pictures every 2 seconds while a bar shows a menu extra.
    // shortcut: polling; a capture stream for each icon would follow animations and cost less when nothing changes.
    private func watchMenuExtras() {
        guard live.contains(where: { !$0.aliases.isEmpty }) else {
            capture?.cancel()
            capture = nil
            pictures = [:]
            return
        }
        guard capture == nil else { return }
        if ThumbnailService.showSettingsOnce() {
            Log.write(.warn, "the tray of the bar needs Screen Recording: turn wm on in System Settings, then restart wm", source: "permissions")
        }
        capture = Task { [weak self] in
            while !Task.isCancelled {
                await self?.takePictures()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func takePictures() async {
        guard !holdsPictures() else { return }
        let wanted = live.reduce(into: Set<String>()) { $0.formUnion($1.aliases) }
        let extras = await Task.detached { MenuExtras.list() }.value.filter { wanted.contains($0.id) }
        let windows = extras.compactMap { extra in extra.window.map { ($0, extra.frame.size) } }
        let images = await screen.pictures(Dictionary(windows) { first, _ in first })
        guard !Task.isCancelled else { return }
        if !ThumbnailService.hasPermission, !warned {
            warned = true
            Log.write(.warn, "tray: Screen Recording is not granted, so it shows the icons of the apps and not the menu bar icons", source: "bar")
        }
        for extra in extras {
            if let image = extra.window.flatMap({ images[$0] }) {
                pictures[extra.id] = BarPicture(image: image, size: extra.frame.size)
            } else if pictures[extra.id] == nil, let other = MenuExtras.placeholder(for: extra) {
                pictures[extra.id] = BarPicture(image: other.image, size: other.size)
            }
        }
        pictures = pictures.filter { id, _ in extras.contains { $0.id == id } }
        draw()
    }

    /// The work area of `display` without the bars that reserve room.
    func room(of display: DisplayInfo) -> CGRect {
        guard !live.isEmpty else { return display.workArea }
        // macOS keeps windows out of the strip of the menu bar, covered or not.
        return placeBars(shown(on: display, among: Displays.all()).map(\.element), in: area(of: display)).remaining
            .intersection(display.workArea)
    }

    /// Where the bars of `display` go: with the menu bar hidden, from the top of the screen.
    private func area(of display: DisplayInfo) -> CGRect {
        var area = display.workArea
        guard hidesNativeBar else { return area }
        area.size.height += area.minY - display.frame.minY
        area.origin.y = display.frame.minY
        return area
    }

    private func shown(on display: DisplayInfo, among displays: [DisplayInfo]) -> [(offset: Int, element: BarSpec)] {
        let sorted = displays.sorted { $0.frame.minX < $1.frame.minX }
        let index = sorted.firstIndex { $0.id == display.id } ?? 0
        let main = sorted.firstIndex(where: \.isMain) ?? 0
        return live.enumerated().filter { _, bar in
            bar.displays == "all" || MonitorSelector.matches(bar.displays, index: index, name: display.name, mainIndex: main)
        }
    }

    private func draw() {
        guard !live.isEmpty else { return overlay.show(pictures: [:], []) }
        let displays = Displays.all()
        overlay.show(pictures: pictures, displays.flatMap { display in
            let shown = shown(on: display, among: displays)
            let frames = placeBars(shown.map(\.element), in: area(of: display)).frames
            return zip(shown, frames).map {
                BarPlacement(
                    display: display.id, index: $0.offset, frame: $1, bounds: display.frame, bar: $0.element, notch: display.notch)
            }
        })
    }
}

/// `menubar.compact`: the room that macOS puts around each menu bar icon. Apps read it when they start, so it takes effect
/// after a logout.
enum MenuBarSpacing {
    private static let keys = ["NSStatusItemSpacing", "NSStatusItemSelectionPadding"]

    static func apply(_ compact: Bool?) {
        guard let compact else { return }
        let value: CFNumber? = compact ? 6 as CFNumber : nil
        let host = kCFPreferencesCurrentHost, user = kCFPreferencesCurrentUser, any = kCFPreferencesAnyApplication
        let changed = keys.contains { (CFPreferencesCopyValue($0 as CFString, any, user, host) as? Int) != (compact ? 6 : nil) }
        guard changed else { return }
        for key in keys { CFPreferencesSetValue(key as CFString, value, any, user, host) }
        CFPreferencesSynchronize(any, user, host)
        Log.write(.info, "menubar.compact is \(compact ? "on" : "off"): log out and in again to see it", source: "bar")
    }
}
