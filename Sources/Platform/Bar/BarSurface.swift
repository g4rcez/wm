import AppKit
import Core

/// What a bar panel shows: the glass of the bar, the glass of the nodes that have a `material`, and `view` on top, which
/// draws the rest and takes the mouse. Liquid Glass on macOS 26, the blur of the menu bar before it.
// shortcut: glass rounds every corner (a popup is not square on the side of the bar), and the picture of a dragged node has
// no glass; draw our own mask if either one matters.
final class BarSurface: NSView {
    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
        override func resizeSubviews(withOldSize oldSize: NSSize) { for view in subviews { view.frame = bounds } }
    }

    private let stack = Flipped()
    private let pillHost = Flipped()
    private var backdrop: (material: BarMaterial, view: NSView)?
    private var pills: [Int: (material: BarMaterial, view: NSView)] = [:]

    init(_ view: BarView) {
        super.init(frame: .zero)
        // The pills keep the frames of their nodes.
        pillHost.autoresizesSubviews = false
        // A container draws many glass views in one pass.
        if #available(macOS 26, *) {
            let container = NSGlassEffectContainerView()
            container.contentView = pillHost
            stack.addSubview(container)
        } else {
            stack.addSubview(pillHost)
        }
        stack.addSubview(view)
        addSubview(stack)
        view.surface = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        backdrop?.view.frame = bounds
        stack.frame = bounds
    }

    /// `backdrop`: the look of the whole panel, `nil` for none. `pills`: the nodes; those with a `material` get glass.
    func update(backdrop style: BarStyle?, pills frames: [BarFrame]) {
        showBackdrop(style)
        var next: [Int: (material: BarMaterial, view: NSView)] = [:]
        var ordered: [NSView] = []
        for item in frames where !item.frame.isEmpty {
            guard let material = item.node.style.material else { continue }
            let old = pills[item.node.key]
            let view = old?.material == material ? old!.view : make(material)
            apply(item.node.style, to: view)
            view.frame = item.frame
            next[item.node.key] = (material, view)
            ordered.append(view)
        }
        pills = next
        // The order of the frames: a container is under its children.
        if pillHost.subviews != ordered { pillHost.subviews = ordered }
    }

    private func showBackdrop(_ style: BarStyle?) {
        if backdrop?.material != style?.material {
            if #available(macOS 26, *) { (backdrop?.view as? NSGlassEffectView)?.contentView = nil }
            backdrop?.view.removeFromSuperview()
            backdrop = style?.material.map { ($0, make($0)) }
            if let view = backdrop?.view {
                addSubview(view, positioned: .below, relativeTo: nil)
                // Content inside the glass stays readable over any wallpaper.
                if #available(macOS 26, *), let glass = view as? NSGlassEffectView { glass.contentView = stack }
            }
            if stack.superview == nil { addSubview(stack) }
        }
        if let style, let view = backdrop?.view { apply(style, to: view) }
        backdrop?.view.frame = bounds
        stack.frame = bounds
        for view in stack.subviews { view.frame = stack.bounds }
    }

    private func make(_ material: BarMaterial) -> NSView {
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.style = material == .clear ? .clear : .regular
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = material == .clear ? .hudWindow : .menu
        blur.blendingMode = .behindWindow
        blur.state = .active
        return blur
    }

    private func apply(_ style: BarStyle, to view: NSView) {
        if #available(macOS 26, *), let glass = view as? NSGlassEffectView {
            // Not `tintColor`: macOS draws it only in a key window, and a bar is never key. `BarView` paints the background.
            glass.cornerRadius = style.radius
        } else if let blur = view as? NSVisualEffectView {
            blur.maskImage = style.radius > 0 ? Theme.roundedMask(radius: style.radius) : nil
        }
    }
}
