import Core
import Foundation
import Platform

/// Sends frames to the real windows. A window has at most one AX call in flight; frames that arrive meanwhile
/// replace each other, so a slow app skips frames instead of building a queue. A frame with a start in `glides` is drawn by the
/// app itself.
@MainActor
final class FrameApplier {
    var watcher: (pid_t) -> AppWatcher? = { _ in nil }
    /// Called right before a window gets its frame.
    var willMove: (WindowID, CGRect) -> Void = { _, _ in }
    private var last: [WindowID: CGRect] = [:]
    private var inFlight: Set<WindowID> = []
    private var pending: [WindowID: (frame: CGRect, glideFrom: CGRect?)] = [:]
    /// Until when (uptime) the app of each window may be drawing a move.
    private var glideEnds: [WindowID: TimeInterval] = [:]
    var stats = AnimationStats()

    func send(_ frames: [WindowID: CGRect], windows: [WindowID: ManagedWindow], glides: [WindowID: CGRect] = [:]) {
        for (id, raw) in frames {
            guard let pid = windows[id]?.info.pid else { continue }
            let frame = PixelFrame.rounded(raw)
            guard last[id] != frame else { continue }
            last[id] = frame
            stats.offered()
            let from = glides[id].map(PixelFrame.rounded)
            if inFlight.contains(id) {
                if pending[id] != nil { stats.replaced() }
                pending[id] = (frame, from)
            } else {
                dispatch(id, pid: pid, frame, glideFrom: from, app: windows[id]?.info.appName ?? "?")
            }
        }
    }

    /// The frame that was sent last (rounded), or `nil` when there is none.
    func sentFrame(_ id: WindowID) -> CGRect? { last[id] }

    /// Whether a frame for this window is being written or waits to be.
    func isBusy(_ id: WindowID) -> Bool { inFlight.contains(id) || pending[id] != nil }

    /// Whether the app may still be drawing a move of this window: where it is now says nothing about where it belongs.
    func isGliding(_ id: WindowID) -> Bool {
        pending[id]?.glideFrom != nil || (glideEnds[id] ?? 0) > ProcessInfo.processInfo.systemUptime
    }

    /// Whether any window is gliding.
    var isAnyGliding: Bool { Set(glideEnds.keys).union(pending.keys).contains(where: isGliding) }

    /// Makes the next `send` write the whole frame, also when it equals the last one: the real window is not where wm put it.
    func resend(_ id: WindowID, pid: pid_t) {
        forget(id)
        watcher(pid)?.forgetSize(id)
    }

    func forget(_ id: WindowID) {
        last[id] = nil
        pending[id] = nil
        glideEnds[id] = nil
    }

    private func dispatch(_ id: WindowID, pid: pid_t, _ frame: CGRect, glideFrom: CGRect?, app: String) {
        guard let watcher = watcher(pid) else { return }
        willMove(id, frame)
        inFlight.insert(id)
        stats.written()
        // Set before the write: the app reports places on the way while the call still runs.
        if glideFrom != nil { glideEnds[id] = ProcessInfo.processInfo.systemUptime + FrameWrite.glideTime }
        watcher.setFrame(id, frame, glideFrom: glideFrom) { [weak self] seconds in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.stats.write(app: app, seconds: seconds)
                    self.inFlight.remove(id)
                    if glideFrom != nil { self.glideEnds[id] = ProcessInfo.processInfo.systemUptime + FrameWrite.glideTime }
                    if let next = self.pending.removeValue(forKey: id) {
                        self.dispatch(id, pid: pid, next.frame, glideFrom: next.glideFrom, app: app)
                    }
                }
            }
        }
    }
}
