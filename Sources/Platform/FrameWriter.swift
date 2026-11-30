import ApplicationServices
import Core

/// Writes the frames of one window on a queue of its own. An app takes the writes of its windows faster side by side than
/// one after the other, and no read or raise of the watcher thread waits in front of them.
final class FrameWriter: @unchecked Sendable {
    let window: AXUIElement
    private let queue: DispatchQueue
    private let interface: EnhancedInterface
    /// The size that was written last. Confined to `queue`.
    private var lastSize: CGSize?

    init(window: AXUIElement, id: WindowID, interface: EnhancedInterface) {
        self.window = window
        self.interface = interface
        queue = DispatchQueue(label: "ax-write-\(id)", qos: .userInteractive)
        // A hung app must fail fast instead of holding its writes for the default 6 seconds.
        AXUIElementSetMessagingTimeout(window, 1)
    }

    /// `completion` runs on the writer's queue with the time of the AX calls in seconds.
    func write(_ frame: CGRect, completion: @escaping @Sendable (Double) -> Void) {
        queue.async { [self] in
            let start = DispatchTime.now().uptimeNanoseconds
            interface.pause()
            for write in FrameWrite.order(from: lastSize, to: frame.size) {
                switch write {
                case .size:
                    var size = frame.size
                    set(kAXSizeAttribute, AXValueCreate(.cgSize, &size))
                case .position:
                    var origin = frame.origin
                    set(kAXPositionAttribute, AXValueCreate(.cgPoint, &origin))
                }
            }
            lastSize = frame.size
            interface.resume()
            completion(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9)
        }
    }

    func forgetSize() {
        queue.async { [self] in lastSize = nil }
    }

    /// Returns when every write that was asked for before this call is done.
    func finish() {
        queue.sync {}
    }

    private func set(_ name: String, _ value: AXValue?) {
        guard let value else { return }
        AXUIElementSetAttributeValue(window, name as CFString, value)
    }
}

/// Apps with "enhanced user interface" animate AX moves themselves, which fights the animator: it is off while any window of the
/// app is written, and on again when the last write is done.
final class EnhancedInterface: @unchecked Sendable {
    private let app: AXUIElement
    private let lock = NSLock()
    private var enhanced = false
    private var writing = 0
    private var lastWrite: UInt64 = 0
    /// After this long without a write (in nanoseconds) the next one reads the attribute again. Not before: the read waits for
    /// the app's main thread, which costs frames.
    private static let maxAge: UInt64 = 500_000_000

    init(app: AXUIElement) {
        self.app = app
    }

    func pause() {
        lock.withLock {
            if writing == 0 {
                if DispatchTime.now().uptimeNanoseconds - lastWrite > Self.maxAge {
                    var value: CFTypeRef?
                    let read = AXUIElementCopyAttributeValue(app, Self.name, &value)
                    enhanced = read == .success && value as? Bool == true
                }
                if enhanced { AXUIElementSetAttributeValue(app, Self.name, kCFBooleanFalse) }
            }
            writing += 1
        }
    }

    func resume() {
        lock.withLock {
            writing -= 1
            guard writing == 0 else { return }
            if enhanced { AXUIElementSetAttributeValue(app, Self.name, kCFBooleanTrue) }
            lastWrite = DispatchTime.now().uptimeNanoseconds
        }
    }

    private static var name: CFString { "AXEnhancedUserInterface" as CFString }
}
