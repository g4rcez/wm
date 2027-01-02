import CoreGraphics
import Foundation
import Core
import PrivateApi

public enum WindowList {
    public typealias Entry = (id: WindowID, pid: pid_t, layer: Int, frame: CGRect)

    /// The windows that macOS draws out of sight (`LayerSpaces`). Everything here says where they are for their app and the user.
    nonisolated(unsafe) private static var hidden: Set<WindowID> = []
    private static let hiddenLock = NSLock()

    static func setHidden(_ id: WindowID, _ on: Bool) {
        hiddenLock.withLock { if on { hidden.insert(id) } else { hidden.remove(id) } }
    }

    /// The frame that the app gave the window.
    public static func ownFrame(of id: WindowID) -> CGRect? {
        var frame = CGRect.zero
        return wm_window_frame(id, &frame) ? frame : nil
    }

    /// The windows on screen that are not of this process: its layers, such as the dim ones, let every click through.
    private static func others() -> [[String: Any]] {
        let own = Int(ProcessInfo.processInfo.processIdentifier)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let moved = hiddenLock.withLock { Self.hidden }
        return list.compactMap { entry -> [String: Any]? in
            guard (entry[kCGWindowOwnerPID as String] as? Int) != own else { return nil }
            guard !moved.isEmpty, let number = entry[kCGWindowNumber as String] as? Int, moved.contains(WindowID(number)),
                  let frame = ownFrame(of: WindowID(number)) else { return entry }
            var own = entry
            own[kCGWindowBounds as String] = frame.dictionaryRepresentation
            return own
        }
    }

    /// The window that is in front at `point`, whoever owns it (also windows that wm does not manage), with its owner.
    public static func frontmost(at point: CGPoint) -> (id: WindowID, pid: pid_t)? {
        for entry in others() {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let owner = entry[kCGWindowOwnerPID as String] as? Int,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) }),
                  bounds.contains(point) else { continue }
            return (WindowID(number), pid_t(owner))
        }
        return nil
    }

    /// The window at `point` that is in front, when it is one of `ids`. A normal window of another app on top of the
    /// point means the user is pointing at that window, so the answer is `nil`. Windows above the normal layer (menus,
    /// the Dock) are skipped.
    public static func topmost(at point: CGPoint, among ids: Set<WindowID>) -> WindowID? {
        // The list is ordered from the front to the back.
        for entry in others() {
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) }),
                  bounds.contains(point) else { continue }
            return ids.contains(WindowID(number)) ? WindowID(number) : nil
        }
        return nil
    }

    /// The normal windows of other processes that are on screen, from the front to the back.
    public static func stacking() -> [(id: WindowID, frame: CGRect)] {
        others().compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0,
                  let number = entry[kCGWindowNumber as String] as? Int,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) })
            else { return nil }
            return (WindowID(number), bounds)
        }
    }

    /// Every window of other processes that is on screen, whatever its level, from the front to the back.
    public static func onScreen() -> [Entry] {
        others().compactMap { entry in
            guard let layer = entry[kCGWindowLayer as String] as? Int, let number = entry[kCGWindowNumber as String] as? Int,
                  let owner = entry[kCGWindowOwnerPID as String] as? Int,
                  let bounds = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0 as CFDictionary) })
            else { return nil }
            return (WindowID(number), pid_t(owner), layer, bounds)
        }
    }

    /// The windows of every desktop at the level of app windows.
    static func normal() -> [(id: WindowID, pid: pid_t)] {
        let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard (entry[kCGWindowLayer as String] as? Int) == 0, let id = entry[kCGWindowNumber as String] as? Int,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int else { return nil }
            return (WindowID(id), pid_t(pid))
        }
    }

    public static func bounds(of id: WindowID) -> CGRect? {
        if hiddenLock.withLock({ hidden.contains(id) }) { return ownFrame(of: id) }
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]] ?? []
        guard let entry = list.first(where: { ($0[kCGWindowNumber as String] as? Int) == Int(id) }),
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds as CFDictionary)
    }
}
