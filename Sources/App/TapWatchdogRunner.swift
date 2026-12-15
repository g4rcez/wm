import ApplicationServices
import Common
import Foundation
import Platform

/// A thread of its own that lets go of the keyboard and the mouse when the main thread cannot. The event taps are active, and run on
/// the main thread: while that thread is stuck, or while macOS does not trust this process any more, every key and click of the Mac
/// waits for it. Nothing on the main thread can see that, so this thread does: each half second it asks the main thread to answer,
/// and when no answer comes for `TapWatchdog.silenceLimit` seconds, or the Accessibility permission is gone, it switches the taps off.
/// When the main thread answers again, with the permission, they go on. The rule is `TapWatchdog.action`.
final class TapWatchdogRunner: @unchecked Sendable {
    private let tap: EventTap
    private let queue = DispatchQueue(label: "wm.tap-watchdog", qos: .userInteractive)
    private let lock = NSLock()
    /// All three belong to `lock`.
    private var lastBeat = ProcessInfo.processInfo.systemUptime
    private var suspended = false
    private var timer: DispatchSourceTimer?

    init(tap: EventTap) {
        self.tap = tap
    }

    /// Watches from now on. Call it on the main thread, right after the taps are installed.
    func start() {
        stop()
        lock.withLock {
            lastBeat = ProcessInfo.processInfo.systemUptime
            suspended = false
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 0.5, leeway: .milliseconds(50))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer
        timer.resume()
    }

    /// Stops watching. Call it when the taps are removed.
    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        // The answer of the main thread: it arrives late, or never, when that thread is busy.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            lock.withLock { lastBeat = ProcessInfo.processInfo.systemUptime }
        }
        let trusted = AXIsProcessTrusted()
        let (silence, wasSuspended) = lock.withLock { (ProcessInfo.processInfo.systemUptime - lastBeat, suspended) }
        switch TapWatchdog.action(secondsSinceBeat: silence, trusted: trusted, suspended: wasSuspended) {
        case .suspend:
            lock.withLock { suspended = true }
            tap.suspendFromAnyThread()
            let why = trusted ? "the main thread did not answer for \(Int(silence)) seconds" : "the Accessibility permission is gone"
            Log.write(.warn, "the event taps went off so that keys and clicks reach the apps: \(why)", source: "input", prefix: "wmd")
        case .resume:
            lock.withLock { suspended = false }
            DispatchQueue.main.async { [tap] in
                MainActor.assumeIsolated { tap.resume() }
            }
            Log.write(.info, "the event taps are on again", source: "input", prefix: "wmd")
        case .keep:
            break
        }
    }
}
