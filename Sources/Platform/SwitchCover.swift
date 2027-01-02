import AppKit
import PrivateApi

/// A dark cover over a display while wm swipes past several desktops, so that the ones between do not flash by.
@MainActor
public final class SwitchCover {
    private var panel: NSPanel?
    private var serial = 0
    /// A window on a desktop slides away with it, also one that is on all desktops. One in a layer stays.
    private lazy var layer: UInt64 = {
        let layer = wm_layer_create()
        wm_layer_set_level(layer, 1000)
        return layer
    }()

    public init() {}

    public func show(on display: CGDirectDisplayID) {
        guard panel == nil, let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        }) else { return }
        let new = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.level = .screenSaver
        new.backgroundColor = .black
        new.ignoresMouseEvents = true
        new.isReleasedWhenClosed = false
        new.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        new.alphaValue = 0
        new.orderFrontRegardless()
        wm_layer_add(layer, UInt32(new.windowNumber))
        panel = new
        fade(new, to: 1, during: 0.08)
        serial += 1
        let mine = serial
        // The screen never stays dark, whatever happens to the switch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            MainActor.assumeIsolated { if self?.serial == mine { self?.hide() } }
        }
    }

    public func hide() {
        guard let old = panel else { return }
        panel = nil
        fade(old, to: 0, during: 0.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { MainActor.assumeIsolated { old.orderOut(nil) } }
    }

    private func fade(_ panel: NSPanel, to alpha: CGFloat, during seconds: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = seconds
            panel.animator().alphaValue = alpha
        }
    }
}
