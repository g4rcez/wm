import CoreGraphics
import Core
import Foundation
import PrivateApi
@preconcurrency import ScreenCaptureKit

/// Takes pictures of single windows with ScreenCaptureKit for the window switcher, the overview and the palette, and of a
/// whole display for the select mode. A window
/// that ScreenCaptureKit cannot give (one that wm parked off screen) comes from SkyLight instead.
/// It never calls ScreenCaptureKit without the Screen Recording permission, because that would show the system prompt.
public actor ThumbnailService {
    private struct Image: @unchecked Sendable { let value: CGImage }
    /// `SCWindow` is not Sendable; each one is used by exactly one capture task.
    private struct Target: @unchecked Sendable { let window: SCWindow }

    private static let promptedKey = "wm.screenCapturePrompted"
    private static let maxConcurrent = 4

    private var content: SCShareableContent?

    public init() {}

    public static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks macOS for the permission at most once ever. Later calls do nothing.
    public static func requestOnce() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: promptedKey), !hasPermission else { return }
        defaults.set(true, forKey: promptedKey)
        _ = CGRequestScreenCaptureAccess()
    }

    @MainActor private static var shownSettings = false

    /// Opens Privacy & Security > Screen & System Audio Recording in System Settings, once for each start of wm, when the
    /// permission is missing. macOS asks only once ever, so `requestOnce` does nothing after that. `true` when it opened.
    @discardableResult
    @MainActor public static func showSettingsOnce() -> Bool {
        guard !hasPermission, !shownSettings,
              let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return false }
        shownSettings = true
        requestOnce()
        return NSWorkspace.shared.open(url)
    }

    /// Windows that fail or give a blank picture are left out, so the caller keeps the image it has.
    public func capture(_ ids: [WindowID], maxPixel: Int = 480) async -> [WindowID: CGImage] {
        guard Self.hasPermission, !ids.isEmpty, maxPixel > 0 else { return [:] }
        let windows = await resolve(ids) ?? []

        var result: [WindowID: CGImage] = [:]
        await withTaskGroup(of: (WindowID, Image?).self) { group in
            var pending = windows.map(Target.init).makeIterator()
            func addNext() {
                guard let target = pending.next() else { return }
                let size = target.window.frame.size
                let scale = CGFloat(maxPixel) / max(size.width, size.height, 1)
                group.addTask { (target.window.windowID, await Self.shoot(target.window, size: size, scale: scale)) }
            }
            for _ in 0..<Self.maxConcurrent { addNext() }
            while let (id, image) = await group.next() {
                if let image { result[id] = image.value }
                addNext()
            }
        }
        let missing = ids.filter { result[$0] == nil }
        if !missing.isEmpty {
            await withTaskGroup(of: (WindowID, Image?).self) { group in
                for id in missing { group.addTask { (id, Self.shootOffScreen(id, maxPixel: maxPixel)) } }
                for await (id, image) in group { if let image { result[id] = image.value } }
            }
        }
        return result
    }

    /// Full pictures of windows of the sizes given in points, at 2 pixels per point, for a slide: also of a window that is partly
    /// or fully off screen. A window that cannot be captured is left out.
    public func pictures(_ sizes: [WindowID: CGSize]) async -> [WindowID: CGImage] {
        guard Self.hasPermission, !sizes.isEmpty else { return [:] }
        let windows = await resolve(Array(sizes.keys)) ?? []
        return await withTaskGroup(of: (WindowID, Image?).self) { group in
            for window in windows {
                guard let size = sizes[window.windowID] else { continue }
                let target = Target(window: window)
                group.addTask { (target.window.windowID, await Self.shoot(target.window, size: size, scale: 2)) }
            }
            var result: [WindowID: CGImage] = [:]
            for await (id, image) in group { if let image { result[id] = image.value } }
            return result
        }
    }

    /// Pictures of windows as the display shows them, much faster than `pictures`. Of a window that is partly off screen only the
    /// part on screen is in its picture. A window that cannot be captured is left out.
    public func screenPictures(_ ids: [WindowID]) async -> [WindowID: CGImage] {
        guard Self.hasPermission, !ids.isEmpty else { return [:] }
        return await withTaskGroup(of: (WindowID, Image?).self) { group in
            for id in ids {
                group.addTask {
                    guard let image = wm_capture_window(id, true), !Self.isBlank(image) else { return (id, nil) }
                    return (id, Image(value: image))
                }
            }
            var result: [WindowID: CGImage] = [:]
            for await (id, image) in group { if let image { result[id] = image.value } }
            return result
        }
    }

    /// A window as the display shows it now, at once.
    public static func picture(of id: WindowID) -> CGImage? { hasPermission ? wm_capture_window(id, true) : nil }

    /// The desktop of a display with nothing on it: the wallpaper and the icons. `strip` limits it to that many points at the
    /// top. `nil` without the permission.
    public func backdrop(display id: UInt32, strip: CGFloat? = nil) async -> CGImage? {
        guard Self.hasPermission, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
        return await Self.shoot(display, SCContentFilter(display: display, including: content.windows.filter { $0.windowLayer < 0 }), strip: strip)
    }

    /// A picture of a whole display at its own resolution, for the select mode. The windows of wm itself are not in it.
    /// `nil` without the permission.
    public func captureDisplay(_ id: UInt32) async -> CGImage? {
        guard Self.hasPermission, let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        return await Self.shoot(display, SCContentFilter(display: display, excludingApplications: own, exceptingWindows: []))
    }

    private static func shoot(_ display: SCDisplay, _ filter: SCContentFilter, strip: CGFloat? = nil) async -> CGImage? {
        let config = SCStreamConfiguration()
        if let strip { config.sourceRect = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: strip) }
        config.width = Int(CGFloat(display.width) * CGFloat(filter.pointPixelScale))
        config.height = Int((strip ?? CGFloat(display.height)) * CGFloat(filter.pointPixelScale))
        config.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    /// The picture of a window that is not on screen. Blank pictures are left out, like in `shoot`.
    private static func shootOffScreen(_ id: WindowID, maxPixel: Int) -> Image? {
        guard let image = wm_capture_window(id, false), let scaled = scaled(image, maxPixel: maxPixel), !isBlank(scaled) else { return nil }
        return Image(value: scaled)
    }

    /// The image with its longest side at most `maxPixel`.
    private static func scaled(_ image: CGImage, maxPixel: Int) -> CGImage? {
        let longest = max(image.width, image.height)
        guard longest > 0 else { return nil }
        guard longest > maxPixel else { return image }
        let factor = CGFloat(maxPixel) / CGFloat(longest)
        let width = max(1, Int((CGFloat(image.width) * factor).rounded())), height = max(1, Int((CGFloat(image.height) * factor).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// Finds the `SCWindow` of each id. The cached list is refreshed once when an id is missing.
    /// An id that is still missing afterwards (window gone, not capturable) is left out.
    private func resolve(_ ids: [WindowID]) async -> [SCWindow]? {
        let wanted = Set(ids)
        func found() -> [SCWindow] { content?.windows.filter { wanted.contains($0.windowID) } ?? [] }
        if Set(found().map(\.windowID)) != wanted {
            content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        }
        return content == nil ? nil : found()
    }

    private static func shoot(_ window: SCWindow, size: CGSize, scale: CGFloat) async -> Image? {
        let width = size.width, height = size.height
        guard width >= 1, height >= 1 else { return nil }
        let config = SCStreamConfiguration()
        config.width = max(1, Int((width * scale).rounded()))
        config.height = max(1, Int((height * scale).rounded()))
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        let filter = SCContentFilter(desktopIndependentWindow: window)
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              !isBlank(image) else { return nil }
        return Image(value: image)
    }

    /// Blank means every pixel of an 8x8 version is transparent or black.
    private static func isBlank(_ image: CGImage) -> Bool {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }
        // Premultiplied: a transparent pixel is all zero, so "all channels zero" covers both transparent and black.
        for i in stride(from: 0, to: pixels.count, by: 4) where pixels[i] != 0 || pixels[i + 1] != 0 || pixels[i + 2] != 0 {
            return false
        }
        return true
    }
}
