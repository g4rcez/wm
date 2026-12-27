import AppKit
import ApplicationServices
import Core
@preconcurrency import CoreGraphics
import Foundation

public enum ScrollPhase: Sendable { case began, changed, ended, none }

public enum MouseButton: Sendable { case left, right }
public enum MouseEventKind: Sendable { case down, dragged, up }

/// A mouse button press, drag step or release.
public struct MouseEvent: Sendable {
    public var kind: MouseEventKind
    public var button: MouseButton
    public var location: CGPoint
    public var flags: CGEventFlags
    /// 2 for the second press of a double click.
    public var clicks: Int
}

/// Session event taps for hotkeys, trackpad scrolling and (when asked for) pointer movement. All handlers run on the main thread.
/// A handler returns `true` to swallow the event.
public final class EventTap: @unchecked Sendable {
    public typealias KeyHandler = @MainActor (_ keyCode: Int, _ flags: CGEventFlags, _ isRepeat: Bool) -> Bool
    public typealias KeyUpHandler = @MainActor (_ keyCode: Int, _ flags: CGEventFlags) -> Bool
    public typealias ScrollHandler = @MainActor (_ dx: CGFloat, _ dy: CGFloat, _ flags: CGEventFlags, _ phase: ScrollPhase) -> Bool
    public typealias PointerHandler = @MainActor (_ location: CGPoint) -> Void
    public typealias ButtonHandler = @MainActor (_ isDown: Bool) -> Void
    /// Return `true` to swallow the event. The left button also goes to `onButton`, unless this swallows it.
    public typealias MouseHandler = @MainActor (_ event: MouseEvent) -> Bool
    /// `move`: the pointer moved, with a button down or not.
    public enum PointerKind: Sendable { case down, up, move, scroll }
    /// Where the event goes instead. `nil` leaves it alone.
    public typealias RedirectHandler = @MainActor (_ location: CGPoint, _ kind: PointerKind) -> CGPoint?
    public typealias FlagsHandler = @MainActor (_ flags: CGEventFlags) -> Void

    /// Events that this process posts carry this tag, so the tap lets them through.
    public static let ownEventTag: Int64 = 0x574D

    /// The tag of the fence, see `postFence`.
    private static let fenceTag: Int64 = 0x574E
    /// F20. Its key up alone does nothing in an app, when the tap is off. macOS drops the events of a code that is no key.
    private static let fenceKeyCode = 90

    public var onKey: KeyHandler?
    /// The fence came back: every event that was posted before `postFence` has gone through the tap.
    public var onFence: (@MainActor () -> Void)?
    /// A key came up. Return `true` when its key down was used, so apps do not see a lone key up.
    public var onKeyUp: KeyUpHandler?
    public var onScroll: ScrollHandler?
    public var onPointer: PointerHandler?
    /// Left mouse button pressed or released. The event is never swallowed.
    public var onButton: ButtonHandler?
    public var onMouse: MouseHandler?
    /// Asked last, for every mouse event that goes on to an app, also the ones that wm posts. Turn it on with `setRedirecting`.
    public var onRedirect: RedirectHandler?
    /// A modifier key changed. The event is never swallowed: apps would be left with stuck modifiers.
    public var onFlags: FlagsHandler?
    /// macOS turned the tap off and it is on again. Key ups that came in the meantime are lost.
    public var onReenabled: (@MainActor () -> Void)?

    /// Where the tap listens: `hid` is before the session tap. When macOS refuses a HID tap, the session tap runs and `level` says so.
    public private(set) var level: EventLevel = .session
    public private(set) var wantedLevel: EventLevel = .session

    private var port: CFMachPort?
    /// A separate tap for pointer movement. It stays disabled unless something needs the pointer, so mouse moves do not
    /// wait for this process. It is a normal tap, not listen-only: that kind could need Input Monitoring permission.
    private var pointerPort: CFMachPort?
    private var pointerWanted: Bool { followsPointer || redirecting }
    private var followsPointer = false
    private var redirecting = false
    private var sources: [CFRunLoopSource] = []
    /// The taps that are installed, for `suspendFromAnyThread()`: the only part of this class that another thread reads.
    private let liveLock = NSLock()
    private var live: [CFMachPort] = []

    /// Types a key: a press and a release. The events carry `ownEventTag`, so this tap does not treat them as hotkeys.
    public static func post(keyCode: Int, flags: CGEventFlags) {
        post(keyCode: keyCode, flags: flags, down: true, isRepeat: false)
        post(keyCode: keyCode, flags: flags, down: false, isRepeat: false)
    }

    /// One half of a key press: the key goes down (`isRepeat`: it is held and repeats) or comes up. Used to remap a key, so
    /// that a held key repeats and a key up follows the key down.
    public static func post(keyCode: Int, flags: CGEventFlags, down: Bool, isRepeat: Bool) {
        guard let event = makeKeyEvent(keyCode: keyCode, down: down) else { return }
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: ownEventTag)
        if isRepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        event.post(tap: .cghidEventTap)
    }

    /// Posts an event that only this tap sees. Events keep their order, so it comes after the keys that were on their way.
    public static func postFence() {
        guard let event = makeKeyEvent(keyCode: fenceKeyCode, down: false) else { return }
        event.setIntegerValueField(.eventSourceUserData, value: fenceTag)
        event.post(tap: .cghidEventTap)
    }

    /// Types text that no key has to have: `text` is at most 20 UTF-16 units.
    public static func post(text: String) {
        let units = Array(text.utf16)
        for down in [true, false] {
            // The space bar: some apps drop an event whose key is the one of code 0.
            guard let event = makeKeyEvent(keyCode: 49, down: down) else { return }
            event.flags = []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event.setIntegerValueField(.eventSourceUserData, value: ownEventTag)
            event.post(tap: .cghidEventTap)
        }
    }

    /// One half of a press of a media key (`NX_KEYTYPE_*`): volume, brightness, play. Macs get these as system events, not as keys.
    public static func postMedia(key: Int, down: Bool) {
        // Subtype 8 is NX_SUBTYPE_AUX_CONTROL_BUTTONS; data1 holds the key in the high half and the state (0xA down, 0xB up) in bits 8...15.
        let data = (key << 16) | ((down ? 0xA : 0xB) << 8)
        guard let event = NSEvent.otherEvent(
            with: .systemDefined, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00), timestamp: 0,
            windowNumber: 0, context: nil, subtype: 8, data1: data, data2: -1)?.cgEvent else { return }
        event.setIntegerValueField(.eventSourceUserData, value: ownEventTag)
        event.post(tap: .cghidEventTap)
    }

    /// Gives an app a press or a release of the left button that wm held back.
    public static func post(_ held: MouseEvent, down: Bool) {
        guard let event = CGEvent(
            mouseEventSource: nil, mouseType: down ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: held.location, mouseButton: .left) else { return }
        event.flags = held.flags
        event.setIntegerValueField(.mouseEventClickState, value: Int64(held.clicks))
        event.setIntegerValueField(.eventSourceUserData, value: ownEventTag)
        event.post(tap: .cgSessionEventTap)
    }

    /// What the events that wm posts look like. `hid`: they come from the HID system state, as if a keyboard sent them, which a tool
    /// that forwards the keyboard (Universal Control, a software KVM) may need. Set from the config before keys are posted.
    nonisolated(unsafe) public static var outputLevel: EventLevel = .session
    private static let hidSource = CGEventSource(stateID: .hidSystemState)

    private static func makeKeyEvent(keyCode: Int, down: Bool) -> CGEvent? {
        CGEvent(keyboardEventSource: outputLevel == .hid ? hidSource : nil, virtualKey: CGKeyCode(keyCode), keyDown: down)
    }

    /// Types a key into one app, without moving the focus: `wm key send`. The app gets it even when it is in the background.
    public static func post(keyCode: Int, flags: CGEventFlags, toPID pid: pid_t) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: down) else { return }
            event.flags = flags
            event.postToPid(pid)
        }
    }

    /// The modifier keys that are down now.
    public static func currentFlags() -> CGEventFlags { CGEventSource.flagsState(.combinedSessionState) }

    public init() {}

    /// Returns `false` when macOS refuses the tap (Accessibility permission is missing).
    @MainActor public func start() -> Bool {
        start(level: wantedLevel)
    }

    /// Listens at `level`; the same level as now changes nothing. A HID tap that macOS refuses falls back to the session tap.
    @MainActor @discardableResult
    public func restart(level: EventLevel) -> Bool {
        let changed = level != wantedLevel
        wantedLevel = level
        guard changed, port != nil else { return port != nil }
        return start(level: level)
    }

    /// Removes the taps. An active tap of a process that lost the Accessibility permission blocks all input of the Mac, so the
    /// app calls this as soon as the permission goes away. `start()` installs the taps again.
    @MainActor public func stop() {
        liveLock.withLock {
            for old in [port, pointerPort] {
                guard let old else { continue }
                CGEvent.tapEnable(tap: old, enable: false)
                CFMachPortInvalidate(old)
            }
            live = []
        }
        for source in sources { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        sources = []
        port = nil
        pointerPort = nil
    }

    @MainActor private func start(level wanted: EventLevel) -> Bool {
        stop()
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.scrollWheel.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)
            | (1 << CGEventType.leftMouseDragged.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.rightMouseUp.rawValue)
            | (1 << CGEventType.rightMouseDragged.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let tap = Unmanaged<EventTap>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated { tap.redirect(type, tap.handle(type, event)) }
        }
        func create(_ events: CGEventMask, at location: CGEventTapLocation) -> CFMachPort? {
            guard let created = CGEvent.tapCreate(
                tap: location,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: events,
                callback: callback,
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else { return nil }
            guard let source = CFMachPortCreateRunLoopSource(nil, created, 0) else {
                CFMachPortInvalidate(created)
                return nil
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            sources.append(source)
            return created
        }
        var location: CGEventTapLocation = wanted == .hid ? .cghidEventTap : .cgSessionEventTap
        var made = create(mask, at: location)
        if made == nil, wanted == .hid {
            location = .cgSessionEventTap
            made = create(mask, at: location)
        }
        guard let created = made else { return false }
        level = location == .cghidEventTap ? .hid : .session
        port = created
        CGEvent.tapEnable(tap: created, enable: true)
        pointerPort = create(
            (1 << CGEventType.mouseMoved.rawValue) | (1 << CGEventType.otherMouseDown.rawValue)
                | (1 << CGEventType.otherMouseUp.rawValue) | (1 << CGEventType.otherMouseDragged.rawValue), at: location)
        liveLock.withLock { live = [created, pointerPort].compactMap { $0 } }
        updatePointerPort()
        return true
    }

    /// Switches the taps off from any thread, at once. An active tap holds every key and click of the Mac until this process
    /// answers: when the main thread is stuck, or macOS does not trust this process any more, only another thread can let go.
    /// `resume()` switches them on again, on the main thread.
    public func suspendFromAnyThread() {
        liveLock.withLock {
            for port in live { CGEvent.tapEnable(tap: port, enable: false) }
        }
    }

    /// Takes the taps back after `suspendFromAnyThread()`. Key ups that came in the meantime are lost, as when macOS switches a tap off.
    @MainActor public func resume() {
        reenable()
        onReenabled?()
    }

    /// Turns the taps on again, in case macOS switched them off without a word.
    @MainActor public func reenable() {
        guard AXIsProcessTrusted() else { return }
        if let port { CGEvent.tapEnable(tap: port, enable: true) }
        if let pointerPort, pointerWanted { CGEvent.tapEnable(tap: pointerPort, enable: true) }
    }

    /// Turns the delivery of pointer movement on or off. Safe to call before `start()`.
    @MainActor public func setPointerTracking(_ enabled: Bool) {
        followsPointer = enabled
        updatePointerPort()
    }

    /// Asks `onRedirect` for every mouse event. Safe to call before `start()`.
    @MainActor public func setRedirecting(_ enabled: Bool) {
        redirecting = enabled
        updatePointerPort()
    }

    @MainActor private func updatePointerPort() {
        if let pointerPort { CGEvent.tapEnable(tap: pointerPort, enable: pointerWanted) }
    }

    @MainActor private func redirect(_ type: CGEventType, _ result: Unmanaged<CGEvent>?) -> Unmanaged<CGEvent>? {
        guard redirecting, let event = result?.takeUnretainedValue() else { return result }
        let kind: PointerKind
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: kind = .down
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: kind = .up
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged: kind = .move
        case .scrollWheel: kind = .scroll
        default: return result
        }
        if let location = onRedirect?(event.location, kind) { event.location = location }
        return result
    }

    @MainActor private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // Keys that arrive while the tap is off go to macOS, not to the binds.
            if ProcessInfo.processInfo.environment["WM_DEBUG"] != nil {
                let reason = type == .tapDisabledByTimeout ? "timeout" : "user input"
                FileHandle.standardError.write(Data("wm: the event tap was disabled by macOS (\(reason))\n".utf8))
            }
            // Without the permission, a tap that is turned on again blocks all input: the app removes it.
            guard AXIsProcessTrusted() else { return pass }
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            if let pointerPort, pointerWanted { CGEvent.tapEnable(tap: pointerPort, enable: true) }
            onReenabled?()
            return pass
        case .keyDown:
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return pass }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return onKey?(code, event.flags, isRepeat) == true ? nil : pass
        case .keyUp:
            if event.getIntegerValueField(.eventSourceUserData) == Self.fenceTag {
                onFence?()
                return nil
            }
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return pass }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            return onKeyUp?(code, event.flags) == true ? nil : pass
        case .scrollWheel:
            // The scroll mode posts these: they are not trackpad gestures.
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return pass }
            let phase: ScrollPhase = switch event.getIntegerValueField(.scrollWheelEventScrollPhase) {
            case 1: .began
            case 2: .changed
            case 4, 8: .ended
            default: .none
            }
            let dx = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2))
            let dy = CGFloat(event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1))
            return onScroll?(dx, dy, event.flags, phase) == true ? nil : pass
        case .mouseMoved:
            onPointer?(event.location)
            return pass
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .rightMouseUp, .rightMouseDragged:
            // The clicks and drags that wm posts itself (on the menu bar, for hints) are not for its mouse features.
            guard event.getIntegerValueField(.eventSourceUserData) != Self.ownEventTag else { return pass }
            let button: MouseButton = [.leftMouseDown, .leftMouseUp, .leftMouseDragged].contains(type) ? .left : .right
            let kind: MouseEventKind = [.leftMouseDown, .rightMouseDown].contains(type) ? .down
                : [.leftMouseUp, .rightMouseUp].contains(type) ? .up : .dragged
            if onMouse?(MouseEvent(
                kind: kind, button: button, location: event.location, flags: event.flags, clicks: Int(event.getIntegerValueField(.mouseEventClickState)))) == true { return nil }
            if type == .leftMouseDown || type == .leftMouseUp { onButton?(type == .leftMouseDown) }
            return pass
        case .flagsChanged:
            onFlags?(event.flags)
            return pass
        default:
            return pass
        }
    }
}
