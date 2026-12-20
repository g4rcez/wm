import AppKit
import Core
import Platform

/// `wm window card`: a card on the window under the pointer, with the keys that act on it. Holding `card.hold` opens it too.
/// While it is open it takes every key: a digit sends the window to that workspace, `f` floats it, an arrow swaps it with its
/// neighbor, and any other key closes the card.
@MainActor
final class CardController {
    private let panel = WindowCardPanel()
    private let dim = DimOverlay()
    private let manager: WindowManager
    private let run: ([String], WindowID?) -> Void
    private var window: WindowID?
    private var hold = CardHold(required: [])
    private var timer: Timer?

    init(manager: WindowManager, run: @escaping ([String], WindowID?) -> Void) {
        self.manager = manager
        self.run = run
        panel.onAction = { [unowned self] action in perform(action) }
    }

    var isOpen: Bool { window != nil }

    /// Reads `card.hold` again, after a config load.
    func configure() {
        timer?.invalidate()
        timer = nil
        if isOpen { close() }
        hold = CardHold(required: manager.settings.card.hold)
    }

    /// `open`, `close` or `toggle`. Returns an error message, or `nil`.
    func command(_ mode: String) -> String? {
        switch mode {
        case "close": close()
        case "open": return isOpen ? nil : open()
        default:
            if isOpen { close() } else { return open() }
        }
        return nil
    }

    private func open() -> String? {
        guard !manager.isUserPaused else { return "wm is paused" }
        let cocoa = NSEvent.mouseLocation
        // The pointer in Accessibility coordinates: the flip is its own inverse.
        let point = Displays.cocoaRect(CGRect(origin: cocoa, size: .zero)).origin
        guard let id = manager.window(at: point), let managed = manager.windows[id], let frame = manager.currentFrame(of: id) else {
            return "there is no window under the pointer"
        }
        window = id
        let area = manager.monitors.first { $0.frame.contains(point) }?.frame ?? frame
        dim.show([DimTarget(id: id, frame: frame, color: Color(red: 0, green: 0, blue: 0, alpha: 0.35), radius: manager.settings.border.radius)], reorder: true)
        panel.show(
            appName: managed.info.appName, icon: NSRunningApplication(processIdentifier: managed.info.pid)?.icon, over: frame, within: area,
            style: manager.settings.overlayStyle())
        return nil
    }

    func close() { close(holdIsOver: false) }

    /// `holdIsOver`: the modifiers have gone, which is what ended the card. Otherwise the card ends while they are held, and the hold
    /// waits for them to change before it can open the card again.
    private func close(holdIsOver: Bool) {
        guard window != nil else { return }
        window = nil
        panel.hide()
        dim.show([], reorder: false)
        if !holdIsOver { hold.closed() }
    }

    private func perform(_ action: CardAction) {
        guard let id = window else { return }
        close()
        guard let command = action.command else { return }
        run(command, id)
    }

    /// A key while the card is open: it is always used up, so no other app gets it.
    func handleKey(_ key: String, flags: CGEventFlags) -> Bool {
        guard isOpen else { return false }
        // A key with Command or Control is a shortcut of the user, not a choice on the card: it closes the card and goes on.
        if !flags.intersection([.maskCommand, .maskControl]).isEmpty {
            close()
            return false
        }
        perform(CardKeys.action(forKey: key))
        return true
    }

    /// A click outside the card closes it.
    func pointerPressed(at location: CGPoint) {
        guard isOpen else { return }
        if panel.contains(location) { return }
        close()
    }

    // MARK: Hold

    /// The modifiers changed. Holding `card.hold` alone for `card.delay` opens the card; letting go closes it.
    func flagsChanged(_ flags: CGEventFlags) {
        var held: Set<CardModifier> = []
        if flags.contains(.maskAlternate) { held.insert(.alt) }
        if flags.contains(.maskShift) { held.insert(.shift) }
        if flags.contains(.maskControl) { held.insert(.ctrl) }
        if flags.contains(.maskCommand) { held.insert(.cmd) }
        apply(hold.flagsChanged(held))
    }

    /// A key went down: with the modifiers held, it is a chord, and the card does not open.
    func keyDown() { apply(hold.keyDown()) }

    private func apply(_ effect: CardHold.Effect) {
        switch effect {
        case .none: break
        case .arm:
            timer?.invalidate()
            let delay = Double(manager.settings.card.delay) / 1000
            timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.timer = nil
                    guard self.hold.timerFired() == .open else { return }
                    // No window under the pointer: nothing opens, and the hold is over until the modifiers change.
                    if self.open() != nil { self.hold.closed() }
                }
            }
        case .cancel:
            timer?.invalidate()
            timer = nil
        case .open: break
        case .release:
            timer?.invalidate()
            timer = nil
            close(holdIsOver: true)
        }
    }
}
