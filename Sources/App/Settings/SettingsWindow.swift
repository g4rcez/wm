import AppKit
import Scripting
import SwiftUI

/// The Settings window of the menu bar menu, `wm settings` and `wm://settings/<page>`.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private var window: NSWindow?

    init(configURL: URL, provenance: @escaping () -> ConfigProvenance, openShortcuts: @escaping () -> Void) {
        model = SettingsModel(configURL: configURL, provenance: provenance, openShortcuts: openShortcuts)
        super.init()
    }

    /// Opens the window, on `page` when it is given. Opening it again brings it to the front.
    func show(page: SettingsPage? = nil) {
        if window == nil { build() }
        if let page { model.open(page) }
        model.reload()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 920, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "wm settings"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let content = NSHostingView(rootView: SettingsView(model: model))
        // The toolbar and the search field of the view go to the window, which AppKit made.
        content.sceneBridgingOptions = [.toolbars]
        window.contentView = content
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.setFrameAutosaveName("wm.settings")
        window.center()
        self.window = window
    }

    /// The file may have changed outside the window (an editor, a command) and init.lua may have too: read both again.
    func windowDidBecomeKey(_ notification: Notification) { model.reload() }

    /// The daemon loaded the config again: what init.lua sets may have changed.
    func configReloaded() {
        guard window?.isVisible == true else { return }
        model.reload()
    }
}
