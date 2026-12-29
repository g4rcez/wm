import AppKit
import Common
import Core
import Platform
import Scripting

/// Text expansion: follows the keys that go to the app in front, and puts the replacement in the place of a trigger.
///
/// What the user types stays in the matcher, in memory, and only its last characters. The log gets the name of a match, never text.
@MainActor
final class ExpandController {
    private static let espansoID = "com.federicoterzi.espanso"
    private static let espansoWarning = "Espanso runs too: a trigger that both have expands twice. Quit it with `espanso stop`"
    /// The keys that move the cursor or leave the text: what was typed before them does not count.
    private static let movingKeys: Set<String> = [
        "left", "right", "up", "down", "home", "end", "pageup", "pagedown", "esc", "delete",
    ]
    /// The keys of the user wait this long, in seconds, for a slow command; then they go to the app.
    private static let holdLimit = 1.0

    private let manager: WindowManager
    private let call: @MainActor @Sendable (_ function: Int, ExpandCall) async throws -> ExpandContent?
    private let notify: (String) -> Void
    private var matches: [ExpandMatch] = []
    private var matcher = ExpandMatcher()
    private var translator = KeyTranslator()
    private let form = ExpandFormPanel()
    private let list: ExpandList
    private let commands = ExpandCommand()
    private let document = FrontDocument()
    private let clipboard: ClipboardWatcher
    /// One expansion at a time: two would type into each other.
    private var isBusy = false
    /// What the user types while a trigger is deleted and its replacement goes in.
    private var keys: ExpandKeyHold<(code: Int, flags: CGEventFlags)>!
    private var holdTimer: Timer?
    /// The last expansion, while a Backspace can take it back.
    private var undo: (typed: String, length: Int, options: ExpandOptions)?
    private var appObserver: NSObjectProtocol?

    /// The form or a list is on screen: it takes the keys.
    var isOpen: Bool { form.isOpen || list.isOpen }

    init(manager: WindowManager, clipboard: ClipboardWatcher, call: @escaping @MainActor @Sendable (Int, ExpandCall) async throws -> ExpandContent?, notify: @escaping (String) -> Void) {
        self.manager = manager
        self.clipboard = clipboard
        self.call = call
        self.notify = notify
        list = ExpandList { manager.settings.overlayStyle() }
        keys = ExpandKeyHold(.init(
            handle: { [unowned self] in handle($0.code, $0.flags) }, post: { EventTap.post(keyCode: $0.code, flags: $0.flags) },
            postFence: { EventTap.postFence() }, setTimer: { [unowned self] in setHoldTimer($0) }))
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reset() } }
    }

    /// Takes the matches of a config that was loaded, or keeps the ones it has and reads the options again.
    func configure(_ matches: [ExpandMatch]? = nil) {
        self.matches = matches ?? self.matches
        matcher = ExpandMatcher(matches: self.matches, options: manager.settings.expand.options)
        reset()
        guard matches?.isEmpty == false else { return }
        Task { await commands.prepare() }
        if espansoRuns { Log.write(.warn, Self.espansoWarning, source: "expand") }
    }

    // MARK: Typing

    /// Forgets what was typed: the cursor may be somewhere else.
    func reset() {
        matcher.reset()
        translator.reset()
        undo = nil
    }

    /// A key that goes to the app in front. Returns `true` when wm uses it up: a Backspace that takes an expansion back, or a key that waits.
    func keyDown(_ code: Int, _ flags: CGEventFlags) -> Bool {
        keys.take((code, flags)) || handle(code, flags)
    }

    private func handle(_ code: Int, _ flags: CGEventFlags) -> Bool {
        guard manager.settings.expand.options.enabled, !matcher.isEmpty else { return false }
        let undo = undo
        self.undo = nil
        let key = KeyCodes.name(for: code) ?? ""
        guard flags.intersection([.maskCommand, .maskControl]).isEmpty, !Self.movingKeys.contains(key) else {
            reset()
            return false
        }
        if key == "backspace" {
            guard !flags.contains(.maskAlternate) else {
                reset()
                return false
            }
            guard let undo, !isBusy else {
                matcher.backspace()
                return false
            }
            isBusy = true
            keys.hold()
            Task {
                await TextInjector.delete(undo.length, options: undo.options)
                await TextInjector.type(undo.typed, options: undo.options)
                isBusy = false
                keys.release()
            }
            return true
        }
        lazy var isEnabled = options().enabled
        for character in translator.text(keyCode: code, flags: flags) {
            // Return is `\r` and the Enter of the number pad `\u{3}`. The other control characters come from keys such as F1.
            let typed: Character = character == "\r" || character == "\u{3}" ? "\n" : character
            guard typed == "\n" || typed == "\t" || typed.unicodeScalars.allSatisfy({ $0.value >= 32 }) else { continue }
            let hits = matcher.type(typed) { _ in isEnabled }
            // The key goes to the app first: the trigger is whole there when it is deleted.
            if !hits.isEmpty, !isBusy {
                keys.hold()
                DispatchQueue.main.async { [self] in expand(hits) }
            }
        }
        return false
    }

    func fencePassed() { keys.fencePassed() }

    private func setHoldTimer(_ isOn: Bool) {
        holdTimer?.invalidate()
        holdTimer = !isOn ? nil : Timer.scheduledTimer(withTimeInterval: Self.holdLimit, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.keys.timeOut() }
        }
    }

    /// The options in the app in front.
    private func options() -> ExpandOptions { manager.settings.expand.options(for: frontApp()) }

    private var espansoRuns: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.espansoID).isEmpty }

    private func frontApp() -> ExpandApp {
        let app = NSWorkspace.shared.frontmostApplication
        let window = manager.focused.flatMap { manager.windows[$0]?.info }
        return ExpandApp(
            bundleID: app?.bundleIdentifier ?? "", path: app?.executableURL?.path ?? "",
            title: window?.pid == app?.processIdentifier ? window?.title ?? "" : "")
    }

    // MARK: Expanding

    private func expand(_ hits: [ExpandHit], deletes: Bool = true) {
        guard !isBusy else { return keys.release() }
        isBusy = true
        let app = NSWorkspace.shared.frontmostApplication
        let options = options()
        // A reload can change the list while a form is open.
        let matches = matches
        Task {
            defer {
                isBusy = false
                keys.release()
            }
            var hit = hits[0]
            if hits.count > 1 {
                // The list comes before the trigger is deleted, so a cancel changes nothing. The last key must be in the app by then.
                await TextInjector.wait(0.05)
                keys.release()
                guard let index = await list.choose(hits.map { item(matches[$0.match]) }, placeholder: "Which one?") else { return }
                hit = hits[index]
                await TextInjector.wait(0.05)
                keys.hold()
            }
            await expand(hit, matches, options, in: app, deletes: deletes)
        }
    }

    private func expand(_ hit: ExpandHit, _ matches: [ExpandMatch], _ options: ExpandOptions, in app: NSRunningApplication?, deletes: Bool) async {
        let match = matches[hit.match]
        if deletes { await TextInjector.delete(hit.typed.count, options: options) }
        var isAppInFront: Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == app?.processIdentifier }
        do {
            // A window of wm that opens now must not get the Backspace keys.
            if match.asks || match.vars.contains(where: \.isInteractive) {
                await TextInjector.wait(0.05)
                keys.release()
            }
            let start = ProcessInfo.processInfo.systemUptime
            let renderer = ExpandRenderer(matches: matches, sources: sources(for: match, in: app))
            let content = try await renderer.render(
                match, trigger: String(hit.typed.dropLast(hit.separator.count)), captures: hit.captures, letterCase: hit.letterCase)
            let rendered = ProcessInfo.processInfo.systemUptime
            guard let content else { return await TextInjector.type(hit.separator, options: options) }
            guard isAppInFront else { return notify("\(match.label ?? match.name): not inserted, another app is in front now") }
            try await insert(content, separator: hit.separator, match: match, typed: deletes ? hit.typed : "", options: options)
            let milliseconds = Int((rendered - start) * 1000)
            Log.write(.debug, "expanded \(match.name) (\(milliseconds) ms to make the text)", source: "expand")
        } catch {
            if !(error is ExpandCancelled) {
                Log.write(.error, "\(match.name): \(error)", source: "expand")
                notify("\(match.label ?? match.name): \(error)")
            }
            // What the user typed comes back.
            if deletes, isAppInFront { await TextInjector.type(hit.typed, options: options) }
        }
    }

    private func insert(_ content: ExpandContent, separator: String, match: ExpandMatch, typed: String, options: ExpandOptions) async throws {
        switch content {
        case .text(let raw):
            let insertion = ExpandInsertion(raw, separator: separator, backend: match.backend, options: options)
            if insertion.pastes {
                _ = await TextInjector.paste(.text(insertion.text), options: options)
            } else {
                await TextInjector.type(insertion.text, options: options)
            }
            await TextInjector.moveLeft(insertion.back, options: options)
            if options.undoBackspace, insertion.back == 0, !insertion.text.isEmpty, !typed.isEmpty { undo = (typed, insertion.text.count, options) }
        case .html(let html): try await paste(html: html, separator, options)
        case .markdown(let text): try await paste(html: ExpandMarkdown.html(text), separator, options)
        case .image(let path):
            let full = (path as NSString).expandingTildeInPath
            guard await TextInjector.paste(.image(path: full), options: options) else { throw ExpandError("there is no picture at \(full)") }
            await TextInjector.type(separator, options: options)
        case .function: break
        }
    }

    private func paste(html: String, _ separator: String, _ options: ExpandOptions) async throws {
        // Without the charset, AppKit reads the bytes as Latin-1.
        let plain = NSAttributedString(html: Data("<meta charset=\"utf-8\">\(html)".utf8), documentAttributes: nil)?.string ?? html
        _ = await TextInjector.paste(.html(html, plain: plain.trimmingCharacters(in: .newlines)), options: options)
        await TextInjector.type(separator, options: options)
    }

    private func sources(for match: ExpandMatch, in app: NSRunningApplication?) -> ExpandSources {
        var sources = ExpandSources()
        sources.clipboard = { await TextInjector.clipboard() }
        sources.copied = { [clipboard] offset in
            guard clipboard.isOn else { throw ExpandError("a clipboard offset needs palette = { clipboard_history = true } in the config") }
            return clipboard.history.items.dropFirst(offset).first
        }
        if let pid = app?.processIdentifier {
            sources.selection = { [document] in await document.selection(pid: pid) }
            sources.document = { [document] in await document.path(pid: pid) }
        }
        sources.call = call
        sources.run = { [commands] in try await commands.run($0) }
        sources.form = { [unowned self] layout, fields in
            let answer = await form.ask(title: match.label ?? match.name, layout: layout, fields: fields, style: manager.settings.overlayStyle())
            await TextInjector.wait(0.05)
            return answer
        }
        sources.choose = { [unowned self] choices in
            let index = await list.choose(choices.map { ExpandList.Item(title: $0.label) }, placeholder: match.label ?? match.name)
            await TextInjector.wait(0.05)
            return index.map { choices[$0].id }
        }
        return sources
    }

    private func item(_ match: ExpandMatch) -> ExpandList.Item {
        ExpandList.Item(title: match.label ?? match.typedNames, subtitle: match.label == nil ? "" : match.typedNames, terms: match.searchTerms)
    }

    // MARK: wm expand

    /// `wm expand search`: a list of every match; Return inserts one.
    func search() -> String? {
        guard !matches.isEmpty else { return "the config has no text expansions" }
        guard !isBusy else { return "another expansion is not done yet" }
        let matches = matches
        Task {
            guard let choice = await list.choose(matches.map(item), placeholder: "Search expansions…") else { return }
            await TextInjector.wait(0.05)
            expand([ExpandHit(match: choice, typed: "")], deletes: false)
        }
        return nil
    }

    /// `wm expand run <trigger>`: inserts the replacement of a trigger, as if it had just been typed.
    func run(trigger: String) -> String? {
        var hits = matches.indices.filter { matches[$0].triggers.contains(trigger) }.map { ExpandHit(match: $0, typed: trigger) }
        if hits.isEmpty {
            var matcher = ExpandMatcher(matches: matches, options: manager.settings.expand.options)
            for character in trigger { hits = matcher.type(character) }
        }
        guard !hits.isEmpty else { return "there is no expansion for '\(trigger)'" }
        guard !isBusy else { return "another expansion is not done yet" }
        expand(hits, deletes: false)
        return nil
    }

    func summary(json: Bool) -> String { json ? expandListValue(matches).json + "\n" : renderExpandList(matches) }

    func status() -> String {
        "text expansion is \(manager.settings.expand.options.enabled ? "on" : "off"): \(matches.count) matches\n"
            + (espansoRuns && !matches.isEmpty ? "warn: \(Self.espansoWarning)\n" : "")
    }
}

private extension ExpandVar {
    /// It opens a window.
    var isInteractive: Bool {
        switch kind {
        case .form, .choice, .match: true
        default: false
        }
    }
}
