import Foundation

/// One kind of animation and whether it runs now, for `wm animations`.
public struct AnimationStatus: Sendable, Equatable {
    public let name: String
    public let enabled: Bool
    public let detail: String

    public static let kinds = ["windows", "workspaces", "special", "overlays"]
}

extension Settings {
    /// What the overlays draw with: the look of `appearance`, and the fade of `animations.overlays`. The fade is 0 (none) when the
    /// master switch or the overlays are off; else `animations.overlays.duration`, else `appearance.animation`, else 0.12.
    public func overlayStyle() -> ResolvedStyle {
        var style = appearance.resolved()
        style.animation = overlayDuration
        return style
    }

    public var overlayDuration: Double {
        guard animations.enabled, animations.overlays.enabled else { return 0 }
        return animations.overlays.duration ?? appearance.animation ?? 0.12
    }

    /// The four kinds of animation and their state, in the order of `AnimationStatus.kinds`. With `reduceMotion` (the setting of macOS) the
    /// windows jump, and a switch of workspace fades pictures when `animations.windows.pictures` is on.
    public func animationStatus(reduceMotion: Bool = false) -> [AnimationStatus] {
        let all = animations
        func seconds(_ value: Double) -> String { String(format: "%g", value) + " s" }
        func spring(_ kind: AnimationKind) -> String { "rate " + String(format: "%g", kind.rate ?? all.rate) }
        let native = all.windows.native && all.windows.enabled
        func slide(_ kind: AnimationKind) -> AnimationStatus {
            let fades = reduceMotion && all.windows.pictures
            if reduceMotion, !fades {
                return AnimationStatus(name: "", enabled: false, detail: "Reduce Motion is on (the windows jump)")
            }
            let drawn = fades ? "a fade, as Reduce Motion is on" : all.windows.pictures ? "pictures, \(spring(kind))" : native ? "drawn by each app" : spring(kind)
            return AnimationStatus(
                name: "", enabled: all.enabled && kind.enabled && kind.style != .none,
                detail: kind.style == .none ? "style none (the windows jump)" : "style \(kind.style.rawValue), \(drawn)")
        }
        func named(_ name: String, _ status: AnimationStatus) -> AnimationStatus {
            AnimationStatus(name: name, enabled: status.enabled, detail: status.detail)
        }
        // With native workspaces macOS draws the slide: `style` has no effect, and off only asks the Dock for a switch with no slide.
        func workspaces(_ status: AnimationStatus) -> AnimationStatus {
            guard workspaceMode == .native else { return named("workspaces", status) }
            let on = all.enabled && all.workspaces.enabled
            return AnimationStatus(
                name: "workspaces", enabled: on,
                detail: on ? "macOS draws the slide (workspaces = \"native\")" : "asks the Dock for a switch with no slide (macOS may still draw one)")
        }
        return [
            AnimationStatus(
                name: "windows", enabled: all.enabled && all.windows.enabled && !reduceMotion,
                detail: reduceMotion ? "Reduce Motion is on (the windows jump)" : all.windows.native && !all.windows.pictures
                    ? "native (each app draws its moves)"
                    : "\(spring(all.windows)), \(String(format: "%g", all.fps)) fps\(all.windows.pictures ? ", pictures" : "")"),
            workspaces(slide(all.workspaces)),
            named("special", slide(all.special)),
            AnimationStatus(
                name: "overlays", enabled: overlayDuration > 0,
                detail: overlayDuration > 0 ? seconds(overlayDuration) : "no fade"),
        ]
    }
}
