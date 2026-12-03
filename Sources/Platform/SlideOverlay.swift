import AppKit
import Core
import QuartzCore

/// The pictures of the windows of one screen over its desktop picture, while the real windows move underneath. Core Animation
/// slides them, so they move at the rate of the display however slow the apps are. It ignores the mouse.
@MainActor
public final class SlideOverlay {
    public struct Patch: Sendable {
        public let image: CGImage
        /// In Accessibility coordinates.
        public let frame: CGRect
        public init(image: CGImage, frame: CGRect) {
            self.image = image
            self.frame = frame
        }
    }

    public struct Picture {
        public let id: WindowID
        public let image: CGImage
        /// In Accessibility coordinates.
        public let frame: CGRect
        /// A newer picture of a part of the window, laid over `image`.
        public let patch: Patch?
        /// 0 for a picture that fades in (`fade`).
        public let opacity: Float
        public init(id: WindowID, image: CGImage, frame: CGRect, patch: Patch? = nil, opacity: Float = 1) {
            self.id = id
            self.image = image
            self.frame = frame
            self.patch = patch
            self.opacity = opacity
        }
    }

    private let panel: NSPanel
    private let root = CALayer()
    private let desktop = CALayer()
    private var layers: [WindowID: (layer: CALayer, target: CGRect)] = [:]
    private var area: CGRect = .zero

    public init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Not opaque: an app whose window is fully covered by an opaque one stops drawing it, and it has to draw underneath.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        let view = NSView()
        view.layer = root
        view.wantsLayer = true
        root.masksToBounds = true
        root.addSublayer(desktop)
        panel.contentView = view
    }

    public func has(_ id: WindowID) -> Bool { layers[id] != nil }

    /// Covers `area` with `backdrop`, a picture of the desktop of the whole `screen`, and `pictures` from the back to the front.
    public func show(area: CGRect, screen: CGRect, backdrop: CGImage, pictures: [Picture]) {
        hide()
        self.area = area
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.setFrame(Displays.cocoaRect(area), display: false)
        desktop.frame = local(screen)
        desktop.contents = backdrop
        for picture in pictures { add(picture) }
        CATransaction.commit()
        panel.orderFrontRegardless()
        CATransaction.flush()
    }

    /// Puts one more picture in front of the others.
    public func add(_ picture: Picture) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let layer = CALayer()
        layer.contents = picture.image
        layer.contentsGravity = .resize
        layer.frame = local(picture.frame)
        layer.opacity = picture.opacity
        if let patch = picture.patch {
            let part = CALayer()
            part.contents = patch.image
            part.contentsGravity = .resize
            part.frame = CGRect(
                x: patch.frame.minX - picture.frame.minX, y: picture.frame.maxY - patch.frame.maxY,
                width: patch.frame.width, height: patch.frame.height)
            // It stretches with the picture when the window changes its size.
            part.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer.addSublayer(part)
        }
        root.addSublayer(layer)
        layers[picture.id] = (layer, picture.frame)
        CATransaction.commit()
    }

    /// Sends each picture to its new frame with a critically damped spring of `rate`, from where it is now. A picture that
    /// already goes there keeps its motion. Returns `true` when a picture got a new target.
    public func slide(to frames: [WindowID: CGRect], rate: Double, fps: Double, duration: Double) -> Bool {
        var turned = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, entry) in layers {
            guard let target = frames[id], target != entry.target else { continue }
            let layer = entry.layer
            let now = layer.presentation() ?? layer
            let end = local(target)
            let position = CGPoint(x: end.midX, y: end.midY)
            spring(layer, "position", from: NSValue(point: now.position), to: NSValue(point: position), rate, fps, duration)
            spring(layer, "bounds.size", from: NSValue(size: now.bounds.size), to: NSValue(size: end.size), rate, fps, duration)
            layer.frame = end
            layers[id] = (layer, target)
            turned = true
        }
        CATransaction.commit()
        return turned
    }

    /// Fades each picture to the opacity it gets (0 or 1), from the one it has now, without moving it: the switch that Reduce Motion asks for.
    public func fade(to opacities: [WindowID: Float], duration: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, opacity) in opacities {
            guard let layer = layers[id]?.layer else { continue }
            let animation = CABasicAnimation(keyPath: "opacity")
            animation.fromValue = layer.presentation()?.opacity ?? layer.opacity
            animation.toValue = opacity
            animation.duration = duration
            layer.opacity = opacity
            layer.add(animation, forKey: "opacity")
        }
        CATransaction.commit()
    }

    public func hide() {
        panel.orderOut(nil)
        for entry in layers.values { entry.layer.removeFromSuperlayer() }
        layers = [:]
        desktop.contents = nil
    }

    private func spring(_ layer: CALayer, _ key: String, from: NSValue, to: NSValue, _ rate: Double, _ fps: Double, _ duration: Double) {
        let animation = CASpringAnimation(keyPath: key)
        animation.mass = 1
        animation.stiffness = rate * rate
        animation.damping = 2 * rate
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(60, fps)), maximum: Float(fps), preferred: Float(fps))
        layer.add(animation, forKey: key)
    }

    /// Accessibility coordinates (from the top) to the ones of the panel's layer (from the bottom).
    private func local(_ rect: CGRect) -> CGRect {
        CGRect(x: rect.minX - area.minX, y: area.maxY - rect.maxY, width: rect.width, height: rect.height)
    }
}
