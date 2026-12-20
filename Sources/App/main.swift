import AppKit
import ApplicationServices
import Common
import Core
import Foundation
import Platform
import Scripting

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let manager = WindowManager()
    private var controller: AppController!
    private var menu: MenuBar!
    private let secureInput = SecureInputWatcher()
    private var watcher: ConfigWatcher?
    private var accessibility: AccessibilityWatcher?
    private var installWatcher: InstallWatcher?
    /// The files of this daemon were replaced or deleted (`brew upgrade`): the taps stay off while it hands over to the new build.
    private var handingOver = false
    private var windowControlStarted = false
    /// macOS refused the taps although the permission is there: wm tries again, and says so once.
    private var keyTapRefused = false
    private var setup: OnboardingWindow?
    private var shortcutsWindow: ShortcutsWindow?
    private var settingsWindow: SettingsWindow?
    private var doctorWindow: DoctorWindow?
    private let prefixLabel = PrefixLabel()
    /// The steps of a sequence that waits for its next key; the label lists the keys that can follow while it waits.
    private var pendingSteps: [Chord]?
    private var screenObserver: NSObjectProtocol?
    /// Runs while the label waits for `prefix.label.delay`. More keys do not start it again.
    private var labelTimer: Timer?
    /// A message from `wm notify`, which takes the label's place until its time is up.
    private var notice: String?
    private var noticeTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let configURL = defaultConfigURL()
        controller = AppController(manager: manager, configURL: configURL)
        menu = MenuBar(
            configFolder: configURL.deletingLastPathComponent(),
            reload: { [controller] in Task.detached { _ = controller!.reload() } },
            setup: { [weak self] in self?.showSetup() },
            shortcuts: { [weak self] in self?.showShortcuts() },
            settings: { [weak self] in self?.showSettings() },
            doctor: { [weak self] in self?.showDoctor() },
            templates: { [manager] in manager.templates(of: manager.focused) },
            tile: { [controller] name in Task.detached { _ = controller!.run(["layout", "tile", name]) } },
            togglePause: { [controller] in Task.detached { _ = controller!.run(["pause", "toggle"]) } }
        )
        menu.onChange = { [manager] segments in manager.menuSegments = segments }
        // While a key sequence waits for its next key: the menu bar icon and a small floating label show it.
        controller.input.onPending = { [weak self] steps in
            guard let self else { return }
            menu.setPending(steps != nil && manager.settings.prefix.menuBar)
            pendingSteps = steps
            refreshLabel()
        }
        // A binding mode other than `main` changes the icon and keeps its name on screen until the mode ends.
        manager.onModeChange = { [weak self] mode in
            guard let self else { return }
            menu.setMode(mode == "main" ? nil : mode)
            refreshLabel()
        }
        manager.onPauseChange = { [menu] paused in menu?.setPaused(paused) }
        // The displays decide `pause_on_builtin_display`; wm reads them here and not in the refresh, which a pause stops.
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [manager] _ in MainActor.assumeIsolated { manager.updateDisplayPause() } }
        controller.onConfigError = { [menu] message in menu?.setError(message) }
        controller.nativeMenu.setLength = { [menu] points in menu?.setLength(points) }
        controller.onShowDoctor = { [weak self] in self?.showDoctor() }
        controller.onShowSettings = { [weak self] name in self?.showSettings(page: name.flatMap(SettingsPage.init(name:))) }
        controller.onConfigLoaded = { [weak self] in self?.settingsWindow?.configReloaded() }
        controller.showOwnMenu = { [menu] in menu?.popUp() }
        controller.onNotify = { [weak self] text, seconds in
            guard let self else { return }
            noticeTimer?.invalidate()
            notice = text
            refreshLabel()
            noticeTimer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.notice = nil
                    self?.refreshLabel()
                }
            }
        }
        controller.trayVisible = { [menu] in menu?.isVisible ?? false }
        controller.trayDebug = { [menu] in menu?.details ?? "" }
        manager.onRelayout = { [menu] workspace, layout, label in menu?.setWorkspace(workspace ?? "", layout: layout, label: label) }
        do {
            try controller.startServer()
        } catch SocketError.alreadyRunning {
            Log.write(.error, "another instance is already running", source: "daemon", prefix: "wmd")
            exit(1)
        } catch {
            Log.write(.error, "cannot start the command socket: \(error)", source: "daemon", prefix: "wmd")
            exit(1)
        }
        watcher = ConfigWatcher(fileURL: configURL) { [controller] in
            Task.detached { _ = controller!.reload() }
        }
        Task.detached { [controller] in _ = controller!.reload(notify: false) }
        // `brew upgrade` replaces the files that this daemon runs from, with its taps on: it must let go of the keys and start the new build.
        let installWatcher = InstallWatcher { [weak self] change in self?.installChanged(change) }
        self.installWatcher = installWatcher
        installWatcher.start()
        // wm moves no window until the user has pressed Start in the setup window, once.
        if Onboarding.isDone() {
            awaitAccessibility()
        } else {
            menu.setError("Finish the setup: wm moves no window yet")
            showSetup()
        }
    }

    private func showDoctor() {
        if doctorWindow == nil { doctorWindow = DoctorWindow() }
        doctorWindow?.show()
    }

    private func showSettings(page: SettingsPage? = nil) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindow(
                configURL: defaultConfigURL(), provenance: { [controller] in controller?.provenance ?? ConfigProvenance() },
                openShortcuts: { [weak self] in self?.showShortcuts() })
        }
        settingsWindow?.show(page: page)
    }

    private func showShortcuts() {
        if shortcutsWindow == nil {
            shortcutsWindow = ShortcutsWindow(
                configURL: defaultConfigURL(), input: controller.input, tapRunning: { [controller] in controller?.keyTapRunning ?? false })
        }
        shortcutsWindow?.show()
    }

    /// The setup window. Before the first Start it is the gate; after it, the menu item opens it to look at the setup again.
    private func showSetup() {
        if setup == nil {
            let configURL = defaultConfigURL()
            setup = OnboardingWindow(configURL: configURL) { [weak self] in
                guard let self else { return }
                do {
                    try Onboarding.markDone()
                } catch {
                    Log.write(.error, "cannot write the setup marker: \(error)", source: "daemon")
                }
                menu.setError(nil)
                // A config that the window wrote may be there before the watcher sees the folder.
                Task.detached { [controller] in _ = controller!.reload() }
                awaitAccessibility()
            }
        }
        setup?.show(gated: !Onboarding.isDone())
    }

    /// What the label shows: a message from `wm notify`, else the sequence that waits for its next key, else the binding
    /// mode. The last two come with the keys that can be pressed next. It uses `prefix.label`.
    private func labelContent() -> LabelContent? {
        let settings = manager.settings.prefix.label
        if let notice { return LabelContent(text: notice) }
        let records = controller.bindRecords
        if let steps = pendingSteps {
            let keys = settings.showKeys ? WhichKey.entries(mode: manager.mode, pending: steps, records: records) : []
            return LabelContent(badge: steps.map(WhichKey.display).joined(separator: " "), entries: keys)
        }
        guard manager.mode != "main" else { return nil }
        let keys = settings.showKeys ? WhichKey.entries(mode: manager.mode, pending: [], records: records) : []
        return LabelContent(badge: manager.mode, entries: keys)
    }

    private func refreshLabel(delayOver: Bool = false) {
        let label = manager.settings.prefix.label
        // A message that was asked for shows even when the key label is turned off.
        let content = label.enabled || notice != nil ? labelContent() : nil
        // A message does not wait, and a label that is on screen changes at once.
        if content != nil, notice == nil, !delayOver, !prefixLabel.isShown, label.delay > 0 {
            guard labelTimer == nil else { return }
            labelTimer = Timer.scheduledTimer(withTimeInterval: label.delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshLabel(delayOver: true) }
            }
            return
        }
        labelTimer?.invalidate()
        labelTimer = nil
        if let content, let monitor = manager.focusedMonitor {
            prefixLabel.show(content, settings: label, style: manager.settings.overlayStyle(), on: monitor.workArea)
        } else {
            prefixLabel.hide()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // First of all, before anything that waits: the taps are active and run on this thread, so while it is busy (restoring the
        // windows waits for other apps, up to 3 seconds) macOS holds every key and click of the Mac. It also gives the keys back.
        controller.stopListening()
        controller.stopServer()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { controller.handle(url: url) }
    }

    /// Hotkeys and window control need the Accessibility permission. Ask, then follow it for as long as wm runs: start when it
    /// is granted, and let go of the keys when it is removed.
    private func awaitAccessibility() {
        guard accessibility == nil else { return }
        let prompt = "AXTrustedCheckOptionPrompt"
        if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary) {
            menu.setError("Grant Accessibility permission to wm")
        }
        let watcher = AccessibilityWatcher { [weak self] trusted in self?.accessibilityChecked(trusted: trusted) }
        accessibility = watcher
        watcher.start()
    }

    private func accessibilityChecked(trusted: Bool) {
        // A hand over keeps the taps off: the files of this daemon are gone, and a tap of a process that is about to quit blocks the Mac.
        guard !handingOver else { return }
        switch KeyTapAccess.action(trusted: trusted, listening: controller.keyTapRunning) {
        case .start: startListening()
        case .stop:
            controller.stopListening()
            menu.setError("Accessibility permission was removed: wm stopped listening for keys")
            Log.write(.warn, "Accessibility permission was removed: wm stopped listening for keys", source: "input", prefix: "wmd")
        // A tap that macOS disabled while the permission was away for a moment listens again.
        case .keep: if trusted { controller.input.tap.reenable() }
        }
    }

    /// The program of this daemon was replaced (an upgrade or a reinstall) or deleted. The taps go first, before anything that waits:
    /// they are active and run on this thread, and the Mac holds every key and click for them. Then the new build takes over.
    private func installChanged(_ change: InstallChange) {
        handingOver = true
        controller.stopListening()
        menu.setError("wm was updated: starting the new version")
        Log.write(.info, "the files of this daemon were \(change == .removed ? "removed" : "replaced"): handing over to the new build", source: "daemon", prefix: "wmd")
        handOver(before: Date().addingTimeInterval(60))
    }

    /// Runs `wm daemon stop` and `wm daemon start` of the new build, from a shell that outlives this process. A missing `wm` may be
    /// the moment between the two steps of an upgrade: it waits for it, and quits when it does not come.
    private func handOver(before deadline: Date) {
        let cli = successorCLI(
            bundlePath: Bundle.main.bundlePath, isAppBundle: Bundle.main.bundleURL.pathExtension == "app",
            executableDirectory: Bundle.main.executableURL?.deletingLastPathComponent().path)
        guard let cli, FileManager.default.isExecutableFile(atPath: cli) else {
            guard Date() < deadline else {
                Log.write(.warn, "no new wm to hand over to: quitting", source: "daemon", prefix: "wmd")
                NSApp.terminate(nil)
                return
            }
            Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.handOver(before: deadline) }
            }
            return
        }
        // `stop` makes this process quit; the shell goes on and `start` opens the new app.
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", "\"$0\" daemon stop; \"$0\" daemon start", cli]
        shell.standardInput = FileHandle.nullDevice
        shell.standardOutput = FileHandle.nullDevice
        shell.standardError = FileHandle.nullDevice
        do {
            try shell.run()
        } catch {
            Log.write(.error, "cannot start the new wm (\(cli)): \(error)", source: "daemon", prefix: "wmd")
            menu.setError("wm was updated: run `wm daemon stop`, then `wm daemon start`")
        }
    }

    private func startListening() {
        if !windowControlStarted {
            windowControlStarted = true
            startWindowControl()
        }
        guard controller.startListening() else {
            if !keyTapRefused { menu.setError("Cannot listen for keys: check Accessibility permission") }
            keyTapRefused = true
            return
        }
        keyTapRefused = false
        menu.setError(nil)
        manager.scheduleRefresh()
    }

    /// What runs once, with the first grant.
    private func startWindowControl() {
        // After sleep the keyboards may be set up again, and the CapsLock mapping with them.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.controller.keyboardsWoke()
                // The Mac may have shrunk or moved windows while it slept: look at them again.
                self?.manager.scheduleRefresh()
            }
        }
        controller.watchKeyboards()
        // Secure Event Input (a password field) hides the keys from wm: show a lock, and start the key state again when it changes.
        secureInput.onChange = { [weak self] holder in
            guard let self else { return }
            menu.setSecureInput(holder)
            controller.input.recoverFromSecureInput()
        }
        secureInput.start()
        manager.start()
    }
}

// `wmd --background` starts a detached copy of itself and returns at once, so a terminal can be closed afterwards.
if CommandLine.arguments.contains(where: { $0 == "--background" || $0 == "-d" }),
   ProcessInfo.processInfo.environment["WM_DETACHED"] == nil {
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = []
    child.environment = ProcessInfo.processInfo.environment.merging(["WM_DETACHED": "1"]) { $1 }
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = FileHandle.nullDevice
    child.standardError = FileHandle.nullDevice
    do {
        try child.run()
        print("wmd started in the background (pid \(child.processIdentifier))")
        exit(0)
    } catch {
        Log.write(.error, "cannot start in the background: \(error)", source: "daemon", prefix: "wmd")
        exit(1)
    }
}
// A detached copy outlives its terminal.
if ProcessInfo.processInfo.environment["WM_DETACHED"] != nil { signal(SIGHUP, SIG_IGN) }

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)

// A signal (Ctrl-C, `kill`) quits through AppKit, so the socket file is removed.
let signalSources = [SIGINT, SIGTERM].map { number -> any DispatchSourceSignal in
    signal(number, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
    source.setEventHandler { NSApplication.shared.terminate(nil) }
    source.resume()
    return source
}
withExtendedLifetime(signalSources) { application.run() }
