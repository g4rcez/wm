import AppKit
import Core

/// Hides the menu bar of macOS: a panel over its strip on each display shows the wallpaper under it. The bar is still drawn
/// below the panel, so `bar:tray` can take pictures of its icons; a bar that macOS makes invisible gives blank pictures. A
/// display that shows a window in fullscreen has no panel.
@MainActor
public final class MenuBarCover {
    private var panels: [UInt32: NSPanel] = [:]
    private let camera = ThumbnailService()
    private var refresh: Task<Void, Never>?
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    public init() {}

    public var isOn = false {
        didSet {
            guard isOn != oldValue else { return }
            if isOn { start() } else { stop() }
        }
    }

    /// The displays that show a window in fullscreen: their strip stays open, or it would be a black band over the window.
    public var hiddenDisplays: Set<UInt32> = [] {
        didSet { if hiddenDisplays != oldValue, isOn { watch() } }
    }

    /// While on, clicks go through the strips to the menu bar under them.
    public func passThrough(_ on: Bool) {
        for panel in panels.values { panel.ignoresMouseEvents = on }
    }

    private func start() {
        ThumbnailService.showSettingsOnce()
        let changes: [(NotificationCenter, Notification.Name)] = [
            (NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (.default, NSApplication.didChangeScreenParametersNotification),
        ]
        tokens = changes.map { center, name in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watch() }
            })
        }
        watch()
    }

    private func stop() {
        refresh?.cancel()
        for (center, token) in tokens { center.removeObserver(token) }
        tokens = []
        for panel in panels.values { panel.orderOut(nil) }
        panels = [:]
    }

    /// Covers the strips now, again when a space slide has ended, and then every 5 seconds, for a wallpaper that changes.
    private func watch() {
        refresh?.cancel()
        refresh = Task { [weak self] in
            var wait = Duration.milliseconds(500)
            while !Task.isCancelled {
                await self?.update()
                try? await Task.sleep(for: wait)
                wait = .seconds(5)
            }
        }
    }

    private func update() async {
        let displays = Displays.all()
        for id in panels.keys where !displays.contains(where: { $0.id == id }) { panels.removeValue(forKey: id)?.orderOut(nil) }
        for display in displays {
            // No strip: macOS already hides the menu bar there.
            let height = display.workArea.minY - display.frame.minY
            guard height > 0, !hiddenDisplays.contains(display.id) else {
                panels.removeValue(forKey: display.id)?.orderOut(nil)
                continue
            }
            let panel = panels[display.id] ?? makePanel()
            panels[display.id] = panel
            let strip = CGRect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: height)
            panel.setFrame(Displays.cocoaRect(strip), display: true)
            panel.orderFrontRegardless()
            let picture = await camera.backdrop(display: display.id, strip: height)
            // Without Screen Recording the strip stays black.
            guard !Task.isCancelled, let picture else { continue }
            panel.contentView?.layer?.contents = picture
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.hasShadow = false
        panel.backgroundColor = .black
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let view = NSView()
        view.wantsLayer = true
        panel.contentView = view
        return panel
    }
}
