import ApplicationServices
import Core

/// Writes the frames of one window on a queue of its own. An app takes the writes of its windows faster side by side than
/// one after the other, and no read or raise of the watcher thread waits in front of them.
final class FrameWriter: @unchecked Sendable {
    let window: AXUIElement
    private let queue: DispatchQueue
    private let interface: EnhancedInterface
    /// The frame that was written last. Confined to `queue`.
    private var last: CGRect?
    /// Counts the writes: only the newest one checks where a move ended. Confined to `queue`.
    private var turn = 0
    /// The app may be drawing a move until this time. Confined to `queue`.
    private var glideEnd = DispatchTime(uptimeNanoseconds: 1)

    init(window: AXUIElement, id: WindowID, interface: EnhancedInterface) {
        self.window = window
        self.interface = interface
        queue = DispatchQueue(label: "ax-write-\(id)", qos: .userInteractive)
        // A hung app must fail fast instead of holding its writes for the default 6 seconds.
        AXUIElementSetMessagingTimeout(window, 1)
    }

    /// With `glideFrom` the app draws the move to `frame` itself; it is where the window is when this writer has not written it
    /// yet. `completion` runs on the writer's queue with the time of the AX calls in seconds.
    func write(_ frame: CGRect, glideFrom: CGRect? = nil, completion: @escaping @Sendable (Double) -> Void) {
        queue.async { [self] in
            let start = DispatchTime.now().uptimeNanoseconds
            turn += 1
            if let from = glideFrom, let plan = FrameWrite.glide(from: last ?? from, to: frame) {
                jump(plan.jump, to: frame)
                interface.animated { set(plan.glide, of: frame) }
                glideEnd = .now() + FrameWrite.glideTime
            } else {
                jump(FrameWrite.order(from: last?.size, to: frame.size), to: frame)
            }
            last = frame
            if glideEnd > .now() { checkAfterGlide(turn) }
            completion(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
        }
    }

    func forgetSize() {
        queue.async { [self] in last = nil }
    }

    /// Returns when every write that was asked for before this call is done.
    func finish() {
        queue.sync {}
    }

    /// Turns the app's "enhanced user interface" on again now, if wm has it off: for the end of wm.
    func restoreInterface() {
        interface.restore()
    }

    /// Writes that the window takes at once.
    private func jump(_ writes: [FrameWrite], to frame: CGRect) {
        guard !writes.isEmpty else { return }
        interface.pause()
        interface.instant { for write in writes { set(write, of: frame) } }
        interface.resume()
    }

    /// A write that arrives while the app draws a move does not stop the move, and the app can end it in the wrong place: when
    /// the move is over, the whole frame is written once more.
    private func checkAfterGlide(_ expected: Int) {
        queue.asyncAfter(deadline: glideEnd) { [self] in
            guard turn == expected, let last else { return }
            jump(FrameWrite.order(from: nil, to: last.size), to: last)
        }
    }

    private func set(_ write: FrameWrite, of frame: CGRect) {
        switch write {
        case .size:
            var size = frame.size
            set(kAXSizeAttribute, AXValueCreate(.cgSize, &size))
        case .position:
            var origin = frame.origin
            set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin))
        }
    }

    private func set(_ name: String, _ value: AXValue?) {
        guard let value else { return }
        AXUIElementSetAttributeValue(window, name as CFString, value)
    }
}

/// Apps with "enhanced user interface" animate AX moves themselves. That fights the animator of wm: it is off from the first
/// write of an animation until `restoreDelay` after the last one. Not around each write: in Chrome the two changes of the
/// attribute cost more than the resize between them, and frames are lost. For a move that the app must draw (`animated`) it is on
/// for that one write.
final class EnhancedInterface: @unchecked Sendable {
    private let read: () -> Bool
    private let write: (Bool) -> Void
    private let restoreDelay: Double
    private let lock = NSLock()
    /// Writes that jump run side by side; one that the app draws runs alone, so no other write falls into its time with the
    /// attribute on.
    private let gate = DispatchQueue(label: "ax-enhanced", attributes: .concurrent)
    private var enhanced = false
    /// wm turned the attribute off and has not turned it on again.
    private var off = false
    private var writing = 0
    private var lastWrite: UInt64 = 0
    /// After this long without a write (in nanoseconds) the next one reads the attribute again. Not before: the read waits for
    /// the app's main thread, which costs frames.
    private static let maxAge: UInt64 = 500_000_000

    /// `restoreDelay` (in seconds) is longer than the time between two frames of an animation.
    init(restoreDelay: Double = 0.25, read: @escaping () -> Bool, write: @escaping (Bool) -> Void) {
        self.restoreDelay = restoreDelay
        self.read = read
        self.write = write
    }

    convenience init(app: AXUIElement) {
        let name = "AXEnhancedUserInterface" as CFString
        self.init(
            read: {
                var value: CFTypeRef?
                return AXUIElementCopyAttributeValue(app, name, &value) == .success && value as? Bool == true
            },
            write: { AXUIElementSetAttributeValue(app, name, $0 ? kCFBooleanTrue : kCFBooleanFalse) })
    }

    func instant(_ body: () -> Void) {
        gate.sync(execute: body)
    }

    /// Runs `body` with the attribute on, so the app draws what it writes, and sets it back.
    func animated(_ body: () -> Void) {
        gate.sync(flags: .barrier) {
            lock.withLock {
                if !off, DispatchTime.now().uptimeNanoseconds - lastWrite > Self.maxAge { enhanced = read() }
                write(true)
                body()
                write(off ? false : enhanced)
            }
        }
    }

    /// Ends the time with the attribute off now.
    func restore() {
        lock.withLock {
            guard off else { return }
            write(true)
            off = false
        }
    }

    func pause() {
        lock.withLock {
            writing += 1
            guard !off else { return }
            if DispatchTime.now().uptimeNanoseconds - lastWrite > Self.maxAge { enhanced = read() }
            if enhanced {
                write(false)
                off = true
            }
        }
    }

    func resume() {
        let stamp = DispatchTime.now().uptimeNanoseconds
        let restore = lock.withLock {
            writing -= 1
            lastWrite = stamp
            return off && writing == 0
        }
        guard restore else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + restoreDelay) { [self] in
            lock.withLock {
                // A newer write has its own turn.
                guard off, writing == 0, lastWrite == stamp else { return }
                write(true)
                off = false
            }
        }
    }
}
