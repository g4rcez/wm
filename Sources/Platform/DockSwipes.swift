import CoreGraphics

/// The sideways trackpad swipes that go from one desktop to the next. macOS handles them; wm only hears of them.
@MainActor
public final class DockSwipes {
    private static let dockControl: UInt64 = 30
    private static let dockSwipe: Int64 = 23
    private static let hidType = CGEventField(rawValue: 110)!
    private static let motion = CGEventField(rawValue: 123)!
    private static let progress = CGEventField(rawValue: 124)!
    private static let phase = CGEventField(rawValue: 132)!

    private let onMove: (_ forward: Bool) -> Void
    private let onEnd: () -> Void
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var direction: Bool?

    /// `onMove` runs when a swipe starts to move, and when it turns around.
    public init(onMove: @escaping (_ forward: Bool) -> Void, onEnd: @escaping () -> Void) {
        self.onMove = onMove
        self.onEnd = onEnd
    }

    public func setEnabled(_ on: Bool) {
        guard on != (port != nil) else { return }
        guard on else {
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            if let port { CFMachPortInvalidate(port) }
            source = nil
            port = nil
            return
        }
        let callback: CGEventTapCallBack = { _, type, event, context in
            if let context {
                let swipes = Unmanaged<DockSwipes>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { swipes.handle(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }
        guard let made = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: 1 << Self.dockControl,
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        port = made
        source = CFMachPortCreateRunLoopSource(nil, made, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            return
        }
        guard UInt64(type.rawValue) == Self.dockControl, event.getIntegerValueField(Self.hidType) == Self.dockSwipe,
              event.getIntegerValueField(Self.motion) == 1 else { return }
        let moved = event.getDoubleValueField(Self.progress)
        if moved != 0, direction != (moved > 0) {
            direction = moved > 0
            onMove(moved > 0)
        }
        // 4: ended, 8: cancelled.
        if event.getIntegerValueField(Self.phase) >= 4 {
            direction = nil
            onEnd()
        }
    }
}
