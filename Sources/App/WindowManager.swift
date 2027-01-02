import AppKit
import Common
import Core
import Platform
import Scripting

struct ManagedWindow {
    var info: WindowInfo
    var workspace: String
    var floating: Bool
    var minimized = false
    var nativeFullscreen = false
    /// Its app is hidden (Cmd-H).
    var appHidden = false
    var swallowedBy: WindowID?
    var swallows: WindowID?
    var isOutOfLayout: Bool { minimized || nativeFullscreen || appHidden || swallowedBy != nil }
    var floatFrame: CGRect?
    var floatRestore: CGRect?
    var sticky = false
    var stickyMonitor: UInt32?
    /// Left out of screen sharing (`window private`).
    var isPrivate = false
    /// `window layer`: 0 is the front. `nil`: the focus decides what is in front, as macOS does.
    var layer: Int?
    var borderColors: [Color]?
    /// Set by a rule; `nil` follows `dim.enabled`.
    var dim: Bool?
}

/// A drag of a tiled window while its neighbours make room. `original` is the layout from before the drag: every zone is tried
/// on it, so a drag that ends nowhere puts it back as it was.
struct DragDrop {
    var workspace: String
    var dragged: WindowID
    var original: any LayoutEngine
    /// The tiles of `original`: the zones are measured on them, so the windows that move aside do not move the zones.
    var tiles: [WindowID: CGRect]
    var zone: DropZone = .none
    /// macOS moves the window (a drag by its title bar): wm leaves the window alone until the drop.
    var native: Bool
}

final class Workspace {
    let name: String
    var kind: LayoutKind
    var engine: any LayoutEngine
    var history: [WindowID] = []
    var fullscreen: WindowID?
    var maximized: Set<WindowID> = [] {
        didSet { if let arrival = arrivalMaximized, !maximized.contains(arrival) { arrivalMaximized = nil } }
    }
    /// The window that is maximized only because it arrived on an empty workspace (`window send workspace`), not because the
    /// user asked for it. That maximize ends when a second window is tiled: see `endArrivalMaximize`.
    var arrivalMaximized: WindowID?
    var pseudo: [WindowID: CGSize] = [:]
    var zen = false
    /// `workspace special --next`: a special workspace shows one of its windows, the one that has the focus or had it last.
    var showsOneWindow = false
    /// The named groups that the sidebar sorts the windows by.
    var groups = WindowGroups()
    /// The work area of the monitor that showed the workspace last: its floating windows are placed in it. When the workspace
    /// shows on another monitor, they move along.
    var shownArea: CGRect?

    var savedLayout: LayoutState {
        if kind == .floating, case .tiling(let state) = engine.state { return .floating(state) }
        return engine.state
    }

    init(name: String, kind: LayoutKind, settings: Settings) {
        self.name = name
        self.kind = kind
        engine = makeEngine(kind, settings: settings)
    }
}

struct Monitor {
    var id: UInt32
    var name: String
    var frame: CGRect
    var workArea: CGRect
    var workspace: String
    var isMain = false
}

/// Saved windows that wait for their windows to open, after a reboot or a `session open`.
private struct PendingWindows {
    var waiting: [Int: SavedWindow]
    /// The session that is opening, or `nil` after a reboot.
    var session: String?
    /// Tells a timeout whether this is still the restore that it was started for.
    var serial: Int
}

@MainActor
final class WindowManager {
    var settings = Settings() {
        didSet {
            workspaceSettingsCache.removeAll()
            // With native workspaces macOS plays the slide: no animation for workspaces asks for a swipe that jumps.
            NativeSpaces.setInstantSwitch(!(settings.animations.enabled && settings.animations.workspaces.enabled))
        }
    }
    private var workspaceSettingsCache: [String: Settings] = [:]
    var customTemplates = CustomTemplates.load(from: StateStore.templatesURL)
    var rules: [WindowRule] = []
    private(set) var workspaceLayouts: [String: LayoutKind] = [:]
    private(set) var workspaceRules: [String: WorkspaceRule] = [:] { didSet { workspaceSettingsCache.removeAll() } }

    private(set) var windows: [WindowID: ManagedWindow] = [:]
    private(set) var workspaces: [String: Workspace] = [:]
    private(set) var monitors: [Monitor] = []
    private var displayMemory = DisplayMemory()
    private var announcedDisplays: Set<UInt32>?
    private var displayAnnouncement: DispatchWorkItem?
    private(set) var focused: WindowID?
    private(set) var focusedMonitorID: UInt32 = 0 {
        didSet { if oldValue != focusedMonitorID, oldValue != 0 { previousMonitorID = oldValue } }
    }
    private(set) var previousMonitorID: UInt32?
    private(set) var previousWorkspace: String?
    private(set) var recent: [WindowID] = []
    private(set) var marks: [String: WindowID] = [:]

    private(set) var nativeBinding = NativeSpaceBinding(displays: [])
    private var nativeListings: [NativeSpaces.Listing] = []
    private var placedSpace: [WindowID: UInt64] = [:]
    private var movingUntil: [WindowID: TimeInterval] = [:]
    /// The desktops of workspaces that have no `space` rule and are not desktop N for workspace N.
    private var givenDesktops: [String: Int] = [:]
    /// Set while `workspaces` goes from emulated to native: what each display showed before.
    private var movesToDesktops: [UInt32: String]?
    private lazy var switcher: SpaceSwitcher = {
        let switcher = NativeSpaces.makeSwitcher()
        switcher.log = { Log.write(.debug, $0, source: "spaces") }
        switcher.onSettled = { [weak self] _ in self?.scheduleRefresh() }
        switcher.onSteps = { [weak self] uuid, on in
            guard let self else { return }
            guard on, let display = nativeListings.first(where: { $0.display.uuid == uuid })?.display.displayID else { return switchCover.hide() }
            switchCover.show(on: display)
        }
        return switcher
    }()
    private let switchCover = SwitchCover()
    private lazy var dockSwipes = DockSwipes(
        onMove: { [weak self] forward in self?.desktopSwipeMoves(forward: forward) },
        onEnd: { [weak self] in self?.desktopSwipeEnded() })
    var isNative: Bool { settings.workspaceMode == .native }

    private(set) var specials: [UInt32: String] = [:]
    private var modes = ModeStack()
    var mode: String { modes.current }
    var modeNames: Set<String> = ["main"]

    let events = EventHub()
    /// The pills of the menu bar and what stands before them. `nil`: the style is `text`, or `menubar set` replaces the workspaces.
    var onPills: ((lead: String, pills: [WorkspacePill])?) -> Void = { _ in }
    var onRelayout: ((_ workspace: String?, _ layout: LayoutKind?, _ label: [StatusSegment]) -> Void)?
    var onWorkspacesShown: ((_ shown: [UInt32: (workspace: String, special: String?)]) -> Void)?
    private(set) var menuLabelOverride: String?
    /// What the menu bar icon shows now: `wm.query("menubar")`.
    var menuSegments: [StatusSegment] = [] {
        didSet {
            guard menuSegments != oldValue else { return }
            events.emit("menubar_changed", ["text": .string(menuSegments.map(\.text).joined())])
        }
    }
    /// Runs the function of a `wm.layout`, by its id. It returns at once, and `done` gets the answer later on the main thread.
    var runLayout: ((_ function: Int, _ request: ScriptRequest, _ done: @escaping @MainActor @Sendable (ScriptAnswer) -> Void) -> Void)?
    var onLayoutProblem: ((_ message: String) -> Void)?
    private var scriptRequests = ScriptRequests()
    /// The relayout that ends the wait of the windows for the cells of a `wm.layout`.
    private var scriptWait: DispatchWorkItem?
    /// A focused window that waits out of sight for those cells: the pointer goes to it when they come (`mouse_follows_focus`).
    private var warpAfterWait: WindowID?
    /// `false` until the first config: a saved `wm.layout` is not missing before that.
    private var hasConfig = false
    var runRuleCommand: ((_ command: [String], _ window: WindowID) -> Void)?
    var runOnEmpty: ((_ request: ExecRequest) -> Void)?
    private var pendingOnEmpty: Set<String> = []
    var onModeChange: ((_ mode: String) -> Void)?

    private var tracker: AppTracker?
    var isPaused: Bool { tracker?.isPaused == true }
    let applier = FrameApplier()
    var animator = Animator()
    private var drift = FrameDrift()
    private var minimumSizes = MinimumSizes()
    /// A check of the real frames that is waiting to run.
    private var driftCheck: Task<Void, Never>?
    /// How many times a tiled window found over a whole display was looked at again, to see whether it is going fullscreen.
    private var coverChecks: [WindowID: Int] = [:]
    /// A window that opened a moment ago, and whether it floated: for a short time a change of its title matches the rules again.
    private var openingRuleCheck: [WindowID: (until: TimeInterval, opened: Bool)] = [:]
    /// A fullscreen animation takes about a second, and the flag that says so can come after the frame.
    private static let coverRechecks = 4
    private let border = BorderOverlay()
    private let backdrop = SpecialBackdrop()
    private let dimOverlay = DimOverlay()
    private var dimSettle: DispatchWorkItem?
    lazy var pip = PipController(manager: self)
    lazy var privacy = PrivacyController(manager: self)
    /// Whether the window shows on a monitor now: not on a hidden workspace, parked, minimized, hidden with its app or swallowed.
    func isOnScreen(_ id: WindowID) -> Bool { lastVisible.contains(id) && !lastParked.contains(id) }
    private let tabIndicator = TabIndicatorOverlay()
    private lazy var pictureSlides = PictureSlides(manager: self)
    private var clock: DisplayClock?
    private var lastTick = CACurrentMediaTime()
    /// When the display shows the frame of the last tick.
    private var lastShown = CACurrentMediaTime()
    private var refreshing = false
    private var refreshAgain = false
    private(set) var lastVisible: Set<WindowID> = []
    private(set) var lastParked: Set<WindowID> = []
    private var lastShownFrame: [WindowID: CGRect] = [:]

    private var pendingRestore: SavedState?
    private var adopted: Set<WindowID> = []
    private var restoring: PendingWindows?
    private var restoreSerial = 0
    var isRestoring: Bool { restoring != nil }
    var layoutHistory = LayoutHistory()
    private var rebootStarted = false
    private var spawnClaims = SpawnClaims<WindowRule>()
    private var swallowedAt: [WindowID: TimeInterval] = [:]
    private var pendingSlide: (kind: SlideKind, workspace: String, forward: Bool)?
    private enum SlideKind { case workspace, special }
    private var urgent = UrgentTracker()
    private var badgeTimer: Timer?
    private var badgeInterval: Double = 0
    private var dynamicTracker = DynamicRuleTracker()
    private var dynamicSaved: [WindowID: (floating: Bool, floatFrame: CGRect?, border: [Color]?, dim: Bool?)] = [:]
    private var refocusAfterRefresh: WindowID?
    private var saveTimer: Timer?
    private var lastSaved: Data?
    private(set) var memory = MemoryStore.load()
    private var floatMemory = FloatMemoryStore.load()
    private var didFirstScan = false
    var openingHold: [WindowID: TimeInterval] = [:]
    private static let openingHoldSeconds: TimeInterval = 1.5
    private var skippedWindows: Set<WindowID> = []
    /// Since when a managed window that the scan does not list has been on no Space.
    private var goneSince: [WindowID: TimeInterval] = [:]
    /// Where the windows of apps that quit were: an app that comes back gets its windows back on their workspaces.
    private var recentlyClosed = RecentlyClosed()
    /// A refresh whose read of the windows takes longer than this is logged.
    private static let slowSnapshot: TimeInterval = 0.05

    init() {
        pendingRestore = StateStore.load()
        workspaceLayouts = pendingRestore?.configLayouts ?? [:]
        givenDesktops = pendingRestore?.desktops ?? [:]
    }

    func start() {
        tracker = AppTracker { [weak self] in self?.scheduleRefresh() }
        updateTitleWatching()
        applier.watcher = { [weak self] pid in self?.tracker?.watcher(for: pid) }
        applier.willMove = { [weak self] id, frame in self?.keepOutOfView(id, movingTo: frame) }
        scheduleRefresh()
    }

    func apply(
        settings new: Settings, rules: [WindowRule], workspaceLayouts newLayouts: [String: LayoutKind] = [:],
        workspaceRules newRules: [String: WorkspaceRule] = [:]
    ) {
        let layoutChanged = new.layout != settings.layout
        let leavesNative = isNative && new.workspaceMode != .native
        let entersNative = hasConfig && !isNative && new.workspaceMode == .native
        let previousKinds = workspaces.mapValues(\.kind)
        if leavesNative { gatherWindows() }
        if new.scriptLayouts != settings.scriptLayouts { scriptRequests.reset() }
        settings = new
        hasConfig = true
        dockSwipes.setEnabled(isNative)
        if entersNative { movesToDesktops = Dictionary(uniqueKeysWithValues: monitors.map { ($0.id, $0.workspace) }) }
        if let saved = pendingRestore, saved.mode != new.workspaceMode.rawValue { changeMode(of: saved) }
        self.rules = rules
        updateTitleWatching()
        updateBadgeWatching()
        animator.enabled = new.animations.enabled
        animator.rate = new.animations.windows.rate ?? new.animations.rate
        let previousLayouts = workspaceLayouts
        workspaceLayouts = newLayouts
        workspaceRules = newRules
        for workspace in workspaces.values {
            let kind = existing(workspace.kind, in: workspace.name)
            if kind != workspace.kind { rebuild(workspace, as: kind) }
        }
        for name in newRules.filter(\.value.persistent).keys { _ = workspace(name) }
        if layoutChanged || workspaces.isEmpty {
            for workspace in workspaces.values where workspace.engine.windows.isEmpty && newLayouts[workspace.name] == nil {
                workspace.kind = new.layout
                workspace.engine = makeEngine(new.layout, settings: settings(forWorkspace: workspace.name))
            }
        }
        for workspace in workspaces.values where workspace.engine.windows.isEmpty {
            workspace.engine = makeEngine(workspace.kind, settings: settings(forWorkspace: workspace.name))
        }
        for workspace in workspaces.values where !workspace.engine.windows.isEmpty {
            applySettings(to: workspace)
        }
        for (name, kind) in newLayouts where previousLayouts[name] != kind {
            let target = workspace(name)
            if target.kind != kind { rebuild(target, as: kind) }
        }
        // A layout that the config changed is not one to undo back to.
        for (name, kind) in previousKinds where workspaces[name]?.kind != kind { layoutHistory.forget(name) }
        updateBackdrop()
        scheduleRefresh()
    }

    /// `kind`, or the layout that the config gives the workspace when no `wm.layout` defines `kind` (any more).
    private func existing(_ kind: LayoutKind, in name: String) -> LayoutKind {
        guard hasConfig, settings.existing(kind) != kind else { return kind }
        return settings.existing(workspaceLayouts[name] ?? settings.layout)
    }

    /// Gives the workspace a saved layout. One of a `wm.layout` that is gone becomes the layout that the config gives the workspace,
    /// with the same windows.
    func restore(_ layout: LayoutState, to space: Workspace) {
        space.kind = layout.kind
        space.engine = makeEngine(restoring: layout, settings: settings(forWorkspace: space.name))
        let kind = existing(layout.kind, in: space.name)
        if kind != space.kind { rebuild(space, as: kind) }
    }

    func settings(forWorkspace name: String) -> Settings {
        guard let overrides = workspaceRules[name]?.overrides else { return settings }
        if let cached = workspaceSettingsCache[name] { return cached }
        var copy = settings
        try? applyWorkspaceOverrides(overrides, to: &copy)
        workspaceSettingsCache[name] = copy
        return copy
    }

    func boundMonitor(of name: String) -> Monitor? {
        guard let spec = workspaceRules[name]?.monitor else { return nil }
        return monitor(matching: spec)
    }

    func scheduleRefresh() {
        guard !refreshing else {
            refreshAgain = true
            return
        }
        refreshing = true
        Task { @MainActor in
            repeat {
                refreshAgain = false
                await refresh()
            } while refreshAgain
            refreshing = false
        }
    }

    private func refresh() async {
        guard let tracker, !tracker.isPaused else { return }
        tracker.syncWatchers()
        let started = ProcessInfo.processInfo.systemUptime
        let (infos, unread, hidden) = await tracker.snapshot(otherDesktops: isNative)
        // Every change reads the windows of every app: a slow read says how much that costs here, before it is made smarter.
        let took = ProcessInfo.processInfo.systemUptime - started
        if took > Self.slowSnapshot {
            Log.write(
                .debug, "reading the windows took \(Int(took * 1000)) ms: \(infos.count) windows, \(unread.count) apps not readable",
                source: "refresh")
        }
        let focusedID = await tracker.focusedWindow()
        guard !tracker.isPaused else { return }
        updateMonitors()
        beginRebootRestore()
        reconcile(infos, unread: unread, hidden: hidden)
        finishRestore()
        moveToDesktops()
        #if DEBUG
        checkLayoutInvariants()
        #endif
        if let previous = refocusAfterRefresh {
            refocusAfterRefresh = nil
            if windows[previous] != nil { focus(previous) }
        } else if let focusedID, windows[focusedID] != nil, focusedID != focused {
            didFocus(focusedID)
        }
        relayout()
        didFirstScan = true
    }

    /// The open sidebar shows the titles, so it needs their changes at once, and it takes the windows dragged onto it.
    var sidebarIsOpen = false {
        didSet { if sidebarIsOpen != oldValue { updateTitleWatching() } }
    }

    /// A window is dragged and the pointer is at the point: the sidebar shows what a drop there does. `false` off the sidebar.
    var sidebarHover: @MainActor (WindowID, CGPoint) -> Bool = { _, _ in false }
    /// The dragged window is released on the sidebar.
    var sidebarDrop: @MainActor (WindowID, CGPoint) -> Void = { _, _ in }

    /// The part of the work area of a display that is left to the windows: the bars of `wm.bar` take the rest.
    var roomForWindows: @MainActor (DisplayInfo) -> CGRect = { $0.workArea }

    private func updateMonitors() {
        let displays = Displays.all().sorted { $0.frame.minX < $1.frame.minX }
        guard !displays.isEmpty else { return }
        let mainIndex = displays.firstIndex(where: \.isMain) ?? 0
        var next: [Monitor] = []
        refreshNative()
        // A display that is new in this update takes over the workspace of one that went away, so those windows stay on screen.
        let leaving = monitors.filter { old in !displays.contains { $0.id == old.id } }.sorted { $0.frame.minX < $1.frame.minX }
        var handover = DisplayMemory.handover(
            leaving: leaving.map(\.workspace),
            keep: Set(monitors.filter { old in displays.contains { $0.id == old.id } }.map(\.workspace)))
        func takeHandover(taken: [String]) -> String? {
            guard let index = handover.firstIndex(where: { !taken.contains($0) }) else { return nil }
            return handover.remove(at: index)
        }
        for (displayIndex, display) in displays.enumerated() {
            let existing = monitors.first { $0.id == display.id }
            let taken = next.map(\.workspace)
            let stays = Set(taken).union(monitors.filter { old in displays.contains { $0.id == old.id } }.map(\.workspace))
            let workspace = nativeWorkspace(onDisplay: display.id) ?? existing?.workspace ?? displayMemory.returning(display.id, shown: stays)
                ?? restoredWorkspace(of: display.id, name: display.name, taken: taken)
                ?? takeHandover(taken: taken)
                ?? defaultWorkspace(display: displayIndex, name: display.name, main: mainIndex, taken: taken)
                ?? unusedWorkspaceName(taken: taken, display: displayIndex, name: display.name, main: mainIndex)
            next.append(Monitor(id: display.id, name: display.name, frame: display.frame, workArea: roomForWindows(display), workspace: workspace, isMain: display.isMain))
            _ = self.workspace(workspace)
        }
        for old in monitors where !next.contains(where: { $0.id == old.id }) {
            displayMemory.lost(old.id, workspace: old.workspace)
        }
        let before = monitors
        monitors = next
        if isNative, movesToDesktops == nil { announceNativeChanges(from: before) }
        announceDisplays(next)
        setSpecials(specials.filter { shown in next.contains { $0.id == shown.key } })
        if !monitors.contains(where: { $0.id == focusedMonitorID }) {
            focusedMonitorID = monitors.first(where: { $0.frame.origin == .zero })?.id ?? monitors.first?.id ?? 0
        }
        // A focus on a workspace that no monitor shows is stale: while it stays, the focus of the system on that window
        // (App Exposé, the Dock, Cmd-Tab) is no change, so wm would never bring the workspace back.
        if !isNative, let id = focused, let managed = windows[id], !isVisible(managed.workspace) { focused = nil }
    }

    private func announceDisplays(_ monitors: [Monitor]) {
        let ids = Set(monitors.map(\.id))
        guard ids != announcedDisplays else { return }
        announcedDisplays = ids
        displayAnnouncement?.cancel()
        let names = monitors.map { LuaValue.string($0.name) }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.events.emit("displays_changed", ["count": .number(Double(names.count)), "monitors": .array(names)])
            }
        }
        displayAnnouncement = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func defaultWorkspace(display index: Int, name: String, main: Int, taken: [String]) -> String? {
        workspaceRules.sorted { $0.key < $1.key }.first { entry in
            entry.value.isDefault && !taken.contains(entry.key)
                && entry.value.monitor.map { MonitorSelector.matches($0, index: index, name: name, mainIndex: main) } == true
        }?.key
    }

    private func unusedWorkspaceName(taken: [String], display index: Int, name: String, main: Int) -> String {
        let used = Set(monitors.map(\.workspace)).union(taken)
        return (1...).lazy.map(String.init).first { candidate in
            !used.contains(candidate)
                && (workspaceRules[candidate]?.monitor.map { MonitorSelector.matches($0, index: index, name: name, mainIndex: main) } ?? true)
        }!
    }

    func workspace(_ name: String) -> Workspace {
        if let existing = workspaces[name] { return existing }
        let created = Workspace(name: name, kind: workspaceLayouts[name] ?? settings.layout, settings: settings(forWorkspace: name))
        workspaces[name] = created
        return created
    }

    /// A tiled window that is not where wm put it (macOS shrank it after a display change or a wake, or the app restored its own
    /// size) gets its frame again: the applier and the watcher would otherwise skip it, as they think it is there.
    private func resendIfDrifted(_ info: WindowInfo, _ managed: ManagedWindow) {
        // A window that wm parked on purpose (zen, a drag picture) is at the corner by design; any other one is not.
        guard !managed.floating, !managed.isOutOfLayout, !lastParked.contains(info.id), !managed.minimized, !managed.nativeFullscreen,
              managed.workspaceVisible(self), modifierDrag?.window != info.id, !applier.isBusy(info.id),
              // A window that the user drags by its title bar is where the user puts it, until the drop.
              titleBarPress?.id != info.id, dragDrop?.dragged != info.id,
              animator.isSettled(info.id), !applier.isGliding(info.id), let sent = applier.sentFrame(info.id) else { return }
        // A window over a whole display, menu bar included, was put there by its app: it is going into fullscreen, and the flag
        // that says so comes a moment later. Writing the tile now would pull it out of the animation. The window is looked at
        // again a few times; one that stays there without the flag (a borderless fullscreen) is left as the app has it.
        let displays = monitors.map(\.frame)
        if MonitorGeometry.coversDisplay(info.frame, displays: displays), !MonitorGeometry.coversDisplay(sent, displays: displays) {
            let checks = coverChecks[info.id, default: 0]
            if checks < Self.coverRechecks {
                coverChecks[info.id] = checks + 1
                Log.write(.debug, "window \(info.id) (\(info.appName)) covers a whole display: waiting to see whether it goes fullscreen", source: "layout", prefix: "wmd")
                checkDriftSoon()
            }
            return
        }
        coverChecks[info.id] = nil
        minimumSizes.observe(info.id, actual: info.frame.size)
        guard drift.shouldResend(info.id, actual: info.frame, sent: sent) else {
            // The app will not take the size: it moves inside the screen, at the relayout after this.
            if drift.isExhausted(info.id, sent: sent), minimumSizes.record(info.id, actual: info.frame.size, sent: sent.size) {
                Log.write(.debug, "window \(info.id) (\(info.appName)) keeps \(info.frame.size), not \(sent.size)", source: "layout", prefix: "wmd")
                checkDriftSoon()
            }
            return
        }
        Log.write(.debug, "window \(info.id) (\(info.appName)) is at \(info.frame), not \(sent): sending the frame again", source: "layout", prefix: "wmd")
        applier.resend(info.id, pid: info.pid)
        checkDriftSoon()
    }

    /// wm hears of no move or resize, so a window that refused a frame would go unnoticed until something else changes.
    /// The wait is longer than an animation and the move that an app draws itself.
    func checkDriftSoon() {
        guard driftCheck == nil else { return }
        driftCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            self?.driftCheck = nil
            self?.scheduleRefresh()
        }
    }

    /// A floating window of a shown workspace that sits at the parking corner although wm did not park it: the write that put it
    /// back was lost, or the window was saved that way. It goes to its own place, or to the middle of the screen when it has none.
    /// The corner is never taken for the place of the window.
    private func bringBackFromCorner(_ info: WindowInfo, _ managed: ManagedWindow) {
        guard !lastParked.contains(info.id), !managed.isOutOfLayout, !managed.minimized, !managed.nativeFullscreen,
              managed.workspaceVisible(self), workspace(managed.workspace).fullscreen != info.id,
              modifierDrag?.window != info.id, titleBarPress?.id != info.id, dragDrop?.dragged != info.id,
              !applier.isBusy(info.id), !applier.isGliding(info.id), animator.isSettled(info.id),
              let area = (monitor(showing: managed.workspace) ?? focusedMonitor)?.workArea else { return }
        let corner = hiddenCorner()
        guard let frame = managed.floatFrame.flatMap({ MonitorGeometry.isParked($0, corner: corner) ? nil : $0 })
                ?? FloatGeometry.unparked(info.frame, corner: corner, in: area),
              drift.shouldResend(info.id, actual: info.frame, sent: frame) else { return }
        Log.write(.debug, "window \(info.id) (\(info.appName)) is at \(info.frame) on a shown workspace: putting it at \(frame)", source: "layout", prefix: "wmd")
        setFloatFrame(info.id, frame)
        applier.resend(info.id, pid: info.pid)
    }

    /// Makes the next relayout write the size and the position of every tiled window of the workspace, also when wm thinks that
    /// the window is already there.
    func resendLaidOut(onWorkspace name: String) {
        for (id, managed) in windows where managed.workspace == name && !managed.floating && !managed.isOutOfLayout {
            // The app is asked again for its share: it may take a smaller size than it did before.
            minimumSizes.forget(id)
            drift.forget(id)
            applier.resend(id, pid: managed.info.pid)
        }
    }

    /// Brings every floating window of the workspace fully onto its screen, at its own size when that fits. Each one is
    /// written again: an app or a drag may have moved it from where wm last put it.
    func fitFloating(onWorkspace workspace: Workspace) {
        guard let area = monitor(showing: workspace.name)?.workArea ?? workspace.shownArea else { return }
        for (id, managed) in windows where managed.workspace == workspace.name && managed.floating && !managed.isOutOfLayout {
            guard let current = managed.floatFrame ?? currentFrame(of: id) else { continue }
            let frame = FloatGeometry.unparked(current, corner: hiddenCorner(), in: area) ?? current
            setFloatFrame(id, FloatGeometry.fitted(frame, in: area))
            applier.resend(id, pid: managed.info.pid)
        }
    }

    private func reconcile(_ infos: [WindowInfo], unread: Set<pid_t>, hidden: Set<pid_t>) {
        var seen: Set<WindowID> = []
        for info in infos {
            seen.insert(info.id)
            goneSince[info.id] = nil
            if var managed = windows[info.id] {
                let titleChanged = info.title != managed.info.title
                if titleChanged {
                    events.emit("window_title", ["id": .number(Double(info.id)), "app": .string(info.bundleID), "title": .string(info.title)])
                }
                managed.info = info
                if managed.appHidden { setAppHidden(info.id, false) }
                if isNative { nativeObserve(info.id) }
                if info.isMinimized != managed.minimized { setMinimized(info.id, info.isMinimized) }
                let fullscreenChanged = info.isFullscreen != managed.nativeFullscreen
                if fullscreenChanged { setNativeFullscreen(info.id, info.isFullscreen) }
                windows[info.id]?.info = managed.info
                let parked = MonitorGeometry.isParked(info.frame, corner: hiddenCorner())
                if managed.floating, !fullscreenChanged, !managed.isOutOfLayout, !parked, managed.workspaceVisible(self), !applier.isGliding(info.id),
                   workspace(managed.workspace).fullscreen != info.id {
                    if let until = openingHold[info.id], ProcessInfo.processInfo.systemUptime < until {
                        if let chosen = managed.floatFrame, !sameFrame(info.frame, chosen) { applier.forget(info.id) }
                    } else {
                        openingHold[info.id] = nil
                        windows[info.id]?.floatFrame = info.frame
                    }
                }
                if parked, managed.floating { bringBackFromCorner(info, managed) }
                resendIfDrifted(info, managed)
                if titleChanged {
                    reevaluateDynamicRules(info.id)
                    recheckOpeningRule(info.id)
                }
                continue
            }
            detect(info)
        }
        skippedWindows.formIntersection(seen)
        let missing = windows.keys.filter { !seen.contains($0) }
        let system = missing.isEmpty ? [] : Self.systemWindowIDs()
        for id in missing { reconcileMissing(id, unread: unread, hidden: hidden, inSystemList: system.contains(id)) }
    }

    /// A debug build says when a window's record and the layouts disagree, which shows as a window on the wrong workspace or a
    /// hole in a layout. It only logs: the user's windows stay where they are.
    private func checkLayoutInvariants() {
        let records = windows.mapValues {
            LayoutInvariants.Window(workspace: $0.workspace, tiled: !$0.floating && !$0.isOutOfLayout)
        }
        let spaces = workspaces.mapValues {
            LayoutInvariants.Workspace(engine: $0.engine.windows, fullscreen: $0.fullscreen, maximized: $0.maximized)
        }
        for problem in LayoutInvariants.problems(windows: records, workspaces: spaces) {
            Log.write(.warn, "layout out of step: \(problem)", source: "invariants")
        }
    }

    private func reconcileMissing(_ id: WindowID, unread: Set<pid_t>, hidden: Set<pid_t>, inSystemList: Bool) {
        // The Space of a layer is not a desktop, so macOS would answer "gone" for a window that is still on screen.
        let layered = LayerSpaces.holds(id) && WindowList.stacking().contains { $0.id == id }
        let place = layered ? .elsewhere : WindowSpace.place(of: id)
        let now = ProcessInfo.processInfo.systemUptime
        // The system lists the window, the Accessibility API does not: it may be between two Spaces, or the app left it out for a
        // moment. Either way it gets the grace before wm forgets it and its workspace.
        let missing = place == .gone || (place == .here && inSystemList)
        let started = missing && goneSince[id] == nil
        goneSince[id] = missing ? goneSince[id] ?? now : nil
        let appHidden = windows[id].map { hidden.contains($0.info.pid) } ?? false
        let forgotten = shouldForgetMissingWindow(
            appUnreadable: windows[id].map { unread.contains($0.info.pid) } ?? false,
            appHidden: appHidden, inSystemList: inSystemList, place: place, goneFor: goneSince[id].map { now - $0 } ?? 0)
        if forgotten {
            Log.write(.debug, "window closed: id=\(id) place=\(place) inSystemList=\(inSystemList)", source: "window")
            forget(id)
            return
        }
        if appHidden { setAppHidden(id, true) }
        if started {
            // No event may follow a real close, so look again when the grace is over.
            DispatchQueue.main.asyncAfter(deadline: .now() + spaceTransitionGrace + 0.05) { [weak self] in
                MainActor.assumeIsolated { self?.scheduleRefresh() }
            }
        }
    }

    private static func systemWindowIDs() -> Set<WindowID> {
        let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(list.compactMap { ($0[kCGWindowNumber as String] as? Int).map { WindowID($0) } })
    }

    private func detect(_ info: WindowInfo) {
        guard !LayerSpaces.isPartOfHidden(info.id) else { return }
        guard info.kind != .ignored else {
            if didFirstScan, skippedWindows.insert(info.id).inserted {
                let app = info.bundleID.isEmpty ? "(no bundle id)" : info.bundleID
                Log.write(
                    .debug,
                    "window skipped: id=\(info.id) app=\(app) name=\(info.appName) title=\(Log.title(info.title)) role=\(info.role) subrole=\(info.subrole.isEmpty ? "(none)" : info.subrole) identifier=\(info.identifier.isEmpty ? "(none)" : info.identifier) fullscreen=\(info.isFullscreen) buttons=\(info.hasTitleButtons) resizable=\(info.isResizable) menu-only=\(info.holdsOnlyMenu)",
                    source: "window")
            }
            return
        }
        if let saved = restoreMatch(for: info) {
            adoptRestored(info, as: saved)
            return
        }
        if let saved = activeRestore?.windows.first(where: { $0.id == info.id && $0.bundleID == info.bundleID }) {
            adopt(info, as: saved)
            return
        }
        var rule = matchingRule(info)
        let spawn = takeSpawnRule(for: info)
        if let spawn { rule = rule.map { $0.merging(spawn) } ?? spawn }
        // An app that quit and came back (an update, a crash) restores its windows as new ones: each takes the place of a
        // window that the app had before, not the workspace that shows now.
        // A window that the app left out of its list and lists again has the same id: it goes back where it was.
        let uptime = ProcessInfo.processInfo.systemUptime
        let sameWindow = didFirstScan ? recentlyClosed.takeSame(id: info.id, pid: info.pid, now: uptime) : nil
        let byApp = didFirstScan && sameWindow == nil
            ? recentlyClosed.takeMatch(bundleID: info.bundleID, pid: info.pid, title: info.title, now: uptime) : nil
        let reopened = sameWindow ?? byApp?.place
        // The workspace of a closed window of the app is a fair guess for a new one. Its floating state and frame are its own:
        // they pass on only to the window itself, or to one with the same title.
        let reopenedIsThis = sameWindow != nil || byApp?.sameTitle == true
        let remembered = didFirstScan ? memory.match(app: info.bundleID, title: info.title) : nil
        let host = didFirstScan && remembered == nil && rule?.workspace == nil && rule?.monitor == nil ? swallowHost(for: info) : nil
        let last = didFirstScan && remembered == nil && settings.floating.rememberPosition && rule?.float == true && rule?.size == nil
            ? floatMemory.last(app: info.bundleID, title: info.title) : nil
        let home = monitor(containing: CGPoint(x: info.frame.midX, y: info.frame.midY)) ?? focusedMonitor
        let ruleMonitor = rule?.monitor.flatMap(monitor(matching:))
        let lastMonitor = last?.monitor.flatMap(monitor(matching:))
        let fromHost: String? = host.flatMap { windows[$0]?.workspace }
        let fromRules: String? = rule?.workspace ?? ruleMonitor.map(activeWorkspace(of:)) ?? lastMonitor.map(activeWorkspace(of:))
        let fromPlace: String? = nativeWorkspace(ofWindow: info.id) ?? home.map(activeWorkspace(of:))
        let asked: String? = spawn?.workspace ?? spawn?.monitor.flatMap(monitor(matching:)).map(activeWorkspace(of:))
        let workspaceName = openingWorkspace(
            host: fromHost, sameWindow: sameWindow?.workspace, asked: asked, reopened: byApp?.place.workspace, remembered: remembered?.workspace,
            rule: fromRules, place: fromPlace)
        let rememberedMonitor = remembered?.monitor.flatMap(monitor(matching:))
        let monitor = monitor(showing: workspaceName) ?? rememberedMonitor ?? focusedMonitor
        let opening = workspace(workspaceName)
        let layout = rule?.layout.flatMap { opening.engine.windows.isEmpty ? $0 : nil } ?? opening.kind
        let floatsByDefault = layout == .floating
        var floating = (reopenedIsThis ? reopened?.floating : nil) ?? remembered?.floating ?? host.flatMap { windows[$0]?.floating } ?? (info.kind == .floating || (rule?.float ?? floatsByDefault))
        var floatFrame: CGRect?
        if reopenedIsThis, let reopened, floating, let frame = reopened.floatFrame {
            floatFrame = frame
        } else if let remembered {
            if floating, let frame = remembered.frame, let area = monitor?.workArea { floatFrame = WindowMemory.absolute(frame, in: area) }
        } else if let host, floating, let frame = windows[host]?.floatFrame {
            floatFrame = frame
        } else if let last, let area = monitor?.workArea {
            floatFrame = WindowMemory.absolute(last.frame, in: area)
        } else if let area = monitor?.workArea, rule?.size != nil || rule?.center == true {
            floating = rule?.float != false
            floatFrame = Self.ruleFloatFrame(size: rule?.size, center: rule?.center == true, from: info.frame, in: area)
        } else if floating, floatsByDefault, didFirstScan {
            let others = windows.filter { $0.value.workspace == workspaceName && $0.value.floating && !$0.value.isOutOfLayout }.keys.sorted()
            var context = layoutContext(forWorkspace: workspaceName)
            context.gaps = settings(forWorkspace: workspaceName).gaps.effective(tiledCount: others.count + 1)
            floatFrame = tilingFrame(
                for: info.id, among: others, after: opening.history.first(where: others.contains),
                settings: settings(forWorkspace: workspaceName), context: context)
        }
        var placed = floatFrame ?? (floating ? info.frame : nil)
        if didFirstScan, floating, let frame = placed, let area = monitor?.workArea, let fitted = fittedFrame(frame, in: area) {
            placed = fitted
        }
        // A window that opens at the parking corner (found there after a restart) is not placed there.
        if floating, let frame = placed, let area = monitor?.workArea, let healed = FloatGeometry.unparked(frame, corner: hiddenCorner(), in: area) {
            placed = healed
        }
        windows[info.id] = ManagedWindow(
            info: info, workspace: workspaceName, floating: floating, minimized: info.isMinimized, nativeFullscreen: info.isFullscreen,
            floatFrame: info.isFullscreen ? nil : placed)
        if isNative {
            placedSpace[info.id] = NativeSpaces.space(of: info.id)
            if !info.isFullscreen { _ = nativeDesktop(of: workspaceName, create: true) }
        }
        if didFirstScan, floating, !info.isMinimized, !info.isFullscreen, let placed, !sameFrame(placed, info.frame) { holdOpeningPlace(of: info.id) }
        let dynamic = dynamicRuleIndices(for: info)
        if !dynamic.isEmpty {
            _ = dynamicTracker.update(window: info.id, matching: dynamic, now: ProcessInfo.processInfo.systemUptime)
            dynamicSaved[info.id] = (floating: info.kind == .floating || floatsByDefault, floatFrame: nil, border: nil, dim: nil)
        }
        windows[info.id]?.borderColors = rule?.border
        windows[info.id]?.dim = rule?.dim
        pendingOnEmpty.remove(workspaceName)
        if didFirstScan, remembered == nil, !reopenedIsThis, host == nil, !info.isFullscreen, hasTitleRule(for: info) {
            openingRuleCheck[info.id] = (until: uptime + OpeningRuleCheck.window, opened: floating)
            // Nothing tells wm that a title changed, so it looks again while the title may still settle.
            for delay in [0.5, 1.5] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    MainActor.assumeIsolated { self?.scheduleRefresh() }
                }
            }
        }
        if didFirstScan {
            let app = info.bundleID.isEmpty ? "(no bundle id)" : info.bundleID
            Log.write(
                .debug,
                "window opened: id=\(info.id) app=\(app) name=\(info.appName) title=\(Log.title(info.title)) workspace=\(workspaceName) floating=\(floating) rule=\(Self.describe(rule))\(remembered == nil ? "" : " remembered=yes")\(reopened == nil ? "" : " reopened=yes")",
                source: "window")
        }
        let target = workspace(workspaceName)
        if let layout = rule?.layout.map({ existing($0, in: workspaceName) }), target.engine.windows.isEmpty { target.kind = layout; target.engine = makeEngine(layout, settings: settings(forWorkspace: workspaceName)) }
        if let host {
            swallow(host, by: info.id, in: target)
        } else if !floating, !info.isMinimized, !info.isFullscreen {
            let anchor = target.history.first { windows[$0]?.workspace == workspaceName && !(windows[$0]?.floating ?? true) }
            let split = presplit(target, anchor: anchor, new: info.id)
            target.engine.insert(info.id, after: split)
            if let width = remembered?.columnWidth ?? rule?.width {
                _ = target.engine.perform(.columnWidth(.fraction(width)), focused: info.id, in: layoutContext(forWorkspace: workspaceName))
            }
            if let size = remembered?.pseudo, target.kind == .tiling { target.pseudo[info.id] = size }
            if remembered?.maximized ?? (rule?.maximize == true) { maximizeOnOpen(info.id, in: target) }
        }
        if remembered == nil, rule?.focus == false, let previous = focused, previous != info.id { refocusAfterRefresh = previous }
        animator.seed(info.id, at: info.frame)
        events.emit("window_open", ["id": .number(Double(info.id)), "app": .string(info.bundleID), "title": .string(info.title), "workspace": .string(workspaceName)])
        if info.isFullscreen { setNativeFullscreen(info.id, true) }
        var commands = rule?.commands ?? []
        if remembered?.strip == .vertical, !floating, target.kind == .scrolling { commands.append("window send strip vertical") }
        withoutLayoutHistory {
            for command in commands { runRuleCommand?(command.split(separator: " ").map(String.init), info.id) }
        }
        if let remembered {
            if remembered.sticky == true, floating {
                windows[info.id]?.sticky = true
                windows[info.id]?.stickyMonitor = monitor?.id
            }
            if floating { windows[info.id]?.layer = remembered.layer }
            for name in remembered.marks { setMark(name, on: info.id) }
            focus(info.id)
        }
    }

    private func holdOpeningPlace(of id: WindowID) {
        openingHold[id] = ProcessInfo.processInfo.systemUptime + Self.openingHoldSeconds
        for delay in [0.25, 0.7, 1.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.openingHold[id] != nil else { return }
                    self.scheduleRefresh()
                }
            }
        }
    }

    func rememberWindow(_ id: WindowID, withTitle: Bool) -> MemorizedWindow? {
        guard let managed = windows[id], !managed.isOutOfLayout else { return nil }
        let space = workspace(managed.workspace)
        let shown = monitor(showing: managed.workspace)
        var frame: RelativeFrame?
        if managed.floating, let area = (shown ?? focusedMonitor)?.workArea, let current = managed.floatFrame ?? currentFrame(of: id) {
            frame = WindowMemory.relative(current, in: area)
        }
        let scrolling = managed.floating ? nil : space.engine as? ScrollingEngine
        let strip = scrolling?.strip(of: id)
        let entry = MemorizedWindow(
            app: managed.info.bundleID, appName: managed.info.appName, title: withTitle ? managed.info.title : nil,
            workspace: managed.workspace, monitor: shown?.name, floating: managed.floating, frame: frame, maximized: isMaximized(id),
            pseudo: space.pseudo[id], columnWidth: strip == .horizontal ? scrolling?.columnSize(of: id) : nil, strip: strip,
            marks: marks(of: id), sticky: managed.sticky ? true : nil, layer: managed.layer)
        memory.remember(entry)
        saveMemory()
        return entry
    }

    func forgetWindow(_ id: WindowID, withTitle: Bool) -> Bool {
        guard let info = windows[id]?.info else { return false }
        let removed = memory.forget(app: info.bundleID, title: withTitle ? info.title : nil)
        if removed { saveMemory() }
        return removed
    }

    func forgetMemory(appNamed name: String, title: String?, allTitles: Bool) -> [MemorizedWindow] {
        let removed = memory.forget(appNamed: name, title: title, allTitles: allTitles)
        if !removed.isEmpty { saveMemory() }
        return removed
    }

    func clearMemory() -> Int {
        let count = memory.clear()
        if count > 0 { saveMemory() }
        return count
    }

    private func saveMemory() {
        do { try MemoryStore.write(memory) } catch { Log.write(.error, "cannot save \(MemoryStore.url.path): \(error)", source: "memory", prefix: "wmd") }
    }

    private func presplit(_ space: Workspace, anchor: WindowID?, new id: WindowID) -> WindowID? {
        let tiling = settings(forWorkspace: space.name).tiling
        guard space.kind == .tiling, tiling.smartSplit || tiling.splitUnderPointer,
              let engine = space.engine as? DwindleEngine, engine.preselection == nil,
              let pointer = CGEvent(source: nil)?.location else { return anchor }
        var chosen = anchor
        if tiling.splitUnderPointer {
            var frames: [WindowID: CGRect] = [:]
            for other in engine.windows where other != id { frames[other] = currentFrame(of: other) }
            chosen = windowUnder(pointer, in: frames) ?? anchor
        }
        guard let chosen, let frame = currentFrame(of: chosen), frame.contains(pointer) else { return anchor }
        _ = space.engine.perform(.preselect(smartSplitSide(of: frame, at: pointer)), focused: chosen, in: layoutContext(forWorkspace: space.name))
        return chosen
    }

    private var activeRestore: SavedState? { hasConfig ? pendingRestore : nil }

    /// The config changed `workspaces` while wm was not running: the saved windows keep their workspaces in the new mode.
    private func changeMode(of saved: SavedState) {
        pendingRestore?.mode = settings.workspaceMode.rawValue
        if isNative {
            let shown = saved.monitors.compactMap { key, name in UInt32(key).map { ($0, name) } }
            movesToDesktops = Dictionary(uniqueKeysWithValues: shown)
        } else if StateStore.isSameBoot(saved.bootTime), let main = NativeSpaces.listings().first(where: { $0.display.displayID == CGMainDisplayID() }) {
            // An app does not list its windows of another desktop, so they come here before the first read.
            let ids = saved.windows.map(\.id).filter { id in NativeSpaces.space(of: id).map { $0 != main.display.current } == true }
            guard !ids.isEmpty, NativeSpaces.move(ids, to: main.display.current) else { return }
            for _ in 0..<50 where ids.contains(where: { NativeSpaces.space(of: $0) != main.display.current }) { usleep(20_000) }
        }
    }

    private func restoredWorkspace(of display: UInt32, name: String, taken: [String]) -> String? {
        guard let saved = activeRestore else { return nil }
        if !StateStore.isSameBoot(saved.bootTime) {
            let named = (saved.monitorNames ?? [:]).filter { $0.value == name }
            if named.count == 1, let key = named.keys.first, let workspace = saved.monitors[key], !taken.contains(workspace) { return workspace }
        }
        guard let workspace = saved.monitors[String(display)], !taken.contains(workspace) else { return nil }
        return workspace
    }

    private func beginRebootRestore() {
        guard !rebootStarted, let saved = activeRestore, !StateStore.isSameBoot(saved.bootTime) else { return }
        rebootStarted = true
        pendingRestore = nil
        var mapping: [WindowID: WindowID] = [:]
        for entry in saved.windows { mapping[entry.id] = Placeholder.id(for: entry.id) }
        for (name, savedSpace) in saved.workspaces {
            let space = workspace(name)
            restore(savedSpace.layout, to: space)
            space.engine.relabel(mapping)
            space.history = savedSpace.history.compactMap { mapping[$0] }
            space.maximized = Set(savedSpace.maximized.compactMap { mapping[$0] })
            space.arrivalMaximized = restoredArrival(
                saved: savedSpace.arrivalMaximized?.compactMap { mapping[$0] }, maximized: space.maximized, tiled: Set(space.engine.windows))
            space.fullscreen = savedSpace.fullscreen.flatMap { mapping[$0] }
            if var groups = savedSpace.groups {
                groups.prune(keeping: Set(mapping.keys))
                groups.relabel(mapping)
                space.groups = groups
            }
            if let kind = workspaceLayouts[name], saved.configLayouts[name] != kind, kind != space.kind { rebuild(space, as: kind) }
        }
        waitFor(saved.windows, session: nil, patience: Self.rebootPatience)
    }

    private static let rebootPatience: TimeInterval = 120
    private static let sessionPatience: TimeInterval = 60

    /// The windows of a session that are not open yet. Their layouts must hold a placeholder for each of them.
    func beginSessionRestore(_ name: String, waiting: [SavedWindow]) {
        waitFor(waiting, session: name, patience: Self.sessionPatience)
        if waiting.isEmpty { finishRestoring() }
    }

    private func waitFor(_ saved: [SavedWindow], session: String?, patience: TimeInterval) {
        restoreSerial += 1
        let serial = restoreSerial
        restoring = PendingWindows(
            waiting: Dictionary(uniqueKeysWithValues: saved.enumerated().map { ($0.offset, $0.element) }), session: session, serial: serial)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(patience * 1_000_000_000))
            if restoring?.serial == serial { finishRestoring() }
        }
    }

    private func restoreMatch(for info: WindowInfo) -> SavedWindow? {
        guard let waiting = restoring?.waiting else { return nil }
        let candidates = waiting.map {
            RestoreCandidate(key: $0.key, bundleID: $0.value.bundleID, title: $0.value.title ?? "", order: $0.value.order ?? $0.key)
        }
        guard let best = bestRestoreMatch(bundleID: info.bundleID, title: info.title, among: candidates) else { return nil }
        let saved = waiting[best.key]
        restoring?.waiting[best.key] = nil
        return saved
    }

    private func adoptRestored(_ info: WindowInfo, as saved: SavedWindow) {
        let placeholder = Placeholder.id(for: saved.id)
        windows[info.id] = ManagedWindow(
            info: info, workspace: saved.workspace, floating: saved.floating, minimized: info.isMinimized,
            nativeFullscreen: info.isFullscreen,
            floatFrame: saved.floatFrame ?? (saved.floating && !info.isFullscreen ? info.frame : nil), sticky: saved.floating && saved.sticky == true, stickyMonitor: saved.stickyMonitor,
            layer: saved.floating ? saved.layer : nil)
        for name in saved.marks ?? [] { marks[name] = info.id }
        let space = workspace(saved.workspace)
        space.engine.relabel([placeholder: info.id])
        space.history = space.history.map { $0 == placeholder ? info.id : $0 }
        space.groups.relabel([placeholder: info.id])
        let arrives = space.arrivalMaximized == placeholder
        if space.maximized.remove(placeholder) != nil {
            space.maximized.insert(info.id)
            if arrives { space.arrivalMaximized = info.id }
        }
        if space.fullscreen == placeholder { space.fullscreen = info.id }
        if saved.floating || info.isMinimized || info.isFullscreen {
            space.engine.remove(info.id)
        } else if !space.engine.windows.contains(info.id) {
            space.engine.insert(info.id, after: space.history.first { $0 != info.id && windows[$0] != nil })
        }
        animator.seed(info.id, at: info.frame)
        if restoring?.waiting.isEmpty == true { finishRestoring() }
    }

    private func finishRestoring() {
        guard let finished = restoring else { return }
        restoring = nil
        if let session = finished.session {
            let missing = Set(finished.waiting.values.map(\.bundleID)).sorted()
            events.emit("session_done", ["name": .string(session), "missing": .string(missing.joined(separator: " "))])
        }
        for space in workspaces.values {
            for id in space.engine.windows where Placeholder.isPlaceholder(id) { space.engine.remove(id) }
            space.history.removeAll { Placeholder.isPlaceholder($0) }
            space.maximized = space.maximized.filter { !Placeholder.isPlaceholder($0) }
            if let full = space.fullscreen, Placeholder.isPlaceholder(full) { space.fullscreen = nil }
            space.groups.prune(keeping: Set(space.groups.groups.flatMap(\.members).filter { !Placeholder.isPlaceholder($0) }))
        }
        relayout()
        saveState()
    }

    private func adopt(_ info: WindowInfo, as saved: SavedWindow) {
        windows[info.id] = ManagedWindow(
            info: info, workspace: saved.workspace, floating: saved.floating, minimized: info.isMinimized,
            nativeFullscreen: info.isFullscreen,
            floatFrame: saved.floatFrame ?? (saved.floating && !info.isFullscreen ? info.frame : nil), sticky: saved.floating && saved.sticky == true, stickyMonitor: saved.stickyMonitor,
            layer: saved.floating ? saved.layer : nil)
        for name in saved.marks ?? [] { marks[name] = info.id }
        windows[info.id]?.swallowedBy = saved.swallowedBy
        if saved.isPrivate == true {
            windows[info.id]?.isPrivate = true
            updateLayers()
        }
        _ = workspace(saved.workspace)
        adopted.insert(info.id)
        animator.seed(info.id, at: info.frame)
    }

    private func finishRestore() {
        guard let saved = pendingRestore else { return }
        guard hasConfig else { return }
        pendingRestore = nil
        // A swallowed terminal stays parked behind its program, when both came back; else it is a window like any other.
        for id in adopted {
            guard let child = windows[id]?.swallowedBy else { continue }
            if windows[child] != nil, adopted.contains(child) {
                windows[child]?.swallows = id
                swallowedAt[child] = ProcessInfo.processInfo.systemUptime
            } else {
                windows[id]?.swallowedBy = nil
            }
        }
        for name in Set(adopted.compactMap { windows[$0]?.workspace }) {
            guard let savedSpace = saved.workspaces[name] else { continue }
            let space = workspace(name)
            restore(savedSpace.layout, to: space)
            let tiled = Set(windows.filter { $0.value.workspace == name && !$0.value.floating && !$0.value.isOutOfLayout }.keys)
            for id in space.engine.windows where !tiled.contains(id) { space.engine.remove(id) }
            for id in tiled.subtracting(space.engine.windows).sorted() { space.engine.insert(id, after: space.engine.windows.last) }
            space.history = savedSpace.history.filter { windows[$0]?.workspace == name }
            space.maximized = Set(savedSpace.maximized.filter(tiled.contains))
            space.arrivalMaximized = restoredArrival(saved: savedSpace.arrivalMaximized, maximized: space.maximized, tiled: tiled)
            space.fullscreen = savedSpace.fullscreen.flatMap { windows[$0]?.workspace == name ? $0 : nil }
            if let kind = workspaceLayouts[name], saved.configLayouts[name] != kind, kind != space.kind { rebuild(space, as: kind) }
        }
        // Apart from the layouts: an empty group of a workspace without windows comes back too.
        for (name, savedSpace) in saved.workspaces {
            guard var groups = savedSpace.groups, !groups.isEmpty else { continue }
            groups.prune(keeping: Set(windows.filter { $0.value.workspace == name }.keys))
            workspace(name).groups = groups
        }
        adopted = []
    }

    func snapshot() -> SavedState {
        var order: [WindowID: Int] = [:]
        for name in workspaces.keys.sorted() {
            for id in workspaces[name]!.engine.windows where order[id] == nil { order[id] = order.count }
        }
        for id in windows.keys.sorted() where order[id] == nil { order[id] = order.count }
        return SavedState(
            mode: settings.workspaceMode.rawValue,
            windows: windows.sorted { $0.key < $1.key }.map {
                SavedWindow(
                    id: $0.key, bundleID: $0.value.info.bundleID, workspace: $0.value.workspace, floating: $0.value.floating,
                    floatFrame: $0.value.floatFrame, marks: marks(of: $0.key), title: $0.value.info.title, order: order[$0.key],
                    sticky: $0.value.sticky ? true : nil, stickyMonitor: $0.value.sticky ? $0.value.stickyMonitor : nil, layer: $0.value.layer,
                    isPrivate: $0.value.isPrivate ? true : nil, swallowedBy: $0.value.swallowedBy)
            },
            workspaces: workspaces.mapValues {
                SavedWorkspace(
                    layout: $0.savedLayout, history: $0.history, maximized: $0.maximized.sorted(), fullscreen: $0.fullscreen,
                    groups: $0.groups.isEmpty ? nil : $0.groups, arrivalMaximized: $0.arrivalMaximized.map { [$0] } ?? [])
            },
            monitors: Dictionary(uniqueKeysWithValues: monitors.map { (String($0.id), $0.workspace) }),
            configLayouts: workspaceLayouts,
            bootTime: StateStore.bootTime(),
            monitorNames: Dictionary(uniqueKeysWithValues: monitors.map { (String($0.id), $0.name) }),
            desktops: givenDesktops.isEmpty ? nil : givenDesktops)
    }

    func saveState() {
        saveTimer?.invalidate()
        saveTimer = nil
        guard pendingRestore == nil, restoring == nil, !windows.isEmpty else { return }
        do {
            let data = try StateStore.encode(snapshot())
            guard data != lastSaved else { return }
            try StateStore.write(data)
            lastSaved = data
        } catch {
            Log.write(.error, "cannot save state: \(error)", source: "state", prefix: "wmd")
        }
    }

    /// Every change of the groups of a workspace goes through here, so it is saved and the sidebar hears of it.
    @discardableResult
    func editGroups<T>(of space: Workspace, _ edit: (inout WindowGroups) -> T) -> T {
        let before = space.groups
        let result = edit(&space.groups)
        if space.groups != before {
            scheduleSave()
            events.emit("group_changed", ["workspace": .string(space.name)])
        }
        return result
    }

    private func scheduleSave() {
        guard saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveState() }
        }
    }

    /// The `launch` list of each workspace: starts the apps that do not run, and sends the first window of each to its workspace
    /// without taking the focus. It runs once for each start of wm, not at every reload of the config.
    func launchWorkspaceApps() {
        for (name, rule) in workspaceRules.sorted(by: { $0.key < $1.key }) {
            for app in rule.launch where !isAppRunning(app) {
                guard AppLauncher.launch(app) else {
                    Log.write(.warn, "workspace \(name): cannot find the app \(app)", source: "launch")
                    continue
                }
                // No process to wait for (-1): the window is found by the app, and the claim runs out after 30 seconds.
                expectWindow(from: -1, options: ExecOptions(rule: WindowRule(workspace: name, focus: false, stop: true), timeout: 30, app: app))
            }
        }
    }

    /// Shows the workspace `name` and opens the app at `url` there.
    func launch(_ url: URL, on name: String) {
        if let problem = workspaceProblem(for: name) { return Log.write(.warn, "cannot open \(url.lastPathComponent): \(problem)", source: "launch") }
        if SpecialWorkspace.isSpecial(name) {
            if specials[focusedMonitorID] != name { toggleSpecial(name) }
        } else {
            showWorkspace(name, on: focusedMonitorID)
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        // An app can take seconds to open its window, and the user can be on another workspace by then.
        guard let app = Bundle(url: url)?.bundleIdentifier else { return }
        expectWindow(from: -1, options: ExecOptions(rule: WindowRule(workspace: name, stop: true), timeout: 30, app: app))
    }

    private func isAppRunning(_ app: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier?.caseInsensitiveCompare(app) == .orderedSame || $0.localizedName?.caseInsensitiveCompare(app) == .orderedSame
        }
    }

    func expectWindow(from pid: Int32, options: ExecOptions) {
        let id = spawnClaims.add(
            pid: pid, app: options.app, value: options.rule, timeout: options.timeout, now: ProcessInfo.processInfo.systemUptime)
        DispatchQueue.main.asyncAfter(deadline: .now() + options.timeout + 0.1) { [weak self] in
            MainActor.assumeIsolated {
                guard self?.spawnClaims.expire(id: id) == true else { return }
                Log.write(.debug, "exec options expired: no window of pid \(pid) opened in \(options.timeout) s", source: "exec")
            }
        }
    }

    private func takeSpawnRule(for info: WindowInfo) -> WindowRule? {
        spawnClaims.take(
            pid: info.pid, bundleID: info.bundleID, appName: info.appName, now: ProcessInfo.processInfo.systemUptime,
            isDescendant: ProcessTree.isDescendant)
    }

    private func followSticky() {
        for id in windows.filter({ $0.value.sticky && !$0.value.isOutOfLayout }).keys {
            guard let managed = windows[id],
                  let monitor = monitors.first(where: { $0.id == managed.stickyMonitor }) ?? focusedMonitor else { continue }
            windows[id]?.stickyMonitor = monitor.id
            let active = activeWorkspace(of: monitor)
            guard managed.workspace != active else { continue }
            let left = workspace(managed.workspace)
            left.history.removeAll { $0 == id }
            if left.fullscreen == id { left.fullscreen = nil }
            windows[id]?.workspace = active
        }
    }

    private func zenWindow(in workspace: Workspace, focused: WindowID?) -> WindowID? {
        func usable(_ id: WindowID) -> Bool { windows[id].map { $0.workspace == workspace.name && !$0.isOutOfLayout } ?? false }
        if let focused, usable(focused) { return focused }
        return workspace.history.first(where: usable) ?? workspace.engine.windows.first(where: usable)
            ?? windows.keys.sorted().first(where: usable)
    }

    func setZen(_ on: Bool?) -> Bool {
        guard let space = focusedWorkspace else { return false }
        space.zen = on ?? !space.zen
        relayout()
        return space.zen
    }

    func monitor(matching spec: String) -> Monitor? {
        let mainIndex = monitors.firstIndex(where: \.isMain) ?? 0
        return monitors.enumerated().first { MonitorSelector.matches(spec, index: $0.offset, name: $0.element.name, mainIndex: mainIndex) }?.element
    }

    private func maximizeOnOpen(_ id: WindowID, in workspace: Workspace) {
        if workspace.engine is ScrollingEngine,
           workspace.engine.perform(.maximize, focused: id, in: layoutContext(forWorkspace: workspace.name)) { return }
        workspace.maximized.insert(id)
    }

    private static func describe(_ rule: WindowRule?) -> String {
        guard let rule else { return "none" }
        var parts: [String] = []
        if let name = rule.name { parts.append("name \(name)") }
        if let float = rule.float { parts.append(float ? "float" : "tile") }
        if let size = rule.size { parts.append("size \(size.width)x\(size.height)") }
        if rule.center { parts.append("center") }
        if let workspace = rule.workspace { parts.append("workspace \(workspace)") }
        if let layout = rule.layout { parts.append("layout \(layout.rawValue)") }
        if rule.maximize == true { parts.append("maximize") }
        if let width = rule.width { parts.append("width \(width)") }
        if let monitor = rule.monitor { parts.append("monitor \(monitor)") }
        if rule.focus == false { parts.append("no-focus") }
        if let border = rule.border { parts.append("border \(border.count == 1 ? "color" : "gradient")") }
        return parts.isEmpty ? "matched (no options)" : parts.joined(separator: ",")
    }

    static func ruleFloatFrame(size wanted: RuleSize?, center: Bool, from frame: CGRect, in area: CGRect) -> CGRect {
        var size = frame.size
        if let wanted {
            size.width = wanted.width <= 1 ? area.width * wanted.width : wanted.width
            size.height = wanted.height <= 1 ? area.height * wanted.height : wanted.height
        }
        var origin = frame.origin
        if center { origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2) }
        return CGRect(origin: origin, size: size)
    }

    /// Whether the workspace has a window of an app that is not hidden. A workspace with only hidden apps counts as empty.
    private func hasShownApp(_ name: String) -> Bool {
        windows.values.contains { $0.workspace == name && !$0.appHidden }
    }

    private func runOnEmptyIfEmpty(_ name: String) {
        guard let request = workspaceRules[name]?.onEmpty, !pendingOnEmpty.contains(name),
              !hasShownApp(name) else { return }
        pendingOnEmpty.insert(name)
        let wait = (request.options?.timeout ?? ExecOptions.defaultTimeout) + 0.5
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated { _ = self?.pendingOnEmpty.remove(name) }
        }
        Log.write(.debug, "workspace \(name) is shown with no window: running on_empty", source: "workspace")
        runOnEmpty?(request)
    }

    var persistentWorkspaces: Set<String> { Set(workspaceRules.filter(\.value.persistent).keys) }

    private func updateBadgeWatching() {
        let wanted = settings.urgent.enabled ? settings.urgent.interval : 0
        guard wanted != badgeInterval else { return }
        badgeTimer?.invalidate()
        badgeTimer = nil
        badgeInterval = wanted
        guard wanted > 0 else {
            urgent = UrgentTracker()
            return
        }
        badgeTimer = Timer.scheduledTimer(withTimeInterval: wanted, repeats: true) { [weak self] _ in
            DispatchQueue.global(qos: .utility).async {
                let badges = DockBadges.read()
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.badgesRead(badges) } }
            }
        }
    }

    private func badgesRead(_ badges: [String: String]) {
        guard badgeInterval > 0, tracker?.isPaused != true else { return }
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        for alert in urgent.update(badges: badges, frontmost: frontmost) {
            guard let id = windowOf(app: alert.app) else { continue }
            events.emit("window_urgent", [
                "id": .number(Double(id)), "app": .string(windows[id]?.info.bundleID ?? alert.app), "badge": .string(alert.badge),
            ])
        }
    }

    private func windowOf(app: String) -> WindowID? {
        let isApp = { (id: WindowID) -> Bool in
            guard let window = self.windows[id], !window.minimized, !window.appHidden, window.swallowedBy == nil else { return false }
            return window.info.bundleID.caseInsensitiveCompare(app) == .orderedSame || window.info.appName.caseInsensitiveCompare(app) == .orderedSame
        }
        return recent.first(where: isApp) ?? windows.keys.sorted().first(where: isApp)
    }

    func urgentWindow() -> WindowID? {
        urgent.urgentApps.lazy.compactMap { self.windowOf(app: $0) }.first
    }

    func previousWindowAnywhere() -> WindowID? {
        recent.first { $0 != focused && windows[$0].map { !$0.isOutOfLayout } == true }
    }

    private func swallowHost(for info: WindowInfo) -> WindowID? {
        guard settings.swallow.enabled, info.kind == .standard, !info.isMinimized, !info.isFullscreen else { return nil }
        let order = recent + windows.keys.sorted().filter { !recent.contains($0) }
        let candidates = order.compactMap { id -> Swallow.Candidate? in
            guard let window = windows[id], !window.isOutOfLayout else { return nil }
            return Swallow.Candidate(id: id, pid: window.info.pid, bundleID: window.info.bundleID, appName: window.info.appName)
        }
        return Swallow.host(
            bundleID: info.bundleID, appName: info.appName, ancestors: { ProcessTree.ancestors(of: info.pid) },
            candidates: candidates, focused: focused, settings: settings.swallow)
    }

    private func swallow(_ host: WindowID, by child: WindowID, in workspace: Workspace) {
        guard windows[host] != nil, let opened = windows[child] else { return }
        windows[host]?.swallowedBy = child
        windows[child]?.swallows = host
        swallowedAt[host] = ProcessInfo.processInfo.systemUptime
        if !opened.floating {
            workspace.engine.relabel([host: child])
            if let size = workspace.pseudo.removeValue(forKey: host) { workspace.pseudo[child] = size }
            let arrives = workspace.arrivalMaximized == host
            if workspace.maximized.remove(host) != nil {
                workspace.maximized.insert(child)
                if arrives { workspace.arrivalMaximized = child }
            }
            if workspace.fullscreen == host { workspace.fullscreen = child }
        }
        workspace.groups.relabel([host: child])
        workspace.history.removeAll { $0 == host }
        recent.removeAll { $0 == host }
        if focused == host { focused = child }
        Log.write(.debug, "window swallowed: id=\(child) took the place of terminal id=\(host)", source: "window")
        events.emit("window_swallow", ["id": .number(Double(child)), "terminal": .number(Double(host)), "workspace": .string(workspace.name)])
    }

    private func giveBackTerminal(of id: WindowID, _ child: ManagedWindow) -> WindowID? {
        guard let host = child.swallows, var terminal = windows[host], terminal.swallowedBy == id else { return nil }
        swallowedAt[host] = nil
        terminal.swallowedBy = nil
        terminal.workspace = child.workspace
        let workspace = workspace(child.workspace)
        if child.floating {
            terminal.floating = true
            terminal.floatFrame = child.floatFrame ?? terminal.floatFrame
        } else {
            terminal.floating = false
            if workspace.engine.windows.contains(id) {
                workspace.engine.relabel([id: host])
            } else {
                workspace.engine.insert(host, after: workspace.history.first { $0 != id })
            }
            if let size = workspace.pseudo[id] { workspace.pseudo[host] = size }
            if workspace.maximized.contains(id) {
                workspace.maximized.insert(host)
                if workspace.arrivalMaximized == id { workspace.arrivalMaximized = host }
            }
            if workspace.fullscreen == id { workspace.fullscreen = host }
        }
        workspace.groups.relabel([id: host])
        windows[host] = terminal
        Log.write(.debug, "window unswallowed: terminal id=\(host) is back, program id=\(id) closed", source: "window")
        events.emit("window_unswallow", ["id": .number(Double(host)), "program": .number(Double(id)), "workspace": .string(child.workspace)])
        return host
    }

    private func unswallow(_ host: WindowID) {
        guard var terminal = windows[host], let childID = terminal.swallowedBy else { return }
        swallowedAt[host] = nil
        terminal.swallowedBy = nil
        guard var child = windows[childID] else {
            windows[host] = terminal
            return
        }
        child.swallows = nil
        terminal.workspace = child.workspace
        let workspace = workspace(child.workspace)
        if child.floating {
            terminal.floating = true
            terminal.floatFrame = child.floatFrame.map { $0.offsetBy(dx: 40, dy: 40) }
        } else {
            terminal.floating = false
            workspace.engine.relabel([childID: host])
            workspace.engine.insert(childID, after: host)
        }
        windows[host] = terminal
        windows[childID] = child
        events.emit("window_unswallow", ["id": .number(Double(host)), "program": .number(Double(childID)), "workspace": .string(child.workspace)])
    }

    private func updateTitleWatching() {
        let dynamic = rules.filter(\.dynamic)
        let all = sidebarIsOpen
        tracker?.watchesTitles = { bundleID, name in
            all || dynamic.contains { rule in
                rule.app.map { $0.caseInsensitiveCompare(bundleID) == .orderedSame || $0.caseInsensitiveCompare(name) == .orderedSame } ?? true
            }
        }
        tracker?.updateTitleWatching()
    }

    private func dynamicRuleIndices(for info: WindowInfo) -> [Int] {
        var found: [Int] = []
        for (index, rule) in rules.enumerated() {
            guard rule.matches(
                bundleID: info.bundleID, appName: info.appName, title: info.title,
                role: info.role, subrole: info.subrole, identifier: info.identifier) else { continue }
            if rule.dynamic { found.append(index) }
            if rule.stop { break }
        }
        return found
    }

    private func reevaluateDynamicRules(_ id: WindowID) {
        guard let managed = windows[id], !managed.isOutOfLayout else { return }
        let indices = dynamicRuleIndices(for: managed.info)
        switch dynamicTracker.update(window: id, matching: indices, now: ProcessInfo.processInfo.systemUptime) {
        case .none:
            return
        case .applied:
            let rule = indices.map { rules[$0] }.reduce(nil) { (merged: WindowRule?, next) in merged.map { $0.merging(next) } ?? next }
            if let rule { applyDynamic(rule, to: id) }
        case .reverted:
            revertDynamic(id)
        }
    }

    /// A rule of the app looks at the title, which the app may still be changing.
    private func hasTitleRule(for info: WindowInfo) -> Bool {
        rules.contains { rule in
            guard rule.title != nil else { return false }
            var ignoringTitle = rule
            ignoringTitle.title = nil
            return ignoringTitle.matches(
                bundleID: info.bundleID, appName: info.appName, title: info.title,
                role: info.role, subrole: info.subrole, identifier: info.identifier)
        }
    }

    /// Whether the rules float a window of this shape, as `detect` decides it for a new window.
    private func rulesFloat(_ info: WindowInfo, layout: LayoutKind) -> Bool {
        let rule = matchingRule(info)
        if rule?.size != nil || rule?.center == true { return rule?.float != false }
        return info.kind == .floating || (rule?.float ?? (layout == .floating))
    }

    /// The title of a window that opened a moment ago changed: the rules that look at the title are matched again, so that the
    /// first title, drawn before the app finished, does not float a normal window or tile a popup for good.
    private func recheckOpeningRule(_ id: WindowID) {
        guard let check = openingRuleCheck[id], let managed = windows[id], !managed.isOutOfLayout else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = OpeningRuleCheck.window - (check.until - now)
        guard elapsed <= OpeningRuleCheck.window else {
            openingRuleCheck[id] = nil
            return
        }
        let layout = workspace(managed.workspace).kind
        guard let floating = OpeningRuleCheck.revisedFloat(
            opened: check.opened, now: rulesFloat(managed.info, layout: layout), current: managed.floating, elapsed: elapsed)
        else { return }
        openingRuleCheck[id] = nil
        Log.write(.debug, "rule re-checked on the title of window \(id) (\(managed.info.appName)): floating=\(floating)", source: "window")
        setFloating(id, floating)
        let rule = matchingRule(managed.info)
        if floating, rule?.size != nil || rule?.center == true,
           let area = (monitor(showing: managed.workspace) ?? focusedMonitor)?.workArea {
            let frame = currentFrame(of: id) ?? managed.info.frame
            setFloatFrame(id, Self.ruleFloatFrame(size: rule?.size, center: rule?.center == true, from: frame, in: area))
        }
    }

    private func applyDynamic(_ rule: WindowRule, to id: WindowID) {
        guard let managed = windows[id] else { return }
        if dynamicSaved[id] == nil { dynamicSaved[id] = (floating: managed.floating, floatFrame: managed.floatFrame, border: managed.borderColors, dim: managed.dim) }
        windows[id]?.borderColors = rule.border ?? dynamicSaved[id]?.border
        windows[id]?.dim = rule.dim ?? dynamicSaved[id]?.dim
        Log.write(.debug, "dynamic rule applied: id=\(id) title=\(Log.title(managed.info.title)) rule=\(Self.describe(rule))", source: "window")
        let destination = rule.workspace ?? rule.monitor.flatMap(monitor(matching:)).map(activeWorkspace(of:))
        if let destination, destination != managed.workspace {
            moveWindow(id, to: destination)
            arrive(id)
        }
        let resizes = rule.size != nil || rule.center
        if let float = rule.float ?? (resizes ? true : nil) { setFloating(id, float) }
        if resizes, windows[id]?.floating == true, let current = windows[id],
           let area = (monitor(showing: current.workspace) ?? focusedMonitor)?.workArea {
            let frame = currentFrame(of: id) ?? current.info.frame
            setFloatFrame(id, Self.ruleFloatFrame(size: rule.size, center: rule.center, from: frame, in: area))
        }
        relayout()
    }

    private func revertDynamic(_ id: WindowID) {
        guard let saved = dynamicSaved.removeValue(forKey: id), let managed = windows[id] else { return }
        Log.write(.debug, "dynamic rule undone: id=\(id) title=\(Log.title(managed.info.title))", source: "window")
        if managed.floating != saved.floating { setFloating(id, saved.floating) }
        if saved.floating, let frame = saved.floatFrame { setFloatFrame(id, frame) }
        windows[id]?.borderColors = saved.border
        windows[id]?.dim = saved.dim
        relayout()
    }

    private func matchingRule(_ info: WindowInfo) -> WindowRule? {
        var merged: WindowRule?
        for rule in rules {
            guard rule.matches(
                bundleID: info.bundleID, appName: info.appName, title: info.title,
                role: info.role, subrole: info.subrole, identifier: info.identifier) else { continue }
            guard let result = merged else {
                merged = rule
                if rule.stop { break }
                continue
            }
            merged = result.merging(rule)
            if rule.stop { break }
        }
        return merged
    }

    private func rememberFloatPlace(of managed: ManagedWindow) {
        guard settings.floating.rememberPosition, managed.floating, !managed.isOutOfLayout, let frame = managed.floatFrame,
              let monitor = monitor(showing: managed.workspace) else { return }
        floatMemory.record(LastFloatFrame(
            app: managed.info.bundleID, title: managed.info.title, frame: WindowMemory.relative(frame, in: monitor.workArea), monitor: monitor.name))
        do { try FloatMemoryStore.write(floatMemory) } catch {
            Log.write(.error, "cannot save \(FloatMemoryStore.url.path): \(error)", source: "memory", prefix: "wmd")
        }
    }

    private func forget(_ id: WindowID) {
        guard let managed = windows.removeValue(forKey: id) else { return }
        // Kept for a while: if the app quits and comes back, its new window goes where this one was.
        if managed.swallowedBy == nil {
            recentlyClosed.add(
                RecentlyClosed.Place(
                    bundleID: managed.info.bundleID, pid: managed.info.pid, title: managed.info.title, workspace: managed.workspace,
                    floating: managed.floating, floatFrame: managed.floatFrame, id: id),
                now: ProcessInfo.processInfo.systemUptime)
        }
        let wasFocused = focused == id
        let returning = giveBackTerminal(of: id, managed)
        swallowedAt[id] = nil
        goneSince[id] = nil
        coverChecks[id] = nil
        openingRuleCheck[id] = nil
        placedSpace[id] = nil
        movingUntil[id] = nil
        lastVisible.remove(id)
        lastParked.remove(id)
        dynamicTracker.forget(id)
        dynamicSaved[id] = nil
        leaveGroup(id, frame: managed.floatFrame)
        openingHold[id] = nil
        rememberFloatPlace(of: managed)
        lastShownFrame[id] = nil
        let workspace = workspace(managed.workspace)
        let otherTab = wasFocused ? (workspace.engine as? DwindleEngine)?.tabs(of: id)?.first { $0 != id } : nil
        workspace.engine.remove(id)
        // The tab that took the tile gets the focus, wherever macOS put it when the window closed.
        if let otherTab { refocusAfterRefresh = workspace.engine.tile(of: otherTab) }
        workspace.history.removeAll { $0 == id }
        if workspace.fullscreen == id { workspace.fullscreen = nil }
        workspace.maximized.remove(id)
        workspace.pseudo[id] = nil
        workspace.groups.remove(id)
        marks = marks.filter { $0.value != id }
        recent.removeAll { $0 == id }
        if focused == id { focused = workspace.history.first }
        hideSpecialIfEmpty(workspace.name)
        applier.forget(id)
        drift.forget(id)
        minimumSizes.forget(id)
        events.emit("window_close", ["id": .number(Double(id))])
        if let returning, wasFocused { focus(returning) }
    }

    private func setMinimized(_ id: WindowID, _ minimized: Bool) {
        guard var managed = windows[id] else { return }
        managed.minimized = minimized
        windows[id] = managed
        let workspace = workspace(managed.workspace)
        if minimized {
            // Out of the layout like a hidden window: no fullscreen that hides the others, no focus that lands on it.
            workspace.maximized.remove(id)
            if workspace.fullscreen == id { workspace.fullscreen = nil }
            workspace.history.removeAll { $0 == id }
            workspace.engine.remove(id)
            if focused == id { focused = workspace.history.first }
        } else if !managed.floating, !managed.isOutOfLayout {
            workspace.engine.insert(id, after: workspace.history.first)
        }
    }

    /// The windows of a hidden app keep their workspace. They leave the layout and the focus history until the app shows again.
    private func setAppHidden(_ id: WindowID, _ hidden: Bool) {
        guard var managed = windows[id], managed.appHidden != hidden else { return }
        managed.appHidden = hidden
        windows[id] = managed
        let workspace = workspace(managed.workspace)
        let what = hidden ? "hidden with its app" : "shown again"
        Log.write(.debug, "window \(what): id=\(id) app=\(managed.info.bundleID) workspace=\(workspace.name)", source: "window")
        if hidden {
            openingHold[id] = nil
            workspace.maximized.remove(id)
            if workspace.fullscreen == id { workspace.fullscreen = nil }
            workspace.history.removeAll { $0 == id }
            workspace.engine.remove(id)
            if focused == id { focused = workspace.history.first }
            hideSpecialIfEmpty(workspace.name)
        } else {
            // The app may have moved it while wm did not look.
            applier.resend(id, pid: managed.info.pid)
            if !managed.floating, !managed.isOutOfLayout {
                workspace.engine.insert(id, after: workspace.history.first { $0 != id })
            }
        }
    }

    private func setNativeFullscreen(_ id: WindowID, _ on: Bool) {
        guard var managed = windows[id] else { return }
        managed.nativeFullscreen = on
        windows[id] = managed
        events.emit("window_fullscreen", ["id": .number(Double(id)), "fullscreen": .bool(on), "native": .bool(true)])
        let workspace = workspace(managed.workspace)
        if on {
            workspace.maximized.remove(id)
            if workspace.fullscreen == id { workspace.fullscreen = nil }
            workspace.engine.remove(id)
        } else if !managed.floating, !managed.isOutOfLayout {
            workspace.engine.insert(id, after: workspace.history.first { $0 != id })
        }
    }

    func setMark(_ name: String, on id: WindowID) { marks[name] = id }

    func removeMarks(named name: String?, of id: WindowID) {
        if let name { marks[name] = nil } else { marks = marks.filter { $0.value != id } }
    }

    func marks(of id: WindowID) -> [String] { marks.filter { $0.value == id }.keys.sorted() }

    var focusedMonitor: Monitor? { monitors.first { $0.id == focusedMonitorID } }

    var focusedWorkspace: Workspace? {
        focusedMonitor.map { workspace(activeWorkspace(of: $0)) }
    }

    private func didFocus(_ id: WindowID) {
        if windows[id]?.swallowedBy != nil {
            if let at = swallowedAt[id], ProcessInfo.processInfo.systemUptime - at < 1.5 { return }
            unswallow(id)
        }
        guard let managed = windows[id] else { return }
        // A tab of a group that got the focus another way (the switcher, a command) shows, in the frame of the group.
        if let front = floatGroups.shownMember(of: id), front != id {
            if let frame = windows[front]?.floatFrame { windows[id]?.floatFrame = frame }
            floatGroups.show(id)
        }
        focused = id
        urgent.focused(managed.info.bundleID, managed.info.appName)
        let workspace = workspace(managed.workspace)
        workspace.history.removeAll { $0 == id }
        workspace.history.insert(id, at: 0)
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        if SpecialWorkspace.isSpecial(managed.workspace) {
            let monitorID = monitor(showing: managed.workspace)?.id ?? focusedMonitorID
            if specials[monitorID] != managed.workspace {
                setSpecials(SpecialWorkspace.toggle(managed.workspace, on: monitorID, shown: specials))
            }
            focusedMonitorID = monitorID
        } else if let monitor = monitors.first(where: { $0.workspace == managed.workspace }) {
            focusedMonitorID = monitor.id
            let hiding = SpecialWorkspace.monitorsHiding(
                onFocusOf: monitor.id, shown: specials, otherMonitors: settings.special.hideOnOtherMonitor
            ) { name in hasShownApp(name) }
            if !hiding.isEmpty { setSpecials(specials.filter { !hiding.contains($0.key) }) }
        } else if !isNative, let monitor = focusedMonitor {
            Log.write(
                .debug, "focus of window \(id) (\(managed.info.appName)) shows workspace \(managed.workspace) on the focused monitor, which showed \(monitor.workspace)",
                source: "focus")
            showWorkspace(managed.workspace, on: monitor.id, focusWindow: false)
        }
        publishStatus()
        events.emit("window_focus", ["id": .number(Double(id)), "app": .string(managed.info.bundleID), "title": .string(managed.info.title)])
    }

    func focus(_ id: WindowID, warpMouse: Bool = true) {
        guard let managed = windows[id] else { return }
        if isNative, !SpecialWorkspace.isSpecial(managed.workspace), let desktop = nativeDesktop(of: managed.workspace),
           !nativeIsCurrent(desktop) {
            showNativeWorkspace(managed.workspace, then: { [weak self] in self?.focus(id, warpMouse: warpMouse) })
            return
        }
        didFocus(id)
        applier.watcher(managed.info.pid)?.raise(id, hidden: LayerSpaces.shift(of: id) != nil)
        relayout()
        if warpMouse, settings.mouseFollowsFocus, let frame = currentFrame(of: id) {
            warpAfterWait = scriptWait != nil && MonitorGeometry.isParked(frame, corner: hiddenCorner()) ? id : nil
            if warpAfterWait == nil { CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: frame.midY)) }
        }
    }

    func currentFrame(of id: WindowID) -> CGRect? {
        animator.frames[id] ?? windows[id]?.info.frame
    }

    func isVisible(_ workspace: String) -> Bool { monitors.contains { activeWorkspace(of: $0) == workspace } }

    func activeWorkspace(of monitor: Monitor) -> String { specials[monitor.id] ?? monitor.workspace }

    func monitor(showing workspace: String) -> Monitor? {
        monitors.first { $0.workspace == workspace || specials[$0.id] == workspace }
    }

    func toggleSpecial(_ name: String) {
        setSpecials(SpecialWorkspace.toggle(name, on: focusedMonitorID, shown: specials))
        if let monitor = focusedMonitor, let id = windowToFocus(in: workspace(activeWorkspace(of: monitor))) {
            focus(id)
        } else {
            focused = nil
            relayout()
        }
    }

    /// Shows one window of a special workspace at a time: the one used last when the workspace was hidden, else the next one.
    func cycleSpecial(_ name: String, step: Int) {
        let space = workspace(name)
        let isShown = specials[focusedMonitorID] == name
        if !isShown { setSpecials(SpecialWorkspace.toggle(name, on: focusedMonitorID, shown: specials)) }
        space.showsOneWindow = true
        let members = windows.filter { $0.value.workspace == name && !$0.value.isOutOfLayout && !$0.value.sticky }
        let tiled = space.engine.windows.filter { members[$0] != nil }
        let order = tiled + members.keys.filter { !tiled.contains($0) }.sorted()
        let current = zenWindow(in: space, focused: focused)
        if let id = isShown ? nextInCycle(after: current, in: order, step: step) : current {
            focus(id)
        } else {
            focused = nil
            relayout()
        }
    }

    /// Exchanges the windows of the workspace that the focused monitor shows with those of `name`, with their layouts. The view
    /// stays on this workspace. Returns what is wrong, or `nil`.
    func swapWorkspaces(with name: String) -> String? {
        guard !isRestoring else { return "wm is still restoring windows" }
        guard let monitor = focusedMonitor else { return "there is no monitor" }
        let here = monitor.workspace
        guard !SpecialWorkspace.isSpecial(name) else { return "a special workspace cannot be swapped" }
        guard name != here else { return "workspace \(name) is the one that this monitor shows" }
        if let problem = workspaceProblem(for: name) { return problem }
        let a = workspace(here), b = workspace(name)
        let areaA = monitor.workArea, areaB = self.monitor(showing: name)?.workArea ?? b.shownArea ?? areaA
        relocateFloats(of: here, from: areaA, to: areaB)
        relocateFloats(of: name, from: areaB, to: areaA)
        (a.shownArea, b.shownArea) = (areaA, areaB)
        (a.kind, b.kind) = (b.kind, a.kind)
        (a.engine, b.engine) = (b.engine, a.engine)
        (a.history, b.history) = (b.history, a.history)
        (a.fullscreen, b.fullscreen) = (b.fullscreen, a.fullscreen)
        let arrivals = (a.arrivalMaximized, b.arrivalMaximized)
        (a.maximized, b.maximized) = (b.maximized, a.maximized)
        (b.arrivalMaximized, a.arrivalMaximized) = arrivals
        (a.pseudo, b.pseudo) = (b.pseudo, a.pseudo)
        (a.zen, b.zen) = (b.zen, a.zen)
        (a.groups, b.groups) = (b.groups, a.groups)
        for (id, managed) in windows where managed.workspace == here || managed.workspace == name {
            let previous = managed.workspace, next = previous == here ? name : here
            windows[id]?.workspace = next
            events.emit("window_moved", ["id": .number(Double(id)), "workspace": .string(next), "previous": .string(previous)])
        }
        // Undo never moves a window between workspaces, so the steps from before the swap are for windows that left.
        for space in [a, b] {
            layoutHistory.forget(space.name)
            applySettings(to: space)
        }
        setSpecials(specials.filter { $0.key != monitor.id })
        if let id = windowToFocus(in: a) {
            focus(id, warpMouse: false)
        } else {
            focused = nil
            relayout()
        }
        return nil
    }

    private func setSpecials(_ next: [UInt32: String]) {
        let old = specials
        specials = next
        for (monitor, name) in old where next[monitor] != name {
            workspace(name).showsOneWindow = false
            events.emit("special_changed", ["workspace": .string(name), "monitor": .number(Double(monitor)), "visible": .bool(false)])
        }
        for (monitor, name) in next where old[monitor] != name {
            _ = workspace(name)
            pendingSlide = (.special, name, true)
            runOnEmptyIfEmpty(name)
            events.emit("special_changed", ["workspace": .string(name), "monitor": .number(Double(monitor)), "visible": .bool(true)])
        }
        updateBackdrop()
    }

    func updateBackdrop() {
        let shown = monitors.filter { specials[$0.id] != nil }.map(\.frame)
        backdrop.show(on: shown, settings.special.backdrop)
    }

    private func hideSpecialIfEmpty(_ name: String) {
        guard let monitor = specials.first(where: { $0.value == name })?.key,
              !hasShownApp(name) else { return }
        setSpecials(specials.filter { $0.key != monitor })
    }

    private func relocateFloats(of name: String, from old: CGRect, to new: CGRect) {
        guard old != new else { return }
        for (id, managed) in windows where managed.workspace == name && managed.floating {
            guard let frame = managed.floatFrame ?? currentFrame(of: id) else { continue }
            windows[id]?.floatFrame = MonitorGeometry.translated(frame, from: old, to: new)
        }
        layoutHistory.moveFloating(of: name) { MonitorGeometry.translated($0, from: old, to: new) }
        workspace(name).shownArea = new
    }

    func moveWorkspace(to target: Monitor) -> String? {
        if isNative { return "with workspaces = \"native\" a workspace is a desktop: it stays on its display" }
        guard let source = focusedMonitor, source.id != target.id,
              let from = monitors.firstIndex(where: { $0.id == source.id }),
              let to = monitors.firstIndex(where: { $0.id == target.id }) else { return nil }
        let moving = monitors[from].workspace
        if let bound = boundMonitor(of: moving), bound.id != target.id {
            return "workspace \(moving) is bound to the monitor '\(bound.name)' by a wm.workspace rule"
        }
        let mainIndex = monitors.firstIndex(where: \.isMain) ?? 0
        let replacement = unusedWorkspaceName(taken: [], display: from, name: source.name, main: mainIndex)
        setSpecials(specials.filter { $0.key != source.id && $0.key != target.id })
        relocateFloats(of: moving, from: source.workArea, to: target.workArea)
        let displaced = monitors[to].workspace
        monitors[to].workspace = moving
        monitors[from].workspace = replacement
        _ = workspace(replacement)
        previousWorkspace = displaced
        events.emit("workspace_changed", ["workspace": .string(moving), "previous": .string(displaced), "monitor": .number(Double(target.id))])
        events.emit("workspace_changed", ["workspace": .string(replacement), "previous": .string(moving), "monitor": .number(Double(source.id))])
        focusMonitor(target.id)
        return nil
    }

    func showWorkspace(_ name: String, on requested: UInt32, focusWindow: Bool = true) {
        if isNative, !SpecialWorkspace.isSpecial(name) {
            showNativeWorkspace(name, focusWindow: focusWindow)
            return
        }
        _ = workspace(name)
        let monitorID = boundMonitor(of: name)?.id ?? requested
        guard let index = monitors.firstIndex(where: { $0.id == monitorID }) else { return }
        setSpecials(specials.filter { $0.key != monitorID })
        if let other = monitors.firstIndex(where: { $0.workspace == name }), other != index {
            relocateFloats(of: name, from: monitors[other].workArea, to: monitors[index].workArea)
            relocateFloats(of: monitors[index].workspace, from: monitors[index].workArea, to: monitors[other].workArea)
            monitors[other].workspace = monitors[index].workspace
        } else if let last = workspace(name).shownArea {
            // A hidden workspace keeps the places of the monitor that showed it last; on another monitor they move along.
            relocateFloats(of: name, from: last, to: monitors[index].workArea)
        }
        let old = monitors[index].workspace
        monitors[index].workspace = name
        focusedMonitorID = monitorID
        if old != name {
            previousWorkspace = old
            pendingSlide = (.workspace, name, WorkspaceSlide.isForward(from: old, to: name))
            runOnEmptyIfEmpty(name)
            events.emit("workspace_changed", ["workspace": .string(name), "previous": .string(old), "monitor": .number(Double(monitorID))])
        }
        if focusWindow {
            let target = workspace(name)
            if let id = windowToFocus(in: target) {
                focus(id, warpMouse: false)
                return
            }
            focused = nil
        }
        relayout()
    }

    func moveWindow(_ id: WindowID, to name: String, after anchor: WindowID? = nil) {
        guard var managed = windows[id], managed.workspace != name else { return }
        let source = workspace(managed.workspace)
        source.engine.remove(id)
        source.history.removeAll { $0 == id }
        if source.fullscreen == id { source.fullscreen = nil }
        source.maximized.remove(id)
        source.pseudo[id] = nil
        source.groups.remove(id)
        let destination = workspace(name)
        let previous = managed.workspace
        managed.workspace = name
        windows[id] = managed
        events.emit("window_moved", ["id": .number(Double(id)), "workspace": .string(name), "previous": .string(previous)])
        if !managed.floating, !managed.isOutOfLayout {
            destination.engine.insert(id, after: anchor ?? destination.history.first)
        }
        if focused == id { focused = source.history.first }
        hideSpecialIfEmpty(source.name)
    }

    func setFloatFrame(_ id: WindowID, _ frame: CGRect) {
        guard frame.isFinite else { return }
        openingHold[id] = nil
        windows[id]?.floatFrame = frame
    }

    /// wm hears of no move or resize, so a floating window that its app or a drag moved is not where wm thinks: a command would start
    /// from the old frame, and the applier would skip a frame that it sent before. Takes the frame that the window has now.
    func adoptRealFrame(_ id: WindowID) {
        guard let managed = windows[id], managed.floating, !managed.isOutOfLayout, managed.workspaceVisible(self),
              workspace(managed.workspace).fullscreen != id, modifierDrag?.window != id, dragDrop?.dragged != id,
              !applier.isBusy(id), !applier.isGliding(id), animator.isSettled(id),
              let frame = WindowList.bounds(of: id), !MonitorGeometry.isParked(frame, corner: hiddenCorner()),
              !sameFrame(frame, managed.floatFrame ?? managed.info.frame) || !sameFrame(frame, applier.sentFrame(id) ?? frame) else { return }
        setFloatFrame(id, frame)
        windows[id]?.info.frame = frame
        animator.place(id, at: frame)
        applier.resend(id, pid: managed.info.pid)
    }

    /// Puts a floating window in the middle of `area`, and once more when its app keeps another size than the one it got.
    func centerFloating(_ id: WindowID, _ frame: CGRect, in area: CGRect) {
        let sent = FloatGeometry.centered(frame, in: area)
        setFloatFrame(id, sent)
        relayout()
        Task { @MainActor [weak self] in
            // The app may draw the move itself, and can be slow.
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, windows[id] != nil else { return }
                if !applier.isBusy(id), !applier.isGliding(id), animator.isSettled(id) { break }
            }
            guard let self, windows[id]?.floating == true, let actual = WindowList.bounds(of: id),
                  let better = FloatGeometry.recentered(actual, sent: sent, in: area) else { return }
            adoptRealFrame(id)
            setFloatFrame(id, better)
            relayout()
        }
    }

    func setFloatRestore(_ id: WindowID, _ frame: CGRect?) { windows[id]?.floatRestore = frame }

    func setFloating(_ id: WindowID, _ floating: Bool) {
        guard var managed = windows[id], managed.floating != floating else { return }
        openingHold[id] = nil
        let workspace = workspace(managed.workspace)
        managed.floating = floating
        if floating {
            workspace.maximized.remove(id)
            workspace.pseudo[id] = nil
            workspace.engine.remove(id)
            let frame = currentFrame(of: id) ?? managed.info.frame
            if let area = (monitor(showing: managed.workspace) ?? focusedMonitor)?.workArea {
                managed.floatFrame = floatFrame(current: frame, in: area)
            } else {
                managed.floatFrame = frame
            }
        } else {
            // Only a floating window can be sticky, be in a layer, or be a tab of a float group.
            leaveGroup(id, frame: managed.floatFrame)
            managed.sticky = false
            managed.stickyMonitor = nil
            managed.layer = nil
            if !managed.isOutOfLayout { workspace.engine.insert(id, after: workspace.history.first { $0 != id }) }
        }
        windows[id] = managed
        events.emit("window_floating", ["id": .number(Double(id)), "floating": .bool(floating)])
    }

    func setSticky(_ id: WindowID, _ on: Bool) {
        guard let managed = windows[id] else { return }
        windows[id]?.sticky = on
        windows[id]?.stickyMonitor = on ? (monitor(showing: managed.workspace) ?? focusedMonitor)?.id : nil
    }

    func setPrivate(_ id: WindowID, _ on: Bool) {
        windows[id]?.isPrivate = on
        updateLayers()
        saveState()
    }

    func setLayer(_ id: WindowID, _ layer: Int?) { windows[id]?.layer = layer }

    /// The window that gets the focus when the workspace shows: the last one used that can take it, else the first of the
    /// layout. A minimized or hidden window, or the place of a window that a restore still waits for, cannot.
    private func windowToFocus(in workspace: Workspace) -> WindowID? {
        func usable(_ id: WindowID) -> Bool { windows[id].map { !$0.isOutOfLayout } ?? false }
        return workspace.history.first(where: usable) ?? workspace.engine.windows.first(where: usable)
    }

    func arrive(_ id: WindowID, tile: Bool = false) {
        guard let managed = windows[id], !managed.floating, !managed.isOutOfLayout else { return }
        let destination = workspace(managed.workspace)
        if tile { return }
        destination.fullscreen = nil
        if destination.engine.windows.contains(where: { $0 != id }) {
            destination.maximized = []
            _ = destination.engine.perform(.balance, focused: id, in: layoutContext(forWorkspace: destination.name))
        } else {
            destination.maximized.insert(id)
            destination.arrivalMaximized = id
        }
        destination.history.removeAll { $0 == id }
        destination.history.insert(id, at: 0)
    }

    func sendQuietly(_ id: WindowID, to name: String) {
        guard windows[id] != nil else { return }
        moveWindow(id, to: name)
        arrive(id)
        relayout()
    }

    func resolveWorkspaceName(_ name: String) -> String {
        if isNative, RelativeWorkspace.words.contains(name), let resolved = resolveNativeName(name) { return resolved }
        guard RelativeWorkspace.words.contains(name), let current = focusedMonitor?.workspace else { return name }
        let used = Set(windows.values.map(\.workspace)).union(monitors.map(\.workspace)).union(persistentWorkspaces)
        return RelativeWorkspace.resolve(name, from: current, used: used) ?? name
    }

    /// `wholeTiles`: a tab group moves with all its tabs, as the commands do. A window that the mouse drags goes alone.
    @discardableResult
    func swapWindows(_ a: WindowID, _ b: WindowID, wholeTiles: Bool = false) -> Bool {
        guard a != b, let first = windows[a], let second = windows[b], first.workspace == second.workspace else { return false }
        let workspace = workspace(first.workspace)
        let tiled = workspace.engine.windows
        guard tiled.contains(a), tiled.contains(b) else { return false }
        if wholeTiles { workspace.engine.swapTiles(a, b) } else { workspace.engine.relabel([a: b, b: a]) }
        // A swap from the keyboard, the mouse or jump mode rearranges the layout: maximize and fullscreen end, so it shows.
        endMaximize(in: workspace)
        return true
    }

    private func applySettings(to workspace: Workspace) {
        workspace.engine = makeEngine(restoring: workspace.engine.state, settings: settings(forWorkspace: workspace.name))
        events.emit("layout_changed", ["workspace": .string(workspace.name), "layout": .string(workspace.kind.rawValue)])
    }

    func rebuild(_ workspace: Workspace, as kind: LayoutKind) {
        if kind == workspace.kind, let old = workspace.engine as? ScrollingEngine {
            workspace.engine = ScrollingEngine(settings: settings(forWorkspace: workspace.name), keeping: old)
            events.emit("layout_changed", ["workspace": .string(workspace.name), "layout": .string(kind.rawValue)])
            return
        }
        if kind == workspace.kind, let old = workspace.engine as? MasterEngine {
            workspace.engine = makeEngine(restoring: old.state, settings: settings(forWorkspace: workspace.name))
            events.emit("layout_changed", ["workspace": .string(workspace.name), "layout": .string(kind.rawValue)])
            return
        }
        let order = workspace.engine.windows
        workspace.kind = kind
        // `window pseudo` belongs to tiling: another layout gives the window its whole cell.
        if kind != .tiling { workspace.pseudo = [:] }
        if kind == .master {
            workspace.engine = MasterEngine(settings: settings(forWorkspace: workspace.name), windows: order)
            events.emit("layout_changed", ["workspace": .string(workspace.name), "layout": .string(kind.rawValue)])
            return
        }
        var engine = makeEngine(kind, settings: settings(forWorkspace: workspace.name))
        var previous: WindowID?
        for id in order {
            engine.insert(id, after: previous)
            previous = id
        }
        workspace.engine = engine
        events.emit("layout_changed", ["workspace": .string(workspace.name), "layout": .string(kind.rawValue)])
    }

    func focusMonitor(_ id: UInt32) {
        guard let monitor = monitors.first(where: { $0.id == id }) else { return }
        focusedMonitorID = id
        let target = workspace(activeWorkspace(of: monitor))
        if let window = windowToFocus(in: target) {
            focus(window)
        } else {
            focused = nil
            relayout()
        }
        events.emit("monitor_changed", ["monitor": .number(Double(id)), "name": .string(monitor.name), "workspace": .string(monitor.workspace)])
    }

    private func refreshNative() {
        guard isNative else { return }
        let listings = NativeSpaces.listings()
        nativeListings = listings
        nativeBinding = NativeSpaceBinding(displays: listings.map(\.display), rules: NativeSpaceBinding.numbers(rules: workspaceRules.compactMapValues(\.space), given: givenDesktops))
    }

    private func nativeWorkspace(onDisplay id: UInt32) -> String? {
        guard isNative, !nativeListings.isEmpty else { return nil }
        // The displays share their desktops: this one has none of its own, and no workspace can show on it alone.
        guard let listing = nativeListings.first(where: { $0.display.displayID == id }) else { return "space:display-\(id)" }
        let space = switcher.destination(on: listing.display.uuid) ?? listing.display.current
        return nativeBinding.workspace(of: space) ?? "space:\(space)"
    }

    private func nativeWorkspace(ofWindow id: WindowID) -> String? {
        guard isNative, let space = NativeSpaces.space(of: id) else { return nil }
        return nativeBinding.workspace(of: space)
    }

    func nativeDesktop(of name: String, create: Bool = false) -> NativeSpaceBinding.Desktop? {
        refreshNative()
        if create, nativeBinding.desktop(of: name) == nil, !SpecialWorkspace.isSpecial(name), !name.hasPrefix("space:"), !nativeBinding.displays.isEmpty {
            let number = nativeBinding.number(for: name)
            if String(number) != name, workspaceRules[name]?.space == nil { givenDesktops[name] = number }
            ensureDesktops(upTo: number)
            refreshNative()
            if nativeBinding.desktop(of: name) == nil { givenDesktops[name] = nil }
        }
        return nativeBinding.desktop(of: name)
    }

    @discardableResult
    private func ensureDesktops(upTo count: Int) -> Bool {
        guard isNative, NativeSpaces.canCreate else { return false }
        while nativeBinding.count < count {
            let before = nativeBinding.count
            guard let last = nativeBinding.displays.last, last.spaces.count + count - before <= NativeSpaceBinding.desktopsPerDisplay else { return false }
            _ = NativeSpaces.create(count - before, on: last)
            for _ in 0..<50 {
                refreshNative()
                if nativeBinding.count > before { break }
                usleep(20_000)
            }
            guard nativeBinding.count > before else {
                Log.write(.warn, "macOS did not make desktop \(before + 1)", source: "spaces")
                return false
            }
            Log.write(.info, "made the desktops \(before + 1) to \(nativeBinding.count)", source: "spaces")
        }
        return true
    }

    /// Makes the missing desktops of the workspaces. Numbers go first: a name takes a desktop after them.
    func makeDesktops(for names: Set<String>) {
        guard isNative else { return }
        refreshNative()
        let ordered = RelativeWorkspace.ordered(names)
        // All the numbers in one step, so that Mission Control shows once.
        let numbers = ordered.filter { String(nativeBinding.number(for: $0)) == $0 }.compactMap(Int.init)
        if let highest = numbers.max() { ensureDesktops(upTo: highest) }
        for name in ordered { _ = nativeDesktop(of: name, create: true) }
    }

    /// The change from emulated to native workspaces: each workspace with windows gets a desktop, the relayout moves the windows
    /// there, and the workspace that was shown shows again. A window whose workspace gets no desktop joins the one it is on.
    private func moveToDesktops() {
        guard isNative, let shown = movesToDesktops, !nativeBinding.displays.isEmpty else { return }
        makeDesktops(for: Set(windows.values.map(\.workspace)).union(shown.values).union(restoring?.waiting.values.map(\.workspace) ?? []))
        movesToDesktops = nil
        for space in workspaces.values {
            guard let desktop = nativeBinding.desktop(of: space.name), let old = space.shownArea,
                  let new = monitors.first(where: { $0.id == desktop.displayID })?.workArea, old != new else { continue }
            relocateFloats(of: space.name, from: old, to: new)
        }
        for id in windows.keys { nativeObserve(id) }
        // The focused display last: it wins when two workspaces share a display now.
        let focusedDisplay = focusedMonitorID
        for (_, name) in shown.sorted(by: { ($0.key == focusedDisplay ? 1 : 0, $0.key) < ($1.key == focusedDisplay ? 1 : 0, $1.key) }) where nativeBinding.desktop(of: name) != nil {
            showNativeWorkspace(name)
        }
        Log.write(.info, "moved \(windows.count) windows to \(nativeBinding.count) desktops", source: "spaces")
    }

    func nativeProblem(for name: String) -> String? {
        guard isNative, !SpecialWorkspace.isSpecial(name) else { return nil }
        guard NativeSpaces.canList else { return "workspaces = \"native\" needs SkyLight, and this macOS does not give the desktops" }
        guard nativeDesktop(of: name, create: true) != nil else {
            return NativeSpaces.canCreate
                ? "workspace \(name) has no desktop, and macOS did not make one (a display has at most \(NativeSpaceBinding.desktopsPerDisplay)): add it in Mission Control"
                : "workspace \(name) has no desktop: grant Accessibility to wm, or add one in Mission Control"
        }
        return nil
    }

    func balancePool(count: Int?) -> (pool: [String], problem: String?) {
        let limit = settings.workspaceLimit
        guard let size = count ?? limit else {
            return ([], "workspaces balance needs the number of workspaces: set `workspaces = <max>` in the config, or pass a count")
        }
        if let count, let limit, count > limit { return ([], "\(count) is above the limit of \(limit) workspaces (`workspaces` in the config)") }
        guard isNative else { return ((1...size).map(String.init), nil) }
        refreshNative()
        ensureDesktops(upTo: size)
        let desktops = nativeBinding.desktops.compactMap { nativeBinding.workspace(of: $0.space) }
        return (Array(desktops.prefix(size)), nil)
    }

    func workspaceProblem(for name: String) -> String? {
        if let problem = WorkspaceLimit.problem(name, limit: settings.workspaceLimit) { return problem }
        return nativeProblem(for: name)
    }

    func nativeFacts() -> NativeFacts? {
        guard isNative else { return nil }
        refreshNative()
        var wanted = Set(workspaceRules.filter { $0.value.space != nil || !SpecialWorkspace.isSpecial($0.key) }.keys)
        wanted.formUnion(windows.values.map(\.workspace))
        wanted = wanted.filter { !SpecialWorkspace.isSpecial($0) && !$0.hasPrefix("space:") }
        return NativeFacts(
            canList: NativeSpaces.canList, canMoveWindows: NativeSpaces.canMoveWindows, canCreate: NativeSpaces.canCreate, rearrangesSpaces: NativeSpaces.rearrangesSpaces,
            separateSpaces: NativeSpaces.displaysHaveSeparateSpaces, desktops: nativeBinding.count,
            missing: nativeBinding.missing(RelativeWorkspace.ordered(wanted)))
    }

    private func nativeIsCurrent(_ desktop: NativeSpaceBinding.Desktop) -> Bool {
        NativeSpaces.listings().first { $0.display.uuid == desktop.display }?.display.current == desktop.space
    }

    private func nativeIsSwitching(_ monitor: Monitor) -> Bool {
        guard let uuid = nativeListings.first(where: { $0.display.displayID == monitor.id })?.display.uuid else { return false }
        return switcher.destination(on: uuid) != nil
    }

    private func showNativeWorkspace(_ name: String, focusWindow: Bool = true, then: (() -> Void)? = nil) {
        _ = workspace(name)
        guard let desktop = nativeDesktop(of: name, create: true), let index = monitors.firstIndex(where: { $0.id == desktop.displayID }) else {
            Log.write(.warn, "workspace \(name) has no desktop", source: "spaces")
            return
        }
        let monitorID = monitors[index].id
        setSpecials(specials.filter { $0.key != monitorID })
        let old = monitors[index].workspace
        monitors[index].workspace = name
        focusedMonitorID = monitorID
        if old != name {
            previousWorkspace = old
            runOnEmptyIfEmpty(name)
            events.emit("workspace_changed", ["workspace": .string(name), "previous": .string(old), "monitor": .number(Double(monitorID))])
        }
        syncNativeWindows()
        if old != name { tuckSlivers(from: old, to: name, on: monitors[index]) }
        let target = workspace(name)
        let arrived: () -> Void = { [weak self] in
            guard let self else { return }
            if let then { return then() }
            if focusWindow, let id = windowToFocus(in: target) {
                focus(id, warpMouse: false)
            } else {
                if focusWindow { focused = nil }
                relayout()
            }
        }
        if !switcher.request(desktop.space, on: desktop.display, landed: { [weak self] in
            MainActor.assumeIsolated {
                arrived()
                self?.scheduleRefresh()
            }
        }) {
            arrived()
        } else {
            publishStatus()
        }
    }

    /// The slide of macOS moves a whole desktop, with the columns that wait past its side edges: they would cross the screen. They
    /// go to the edge that stays out of view, and the relayout after the slide puts them back.
    private func tuckSlivers(from old: String, to name: String, on monitor: Monitor) {
        guard let listing = nativeListings.first(where: { $0.display.displayID == monitor.id }),
              let start = listing.allSpaces.firstIndex(of: listing.display.current),
              let end = nativeBinding.desktop(of: name).flatMap({ listing.allSpaces.firstIndex(of: $0.space) }), start != end else { return }
        tuckSlivers(from: old, to: name, forward: end > start, on: monitor)
    }

    private func tuckSlivers(from old: String, to name: String?, forward: Bool, on monitor: Monitor) {
        let sliver = settings.scrolling.sliverWidth
        // An edge with another monitor has no slivers.
        let edges = layoutContext(for: monitor).sliverEdges
        var frames: [WindowID: CGRect] = [:]
        for (id, managed) in windows where !managed.floating && !managed.isOutOfLayout && (managed.workspace == old || managed.workspace == name) {
            let side: Direction = (managed.workspace == old) == forward ? .left : .right
            // The frames that wm knows of a desktop that does not show can be old.
            guard edges.contains(side), let frame = WindowList.bounds(of: id),
                  MonitorGeometry.waitsBeside(frame, screen: monitor.frame, sliver: sliver) else { continue }
            frames[id] = MonitorGeometry.beside(frame, screen: monitor.frame, left: side == .left)
        }
        applier.send(frames, windows: windows)
    }

    /// A swipe of the user on the trackpad, which macOS draws.
    private func desktopSwipeMoves(forward: Bool) {
        guard isNative, !isPaused, !switcher.switching, let pointer = CGEvent(source: nil)?.location,
              let monitor = monitor(containing: pointer) ?? focusedMonitor else { return }
        refreshNative()
        guard let listing = nativeListings.first(where: { $0.display.displayID == monitor.id }),
              let index = listing.allSpaces.firstIndex(of: listing.display.current) else { return }
        let next = index + (forward ? 1 : -1)
        let name = listing.allSpaces.indices.contains(next) ? nativeBinding.workspace(of: listing.allSpaces[next]) : nil
        tuckSlivers(from: monitor.workspace, to: name, forward: forward, on: monitor)
    }

    /// Also for a swipe that went back: then the desktop stays, and nothing else puts the columns in their places.
    private func desktopSwipeEnded() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isNative, !self.isPaused, !self.switcher.switching else { return }
                self.relayout()
            }
        }
    }

    private func resolveNativeName(_ word: String) -> String? {
        refreshNative()
        guard let monitor = focusedMonitor, let uuid = nativeListings.first(where: { $0.display.displayID == monitor.id })?.display.uuid
        else { return nil }
        let names = nativeBinding.workspaces(on: uuid)
        guard let index = names.firstIndex(of: monitor.workspace) else { return nil }
        switch word {
        case "next": return names[(index + 1) % names.count]
        case "prev": return names[(index + names.count - 1) % names.count]
        default:
            let taken = Set(windows.values.map(\.workspace)).union(monitors.map(\.workspace))
            return names.first { !taken.contains($0) }
        }
    }

    private func nativeObserve(_ id: WindowID) {
        let now = ProcessInfo.processInfo.systemUptime
        if let until = movingUntil[id] {
            if now < until { return }
            movingUntil[id] = nil
        }
        guard movesToDesktops == nil, let space = NativeSpaces.space(of: id) else { return }
        defer { placedSpace[id] = space }
        // A window whose workspace has no desktop (the user removed it, or macOS made none) belongs to the one it is on.
        guard let managed = windows[id], placedSpace[id].map({ $0 != space }) == true || nativeBinding.desktop(of: managed.workspace) == nil, !managed.sticky,
              !SpecialWorkspace.isSpecial(managed.workspace), let name = nativeBinding.workspace(of: space), name != managed.workspace
        else { return }
        moveWindow(id, to: name)
    }

    private func nativeSpace(for managed: ManagedWindow) -> UInt64? {
        guard SpecialWorkspace.isSpecial(managed.workspace) else { return nativeBinding.desktop(of: managed.workspace)?.space }
        guard let monitor = monitor(showing: managed.workspace),
              let listing = nativeListings.first(where: { $0.display.displayID == monitor.id }) else { return nil }
        return switcher.destination(on: listing.display.uuid) ?? listing.display.current
    }

    private func syncNativeWindows() {
        guard isNative, NativeSpaces.canMoveWindows else { return }
        let now = ProcessInfo.processInfo.systemUptime
        var batches: [UInt64: [WindowID]] = [:]
        for (id, managed) in windows where !managed.isOutOfLayout && !LayerSpaces.holds(id) {
            guard let desired = nativeSpace(for: managed) else { continue }
            if let until = movingUntil[id], now < until { continue }
            if placedSpace[id] == nil { placedSpace[id] = NativeSpaces.space(of: id) }
            guard let current = placedSpace[id], current != desired else { continue }
            batches[desired, default: []].append(id)
        }
        for (space, ids) in batches where NativeSpaces.move(ids, to: space) {
            for id in ids {
                placedSpace[id] = space
                movingUntil[id] = now + 2
            }
        }
    }

    /// How long macOS takes to move a window out of its layer.
    private static let layerExit: TimeInterval = 0.4

    /// macOS can leave a window that comes out of a layer off screen, when it was minimized or hidden before. A raise shows it.
    private func showAfterLayer(_ ids: [WindowID], raised: @escaping @Sendable () -> Void = {}) {
        let onScreen = Set(WindowList.stacking().map(\.id))
        let group = DispatchGroup()
        for id in ids where !onScreen.contains(id) && !LayerSpaces.holds(id) {
            guard let managed = windows[id], !managed.isOutOfLayout, !isNative || lastVisible.contains(id),
                  let watcher = watcher(for: managed.info.pid) else { continue }
            group.enter()
            watcher.raiseBehind(id) { group.leave() }
        }
        group.notify(queue: .global(), execute: raised)
    }

    /// For the end of wm: its layers go with it, so the windows leave them first.
    func endLayers() {
        let left = LayerSpaces.show([:])
        guard !left.isEmpty else { return }
        Thread.sleep(forTimeInterval: Self.layerExit)
        let done = DispatchSemaphore(value: 0)
        showAfterLayer(left) { done.signal() }
        _ = done.wait(timeout: .now() + 1)
    }

    /// Runs while a window is in a layer or private. macOS tells nobody when it moves one to the desktop, so wm has to look.
    private var layerTimer: Timer?

    private func watchLayers() {
        guard LayerSpaces.isEmpty == (layerTimer != nil) else { return }
        layerTimer?.invalidate()
        layerTimer = nil
        guard !LayerSpaces.isEmpty else { return }
        let new = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { for id in LayerSpaces.takeBack() { self?.showAgain(id) } }
        }
        RunLoop.main.add(new, forMode: .common)
        layerTimer = new
    }

    /// Raises a window that macOS stopped drawing, when it can be on screen.
    private func showAgain(_ id: WindowID) {
        guard let managed = windows[id], !managed.isOutOfLayout else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated { self?.watcher(for: managed.info.pid)?.raiseBehind(id) }
        }
    }

    /// Keeps a private window out of view where it is now, and on the way to the frame that wm sent last.
    func keepOutOfView(_ id: WindowID, at origin: CGPoint) {
        let next = applier.isBusy(id) || applier.isGliding(id) ? applier.sentFrame(id)?.origin : nil
        LayerSpaces.shift(id, by: PrivateShift.distance(from: origin, next: next, corner: PrivateShift.corner(of: monitors.map(\.frame))))
    }

    /// Before the app gets the new frame: done after it, a recording could see a part of the window.
    private func keepOutOfView(_ id: WindowID, movingTo frame: CGRect) {
        guard LayerSpaces.shift(of: id) != nil, let origin = WindowList.ownFrame(of: id)?.origin else { return }
        LayerSpaces.shift(id, by: PrivateShift.distance(from: origin, next: frame.origin, corner: PrivateShift.corner(of: monitors.map(\.frame))))
    }

    private func updateLayers() {
        var layers: [WindowID: Int] = [:]
        // A minimized or hidden private window stays out of sight, or it would show for a moment when it comes back.
        let hidden = windows.filter { $0.value.isPrivate && !$0.value.nativeFullscreen }.keys.sorted()
        privacy.prepare(hidden)
        for (id, managed) in windows where !managed.isOutOfLayout && !managed.isPrivate {
            // A layer shows on every desktop, so with native workspaces a window is in it only while its workspace shows.
            guard let layer = managed.layer, managed.sticky || !isNative || lastVisible.contains(id) else { continue }
            layers[id] = layer
        }
        let left = LayerSpaces.show(layers, hidden: hidden)
        watchLayers()
        if !hidden.isEmpty || !left.isEmpty { privacy.update() }
        if !left.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.layerExit) { [weak self] in
                MainActor.assumeIsolated { self?.showAfterLayer(left) }
            }
        }
        guard isNative else { return }
        for id in left {
            placedSpace[id] = nil
            guard let managed = windows[id], !managed.isOutOfLayout, let space = nativeSpace(for: managed), NativeSpaces.move([id], to: space) else { continue }
            placedSpace[id] = space
            movingUntil[id] = ProcessInfo.processInfo.systemUptime + 2
        }
    }

    private func parksWhenHidden(_ managed: ManagedWindow) -> Bool {
        !isNative || SpecialWorkspace.isSpecial(managed.workspace) || isVisible(managed.workspace)
    }

    private func parkedForRestore(_ id: WindowID, _ managed: ManagedWindow) -> Bool {
        guard isNative else { return !lastVisible.contains(id) || lastParked.contains(id) }
        if lastParked.contains(id) || (!lastVisible.contains(id) && parksWhenHidden(managed)) { return true }
        // A column past the edge of its desktop would stay out of reach there.
        guard !managed.floating, let frame = WindowList.bounds(of: id) else { return false }
        return !monitors.contains { !MonitorGeometry.waitsBeside(frame, screen: $0.frame, sliver: settings.scrolling.sliverWidth) }
    }

    private func gatherWindows() {
        refreshNative()
        var batches: [UInt64: [UInt32]] = [:]
        for (id, managed) in windows where !managed.isOutOfLayout {
            let display = (monitor(showing: managed.workspace) ?? focusedMonitor)?.id
            guard let space = nativeListings.first(where: { $0.display.displayID == display })?.display.current else { continue }
            batches[space, default: []].append(id)
        }
        for (space, ids) in batches { NativeSpaces.move(ids, to: space) }
        placedSpace = [:]
        movingUntil = [:]
    }

    private func announceNativeChanges(from before: [Monitor]) {
        for monitor in monitors {
            guard let old = before.first(where: { $0.id == monitor.id }), old.workspace != monitor.workspace else { continue }
            previousWorkspace = old.workspace
            runOnEmptyIfEmpty(monitor.workspace)
            events.emit(
                "workspace_changed",
                ["workspace": .string(monitor.workspace), "previous": .string(old.workspace), "monitor": .number(Double(monitor.id))])
        }
    }

    /// A window that arrived alone on a workspace is maximized. When a second window is tiled there, the maximize ends, so the
    /// first window does not cover every window that opens later. Done here, before the frames are made, because windows reach
    /// a workspace by many ways (a new window, a drag, the sidebar, a swallow) and every one of them ends in a relayout.
    private func endArrivalMaximize() {
        for space in workspaces.values {
            guard let window = space.arrivalMaximized,
                  arrivalMaximizeEnds(window: window, tiled: space.engine.windows, maximized: space.maximized) else { continue }
            space.maximized.remove(window)
            space.arrivalMaximized = nil
        }
    }

    /// Asks for the cells of a `wm.layout` when something that they depend on changed. It does not wait for them: `receive` gets them.
    private func askForCells(of space: Workspace) {
        guard let engine = space.engine as? ScriptEngine, let function = settings.scriptLayouts[engine.name] else { return }
        let request = engine.request(in: layoutContext(forWorkspace: space.name), focused: focused)
        guard let id = scriptRequests.ask(request, answered: engine.answered, in: space.name) else { return }
        runLayout?(function, request) { [weak self, name = space.name] answer in self?.receive(answer, id: id, of: name) }
    }

    /// The answer of a `wm.layout`. The windows move only when it changes a place, so an answer never leads to an endless chain.
    private func receive(_ answer: ScriptAnswer, id: Int, of name: String) {
        guard let result = scriptRequests.receive(answer, id: id, in: name) else { return }
        if let problem = result.problem { onLayoutProblem?(problem) }
        guard let space = workspaces[name], var engine = space.engine as? ScriptEngine else { return }
        let moves = result.cells.map { engine.take($0, for: result.request) } ?? !engine.hasCells
        space.engine = engine
        guard isVisible(name) else { return }
        // Something may have changed since this request: the newest one is asked now.
        if moves { relayout() } else { askForCells(of: space) }
    }

    /// The frames that the windows keep while the first cells for their number are on the way, so that no grid flashes. A window that
    /// is out of sight is not in it. `nil`: the layout places the windows.
    private func heldFrames(in space: Workspace) -> [WindowID: CGRect]? {
        guard let engine = space.engine as? ScriptEngine,
              let left = scriptRequests.wait(in: space.name, hasCells: engine.hasCells, now: ProcessInfo.processInfo.systemUptime)
        else { return nil }
        if scriptWait == nil {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    self?.scriptWait = nil
                    self?.relayout()
                }
            }
            scriptWait = work
            DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: work)
        }
        let corner = hiddenCorner()
        var frames: [WindowID: CGRect] = [:]
        for id in engine.windows {
            guard let frame = isOnScreen(id) ? lastShownFrame[id] : currentFrame(of: id) else { continue }
            // A window that fills the screen gets its frame from the relayout.
            if space.fullscreen != id, !space.maximized.contains(id), MonitorGeometry.isParked(frame, corner: corner) { continue }
            frames[id] = frame
        }
        return frames
    }

    func relayout(snapAll: Bool = false) {
        // `wm pause`: the windows stay where they are, and the state waits for `wm resume`.
        guard !isUserPaused else { return }
        let started = CACurrentMediaTime()
        // Counted only while an animation runs: that is when its time competes with the frames.
        defer { if clock != nil { applier.stats.relayout(seconds: CACurrentMediaTime() - started) } }
        followSticky()
        endArrivalMaximize()
        var targets: [WindowID: CGRect] = [:]
        var visible: Set<WindowID> = []
        var waiting: Set<String> = []
        syncNativeWindows()
        for monitor in monitors {
            if isNative, nativeIsSwitching(monitor) { continue }
            let workspace = workspace(activeWorkspace(of: monitor))
            if !SpecialWorkspace.isSpecial(workspace.name) { workspace.shownArea = monitor.workArea }
            let context = layoutContext(forWorkspace: workspace.name)
            let focusHere = focused.flatMap { windows[$0]?.workspace == workspace.name ? $0 : nil }
            if workspace.zen, workspace.fullscreen == nil, let shown = zenWindow(in: workspace, focused: focusHere) {
                targets[shown] = zenFrame(in: context.gaps.outerArea(context.viewport), width: settings.zen.width)
                visible.insert(shown)
                continue
            }
            askForCells(of: workspace)
            let held = heldFrames(in: workspace)
            if held != nil { waiting.insert(workspace.name) }
            for (id, frame) in held ?? workspace.engine.frames(in: context, focused: focusHere) {
                // The tabs of a group take the size of the one that shows, or a larger one would stick out from under it.
                let pseudo = workspace.kind == .tiling ? workspace.pseudo[workspace.engine.tile(of: id)] : nil
                let cell = pseudo.map { PixelFrame.centered($0, in: frame) } ?? frame
                targets[id] = workspace.fullscreen == id ? monitor.workArea : minimumSizes.fitted(id, target: cell, area: monitor.workArea)
                visible.insert(id)
            }
            if let full = workspace.fullscreen, windows[full] != nil { targets[full] = monitor.workArea }
            if workspace.fullscreen == nil {
                for maximized in workspace.maximized where windows[maximized] != nil {
                    targets[maximized] = context.gaps.outerArea(context.viewport)
                }
            }
            let waiting = floatGroups.waiting
            let one = workspace.showsOneWindow ? zenWindow(in: workspace, focused: focusHere) : nil
            for (id, managed) in windows where managed.workspace == workspace.name && managed.floating && !managed.isOutOfLayout {
                // A tab of a group that does not show waits out of sight, like a window of a hidden workspace.
                if waiting.contains(id) { continue }
                var frame = managed.floatFrame ?? managed.info.frame
                // A frame that is the parking place (saved that way, or taken from a window that was parked) would keep the window
                // out of sight on a shown workspace.
                if let healed = FloatGeometry.unparked(frame, corner: hiddenCorner(), in: monitor.workArea) {
                    frame = healed
                    windows[id]?.floatFrame = healed
                }
                targets[id] = workspace.fullscreen == id ? monitor.workArea : frame
                visible.insert(id)
            }
            if let one {
                for id in visible where id != one && windows[id]?.workspace == workspace.name && windows[id]?.sticky != true {
                    targets[id] = nil
                    visible.remove(id)
                }
            }
        }
        if let drag = modifierDrag, drag.followsPointer { targets[drag.window] = drag.frame }
        // macOS moves a window that is dragged by its title bar: wm gives it no frame until the drop.
        if let drop = dragDrop, drop.native { targets[drop.dragged] = nil }
        // The window of a drag with a picture waits out of sight; the picture is what moves.
        if let drag = modifierDrag, drag.picture, let size = currentFrame(of: drag.window)?.size {
            targets[drag.window] = CGRect(origin: hiddenCorner(), size: size)
        }
        if waiting.isEmpty {
            scriptWait?.cancel()
            scriptWait = nil
        }
        let corner = hiddenCorner()
        for (id, managed) in windows where !visible.contains(id) && !managed.isOutOfLayout && parksWhenHidden(managed) {
            let size = animator.frames[id]?.size ?? managed.info.frame.size
            targets[id] = CGRect(origin: corner, size: size)
        }
        for (id, managed) in windows where managed.swallowedBy != nil {
            let size = animator.frames[id]?.size ?? managed.info.frame.size
            targets[id] = CGRect(origin: corner, size: size)
        }
        let parkedNow = Set(visible.filter { targets[$0]?.origin == corner })
        // A workspace that waits for its cells slides in when it has them.
        let slides = pendingSlide.map { waiting.contains($0.workspace) } == true ? [:] : slideStarts(targets: targets, visible: visible, corner: corner)
        var snap = visible.symmetricDifference(lastVisible)
            .union(targets.keys.filter { !visible.contains($0) })
            .union(parkedNow).union(lastParked)
        if !settings.animations.windows.enabled { snap.formUnion(targets.keys) }
        if let drag = modifierDrag, drag.picture { snap.insert(drag.window) }
        snap.subtract(slides.keys)
        // Pictures slide only for a change that moves or resizes the windows that already show.
        let animations = settings.animations
        let pictures = animations.enabled && animations.windows.enabled && animations.windows.pictures && !snapAll && slides.isEmpty
            && modifierDrag == nil && dragDrop == nil && visible == lastVisible && parkedNow == lastParked && pictureSlides.isAllowed()
            && !windows.values.contains(where: \.isPrivate)
        if pictures { snap.formUnion(targets.keys) }
        let from = animator.frames
        lastVisible = visible
        lastParked = parkedNow
        for id in visible where !parkedNow.contains(id) { lastShownFrame[id] = targets[id] }
        animator.setTargets(targets, snap: snapAll ? Set(targets.keys) : snap)
        if !snapAll { for (id, slide) in slides { animator.start(id, from: slide.from, rate: slide.rate) } }
        // Apps draw the moves themselves, but not the ones that follow the pointer: those change with every mouse event.
        let native = animations.enabled && animations.windows.enabled && animations.windows.native && !snapAll
            && modifierDrag == nil && dragDrop == nil
        let glides = native ? animator.handOver() : [:]
        if !glides.isEmpty, clock == nil { applier.stats.reset() }
        // A window that slides in goes to where it comes from first.
        applier.send(glides.filter { slides[$0.key] != nil }, windows: windows)
        if !pictureSlides.relayout(from: from, eligible: pictures) { applier.send(animator.frames, windows: windows, glides: glides) }
        startClockIfNeeded()
        updateLayers()
        updateBorder()
        updateDim()
        updateTabIndicator()
        publishStatus()
        onWorkspacesShown?(Dictionary(uniqueKeysWithValues: monitors.map { ($0.id, (workspace: $0.workspace, special: specials[$0.id])) }))
        if waiting.isEmpty, let id = warpAfterWait {
            warpAfterWait = nil
            if id == focused, isOnScreen(id), let frame = currentFrame(of: id) { CGWarpMouseCursorPosition(CGPoint(x: frame.midX, y: frame.midY)) }
        }
        scheduleSave()
    }

    private func slideStarts(
        targets: [WindowID: CGRect], visible: Set<WindowID>, corner: CGPoint
    ) -> [WindowID: (from: CGRect, rate: Double)] {
        guard let request = pendingSlide else { return [:] }
        pendingSlide = nil
        if isNative { return [:] }
        let animations = settings.animations
        let kind = request.kind == .workspace ? animations.workspaces : animations.special
        guard animations.enabled, kind.enabled, kind.style != .none,
              let monitor = monitor(showing: request.workspace) else { return [:] }
        let edges = layoutContext(for: monitor).sliverEdges
        var starts: [WindowID: (from: CGRect, rate: Double)] = [:]
        for id in visible where !lastVisible.contains(id) {
            guard let managed = windows[id], managed.workspace == request.workspace, let target = targets[id],
                  target.origin != corner,
                  let from = WorkspaceSlide.start(
                    of: target, viewport: monitor.workArea, style: kind.style, forward: request.forward, freeEdges: edges)
            else { continue }
            starts[id] = (from, kind.rate ?? animations.rate)
        }
        return starts
    }

    func publishStatus() {
        let shown = focusedWorkspace
        let floating = focused.flatMap { windows[$0] }.map { $0.floating && !$0.isOutOfLayout && ($0.sticky || $0.workspace == shown?.name) } ?? false
        var label = menuLabelOverride.map { [StatusSegment($0)] }
        var pills: (lead: String, pills: [WorkspacePill])?
        if label == nil, let shown {
            var counts: [String: Int] = [:]
            for managed in windows.values where !managed.sticky && !SpecialWorkspace.isSpecial(managed.workspace) {
                counts[managed.workspace, default: 0] += 1
            }
            let persistent = persistentWorkspaces.filter { !SpecialWorkspace.isSpecial($0) }
            var all = counts.map { WorkspaceStatus(name: $0.key, layout: workspaces[$0.key]?.kind, count: $0.value, persistent: persistent.contains($0.key)) }
            for name in persistent where counts[name] == nil {
                all.append(WorkspaceStatus(name: name, layout: workspaces[name]?.kind, count: 0, persistent: true))
            }
            let current = WorkspaceStatus(name: shown.name, layout: shown.kind, count: counts[shown.name] ?? 0)
            label = StatusLabel.segments(workspaces: all, current: current, floating: floating, settings: settings.menuBar)
            if settings.menuBar.style == .pills {
                let shownWindows = windows.sorted { $0.key < $1.key }.filter { !$0.value.sticky }
                    .map { (workspace: $0.value.workspace, pid: $0.value.info.pid, isFocused: $0.key == focused) }
                pills = (
                    StatusLabel.letter(layout: shown.kind, floating: floating, modes: settings.menuBar.modes),
                    WorkspacePill.list(all.filter { $0.name != current.name } + [current], current: current.name, windows: shownWindows, settings: settings.menuBar))
            }
        }
        onPills(pills)
        onRelayout?(shown?.name, shown?.kind, label ?? [])
    }

    func setMenuLabel(_ text: String?) {
        menuLabelOverride = text
        publishStatus()
    }

    func layoutContext(for monitor: Monitor, gaps: Gaps? = nil) -> LayoutContext {
        let frames = monitors.map { MonitorFrame(id: $0.id, frame: $0.frame) }
        var edges: Set<Direction> = [.left, .right, .down]
        for direction in [Direction.left, .right, .down] where MonitorGeometry.adjacent(to: monitor.id, direction, in: frames) != nil {
            edges.remove(direction)
        }
        return LayoutContext(viewport: monitor.workArea, gaps: gaps ?? settings.gaps, hiddenCorner: hiddenCorner(), sliverEdges: edges)
    }

    func layoutContext(forWorkspace name: String) -> LayoutContext {
        let count = workspaces[name].map { $0.kind == .monocle ? min($0.engine.windows.count, 1) : $0.engine.tiles.count } ?? 0
        let gaps = settings(forWorkspace: name).gaps.effective(tiledCount: count)
        guard let monitor = monitor(showing: name) ?? focusedMonitor else { return LayoutContext(viewport: .zero, gaps: gaps) }
        var context = layoutContext(for: monitor, gaps: gaps)
        if specials[monitor.id] == name {
            context.viewport = SpecialWorkspace.viewport(in: monitor.workArea, size: settings.special.size)
            context.sliverEdges = []
        }
        return context
    }

    private func hiddenCorner() -> CGPoint {
        MonitorGeometry.hiddenCorner(of: monitors.map(\.frame))
    }

    var animationSummary: String { applier.stats.summary }

    private func startClockIfNeeded() {
        guard !animator.isSettled, clock == nil else { return }
        applier.stats.reset()
        lastTick = CACurrentMediaTime()
        lastShown = lastTick
        clock = DisplayClock(fps: settings.animations.fps) { [weak self] shown in self?.tick(shown: shown) }
    }

    /// `shown` is when the display shows the frame of this tick. The spring steps to that time and not to now, as Core Animation does.
    private func tick(shown: CFTimeInterval) {
        let now = CACurrentMediaTime()
        defer { applier.stats.work(seconds: CACurrentMediaTime() - now) }
        let changed = animator.step(dt: max(0, shown - lastShown))
        lastShown = shown
        applier.stats.tick(interval: now - lastTick)
        lastTick = now
        applier.send(changed.filter { windows[$0.key] != nil }, windows: windows)
        updateBorder()
        updateDim(reorder: false)
        updateTabIndicator()
        if animator.isSettled {
            clock?.stop()
            clock = nil
        }
    }

    private func tabPosition(of window: WindowID, in engine: any LayoutEngine) -> (index: Int, count: Int)? {
        if let tabs = engine.tabs(of: window) { return tabs.firstIndex(of: window).map { ($0, tabs.count) } }
        if let monocle = engine as? MonocleEngine, let position = monocle.position(of: window), position.count > 1 { return position }
        return nil
    }

    func updateTabIndicator() {
        // The windows are under their pictures: a layer at their new place would show too early.
        if pictureSlides.isActive { return tabIndicator.hide() }
        // A float group shows its tabs like a tabbed column.
        if settings.tabIndicator.enabled, let focused, let managed = windows[focused], managed.floating, isVisible(managed.workspace),
           let members = floatGroups.group(of: focused), let index = members.firstIndex(of: focused), let frame = currentFrame(of: focused) {
            tabIndicator.show(on: frame, count: members.count, selected: index, settings.tabIndicator)
            return
        }
        guard settings.tabIndicator.enabled, let focused, let managed = windows[focused], !managed.isOutOfLayout, !managed.floating,
              isVisible(managed.workspace), workspace(managed.workspace).fullscreen == nil,
              let (index, count) = tabPosition(of: focused, in: workspace(managed.workspace).engine),
              let frame = currentFrame(of: focused) else {
            tabIndicator.hide()
            return
        }
        tabIndicator.show(on: frame, count: count, selected: index, settings.tabIndicator)
    }

    /// `reorder` is false for the frames of an animation: the layers only move. After a change they are ordered again
    /// a moment later, when the windows that were raised are in place.
    func updateDim(reorder: Bool = true) {
        dimOverlay.show(dimTargets(actual: false), reorder: reorder)
        if reorder { settleDim() }
    }

    private func settleDim() {
        dimSettle?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.animator.isSettled else { return self.settleDim() }
                self.dimOverlay.show(self.dimTargets(actual: true), reorder: true)
            }
        }
        dimSettle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func updateBorder() {
        guard !pictureSlides.isActive, let focused, let managed = windows[focused], !managed.isOutOfLayout, settings(forWorkspace: managed.workspace).border.enabled,
              let frame = borderLiveFrame.flatMap({ $0.id == focused ? $0.frame : nil }) ?? currentFrame(of: focused),
              isVisible(managed.workspace) else {
            border.hide()
            return
        }
        var style = settings(forWorkspace: managed.workspace).border
        if let colors = managed.borderColors, let first = colors.first {
            style.active = first
            style.gradient = colors.count >= 2 ? colors : []
        }
        border.setPrivate(managed.isPrivate)
        border.show(around: frame, style)
    }

    // MARK: Workspace HUD

    /// The card for the workspace `name` that the monitor `monitorID` now shows, and the work area of that monitor. The tiled
    /// windows have the frames that the layout gives them (they may be parked still), the floating ones their own.
    func hudContent(workspace name: String, monitor monitorID: UInt32) -> (content: HUDContent, area: CGRect)? {
        guard !SpecialWorkspace.isSpecial(name), let monitor = monitors.first(where: { $0.id == monitorID }) else { return nil }
        var items: [(id: WindowID, frame: CGRect)] = []
        if let shown = workspaces[name] {
            let context = layoutContext(forWorkspace: name)
            let focusHere = focused.flatMap { windows[$0]?.workspace == name ? $0 : nil }
            let frames = shown.engine.frames(in: context, focused: focusHere)
            let tiles = Set(shown.engine.tiles)
            // The tab that shows comes after the ones under it: the card draws a later window over an earlier one.
            items = frames.map { ($0.key, $0.value) }
                .sorted { ($0.1.minX, $0.1.minY, tiles.contains($0.0) ? 1 : 0, $0.0) < ($1.1.minX, $1.1.minY, tiles.contains($1.0) ? 1 : 0, $1.0) }
        }
        let tiled = Set(items.map(\.id))
        let floating = windows.filter { $0.value.workspace == name && !tiled.contains($0.key) && !$0.value.isOutOfLayout }
            .sorted { $0.key < $1.key }.map { (id: $0.key, frame: $0.value.floatFrame ?? $0.value.info.frame) }
        let list = (items + floating).compactMap { item -> HUDWindow? in
            guard let managed = windows[item.id], !managed.isOutOfLayout else { return nil }
            return HUDWindow(bundleID: managed.info.bundleID, appName: managed.info.appName, frame: item.frame, floating: managed.floating)
        }
        return (HUDModel.content(workspace: name, windows: list, area: monitor.workArea), monitor.workArea)
    }

    // MARK: Pause

    /// `wm pause` and `pause_on_builtin_display`: wm leaves the windows alone until the pause ends. The layouts stay in memory, so
    /// `wm resume` puts every window back where it was.
    private(set) var pauseState = TilingPause()
    var isUserPaused: Bool { pauseState.isPaused }
    /// Called on the main thread when the pause starts (`true`) or ends (`false`).
    var onPauseChange: ((Bool) -> Void)?

    /// `false` when wm was paused already.
    @discardableResult
    func pauseTiling() -> Bool {
        var next = pauseState
        next.pause()
        return setPauseState(next)
    }

    /// `false` when wm was not paused. It also ends a pause that the built-in display made.
    @discardableResult
    func resumeTiling() -> Bool {
        var next = pauseState
        next.resume()
        return setPauseState(next)
    }

    /// Reads the displays and the setting `pause_on_builtin_display`: call it when either changes.
    func updateDisplayPause() {
        let displays = Displays.all()
        var next = pauseState
        next.displays(onlyBuiltin: !displays.isEmpty && displays.allSatisfy(\.isBuiltin), enabled: settings.pauseOnBuiltinDisplay)
        setPauseState(next)
    }

    @discardableResult
    private func setPauseState(_ next: TilingPause) -> Bool {
        let was = pauseState.isPaused
        pauseState = next
        guard next.isPaused != was else { return false }
        if next.isPaused {
            tracker?.setUserPause(true)
            pictureSlides.cancel()
            // The windows that wm hides (the other workspaces) come back on screen, as when wm quits.
            restoreAll()
            border.hide()
            tabIndicator.hide()
            dimOverlay.show([], reorder: false)
            events.emit("tiling_paused")
        } else {
            // The tracker reads the windows again, and the layout puts every window back.
            tracker?.setUserPause(false)
            events.emit("tiling_resumed")
        }
        onPauseChange?(next.isPaused)
        return true
    }

    func restoreAll() {
        pictureSlides.cancel()
        let group = DispatchGroup()
        for (id, managed) in windows where parkedForRestore(id, managed) && (!managed.isOutOfLayout || managed.swallowedBy != nil) {
            let size = lastShownFrame[id]?.size ?? managed.info.frame.size
            let area = (monitors.first { $0.id == focusedMonitorID } ?? monitors.first)?.workArea ?? .zero
            let frame = lastShownFrame[id] ?? CGRect(
                x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height
            )
            let inside = MonitorGeometry.clamped(frame, in: area)
            group.enter()
            keepOutOfView(id, movingTo: inside)
            watcher(for: managed.info.pid)?.setFrame(id, inside.integral) { _ in group.leave() }
        }
        _ = group.wait(timeout: .now() + 3)
        for pid in Set(windows.values.map(\.info.pid)) { watcher(for: pid)?.restoreInterface() }
    }

    func setMode(_ name: String) -> Bool {
        guard modeNames.contains(name) else { return false }
        if modes.enter(name) { modeChanged() }
        return true
    }

    @discardableResult
    func modeBack() -> Bool {
        guard modes.back() else { return false }
        modeChanged()
        return true
    }

    private func modeChanged() {
        events.emit("mode_changed", ["mode": .string(mode)])
        onModeChange?(mode)
    }

    func watcher(for pid: pid_t) -> AppWatcher? { tracker?.watcher(for: pid) }

    var modifierDrag: ModifierDrag?
    var titlePress: TitlePress?
    /// A tiled window that is being dragged with a space opened for it: the layout already shows the drop.
    private var dragDrop: DragDrop?
    /// A floating window that is dragged, and where it goes if it is dropped now (`nil`: where it is let go).
    private var floatDrag: (id: WindowID, target: FloatDrop?, native: Bool, start: CGRect)?
    /// Floating windows grouped as tabs.
    var floatGroups = FloatGroups()
    let movePreview = MovePreviewOverlay()
    let dragPicture = DragPicture()
    /// A tiled window whose title bar the button went down on: it may be dragged by macOS. `moving` once it has really moved.
    private var titleBarPress: (id: WindowID, start: CGRect, moving: Bool)?
    private var lastPreviewCheck: TimeInterval = 0
    private var mouseIsDown = false
    private var gestureCounter = 0
    private var gestureBaseline: [WindowID: CGRect]?
    private var borderLiveFrame: (id: WindowID, frame: CGRect)?
    private var borderClock: DisplayClock?
    private var borderStableTicks = 0
    private var borderSettleStart: TimeInterval = 0

    func mouseButton(isDown: Bool) {
        mouseIsDown = isDown
        if isDown { beginGesture() } else { endGesture() }
    }

    private func beginGesture() {
        gestureBaseline = nil
        gestureCounter += 1
        // Only a border has to follow the window while the button is down.
        let shown = windows.filter { !$0.value.isOutOfLayout && isVisible($0.value.workspace) }
        if shown.values.contains(where: { settings(forWorkspace: $0.workspace).border.enabled }) { followBorder() }
        let tiledFrames = shown.filter { !$0.value.floating }.keys.compactMap(currentFrame(of:))
        titleBarPress = nil
        if settings.mouse.movePreview || sidebarIsOpen, modifierDrag == nil, let pointer = CGEvent(source: nil)?.location {
            if let id = WindowList.topmost(at: pointer, among: Set(shown.keys)), !applier.isGliding(id), let frame = currentFrame(of: id),
               pointer.y < frame.minY + MouseGesture.titleBar {
                titleBarPress = (id, frame, false)
            }
        }
        guard let tracker, animator.isSettled, !applier.isAnyGliding, let pointer = CGEvent(source: nil)?.location,
              MouseGesture.mayRearrange(at: pointer, frames: tiledFrames) else { return }
        let gesture = gestureCounter
        Task { @MainActor in
            let frames = await tracker.frameSnapshot()
            guard mouseIsDown, gesture == gestureCounter else { return }
            gestureBaseline = frames.filter { isLaidOutAndShown($0.key) }
        }
    }

    private func followBorder() {
        commitBorder()
        borderClock?.stop()
        borderClock = nil
        guard modifierDrag == nil else { return }
        borderClock = DisplayClock(fps: 120) { [weak self] _ in self?.tickBorder() }
    }

    private func tickBorder() {
        if mouseIsDown { refreshLiveBorder() } else { settleBorder() }
    }

    func refreshLiveBorder() {
        guard mouseIsDown, modifierDrag == nil, let id = borderLiveFrame?.id ?? focused, let managed = windows[id],
              settings(forWorkspace: managed.workspace).border.enabled, let frame = WindowList.bounds(of: id),
              frame != (borderLiveFrame?.frame ?? currentFrame(of: id)) else { return }
        borderLiveFrame = (id, frame)
        updateBorder()
    }

    private func settleBorder() {
        guard let live = borderLiveFrame else { return commitBorder() }
        if let frame = WindowList.bounds(of: live.id), frame != live.frame {
            borderLiveFrame = (live.id, frame)
            borderStableTicks = 0
            updateBorder()
        } else {
            borderStableTicks += 1
        }
        if borderStableTicks >= 3 || ProcessInfo.processInfo.systemUptime - borderSettleStart > 0.3 { commitBorder() }
    }

    private func commitBorder() {
        borderClock?.stop()
        borderClock = nil
        borderStableTicks = 0
        guard let live = borderLiveFrame else { return }
        borderLiveFrame = nil
        guard windows[live.id]?.floating == true else { return updateBorder() }
        setFloatFrame(live.id, live.frame)
        windows[live.id]?.info.frame = live.frame
        animator.place(live.id, at: live.frame)
        applier.forget(live.id)
        relayout()
    }

    private func endGesture() {
        titleBarPress = nil
        // Without a border nothing followed the window: the next command would use the size from before.
        if let id = focused, windows[id]?.floating == true, let frame = WindowList.bounds(of: id), frame != currentFrame(of: id) { scheduleRefresh() }
        movePreview.hide()
        if let drag = floatDrag, drag.native {
            finishFloatDrop(from: WindowList.bounds(of: drag.id))
            gestureBaseline = nil
            updateBorder()
            return
        }
        if let drop = dragDrop, drop.native {
            // The drop is already in the layout: no swap, no resize to read back.
            finishDrop(from: WindowList.bounds(of: drop.dragged))
            gestureBaseline = nil
            borderClock?.stop()
            borderClock = nil
            borderLiveFrame = nil
            updateBorder()
            return
        }
        if let live = borderLiveFrame, windows[live.id]?.floating == true {
            borderSettleStart = ProcessInfo.processInfo.systemUptime
            borderStableTicks = 0
        } else {
            borderClock?.stop()
            borderClock = nil
        }
        guard let baseline = gestureBaseline, let tracker else {
            gestureBaseline = nil
            if borderClock == nil { borderLiveFrame = nil; updateBorder() }
            return
        }
        gestureBaseline = nil
        Task { @MainActor in
            let frames = await tracker.frameSnapshot()
            if borderClock == nil { borderLiveFrame = nil }
            applyMouseResize(frames, baseline)
            updateBorder()
        }
    }

    /// A drag event with no modifier drag: when the window pressed by its title bar has moved, the placeholder follows the pointer.
    func nativeDragMoved(to pointer: CGPoint) {
        guard let press = titleBarPress else { return }
        if !press.moving {
            // One look at the real frame per frame of the screen: a press on a title bar is not always a move.
            let now = ProcessInfo.processInfo.systemUptime
            guard now - lastPreviewCheck >= 1.0 / 60 else { return }
            lastPreviewCheck = now
            guard let frame = WindowList.bounds(of: press.id), MovePreview.isMoving(from: press.start, to: frame) else { return }
            titleBarPress?.moving = true
        }
        if sidebarHover(press.id, pointer) { return clearDropPreview() }
        if windows[press.id]?.floating == true { return updateFloatDrop(of: press.id, pointer: pointer, native: true) }
        if !updateDrop(of: press.id, pointer: pointer, native: true) { showMovePreview(of: press.id, pointer: pointer) }
    }

    /// A drag by the title bar ends. On the sidebar it is the sidebar's drop, and macOS's move of the window is undone.
    func nativeDragEnded(at pointer: CGPoint) {
        guard let press = titleBarPress, press.moving, sidebarHover(press.id, pointer) else { return }
        titleBarPress = nil
        let floatStart = windows[press.id]?.floating == true ? press.start : nil
        returnFromSidebar(press.id, from: WindowList.bounds(of: press.id), floatStart: floatStart)
        sidebarDrop(press.id, pointer)
    }

    /// The dragged window is over the sidebar: the layout goes back to how it was and no placeholder shows.
    func clearDropPreview() {
        movePreview.hide()
        floatDrag?.target = nil
        guard var drop = dragDrop, drop.zone != .none else { return }
        drop.zone = .none
        dragDrop = drop
        workspace(drop.workspace).engine = drop.original
        relayout()
    }

    /// A window released on the sidebar ends its drag without a move of its own: a tiled one goes to its tile, a floating one
    /// to `floatStart`. It springs there from `from`.
    func returnFromSidebar(_ id: WindowID, from: CGRect?, floatStart: CGRect?) {
        clearDropPreview()
        let native = floatDrag?.native == true
        floatDrag = nil
        // Neither the border nor the read of a mouse resize may take the place under the sidebar for the window's.
        borderClock?.stop()
        borderClock = nil
        borderLiveFrame = nil
        gestureBaseline = nil
        if finishDrop(from: from) { return }
        springBack(id)
        if let from { animator.seed(id, at: from) }
        if let floatStart {
            setFloatFrame(id, floatStart)
            animator.place(id, at: floatStart)
        }
        if let managed = windows[id] { applier.resend(id, pid: managed.info.pid) }
        relayout()
        if native { endLayoutChange() }
    }

    /// Shows where the dragged floating window goes if it is dropped now: an edge or a corner of the screen, against another
    /// floating window, or into a group with it (Cmd held over its middle).
    func updateFloatDrop(of id: WindowID, pointer: CGPoint, native: Bool) {
        guard settings.mouse.movePreview, let managed = windows[id], managed.floating, isVisible(managed.workspace),
              let frame = currentFrame(of: id) else { return }
        if floatDrag == nil, native { beginLayoutChange() }
        let context = layoutContext(forWorkspace: managed.workspace)
        let others = Dictionary(uniqueKeysWithValues: windows.compactMap { other, window -> (WindowID, CGRect)? in
            guard other != id, window.workspace == managed.workspace, window.floating, !window.isOutOfLayout,
                  !floatGroups.waiting.contains(other), let frame = currentFrame(of: other) else { return nil }
            return (other, frame)
        })
        // A drag by the title bar reaches macOS too: when macOS tiles at the edges, wm leaves them to it.
        let target = FloatDrop.target(
            pointer: pointer, dragged: id, size: frame.size, others: others, area: context.gaps.outerArea(context.viewport),
            edges: !native || !SystemGestures.tilesByEdgeDrag, grouping: EventTap.currentFlags().contains(.maskCommand))
        floatDrag = (id, target, native, floatDrag?.start ?? frame)
        let radius = settings(forWorkspace: managed.workspace).border.radius
        switch target {
        case .frame(let slot)?: movePreview.show(slot, radius: radius, below: id)
        case .group(let other)?: if let slot = others[other] { movePreview.show(slot, radius: radius, below: id) }
        case nil: movePreview.hide()
        }
    }

    /// Ends the drag of a floating window: it springs from `frame` to the place that the drop chose, or joins a group. `false` when
    /// no floating window was dragged.
    @discardableResult
    func finishFloatDrop(from frame: CGRect?) -> Bool {
        guard let drag = floatDrag else { return false }
        floatDrag = nil
        movePreview.hide()
        if drag.native, drag.target == nil {
            // A plain move by the title bar: the window is where macOS left it (maybe tiled by macOS at an edge), and the next
            // refresh reads that place. Writing the frame of the release back would undo macOS's tile.
            if floatGroups.group(of: drag.id) != nil { leaveGroup(drag.id, frame: drag.start) }
            endLayoutChange()
            return true
        }
        if let frame { animator.place(drag.id, at: frame) }
        if case .group = drag.target {} else if floatGroups.group(of: drag.id) != nil {
            // Dragged out of its group: the next tab stays where the group was.
            leaveGroup(drag.id, frame: drag.start)
        }
        switch drag.target {
        case .frame(let slot)?:
            setFloatFrame(drag.id, slot)
        case .group(let other)?:
            if let place = windows[other]?.floatFrame ?? currentFrame(of: other) { setFloatFrame(drag.id, place) }
            floatGroups.join(drag.id, with: other)
        case nil:
            if let frame { setFloatFrame(drag.id, frame) }
        }
        // The border must not write the frame of the drag back over the drop.
        borderClock?.stop()
        borderClock = nil
        borderLiveFrame = nil
        relayout()
        if drag.native { endLayoutChange() }
        return true
    }

    /// `id` leaves its float group. When it was the tab that showed, the next tab shows in `frame`, where the group was.
    func leaveGroup(_ id: WindowID, frame: CGRect?) {
        guard let members = floatGroups.group(of: id) else { return }
        let wasFront = floatGroups.shownMember(of: id) == id
        floatGroups.leave(id)
        guard wasFront, let frame, let rest = members.first(where: { $0 != id }) else { return }
        // A group of one ends: its last window is then a plain floating window, in the frame of the group.
        let next = floatGroups.shownMember(of: rest) ?? rest
        windows[next]?.floatFrame = frame
    }

    /// The window `step` tabs away in the group of `id` shows, in the same frame. `false` when `id` is in no group.
    func cycleGroup(of id: WindowID, by step: Int) -> Bool {
        guard let front = floatGroups.shownMember(of: id), let next = floatGroups.cycle(id, by: step), next != front else {
            return floatGroups.group(of: id) != nil
        }
        if let frame = windows[front]?.floatFrame { setFloatFrame(next, frame) }
        focus(next)
        return true
    }

    /// Opens a space for the dragged tiled window at the zone under `pointer`: its neighbours move aside and the placeholder shows
    /// the slot. The layout changes only when the zone does. `false` when this layout has no live drop (monocle, floating,
    /// maximize, fullscreen); the caller then shows the plain placeholder.
    func updateDrop(of id: WindowID, pointer: CGPoint, native: Bool) -> Bool {
        guard settings.mouse.movePreview, let managed = windows[id], !managed.floating, !managed.isOutOfLayout,
              isVisible(managed.workspace) else { return false }
        let space = workspace(managed.workspace)
        guard [.tiling, .scrolling, .master].contains(space.kind), space.fullscreen == nil, !space.maximized.contains(id) else { return false }
        let context = layoutContext(forWorkspace: space.name)
        if dragDrop == nil {
            // A drag by the title bar is one step of `layout undo`; a modifier drag is one already.
            if native { beginLayoutChange() }
            let frames = space.engine.frames(in: context, focused: id)
            // The tabs under another one are no targets: they have the frame of the tab that shows.
            let shown = Set(space.engine.tiles)
            let tiles = frames.filter { shown.contains($0.key) }
            dragDrop = DragDrop(workspace: space.name, dragged: id, original: space.engine, tiles: tiles, native: native)
        }
        guard var drop = dragDrop, drop.dragged == id else { return true }
        let zone = DropZone.find(pointer: pointer, dragged: id, tiles: drop.tiles, area: context.gaps.outerArea(context.viewport))
        guard zone != drop.zone else { return true }
        drop.zone = zone
        dragDrop = drop
        space.engine = DropPlan.apply(zone, dragged: id, to: drop.original, in: context) ?? drop.original
        relayout()
        if zone != .none, let slot = space.engine.frames(in: context, focused: id)[id] {
            movePreview.show(slot, radius: settings(forWorkspace: space.name).border.radius, below: id)
        } else {
            movePreview.hide()
        }
        return true
    }

    /// A window that waited out of sight during a drag with a picture animates to its tile at the drop, instead of jumping there
    /// as a window that comes back from a hidden workspace does.
    func springBack(_ id: WindowID) {
        lastParked.remove(id)
    }

    /// Ends a drag that opened a space. The layout keeps the drop, or goes back to how it was when the zone is none. The window
    /// springs from `frame`, where the user let go, into its tile. `false` when no such drag was going on.
    @discardableResult
    func finishDrop(from frame: CGRect?) -> Bool {
        guard let drop = dragDrop else { return false }
        dragDrop = nil
        movePreview.hide()
        let space = workspace(drop.workspace)
        if drop.zone == .none {
            space.engine = drop.original
            // A window that closed during the drag is not in the layout any more.
            for id in space.engine.windows where windows[id] == nil && !Placeholder.isPlaceholder(id) { space.engine.remove(id) }
        }
        springBack(drop.dragged)
        if let managed = windows[drop.dragged] {
            if let frame {
                // From where the user let go: the place of a window that waited out of sight, or the start of one that macOS moved.
                animator.seed(drop.dragged, at: frame)
                animator.place(drop.dragged, at: frame)
            }
            applier.resend(drop.dragged, pid: managed.info.pid)
        }
        relayout()
        if drop.native { endLayoutChange() }
        return true
    }

    /// Shows the slot where the tiled window `id` lands when it is dropped at `pointer`, or hides the placeholder when there is
    /// none: a floating, maximized or fullscreen window has no slot to show.
    func showMovePreview(of id: WindowID, pointer: CGPoint) {
        guard settings.mouse.movePreview, let managed = windows[id], !managed.floating, !managed.isOutOfLayout,
              isVisible(managed.workspace) else { return movePreview.hide() }
        let space = workspace(managed.workspace)
        guard space.fullscreen == nil, !space.maximized.contains(id) else { return movePreview.hide() }
        let tiles = space.engine.frames(in: layoutContext(forWorkspace: space.name), focused: id)
        guard let slot = MovePreview.target(pointer: pointer, dragged: id, tiles: tiles) else { return movePreview.hide() }
        movePreview.show(slot, radius: settings(forWorkspace: space.name).border.radius, below: id)
    }

    private func isLaidOutAndShown(_ id: WindowID) -> Bool {
        guard let managed = windows[id] else { return false }
        return !managed.floating && !managed.isOutOfLayout && isVisible(managed.workspace)
    }

    private func isPinnedToArea(_ id: WindowID) -> Bool {
        guard let managed = windows[id] else { return false }
        let space = workspace(managed.workspace)
        return space.fullscreen == id || space.maximized.contains(id)
    }

    private func isTiledAndShown(_ id: WindowID) -> Bool {
        guard let managed = windows[id] else { return false }
        return !managed.floating && !managed.isOutOfLayout && isVisible(managed.workspace)
            && workspace(managed.workspace).fullscreen == nil && !workspace(managed.workspace).maximized.contains(id)
    }

    private func applyMouseResize(_ frames: [WindowID: CGRect], _ baseline: [WindowID: CGRect]) {
        beginLayoutChange()
        defer { endLayoutChange() }
        let tolerance: CGFloat = 3
        var changed = false
        for (id, after) in frames {
            guard let before = baseline[id], !applier.isGliding(id), isLaidOutAndShown(id), let managed = windows[id] else { continue }
            let resized = abs(after.width - before.width) > tolerance || abs(after.height - before.height) > tolerance
            let moved = hypot(after.minX - before.minX, after.minY - before.minY) > tolerance
            guard resized || moved else { continue }
            changed = true
            applier.resend(id, pid: managed.info.pid)
            if isPinnedToArea(id) { continue }
            guard isTiledAndShown(id) else { continue }
            animator.place(id, at: after)
            guard resized else {
                if moved, let pointer = CGEvent(source: nil)?.location,
                   let other = baseline.first(where: {
                       $0.key != id && windows[$0.key]?.workspace == managed.workspace && $0.value.contains(pointer)
                           && self.workspace(managed.workspace).engine.tile(of: $0.key) == $0.key
                   })?.key {
                    swapWindows(id, other)
                }
                continue
            }
            let workspace = workspace(managed.workspace)
            let context = layoutContext(forWorkspace: managed.workspace)
            let edges: [(Direction, CGFloat)] = [
                (.left, before.minX - after.minX), (.right, after.maxX - before.maxX),
                (.up, before.minY - after.minY), (.down, after.maxY - before.maxY),
            ]
            for (direction, delta) in edges where abs(delta) > tolerance {
                _ = workspace.engine.perform(.resizeEdge(direction, delta), focused: id, in: context)
            }
        }
        if changed { relayout() }
    }

    func window(matching selector: String) -> WindowID? {
        if selector == "focused" { return focused }
        if selector.hasPrefix("mark:") { return marks[String(selector.dropFirst(5))].flatMap { windows[$0] == nil ? nil : $0 } }
        let matches: [WindowID]
        if selector.hasPrefix("app:") {
            let name = String(selector.dropFirst(4))
            matches = windows.filter {
                $0.value.info.bundleID.caseInsensitiveCompare(name) == .orderedSame
                    || $0.value.info.appName.caseInsensitiveCompare(name) == .orderedSame
            }.map(\.key)
        } else if selector.hasPrefix("title:") {
            let pattern = String(selector.dropFirst(6))
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
            matches = windows.filter {
                let title = $0.value.info.title
                return regex.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)) != nil
            }.map(\.key)
        } else if selector.hasPrefix("pid:"), let pid = Int32(selector.dropFirst(4)) {
            matches = windows.filter { $0.value.info.pid == pid }.map(\.key)
        } else {
            return nil
        }
        let recent = focusedWorkspace?.history ?? []
        func rank(_ id: WindowID) -> (Int, Int, WindowID) {
            (id == focused ? 0 : 1, recent.firstIndex(of: id) ?? Int.max, id)
        }
        return matches.min { rank($0) < rank($1) }
    }

    func titleBarWindow(at point: CGPoint) -> WindowID? {
        let candidates = Set(windows.filter { !$0.value.isOutOfLayout && isVisible($0.value.workspace) }.keys)
        guard let id = WindowList.topmost(at: point, among: candidates), let frame = currentFrame(of: id),
              titleBarContains(point, frame: frame, height: CGFloat(settings.trackpad.titleBarHeight)) else { return nil }
        return id
    }

    /// The managed window under `point` that is in front. Where only one window is there, as in a tiled layout, its frame says
    /// so without a look at the system: this runs on every move of the mouse with focus-follows-mouse. Where windows overlap (a
    /// floating window over a tile), the window list of macOS says which one is on top.
    func window(at point: CGPoint) -> WindowID? {
        var under: [WindowID] = []
        for monitor in monitors {
            let name = activeWorkspace(of: monitor)
            let space = workspace(name)
            for (id, managed) in windows where managed.workspace == name && !managed.isOutOfLayout {
                // A tab under another one is not in front, also in the moment before macOS has raised the new one.
                if space.engine.tile(of: id) != id, space.fullscreen != id { continue }
                if currentFrame(of: id)?.contains(point) == true { under.append(id) }
            }
        }
        guard under.count > 1 else { return under.first }
        return WindowList.topmost(at: point, among: Set(under)) ?? under.first
    }

    func readWindow(_ id: WindowID, pid: pid_t) async -> WindowInfo? {
        await tracker?.watcher(for: pid)?.snapshot()?.first { $0.id == id }
    }

    func monitor(containing point: CGPoint) -> Monitor? {
        monitors.first { $0.frame.contains(point) }
    }

    func tiledIDs(of workspace: Workspace) -> [WindowID] {
        workspace.engine.windows
    }
}

private extension ManagedWindow {
    @MainActor func workspaceVisible(_ manager: WindowManager) -> Bool {
        manager.isVisible(workspace)
    }
}
