/// Keeps what the user types while a trigger is deleted and its replacement goes in, so that it comes after the replacement.
///
/// A key can still be on its way to the event tap when the replacement has been posted. So the end of a hold is a fence: an event that
/// is posted after everything else, and that comes back when all the events before it have gone through the tap.
@MainActor
public final class ExpandKeyHold<Key> {
    public struct Actions {
        /// What wm does with a key that nobody holds. `true` when it uses the key up.
        public var handle: (Key) -> Bool
        /// Types a key in the app.
        public var post: (Key) -> Void
        /// Posts the fence. `fencePassed` must follow when it comes back.
        public var postFence: () -> Void
        /// Starts the time limit again (`true`), or stops it. `timeOut` must follow when the time is over.
        public var setTimer: (Bool) -> Void

        public init(handle: @escaping (Key) -> Bool, post: @escaping (Key) -> Void, postFence: @escaping () -> Void, setTimer: @escaping (Bool) -> Void) {
            self.handle = handle
            self.post = post
            self.postFence = postFence
            self.setTimer = setTimer
        }
    }

    private enum State {
        case idle
        /// Keys wait until `release`.
        case holding([Key])
        /// The keys that waited go to the app, until a fence finds none.
        case releasing([Key])
    }

    private var state = State.idle
    private let actions: Actions

    public init(_ actions: Actions) { self.actions = actions }

    /// A key that the user pressed. `true`: it waits, and must not go to the app now.
    public func take(_ key: Key) -> Bool {
        switch state {
        case .idle: return false
        case .holding(let keys): state = .holding(keys + [key])
        case .releasing(let keys): state = .releasing(keys + [key])
        }
        return true
    }

    /// The next keys wait. A hold that ends goes on with the keys it has.
    public func hold() {
        switch state {
        case .idle: state = .holding([])
        case .holding: break
        case .releasing(let keys): state = .holding(keys)
        }
        actions.setTimer(true)
    }

    /// Lets the keys that waited go to the app, after what wm has posted.
    public func release() {
        guard case .holding(let keys) = state else { return }
        state = .releasing(keys)
        actions.setTimer(true)
        actions.postFence()
    }

    /// Types the keys that waited until now, and waits for the ones that came meanwhile. When none did, the hold is over.
    public func fencePassed() {
        guard case .releasing(let keys) = state else { return }
        guard !keys.isEmpty else {
            state = .idle
            return actions.setTimer(false)
        }
        state = .releasing([])
        for (index, key) in keys.enumerated() {
            if !actions.handle(key) { actions.post(key) }
            // The key ended a trigger, or took an expansion back: the ones after it wait for that.
            if case .holding = state {
                state = .holding(Array(keys[(index + 1)...]))
                return
            }
        }
        actions.postFence()
    }

    /// The limit passed. A slow command must not keep the keys, and a fence does not come back when the tap is off.
    public func timeOut() {
        guard case .releasing(let keys) = state else { return release() }
        state = .idle
        keys.forEach(actions.post)
    }
}
