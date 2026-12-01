import AppKit
import Scripting

/// Emits the events of `wm.on` that come from macOS and not from windows: apps and wake.
@MainActor
final class SystemEvents {
    private var tokens: [NSObjectProtocol] = []

    init(emit: @escaping @MainActor (_ name: String, _ payload: [String: LuaValue]) -> Void) {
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
    }
}
