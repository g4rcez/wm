import AppKit
import IOKit.ps
import Network
import Scripting

/// Emits the events of `wm.on` that come from macOS and not from windows: apps, wake, power, network and players.
@MainActor
final class SystemEvents {
    private var tokens: [NSObjectProtocol] = []
    private var distributed: [NSObjectProtocol] = []
    private var powerSource: CFRunLoopSource?
    private let monitor = NWPathMonitor()
    private var watching = false
    private let emit: @MainActor (_ name: String, _ payload: [String: LuaValue]) -> Void

    init(emit: @escaping @MainActor (_ name: String, _ payload: [String: LuaValue]) -> Void) {
        self.emit = emit
        let center = NSWorkspace.shared.notificationCenter
        let apps: [(Notification.Name, String)] = [
            (NSWorkspace.didLaunchApplicationNotification, "app_launched"),
            (NSWorkspace.didTerminateApplicationNotification, "app_terminated"),
            (NSWorkspace.didActivateApplicationNotification, "front_app_changed"),
        ]
        for (notification, event) in apps {
            tokens.append(center.addObserver(forName: notification, object: nil, queue: .main) { note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.activationPolicy == .regular else { return }
                let payload: [String: LuaValue] = [
                    "app": .string(app.bundleIdentifier ?? ""), "name": .string(app.localizedName ?? ""),
                    "pid": .number(Double(app.processIdentifier)),
                ]
                MainActor.assumeIsolated { emit(event, payload) }
            })
        }
        tokens.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { emit("system_woke", [:]) }
        })

        // Plug and unplug, and the charge.
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let events = Unmanaged<SystemEvents>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { events.emit("power_changed", [:]) }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        // Low Power Mode.
        tokens.append(NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { emit("power_changed", [:]) }
        })

        // The first callback is the state at the start, not a change.
        monitor.pathUpdateHandler = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.watching { self.emit("network_changed", [:]) }
                self.watching = true
            }
        }
        monitor.start(queue: .main)

        let players = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            distributed.append(players.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { emit("media_changed", [:]) }
            })
        }
    }

    // The controller keeps this for the life of the app; the source and the monitor die with it.
    isolated deinit {
        if let powerSource { CFRunLoopSourceInvalidate(powerSource) }
        monitor.cancel()
        let players = DistributedNotificationCenter.default()
        for token in distributed { players.removeObserver(token) }
    }
}
