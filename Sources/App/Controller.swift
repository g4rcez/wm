import AppKit
import Cheatsheet
import Common
import Core
import Foundation
import Platform
import Scripting
import ServiceManagement

final class AppController: HostBridge, @unchecked Sendable {
    static let version = wmVersion
    /// The commit that this build is of (`nil` for a build outside an app).
    static let commit = buildCommit(infoPlist: Bundle.main.bundleURL.appendingPathComponent("Contents/Info.plist"))

    let manager: WindowManager
    let configURL: URL
    private let broadcaster = Broadcaster()
    private(set) var input: InputRouter!
    @MainActor var keyTapRunning = false
    /// Lets go of the taps when the main thread is stuck or the permission is gone: see `TapWatchdogRunner`.
    @MainActor private lazy var tapWatchdog = TapWatchdogRunner(tap: input.tap)
    private(set) var switcher: SwitcherController!
    @MainActor private var idleWatcher: IdleWatcher!
    @MainActor private let hudPanel = WorkspaceHUDPanel()
    /// Where each setting of the config that runs comes from, for the Settings window.
    @MainActor private(set) var provenance = ConfigProvenance()
    @MainActor var onShowSettings: ((String?) -> Void)?
    @MainActor var onConfigLoaded: (() -> Void)?
    /// The apps of the `launch` lists of the workspaces start once for each start of wm, with the first config.
    @MainActor private var launchedWorkspaceApps = false
    @MainActor private var wallpaper: WallpaperSwitcher!
    @MainActor private(set) var palette: PaletteController!
    @MainActor let cheatsheet = CheatsheetController()
    @MainActor private var pickerTarget: WindowID?
    @MainActor private lazy var picker: TemplatePicker = {
        let picker = TemplatePicker()
        picker.style = { [unowned self] in manager.settings.overlayStyle() }
        picker.onChoose = { [unowned self] template in
            if let template, template.isFrame, !manager.templates(of: pickerTarget).contains(template) { manager.remember(frame: template) }
            _ = run(["layout", "tile", TemplateGlyph.label(template)], target: pickerTarget)
        }
        return picker
    }()
    @MainActor private lazy var trackpad = TrackpadInput(
        deliver: { [unowned self] events in input.handleFinger(events) }, pinch: { [unowned self] pinch in input.handlePinch(pinch) })
    @MainActor private lazy var hints = HintController(colors: { [unowned self] in manager.settings.hints }, look: { [unowned self] in labelLook })
    @MainActor private lazy var scroller = ScrollController(colors: { [unowned self] in
        var hints = manager.settings.hints
        hints.area = manager.settings.scrollAreaColor
        return hints
    }, look: { [unowned self] in labelLook })
    @MainActor private lazy var jump = JumpController(
        colors: { [unowned self] in manager.settings.hints }, windows: { [unowned self] in manager.jumpWindows() },
        choose: { [unowned self] id, action in manager.jumpChoose(id, action) })
    @MainActor private lazy var card = CardController(manager: manager, run: { [unowned self] command, id in _ = run(command, target: id) })
    @MainActor private lazy var selector = SelectController(
        colors: { [unowned self] in manager.settings.hints }, keys: { [unowned self] in manager.settings.select },
        look: { [unowned self] in labelLook }, display: { [unowned self] in manager.focusedMonitor.map { ($0.id, $0.frame) } },
        notify: { [unowned self] text in onNotify(text, 2) })
    @MainActor private var labelLook: LabelLook {
        LabelLook(settings: manager.settings.prefix.label, style: manager.settings.overlayStyle())
    }
    @MainActor private lazy var expander = ExpandController(manager: manager, call: { [unowned self] function, call in
        try await withCheckedThrowingContinuation { continuation in
            host.expand(function: function, call) { continuation.resume(with: $0) }
        }
    }, notify: { [unowned self] text in onNotify(text, 3) })
    private let menuReader = MenuReader()
    @MainActor private lazy var menuPopup = MenuPopup()
    private lazy var host = LuaHost(bridge: self)
    @MainActor private var systemEvents: SystemEvents?
    @MainActor private var volume: VolumeWatcher?
    @MainActor private lazy var themePicker: ThemePickerPanel = {
        let picker = ThemePickerPanel()
        // The reload waits for the Lua thread, which may wait for the main thread.
        picker.onApply = { [unowned self] name in Task.detached { _ = self.setTheme(name) } }
        return picker
    }()
    private lazy var themeFiles = ThemeFiles(
        folder: StateStore.url.deletingLastPathComponent().appendingPathComponent("themes"),
        run: { [unowned self] in runShell($0) },
        problem: { [unowned self] message in
            Log.write(.error, message, source: "config")
            Task { @MainActor in onNotify(message, 4) }
        })
    @MainActor private lazy var calendarPanel = CalendarPanel()
    @MainActor private lazy var sidebar = SidebarController(manager: manager, bar: bar)
    @MainActor lazy var nativeMenu: NativeMenu = {
        let menu = NativeMenu()
        menu.passThrough = { [unowned self] in bar.passThrough($0) }
        bar.holdsPictures = { [unowned menu] in menu.isMoving }
        return menu
    }()
    @MainActor private lazy var bar = BarController { [unowned self] generation, key, event, detail in
        let payload: [String: LuaValue] = switch detail {
        case .click(let button, let frame): [
            "button": .string(button), "x": .number(frame.minX), "y": .number(frame.minY),
            "w": .number(frame.width), "h": .number(frame.height),
        ]
        case .scroll(let delta): ["delta": .number(Double(delta))]
        case .hover(let inside): ["inside": .bool(inside)]
        case .drop(let data, let after): ["data": .string(data), "after": .bool(after)]
        case .change(let value): ["value": .number(Double(value))]
        }
        if case .click = detail {
            // When the button came up, for the timing of a menu in the log.
            let age = NSApp.currentEvent.map { ProcessInfo.processInfo.systemUptime - $0.timestamp } ?? 0
            nativeMenu.clickedAt = Date().addingTimeInterval(-age)
        }
        host.barEvent(generation: generation, key: key, name: event.rawValue, payload: payload)
    }
    private var server: SocketServer?
    @MainActor var onConfigError: (String?) -> Void = { _ in }
    @MainActor var trayVisible: () -> Bool = { false }
    @MainActor var trayDebug: () -> String = { "" }
    @MainActor var onNotify: (String, TimeInterval) -> Void = { _, _ in }
    @MainActor var onShowDoctor: () -> Void = {}
    @MainActor var showOwnMenu: () -> Void = {}
    @MainActor private(set) var bindRecords: [BindRecord] = []

    @MainActor init(manager: WindowManager, configURL: URL) {
        self.manager = manager
        self.configURL = configURL
        input = InputRouter(
            manager: manager,
            run: { [unowned self] command in
                let words = splitCommand(command)
                let answer = run(words)
                if words.first == "window", ["remember", "forget"].contains(words.dropFirst().first) {
                    notifyOutcome(of: answer)
                }
            },
            call: { [unowned self] id in host.call(function: id) }
        )
        switcher = SwitcherController(manager: manager)
        input.switcher = switcher
        palette = PaletteController(
            manager: manager, reader: menuReader,
            cachedImage: { [unowned switcher = switcher!] id in switcher.cachedImage(id) },
            run: { [unowned self] words in run(words) },
            notify: { [unowned self] text in onNotify(text, 3) })
        input.palette = palette
        manager.privacy.onActive = { [unowned self] on in input.tap.setRedirecting(on) }
        input.tap.onRedirect = { [unowned manager] point, kind in manager.privacy.redirect(point, kind) }
        manager.privacy.onProblem = { [unowned self] text in onNotify(text, 8) }
        input.cheatsheet = cheatsheet
        input.picker = picker
        input.hints = hints
        input.scroller = scroller
        input.jump = jump
        input.selector = selector
        input.card = card
        input.expander = expander
        switcher.chordFlags = { [unowned input = input!] in input.currentFlags }
        idleWatcher = IdleWatcher(emit: { [manager] name, payload in manager.events.emit(name, payload) }, isPaused: { [manager] in manager.isPaused })
        wallpaper = WallpaperSwitcher()
        // The main thread never waits here: Lua may be waiting for it (`onMain`).
        manager.runLayout = { [unowned self] function, request, done in
            host.layout(function: function, request) { answer in
                DispatchQueue.main.async { MainActor.assumeIsolated { done(answer) } }
            }
        }
        manager.onLayoutProblem = { [unowned self] message in
            logError(message)
            notifyConfig(title: "wm: layout error", body: message)
        }
        manager.onWorkspacesShown = { [unowned self] shown in wallpaper.update(shown: shown) }
        manager.runOnEmpty = { [unowned self] request in
            guard let pid = runShell(request.command) else { return }
            if let options = request.options { manager.expectWindow(from: pid, options: options) }
        }
        systemEvents = SystemEvents(emit: { [manager] name, payload in manager.events.emit(name, payload) })
        volume = VolumeWatcher { [manager] state in manager.events.emit("volume_changed", Self.payload(state)) }
        manager.roomForWindows = { [unowned self] display in sidebar.room(of: display, in: bar.room(of: display)) }
        bar.onRoomChange = { [unowned self] in
            manager.scheduleRefresh()
            sidebar.redraw()
        }
        manager.runRuleCommand = { [unowned self] command, window in _ = run(command, target: window) }
        hudPanel.onAction = { [unowned self] icon, action in saveHUDRule(icon, action) }
        manager.events.add { [unowned self] name, payload in
            hudEvent(name, payload)
        }
        manager.events.add { [unowned self] name, payload in
            host.fire(event: name, payload: payload)
            broadcaster.send(event: name, json: LuaValue.table(payload.merging(["event": .string(name)]) { $1 }).json)
        }
    }

    /// The card of the `hud` setting shows when a monitor changes workspace, and goes when the setting is turned off.
    @MainActor private func hudEvent(_ name: String, _ payload: [String: LuaValue]) {
        switch name {
        case "workspace_changed":
            guard manager.settings.hud.enabled, !manager.isUserPaused, case .string(let workspace)? = payload["workspace"],
                  case .number(let monitor)? = payload["monitor"],
                  let shown = manager.hudContent(workspace: workspace, monitor: UInt32(monitor)) else { return }
            hudPanel.show(shown.content, settings: manager.settings.hud, style: manager.settings.overlayStyle(), on: shown.area)
        case "config_reloaded", "tiling_paused":
            if !manager.settings.hud.enabled || manager.isUserPaused { hudPanel.hide() }
        default: break
        }
    }

    /// A choice in the menu of an icon of the card: a rule for the app, saved in settings.toml (`wm rules add`).
    @MainActor private func saveHUDRule(_ icon: HUDIcon, _ action: HUDAction) {
        let words: [String]
        switch action {
        case .float: words = ["--app", icon.bundleID, "--float"]
        case .tile: words = ["--app", icon.bundleID, "--tile"]
        case .alwaysOpen(let workspace): words = ["--app", icon.bundleID, "--workspace", workspace]
        }
        let url = settingsURL(for: configURL)
        do {
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? settingsFileHeader
            let result = try SettingsCommands.addRule(text, entries: SettingsCommands.ruleEntries(words))
            try writeSettings(result.text, to: url)
            let what: String
            switch action {
            case .float: what = "floats"
            case .tile: what = "tiles"
            case .alwaysOpen(let workspace): what = "opens on workspace \(workspace)"
            }
            onNotify("\(icon.name) \(what) from now on (rule \(result.number) of settings.toml)", 3)
        } catch let error as ConfigError {
            onNotify("cannot save the rule: \(error.message)", 4)
        } catch {
            onNotify("cannot save the rule: \(error.localizedDescription)", 4)
        }
    }

    @MainActor private func notifyOutcome(of answer: ServerAnswer) {
        let failed = answer.exitCode != 0
        let line = (failed ? answer.stderr : answer.stdout).split(separator: "\n").first.map(String.init) ?? ""
        let message = line.replacingOccurrences(of: "wm: error: ", with: "")
        if !message.isEmpty { onNotify(failed ? "wm: \(message)" : message, failed ? 4 : 2) }
    }

    @MainActor func startServer() throws {
        server = try SocketServer(subscriber: { [broadcaster, unowned self] descriptor, words in
            guard case .success(let subscription) = Subscription.parse(words) else {
                close(descriptor)
                return
            }
            broadcaster.add(descriptor, subscription, snapshot: subscription.snapshot ? snapshotJSON() : nil)
        }) { [unowned self] request in
            run(request)
        }
    }

    private func snapshotJSON() -> String {
        let overview = run(ClientRequest(args: ["list", "--json"])).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let mode = onMain { manager.mode }
        return #"{"event":"snapshot","mode":\#(LuaValue.string(mode).json),"state":\#(overview.isEmpty ? "null" : overview)}"#
    }

    @MainActor func stopServer() {
        server?.stop()
        manager.saveState()
        manager.endLayers()
        manager.restoreAll()
        wallpaper.restore()
    }

    func run(_ request: ClientRequest) -> ServerAnswer {
        let (args, verbose) = stripVerbose(request.args)
        if let id = request.windowId, onMain({ manager.windows[id] == nil }) {
            return fail("no window with id \(id)", 1, hint: "see `wm list windows` for ids")
        }
        var target = request.windowId
        if let selector = request.windowSelector {
            guard let id = onMain({ manager.window(matching: selector) }) else {
                return fail("no window matches '\(selector)'", 1, hint: "see `wm list windows`")
            }
            target = id
        }
        if args.first == "choose", let lines = request.lines { return choose(lines, Array(args.dropFirst())) }
        var answer = run(args, target: target)
        if verbose, answer.exitCode == 0 { answer.stdout += onMain { stateLine() } }
        return answer
    }

    /// The menus of the app of `target`, or with `apple` the Apple menu, at the pointer.
    @MainActor private func showMenu(of target: WindowID?, apple: Bool = false) -> ServerAnswer {
        let pid: pid_t
        if apple, let owner = NSWorkspace.shared.menuBarOwningApplication {
            pid = owner.processIdentifier
        } else if let id = target ?? manager.focused, let managed = manager.windows[id] {
            pid = managed.info.pid
        } else if let front = NSWorkspace.shared.frontmostApplication {
            pid = front.processIdentifier
        } else {
            return fail("there is no app to show the menus of")
        }
        let reader = menuReader
        Task { @MainActor in
            guard let tree = await apple ? reader.readApple(pid: pid) : reader.read(pid: pid) else {
                onNotify("This app has no menus that wm can read", 2)
                return
            }
            runOutsideMainQueue { [self] in
                menuPopup.show(tree) { token in
                    NSRunningApplication(processIdentifier: pid)?.activate()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { reader.press(token: token) }
                }
            }
        }
        return ok()
    }

    @MainActor private func updateTrackpad(_ settings: TrackpadSettings) {
        trackpad.stop()
        guard settings.enabled else { return }
        guard !trackpad.start() else { return }
        let message = "trackpad gestures need MultitouchSupport and a trackpad"
        if settings.warnsWhenMissing { onNotify("wm: \(message)", 3) } else { Log.write(.info, message, source: "trackpad") }
    }

    @MainActor private func stateLine() -> String {
        let workspace = manager.focusedWorkspace
        var parts = ["workspace \(workspace?.name ?? "-") (\(workspace?.kind.rawValue ?? "-"))"]
        if let id = manager.focused, let window = manager.windows[id] { parts.append("focus \(id) \(window.info.appName)") }
        parts.append("\(manager.windows.count) windows")
        return parts.joined(separator: " · ") + "\n"
    }

    /// What changes windows, layouts and workspaces: while wm is paused, it answers that it is paused instead of changing a state that
    /// nothing shows.
    private static let stopsWhilePaused: Set<String> = [
        "focus", "move", "swap", "resize", "window", "group", "workspace", "workspaces", "layout", "switcher", "overview", "palette",
        "hints", "scroll", "select", "jump", "zen", "pointer", "app",
    ]

    func run(_ args: [String], target: WindowID? = nil) -> ServerAnswer {
        if let first = args.first, Self.stopsWhilePaused.contains(first), onMain({ manager.isUserPaused }) {
            // `workspaces list|assign|launch|clear` and `window` queries do not touch the windows; the CLI handles the first itself.
            return fail("wm is paused", 1, hint: "`wm resume` starts tiling again")
        }
        switch args.first {
        case "settings":
            let pages = SettingsPage.allCases.map(\.rawValue)
            guard args.count <= 2, args.dropFirst().first.map({ SettingsPage(name: $0) != nil }) ?? true else {
                return fail("settings takes one of the pages", 2, usage: "settings", hint: "pages: " + pages.joined(separator: ", "))
            }
            return onMain { onShowSettings?(args.dropFirst().first); return ok() }
        case "pause", "resume": return onMain { pauseCommand(args) }
        case "window" where args.dropFirst().first == "send-tab": return sendTab(Array(args.dropFirst(2)), target: target)
        case "window" where args.dropFirst().first == "card":
            let parsed = parseToggleArguments(Array(args.dropFirst(2)))
            guard parsed.isValid, parsed.flags.isEmpty else { return fail("window card takes open, close or toggle", 2, usage: "window card") }
            let mode = parsed.mode?.rawValue ?? "toggle"
            return onMain {
                if mode != "close" { hints.close(); scroller.close(); jump.close(); selector.close() }
                return card.command(mode).map { fail($0) } ?? ok()
            }
        case "version": return ok(versionLine(commit: Self.commit) + " (Lua 5.4)\n")
        case "noop": return ok()
        case "bar": return barCommand(Array(args.dropFirst()))
        case "volume": return volumeCommand(Array(args.dropFirst()))
        case "theme": return themeCommand(Array(args.dropFirst()))
        case "calendar": return calendarCommand(Array(args.dropFirst()))
        case "doctor":
            if args.count > 1 {
                guard args.dropFirst() == ["show"] else { return fail("doctor takes show", 2, usage: "doctor show") }
                return onMain { onShowDoctor(); return ok() }
            }
            return onMain {
                var facts = DoctorFacts(
                    accessibility: AXIsProcessTrusted(), keyTap: keyTapRunning, screenRecording: CGPreflightScreenCaptureAccess(),
                    loginItemWanted: manager.settings.startAtLogin, loginItemEnabled: SMAppService.mainApp.status == .enabled,
                    isAppBundle: Bundle.main.bundleURL.pathExtension == "app", onboarded: Onboarding.isDone(),
                    native: manager.nativeFacts(), secureInput: SecureInput.state(),
                    keyLevelRefused: input.tap.wantedLevel != input.tap.level, menuBarShown: trayVisible())
                facts.hiddenMenuIcons = MenuExtras.list().filter { $0.window == nil }.map { $0.appName.isEmpty ? $0.name : $0.appName }
                if let conflicts = swipeConflicts() {
                    facts.takenGestures = conflicts.user
                    facts.takenSwipes = conflicts.builtIn
                }
                return (try? JSONEncoder().encode(facts)).map { ok(String(decoding: $0, as: UTF8.self)) } ?? fail("cannot encode the facts")
            }
        case "switcher":
            return onMain {
                switcher.command(Array(args.dropFirst()), preselect: target).map { fail($0, 1, usage: "switcher") } ?? ok()
            }
        case "overview":
            let mode = args.dropFirst().first
            guard mode == nil || ["open", "close", "toggle", "spread"].contains(mode) else {
                return fail("overview takes open, close, toggle or spread", 2, usage: "overview")
            }
            if mode == "spread" { return onMain { switcher.spread().map { fail($0) } ?? ok() } }
            return onMain { switcher.overview(mode: mode ?? "toggle").map { fail($0) } ?? ok() }
        case "sidebar":
            let parsed = parseToggleArguments(Array(args.dropFirst()))
            if let bad = unknownOption(parsed.flags, allowed: [], usage: "sidebar") { return bad }
            guard parsed.isValid else { return fail("sidebar takes open, close or toggle", 2, usage: "sidebar") }
            return onMain { sidebar.toggle(parsed.mode ?? .toggle); return ok() }
        case "hints", "scroll":
            let isHints = args[0] == "hints"
            let (scope, parsed) = isHints
                ? parseHintsArguments(Array(args.dropFirst()))
                : (HintScope.all, parseToggleArguments(Array(args.dropFirst())))
            let flags = parsed.flags
            if let bad = unknownOption(flags, allowed: isHints ? ["--wait"] : [], usage: args[0]) { return bad }
            guard parsed.isValid else {
                return fail(isHints ? "hints takes all or window, and open, close or toggle" : "scroll takes open, close or toggle", 2, usage: args[0])
            }
            let mode = parsed.mode?.rawValue
            return onMain {
                if mode != "close" { selector.close(); jump.close() }
                let error: String?
                if args[0] == "hints" {
                    if mode != "close" { scroller.close() }
                    error = hints.command(mode ?? "toggle", wait: flags.contains("--wait"), scope: scope)
                } else {
                    if mode != "close" { hints.close() }
                    error = scroller.command(mode ?? "toggle")
                }
                return error.map { fail($0) } ?? ok()
            }
        case "jump":
            let parsed = parseToggleArguments(Array(args.dropFirst()))
            let flags = parsed.flags
            if let bad = unknownOption(flags, allowed: ["--swap", "--close"], usage: "jump") { return bad }
            guard parsed.isValid else { return fail("jump takes open, close or toggle", 2, usage: "jump") }
            let mode = parsed.mode?.rawValue
            guard flags.count < 2 else { return fail("jump takes --swap or --close, not both", 2, usage: "jump") }
            let action: JumpAction = flags.contains("--swap") ? .swap : flags.contains("--close") ? .close : .focus
            return onMain {
                if mode != "close" { hints.close(); scroller.close(); selector.close() }
                return jump.command(mode ?? "toggle", action: action).map { fail($0) } ?? ok()
            }
        case "select":
            let mode = args.dropFirst().first
            guard args.count <= 2, mode == nil || ["open", "close", "toggle"].contains(mode) else {
                return fail("select takes open, close or toggle", 2, usage: "select")
            }
            return onMain {
                if mode != "close" {
                    hints.close()
                    scroller.close()
                    jump.close()
                }
                return selector.command(mode ?? "toggle").map { fail($0) } ?? ok()
            }
        case "menu":
            let words = Array(args.dropFirst())
            guard words.isEmpty || words == ["apple"] || words == ["wm"] else { return fail("menu takes apple, wm or nothing", 2, usage: "menu") }
            return onMain {
                guard words == ["wm"] else { return showMenu(of: target, apple: words == ["apple"]) }
                // The menu holds the main thread until it closes, so the command answers first.
                runOutsideMainQueue { [self] in showOwnMenu() }
                return ok()
            }
        case "palette":
            return onMain { palette.command(Array(args.dropFirst())).map { fail($0, 2, usage: "palette") } ?? ok() }
        case "layout" where args == ["layout", "tile"]:
            return onMain {
                guard let monitor = manager.focusedMonitor else { return fail("there is no monitor") }
                let id = target ?? manager.focused
                pickerTarget = id
                picker.show(on: monitor.workArea, templates: manager.templates(of: id), current: manager.template(of: id), allowsGrid: manager.layoutKind(of: id) == .tiling)
                return ok()
            }
        case "expand":
            return onMain { expandCommand(Array(args.dropFirst())) }
        case "cheatsheet":
            return cheatsheetCommand(Array(args.dropFirst()))
        case "list" where args.dropFirst().first == "binds":
            return onMain { listBinds(Set(args.filter { $0.hasPrefix("--") })) }
        case "daemon": return daemon(Array(args.dropFirst()))
        case "subscribe":
            if case .failure(let error) = Subscription.parse(Array(args.dropFirst())) {
                return fail(error.message, 2, usage: "subscribe", hint: "events: " + subscribableEvents.joined(separator: ", "))
            }
            return ok()
        case "choose": return fail("choose only works from the command line", 1, hint: "run `ls | wm choose` in a terminal or a script")
        case "pick":
            return pick(Array(args.dropFirst()))
        case "exec":
            let text = args.dropFirst().joined(separator: " ")
            let parsed: ExecRequest
            // Only a layout needs the main thread, which can be busy.
            let layouts = text.contains("--layout") ? onMain { manager.settings.scriptLayouts } : [:]
            do { parsed = try parseExecRule(text, scripts: layouts.keys) } catch let error as ConfigError { return fail(error.message, 2, usage: "exec") } catch { return fail("\(error)") }
            guard !parsed.command.isEmpty else { return fail("exec needs a shell command", 2, usage: "exec") }
            let pid = runShell(parsed.command, window: target)
            if let options = parsed.options, let pid { onMain { manager.expectWindow(from: pid, options: options) } }
            return ok()
        case "batch":
            return batch(args.dropFirst().joined(separator: " "), target: target)
        case "set":
            return onMain { setSetting(Array(args.dropFirst())) }
        case "animations":
            return onMain { animationsCommand(Array(args.dropFirst())) }
        case "notify":
            return onMain { notify(Array(args.dropFirst())) }
        case "key":
            return onMain { sendKey(Array(args.dropFirst()), target: target) }
        case "mode":
            guard let name = args.dropFirst().first else { return fail("mode needs a name", 2, usage: "mode") }
            if name == "back" { return onMain { _ = manager.modeBack(); return ok() } }
            return onMain {
                manager.setMode(name) ? ok() : fail("no mode '\(name)'", 1, hint: "modes: " + manager.modeNames.sorted().joined(separator: ", "))
            }
        case nil:
            return fail("missing command", 2, hint: "run `wm help` to see the commands")
        default:
            return onMain { manager.execute(args, target: target) }
        }
    }

    /// Waits, off the main thread, until the user chose one of `lines` or closed the palette.
    private func choose(_ lines: [String], _ rest: [String]) -> ServerAnswer {
        var prompt = "Choose…"
        for word in rest {
            guard word.hasPrefix("--prompt=") else { return fail("choose takes --prompt=<text>", 2, usage: "choose") }
            prompt = String(word.dropFirst("--prompt=".count))
        }
        let chosen = Slot<String>()
        let closed = DispatchSemaphore(value: 0)
        onMain {
            palette.choose(lines, prompt: prompt) { line in
                chosen.value = line
                closed.signal()
            }
        }
        closed.wait()
        return chosen.value.map { ok($0 + "\n") } ?? ServerAnswer(exitCode: 1)
    }

    private func pick(_ rest: [String]) -> ServerAnswer {
        if let bad = unknownOption(Set(rest.filter { $0.hasPrefix("--") }), allowed: ["--json"], usage: "pick") { return bad }
        if rest.contains(where: { !$0.hasPrefix("--") }) { return fail("pick takes no arguments", 2, usage: "pick") }
        if Thread.isMainThread { return fail("pick only works from the command line", 1, hint: "run `wm pick` in a terminal") }

        let click = Slot<CGPoint>()
        let clicked = DispatchSemaphore(value: 0)
        let armed = onMain {
            let armed = input.beginPick { point in
                click.value = point
                clicked.signal()
            }
            if armed { onNotify("Click a window · Esc cancels", 2) }
            return armed
        }
        guard armed else { return fail("another `wm pick` is waiting for a click") }
        let finished = clicked.wait(timeout: .now() + 30) == .success
        let point = onMain {
            input.endPick()
            return click.value
        }
        guard let point else { return fail(finished ? "pick cancelled" : "no click within 30 seconds") }
        guard let hit = WindowList.frontmost(at: point) else { return fail("there is no window at the click") }

        let unmanaged = Slot<WindowInfo>()
        if onMain({ manager.windows[hit.id] == nil }) {
            let read = DispatchSemaphore(value: 0)
            Task { @MainActor in
                unmanaged.value = await manager.readWindow(hit.id, pid: hit.pid)
                read.signal()
            }
            read.wait()
        }
        return onMain {
            guard let picked = manager.pickedWindow(hit.id, unmanaged: unmanaged.value) else {
                return fail("wm cannot read this window", 1, hint: "it belongs to an app that wm does not watch (pid \(hit.pid))")
            }
            return ok(rest.contains("--json") ? manager.pickValue(picked).json + "\n" : renderPick(picked))
        }
    }

    private func cheatsheetCommand(_ words: [String]) -> ServerAnswer {
        guard words.count <= 1, words.first.map({ ["tui", "gui"].contains($0) }) ?? true else {
            return fail("expected tui or gui", 2, usage: "cheatsheet")
        }
        if words.first == "tui" {
            return fail("the terminal sheet is drawn by `wm` in a terminal", 2, usage: "cheatsheet", hint: "run `wm cheatsheet tui` in a terminal")
        }
        return onMain {
            cheatsheet.toggle(binds: listedBinds().map(CheatBind.init), mode: manager.mode, style: manager.settings.overlayStyle())
            return ok()
        }
    }

    /// `expand`, `expand on|off|toggle`, `expand list [--json]`, `expand search` and `expand run <trigger>`.
    @MainActor private func expandCommand(_ words: [String]) -> ServerAnswer {
        switch words.first {
        case nil: return ok(expander.status())
        case "on" where words.count == 1, "off" where words.count == 1, "toggle" where words.count == 1:
            let isOn = words[0] == "toggle" ? !manager.settings.expand.options.enabled : words[0] == "on"
            let answer = setSetting(["expand.enabled", String(isOn)])
            return answer.exitCode == 0 ? ok("text expansion is \(isOn ? "on" : "off")\n") : answer
        case "list":
            if let bad = unknownOption(Set(words.dropFirst()), allowed: ["--json"], usage: "expand list") { return bad }
            return ok(expander.summary(json: words.contains("--json")))
        case "search" where words.count == 1: return expander.search().map { fail($0) } ?? ok()
        case "run" where words.count == 2: return expander.run(trigger: words[1]).map { fail($0) } ?? ok()
        case "run": return fail("expand run needs a trigger", 2, usage: "expand run", hint: "put it in quotes in a shell: wm expand run ';date'")
        default: return fail("expand takes on, off, toggle, list, search or run", 2, usage: "expand")
        }
    }

    /// The binds as they work now: a swipe that macOS uses says that it is off.
    @MainActor private func listedBinds() -> [BindRecord] {
        let off = Set(takenGestures().map(\.label))
        return bindRecords.map { record in
            guard record.mode == "gesture", off.contains(record.keys) else { return record }
            var copy = record
            copy.options.description = [record.options.description, "(off: macOS uses this swipe)"].compactMap { $0 }.joined(separator: " ")
            return copy
        }
    }

    @MainActor private func takenGestures() -> [Gesture] {
        guard manager.settings.trackpad.enabled else { return [] }
        let system = SystemSwipes.current()
        return input.gestures.filter { system.takes($0) }
    }

    /// The gestures of the config and the swipes of wm itself that macOS uses, for `wm doctor`. `nil` with the trackpad off.
    @MainActor private func swipeConflicts() -> (user: [String], builtIn: [String])? {
        let pad = manager.settings.trackpad
        guard pad.enabled else { return nil }
        let taken = takenGestures()
        var builtIn = taken.filter(\.isBuiltIn).map(\.label)
        let scrolls = manager.settings.layout == .scrolling || manager.workspaceLayouts.values.contains(.scrolling)
            || manager.workspaces.values.contains { $0.kind == .scrolling }
        if scrolls, SystemSwipes.current().takes(fingers: pad.scrollFingers, horizontal: true) {
            builtIn.append("\(pad.scrollFingers)-finger strip scroll")
        }
        return (taken.filter { !$0.isBuiltIn }.map(\.label), builtIn)
    }

    @MainActor private func listBinds(_ flags: Set<String>) -> ServerAnswer {
        if let bad = unknownOption(flags, allowed: ["--json"], usage: "list") { return bad }
        func when(_ trigger: BindTrigger) -> String { trigger == .longPress ? "long press" : trigger.rawValue }
        if flags.contains("--json") {
            return ok(LuaValue.array(listedBinds().map { record in
                .table([
                    "mode": .string(record.mode), "keys": .string(record.keys), "trigger": .string(record.trigger.rawValue),
                    "command": .string(record.action), "description": record.options.description.map { .string($0) } ?? .nil,
                    "repeating": record.options.repeating.map { .bool($0) } ?? .nil, "universal": .bool(record.options.universal),
                    "hidden": .bool(record.options.hidden),
                ])
            }).json + "\n")
        }
        return ok(renderTable(["mode", "keys", "when", "command", "description"], listedBinds().map {
            [$0.mode, $0.keys, when($0.trigger), truncated($0.action, to: 40), $0.options.description ?? ""]
        }))
    }

    private func daemon(_ words: [String]) -> ServerAnswer {
        let flags = Set(words.filter { $0.hasPrefix("--") })
        switch words.first(where: { !$0.hasPrefix("--") }) {
        case "status":
            if let bad = unknownOption(flags, allowed: ["--json"], usage: "daemon status") { return bad }
            return onMain { status(json: flags.contains("--json")) }
        case "reload":
            if let bad = unknownOption(flags, allowed: [], usage: "daemon reload") { return bad }
            return reloadFromAnyThread()
        case "stop":
            if let bad = unknownOption(flags, allowed: [], usage: "daemon stop") { return bad }
            DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
            return ok()
        case "start":
            return ok("wm is already running\n")
        default:
            return fail("daemon needs start, stop, status or reload", 2, usage: "daemon")
        }
    }

    @MainActor private func status(json: Bool) -> ServerAnswer {
        let workspace = manager.focusedWorkspace
        let debug = ProcessInfo.processInfo.environment["WM_DEBUG"] != nil
        if json {
            return ok(LuaValue.table([
                "running": .bool(true), "version": .string(Self.version), "commit": .string(Self.commit ?? ""),
                "bundle": .string(Bundle.main.bundleURL.path),
                "workspace": .string(workspace?.name ?? ""), "layout": .string(workspace?.kind.rawValue ?? ""),
                "mode": .string(manager.mode), "windows": .number(Double(manager.windows.count)),
                "monitors": .number(Double(manager.monitors.count)), "menu_bar_visible": .bool(trayVisible()),
            ]).json + "\n")
        }
        var rows = [
            ["workspace", workspace.map { "\($0.name) (\($0.kind.rawValue))" } ?? "-"],
            ["mode", manager.mode],
            ["windows", String(manager.windows.count)],
            ["monitors", String(manager.monitors.count)],
            ["menu bar", trayVisible() ? "shown" : "hidden by macOS: allow wm in System Settings > Menu Bar"],
        ]
        if let commit = Self.commit { rows.insert(["commit", commit], at: 0) }
        if debug { rows += [["tray", trayDebug()], ["animation", manager.animationSummary]] }
        let width = rows.map { $0[0].count }.max() ?? 0
        return ok((["wm \(Self.version) is running"] + rows.map { "  " + $0[0].padding(toLength: width, withPad: " ", startingAt: 0) + "  " + $0[1] }).joined(separator: "\n") + "\n")
    }

    private func onMain<T: Sendable>(_ body: @MainActor () -> T) -> T {
        if Thread.isMainThread { return MainActor.assumeIsolated(body) }
        return DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
    }

    private func batch(_ text: String, target: WindowID?) -> ServerAnswer {
        let commands = splitBatch(text)
        guard !commands.isEmpty else { return fail("batch needs commands separated by ;", 2, usage: "batch") }
        var output = ""
        // The whole batch is one step for `layout undo`.
        onMain { manager.beginLayoutChange() }
        defer { onMain { manager.endLayoutChange() } }
        for command in commands {
            let words = splitCommand(command)
            guard words.first != "batch" else { return fail("a batch cannot contain a batch", 2, usage: "batch") }
            var answer = run(words, target: target)
            output += answer.stdout
            if answer.exitCode != 0 {
                answer.stdout = output
                answer.stderr += "hint: the batch stopped at `\(command)`\n"
                return answer
            }
        }
        return ok(output)
    }

    /// What a task on the main actor gives to the thread that waits for it.
    private final class Handoff<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Value?
        func set(_ value: Value) { lock.withLock { stored = value } }
        var value: Value? { lock.withLock { stored } }
    }

    /// `window send-tab workspace <name> [--follow]`: presses "Move Tab to New Window" in the menus of the app of the window, and
    /// sends the window that this opens to the workspace. A window with no tab to move goes whole, as `window send workspace` does.
    private func sendTab(_ words: [String], target: WindowID?) -> ServerAnswer {
        let usage = "window send-tab"
        let flags = Set(words.filter { $0.hasPrefix("--") })
        let rest = words.filter { !$0.hasPrefix("--") }
        if let bad = flags.subtracting(["--follow"]).sorted().first { return fail("unknown option \(bad)", 2, usage: usage) }
        guard rest.count == 2, rest[0] == "workspace" else { return fail("window send-tab needs `workspace <name>`", 2, usage: usage) }
        let follow = flags.contains("--follow")
        let resolved: (id: WindowID, pid: pid_t, name: String, problem: String?)? = onMain {
            guard let id = target ?? manager.focused, let managed = manager.windows[id] else { return nil }
            let name = manager.resolveWorkspaceName(rest[1])
            return (id, managed.info.pid, name, manager.workspaceProblem(for: name))
        }
        guard let resolved else { return fail("there is no focused window") }
        if let problem = resolved.problem { return fail(problem) }

        // The menus are read off the main thread, and the command waits for them: its answer says what was done.
        let handoff = Handoff<MenuNode?>()
        let done = DispatchSemaphore(value: 0)
        let reader = menuReader
        Task { @MainActor in
            handoff.set(await reader.read(pid: resolved.pid))
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
        guard let item = handoff.value.flatMap({ $0 })?.firstItem(titled: moveTabMenuTitles), let token = item.token else {
            let whole = run(["window", "send", "workspace", resolved.name] + (follow ? [] : ["--stay"]), target: resolved.id)
            guard whole.exitCode == 0 else { return whole }
            return ok("no tab to move: sent the whole window to workspace \(resolved.name)\n")
        }
        // One new window opens in this app: it goes to the workspace, and takes the focus only with --follow.
        onMain {
            manager.expectWindow(
                from: resolved.pid, options: ExecOptions(rule: WindowRule(workspace: resolved.name, focus: follow, stop: true), timeout: 5))
            NSRunningApplication(processIdentifier: resolved.pid)?.activate()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { reader.press(token: token) }
        }
        return ok("sent the tab to workspace \(resolved.name)\n")
    }

    /// `pause [toggle]` and `resume`: stop tiling and bring the hidden windows back, or start again.
    @MainActor private func pauseCommand(_ args: [String]) -> ServerAnswer {
        let usage = args.first == "resume" ? "resume" : "pause"
        let words = Array(args.dropFirst())
        if args.first == "resume" {
            guard words.isEmpty else { return fail("resume takes no argument", 2, usage: usage) }
            return ok(manager.resumeTiling() ? "resumed\n" : "wm was not paused\n")
        }
        switch words.first {
        case nil:
            return ok(manager.pauseTiling() ? "paused\n" : "wm was paused already\n")
        case "toggle" where words.count == 1:
            if manager.isUserPaused {
                manager.resumeTiling()
                return ok("resumed\n")
            }
            manager.pauseTiling()
            return ok("paused\n")
        default:
            return fail("pause takes toggle, or nothing", 2, usage: usage)
        }
    }

    @MainActor private func setSetting(_ words: [String]) -> ServerAnswer {
        guard words.count >= 2 else { return fail("set needs a setting and a value", 2, usage: "set") }
        var next = manager.settings
        do {
            try applyRuntimeSetting(path: words[0], value: words.dropFirst().joined(separator: " "), to: &next)
        } catch let error as ConfigError {
            return fail(error.message, 2, usage: "set")
        } catch {
            return fail("\(error)")
        }
        manager.apply(settings: next, rules: manager.rules, workspaceLayouts: manager.workspaceLayouts, workspaceRules: manager.workspaceRules)
        palette.clipboard.configure(enabled: next.palette.clipboardHistory)
        themeFiles.update(next.themeFiles, theme: StateStore.theme)
        expander.configure()
        input.tap.setPointerTracking(next.focusFollowsMouse.enabled)
        bar.configure(enabled: next.bar.enabled, hideNative: next.menuBar.hideNative)
        sidebar.configure()
        updateTrackpad(next.trackpad)
        return ok()
    }

    /// `animations [on|off] [windows|workspaces|special|overlays] [--json]`: shows every animation and whether it runs, or switches
    /// one kind (or all of them) until the next reload.
    @MainActor private func animationsCommand(_ args: [String]) -> ServerAnswer {
        let usage = "animations"
        let flags = Set(args.filter { $0.hasPrefix("--") })
        if let bad = unknownOption(flags, allowed: ["--json"], usage: usage) { return bad }
        let words = args.filter { !$0.hasPrefix("--") }
        if let word = words.first {
            guard ["on", "off"].contains(word), words.count <= 2 else {
                return fail("animations takes on or off, and a kind", 2, usage: usage, hint: "kinds: " + AnimationStatus.kinds.joined(separator: ", "))
            }
            var path = "animations.enabled"
            if words.count == 2 {
                guard AnimationStatus.kinds.contains(words[1]) else {
                    return fail("unknown animation '\(words[1])'", 2, usage: usage, hint: "kinds: " + AnimationStatus.kinds.joined(separator: ", "))
                }
                path = "animations.\(words[1]).enabled"
            }
            let answer = setSetting([path, word == "on" ? "true" : "false"])
            guard answer.exitCode == 0 else { return answer }
        }
        let master = manager.settings.animations.enabled
        let status = manager.settings.animationStatus()
        if flags.contains("--json") {
            let kinds = status.map { entry -> LuaValue in
                .table(["name": .string(entry.name), "enabled": .bool(entry.enabled), "detail": .string(entry.detail)])
            }
            return ok(LuaValue.table(["enabled": .bool(master), "animations": .array(kinds)]).json + "\n")
        }
        let rows = status.map { [$0.name, $0.enabled ? "on" : "off", $0.detail] }
        return ok((master ? "" : "all animations are off (animations.enabled = false)\n") + renderTable(["animation", "state", "detail"], rows))
    }

    @MainActor private func notify(_ words: [String]) -> ServerAnswer {
        let request: NotifyRequest
        do { request = try parseNotify(words) } catch { return fail("\(error)", 2, usage: "notify") }
        switch request.type {
        case .wm: onNotify(request.text, request.seconds)
        case .native: postNotification(title: "wm", body: request.text, id: "wm.notify.\(Date().timeIntervalSince1970)")
        }
        return ok()
    }

    /// The first notification asks for permission, so the command does not wait for it: a refusal shows as a message of wm.
    @MainActor private func postNotification(title: String, body: String, id: String) {
        Task { @MainActor in
            do { try await SystemNotification.post(title: title, body: body, id: id) } catch {
                onNotify("wm: \(error)", 4)
            }
        }
    }

    @MainActor private func sendKey(_ words: [String], target: WindowID?) -> ServerAnswer {
        guard let verb = words.first, ["send", "press"].contains(verb), let text = words.dropFirst().first else {
            return fail("key needs send or press, and a chord", 2, usage: "key send")
        }
        if verb == "press" {
            guard let chord = try? parseChord(text, allowMedia: true), !chord.modifiers.contains(.hyper) else {
                return fail("'\(text)' is not a chord like cmd-shift-r or a media key like play", 2, usage: "key press")
            }
            KeyOutput.tap(chord)
            return ok()
        }
        guard let chord = try? parseChord(text), !chord.modifiers.contains(.hyper), let code = KeyCodes.code(for: chord.key) else {
            return fail("'\(text)' is not a chord like cmd-shift-r", 2, usage: "key send")
        }
        guard let id = target ?? manager.focused, let window = manager.windows[id] else { return fail("there is no window to send the key to") }
        EventTap.post(keyCode: code, flags: KeyOutput.flags(of: chord.modifiers), toPID: window.info.pid)
        return ok()
    }

    /// `theme`, `theme list`, `theme set <name|none>`, `theme pick`.
    private func themeCommand(_ words: [String]) -> ServerAnswer {
        let current = StateStore.theme?.name
        switch words.first {
        case nil: return ok((current ?? "none") + "\n")
        case "list" where words.count == 1:
            return ok(ColorTheme.builtIn.map { ($0.name == current ? "* " : "  ") + $0.name }.joined(separator: "\n") + "\n")
        case "set" where words.count == 2:
            let name = words[1]
            guard name == "none" || ColorTheme.named(name) != nil else {
                return fail("there is no theme '\(name)'; `wm theme list` shows them", 2, usage: "theme")
            }
            return setTheme(name == "none" ? nil : name)
        case "pick" where words.count == 1:
            return onMain {
                themePicker.show(ColorTheme.builtIn.map(Self.card), current: current, style: manager.settings.overlayStyle())
                return ok()
            }
        default: return fail("theme takes list, set <name|none> or pick", 2, usage: "theme")
        }
    }

    /// `calendar [--at <x> <y> <w> <h>]`: opens or closes the calendar, under that frame (screen, origin at the top left).
    private func calendarCommand(_ words: [String]) -> ServerAnswer {
        var anchor: CGRect?
        if !words.isEmpty {
            let numbers = words.dropFirst().compactMap(Double.init)
            guard words.first == "--at", words.count == 5, numbers.count == 4 else {
                return fail("calendar takes --at <x> <y> <w> <h>", 2, usage: "calendar")
            }
            anchor = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        }
        return onMain {
            calendarPanel.toggle(under: anchor, style: manager.settings.overlayStyle())
            return ok()
        }
    }

    private func setTheme(_ name: String?) -> ServerAnswer {
        do { try StateStore.saveTheme(name) } catch { return fail("cannot save the theme: \(error.localizedDescription)") }
        Log.write(.info, "theme: \(name ?? "none")", source: "config")
        return reload(notify: false)
    }

    private nonisolated static func card(_ theme: ColorTheme) -> ThemePickerPanel.Card {
        func color(_ hex: String) -> Color { Color(hex: hex) ?? .clear }
        return ThemePickerPanel.Card(
            name: theme.name, background: color(theme.background), foreground: color(theme.foreground), swatches: theme.swatches.map(color))
    }

    /// `volume <0-100>|mute|unmute|toggle`: the default output device.
    private func volumeCommand(_ words: [String]) -> ServerAnswer {
        guard words.count == 1, let word = words.first else { return fail("volume needs a level or mute, unmute or toggle", 2, usage: "volume") }
        let change: @MainActor (VolumeWatcher) -> Bool
        switch word {
        case "mute": change = { $0.show(muted: true) }
        case "unmute": change = { $0.show(muted: false) }
        case "toggle": change = { $0.show(muted: !(VolumeWatcher.read()?.muted ?? false)) }
        default:
            guard let level = Int(word), (0...100).contains(level) else {
                return fail("'\(word)' is not a level from 0 to 100, mute, unmute or toggle", 2, usage: "volume")
            }
            change = { $0.show(volume: level) }
        }
        let done = onMain { volume.map(change) ?? false }
        return done ? ok() : fail("the output device has no volume that wm can set")
    }

    private static func payload(_ state: VolumeWatcher.State) -> [String: LuaValue] {
        ["volume": .number(Double(state.volume)), "muted": .bool(state.muted)]
    }

    private func barCommand(_ words: [String]) -> ServerAnswer {
        if words.count >= 2, words[0] == "press" {
            guard let press = BarPress(Array(words.dropFirst())) else {
                return fail("bar press needs the id of a menu bar icon; --at takes a number, --button left or right", 2, usage: "bar press")
            }
            Task { @MainActor [self] in
                // macOS shows no icon left of the notch, so the menu of one drawn there opens right of it.
                let edge = Displays.all().first(where: \.isMain)?.notch?.maxX
                let anchor = bar.hidesNativeBar ? press.at.map { max(CGFloat($0), edge ?? CGFloat($0)) } : nil
                if await nativeMenu.open(press.ids, anchorX: anchor, right: press.right) { return }
                guard let other = press.fallback else {
                    return Log.write(.warn, "there is no menu extra '\(press.ids.joined(separator: "', '"))'", source: "bar")
                }
                _ = NSWorkspace.shared.open(other)
            }
            return ok()
        }
        guard words.count >= 2, ["set", "trigger"].contains(words[0]) else {
            return fail("bar needs set <id>, trigger <event> or press <id>", 2, usage: "bar set")
        }
        let name = words[1]
        guard let values = barValues(Array(words.dropFirst(2))) else {
            return fail("the values are key=value", 2, usage: "bar \(words[0])")
        }
        if words[0] == "trigger" {
            host.fire(event: name, payload: values)
            return ok()
        }
        guard !values.isEmpty else { return fail("bar set needs a key=value", 2, usage: "bar set") }
        // The main thread must not wait for the Lua thread, which may be waiting for the main thread.
        if Thread.isMainThread {
            Task.detached { [self] in
                if let message = host.barSet(id: name, props: values) { logError(message) }
            }
            return ok()
        }
        return host.barSet(id: name, props: values).map { fail($0) } ?? ok()
    }

    @discardableResult
    private func runShell(_ command: String, window: WindowID? = nil) -> Int32? {
        let process = Process()
        if let window {
            process.environment = ProcessInfo.processInfo.environment.merging(["WM_WINDOW_ID": String(window)]) { $1 }
        }
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return process.processIdentifier
        } catch {
            Log.write(.error, "exec failed: \(error)", source: "exec")
            return nil
        }
    }

    @MainActor func handle(url: URL) {
        guard let request = commandRequest(fromURL: url) else { return }
        if let command = urlBlockedCommand(in: request.args, allowed: manager.settings.urlAllow) {
            Log.write(.warn, "blocked wm:// command '\(command)'; add it to url.allow to permit it", source: "url")
            return
        }
        let answer = run(request)
        if answer.exitCode != 0 { Log.write(.error, answer.stderr.trimmingCharacters(in: .whitespacesAndNewlines), source: "url") }
    }

    private func reloadFromAnyThread() -> ServerAnswer {
        if Thread.isMainThread { return reloadInBackground() }
        return reload()
    }

    private func reloadInBackground() -> ServerAnswer {
        Task.detached { [self] in _ = reload() }
        return ok("reloading\n")
    }

    func reload(notify: Bool = true) -> ServerAnswer {
        guard FileManager.default.fileExists(atPath: configURL.path) else {
            let message = "no config at \(configURL.path); using defaults"
            var settings = Settings()
            if let theme = StateStore.theme { settings.apply(theme) }
            onMain { apply(LoadedConfig(settings: settings, binds: [:], rules: [])); onConfigError(message) }
            updateBars([], generation: 0)
            if notify { notifyConfig(title: "wm: no config", body: message) }
            return fail(message)
        }
        do {
            let loaded = try host.load(configURL: configURL, theme: StateStore.theme)
            onMain { apply(loaded); onConfigError(nil) }
            Log.write(.info, "config loaded: \(configURL.path)", source: "config")
            if notify { notifyConfig(title: "wm", body: "Config reloaded: \(configURL.lastPathComponent)") }
            return ok("config reloaded\n")
        } catch {
            let message = (error as? ConfigError)?.message ?? "\(error)"
            Log.write(.error, "config error: \(message)", source: "config")
            onMain { onConfigError(message) }
            if notify { notifyConfig(title: "wm: config error", body: message) }
            return fail(message)
        }
    }

    private func notifyConfig(title: String, body: String) {
        Task {
            do { try await SystemNotification.post(title: title, body: body, id: "wm.config") } catch {
                Log.write(.debug, "cannot show a notification: \(error)", source: "notification")
            }
        }
    }

    private var systemCmdTabDisabled = false

    @MainActor private func setSystemCmdTab(disabled: Bool) {
        guard disabled != systemCmdTabDisabled else { return }
        systemCmdTabDisabled = disabled
        SystemShortcuts.setCommandTab(enabled: !disabled)
    }

    private var capsLockMapped = false
    private var keyboardSettings = KeyboardSettings()
    @MainActor private lazy var keyboardWatcher = KeyboardWatcher { [unowned self] in refreshKeyboards() }

    @MainActor private func setCapsLockHyper(_ on: Bool) {
        guard on || capsLockMapped else { return }
        capsLockMapped = on
        if on { refreshKeyboards() } else { KeyboardRemap.removeCapsLockMapping() }
    }

    @MainActor private func refreshKeyboards() {
        guard capsLockMapped else { return }
        let keyboards = KeyboardDevices.list()
        if keyboards.isEmpty {
            KeyboardRemap.setCapsLockToF18(true)
        } else {
            KeyboardRemap.apply(KeyboardPlan.plan(keyboards, settings: keyboardSettings))
        }
    }

    @MainActor func watchKeyboards() {
        keyboardWatcher.start()
    }

    /// Installs the key taps, then takes over the system shortcuts that the config asks for. `false` when macOS refuses the taps.
    @MainActor func startListening() -> Bool {
        keyTapRunning = input.start()
        guard keyTapRunning else { return false }
        tapWatchdog.start()
        input.tap.setPointerTracking(manager.settings.focusFollowsMouse.enabled)
        applySystemShortcuts()
        return true
    }

    /// Removes the key taps and gives macOS its shortcuts back.
    @MainActor func stopListening() {
        tapWatchdog.stop()
        input.stop()
        keyTapRunning = false
        restoreSystemShortcuts()
    }

    /// Cmd+Tab and CapsLock change only while wm listens for keys: without the taps nothing would answer them.
    @MainActor private func applySystemShortcuts() {
        guard keyTapRunning else { return }
        setSystemCmdTab(disabled: manager.settings.binds.disableSystemCmdTab)
        setCapsLockHyper(manager.settings.binds.capsLockHyper)
    }

    @MainActor func restoreSystemShortcuts() {
        setSystemCmdTab(disabled: false)
        setCapsLockHyper(false)
    }

    @MainActor func keyboardsWoke() {
        refreshKeyboards()
    }

    @MainActor private func apply(_ loaded: LoadedConfig) {
        manager.modeNames = Set(loaded.binds.keys).subtracting([universalMode]).union(["main"])
        _ = manager.setMode("main")
        input.cancelSequence()
        input.binds = loaded.binds
        input.sequences = loaded.sequences
        input.releaseBinds = loaded.releaseBinds
        input.longPressBinds = loaded.longPressBinds
        input.holdBinds = loaded.holdBinds
        keyboardSettings = loaded.settings.keyboards
        input.noRepeat = loaded.noRepeat
        EventTap.outputLevel = loaded.settings.binds.eventLevel
        if input.tap.restart(level: loaded.settings.binds.eventLevel), input.tap.level != loaded.settings.binds.eventLevel {
            Log.write(.warn, "macOS refused a HID event tap: wm listens at the session level (binds.event_level = \"hid\")", source: "input", prefix: "wmd")
        }
        input.modeOptions = loaded.modeOptions
        input.longPressTimeouts = loaded.longPressTimeouts
        let pad = loaded.settings.trackpad
        let builtIn = pad.enabled ? Gesture.missingDefaults(loaded.gestures, fingers: pad.fingers) : []
        let titleBar = pad.enabled && pad.titleBar
            ? loaded.gestures.filter { $0.zone == .titleBar } + Gesture.missingTitleBarDefaults(loaded.gestures) : []
        input.gestures = loaded.gestures + builtIn
        input.titleBarGestures = titleBar
        bindRecords = loaded.bindRecords + builtIn.map(\.bindRecord) + titleBar.filter(\.isBuiltIn).map(\.bindRecord)
        manager.apply(
            settings: loaded.settings, rules: loaded.rules, workspaceLayouts: loaded.workspaceLayouts,
            workspaceRules: loaded.workspaceRules)
        palette.clipboard.configure(enabled: loaded.settings.palette.clipboardHistory)
        themeFiles.update(loaded.settings.themeFiles, theme: StateStore.theme)
        bar.configure(enabled: loaded.settings.bar.enabled, hideNative: loaded.settings.menuBar.hideNative)
        sidebar.configure()
        expander.configure(loaded.expansions)
        MenuBarSpacing.apply(loaded.settings.menuBar.compact)
        applySystemShortcuts()
        input.tap.setPointerTracking(loaded.settings.focusFollowsMouse.enabled)
        updateTrackpad(loaded.settings.trackpad)
        let off = takenGestures().map(\.label)
        if !off.isEmpty { Log.write(.info, "off, because macOS uses these swipes: \(off.joined(separator: ", "))", source: "trackpad") }
        updateStartAtLogin(loaded.settings.startAtLogin)
        idleWatcher.configure(thresholds: loaded.idleThresholds)
        wallpaper.configure(Dictionary(uniqueKeysWithValues: loaded.workspaceRules.compactMap { name, rule in rule.wallpaper.map { (name, $0) } }))
        provenance = loaded.provenance
        manager.updateDisplayPause()
        card.configure()
        if !launchedWorkspaceApps {
            launchedWorkspaceApps = true
            manager.launchWorkspaceApps()
        }
        manager.events.emit("config_reloaded")
        onConfigLoaded?()
    }

    @MainActor private func updateStartAtLogin(_ wanted: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let service = SMAppService.mainApp
        do {
            if wanted, service.status != .enabled { try service.register() }
            if !wanted, service.status == .enabled { try service.unregister() }
        } catch {
            Log.write(.error, "start_at_login: \(error)", source: "login")
        }
    }

    func dispatch(_ command: String, window: UInt32?) -> (exitCode: Int32, stdout: String, stderr: String) {
        var words = splitCommand(command)
        var target = window
        var selector: String?
        if target == nil {
            do {
                let parsed = try parseWindowFlag(words)
                target = parsed.windowId
                selector = parsed.selector
                words = parsed.rest
            } catch let error as WindowFlagError {
                return (2, "", "wm: \(error.message)\n")
            } catch {}
        }
        let answer = Array(words.prefix(2)) == ["daemon", "reload"] ? reloadInBackground() : run(ClientRequest(args: words, windowId: target, windowSelector: selector))
        return (answer.exitCode, answer.stdout, answer.stderr)
    }

    func query(_ what: String) -> LuaValue {
        // On the Lua thread: it asks every app, which would stop the main thread. The pictures of the tray list them every 2
        // seconds; a click waits on the Lua thread, so reuse that.
        if what == "tray" {
            return .array(MenuExtras.list(within: 3).map { extra in
                .table(["id": .string(extra.id), "app": .string(extra.app), "app_name": .string(extra.appName), "name": .string(extra.name)])
            })
        }
        if what == "volume" { return VolumeWatcher.read().map { .table(Self.payload($0)) } ?? .nil }
        return onMain { manager.query(what) ?? .nil }
    }

    func exec(_ command: String) {
        runShell(command)
    }

    func exec(_ command: String, options: ExecOptions) {
        guard let pid = runShell(command) else { return }
        onMain { manager.expectWindow(from: pid, options: options) }
    }

    // shortcut: the timeout stops zsh only, so a pipeline can run past it; stop the process group if that happens.
    func spawn(_ command: String, completion: @escaping @Sendable (String, Int32) -> Void) {
        Task.detached {
            let result = await Subprocess.run("/bin/zsh", ["-c", command], timeout: 10)
            completion(result.output, result.status)
        }
    }

    // Async: the Lua thread must not wait for the main thread here, and the main queue keeps the order.
    func updateBars(_ bars: [BarSpec], generation: Int) {
        DispatchQueue.main.async { [self] in bar.apply(bars, generation: generation) }
    }

    func log(_ message: String) {
        Log.write(.info, message, source: "lua")
    }

    func logError(_ message: String) {
        Log.write(.error, message, source: "lua")
    }
}

final class Broadcaster: @unchecked Sendable {
    private let queue = DispatchQueue(label: "wm.broadcast")
    private var subscribers: [(descriptor: Int32, subscription: Subscription)] = []

    func add(_ descriptor: Int32, _ subscription: Subscription, snapshot: String? = nil) {
        queue.async {
            if let snapshot, (try? writeFrame(descriptor, Data(snapshot.utf8))) == nil {
                close(descriptor)
                return
            }
            self.subscribers.append((descriptor, subscription))
        }
    }

    func send(event: String, json: String) {
        queue.async {
            let payload = Data(json.utf8)
            self.subscribers.removeAll { subscriber in
                guard subscriber.subscription.wants(event) else { return false }
                guard (try? writeFrame(subscriber.descriptor, payload)) == nil else { return false }
                close(subscriber.descriptor)
                return true
            }
        }
    }
}

private final class Slot<Value>: @unchecked Sendable {
    var value: Value?
}
