import AppKit
import Core
import Platform
import Scripting

/// A drag that started with the mouse modifier held (`mouse = { move_modifier, resize_modifier }`): the left button
/// moves the window under the pointer, the right button resizes it.
struct ModifierDrag {
    enum Kind { case move, resize }

    var kind: Kind
    var button: MouseButton
    var window: WindowID
    var floating: Bool
    var startPointer: CGPoint
    var startFrame: CGRect
    var edges: (horizontal: Direction, vertical: Direction)
    /// Where the window is now while it follows the pointer.
    var frame: CGRect
    /// A tiled resize moves dividers step by step: the pointer of the last step and its time.
    var lastPointer: CGPoint
    var lastStep: TimeInterval = 0
    /// A small picture follows the pointer; the window itself waits out of sight until the drop.
    var picture = false

    /// The window itself follows the pointer: a move, or the resize of a floating window. The resize of a tiled window
    /// moves dividers, and the layout decides the frame.
    var followsPointer: Bool { (kind == .move && !picture) || floating }
}

extension WindowManager {
    private static let minimumDragSize = CGSize(width: 120, height: 80)

    /// The modifiers of `text` as event flags, or `nil` when the text is not valid (the config was checked already).
    private func eventFlags(_ text: String?) -> CGEventFlags? {
        guard let text, let modifiers = try? parseModifiers(text) else { return nil }
        var flags: CGEventFlags = []
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        return flags
    }

    private static let modifierMask: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]

    /// Returns `true` when the event belongs to a modifier drag, so apps never see it.
    func handleMouse(_ event: MouseEvent) -> Bool {
        switch event.kind {
        case .down: return beginDrag(event)
        case .dragged:
            guard let drag = modifierDrag, drag.button == event.button else {
                refreshLiveBorder()
                nativeDragMoved(to: event.location)
                return false
            }
            continueDrag(drag, to: event.location)
            return true
        case .up:
            guard let drag = modifierDrag, drag.button == event.button else {
                if event.button == .left { nativeDragEnded(at: event.location) }
                return false
            }
            endDrag(drag, at: event.location)
            return true
        }
    }

    private func beginDrag(_ event: MouseEvent) -> Bool {
        guard modifierDrag == nil else { return false }
        let text = event.button == .left ? settings.mouse.moveModifier : settings.mouse.resizeModifier
        guard let wanted = eventFlags(text), event.flags.intersection(Self.modifierMask) == wanted else { return false }
        let candidates = Set(windows.filter { !$0.value.isOutOfLayout && isVisible($0.value.workspace) }.keys)
        guard let id = WindowList.topmost(at: event.location, among: candidates), let managed = windows[id],
              workspace(managed.workspace).fullscreen != id, let frame = currentFrame(of: id) else { return false }
        focus(id, warpMouse: false)
        // The user moves the window: where it ends is its place, even if it just opened.
        openingHold[id] = nil
        // The whole drag is one step for `layout undo`.
        beginLayoutChange()
        var drag = ModifierDrag(
            kind: event.button == .left ? .move : .resize, button: event.button, window: id, floating: managed.floating,
            startPointer: event.location, startFrame: frame,
            edges: MonitorGeometry.nearestEdges(of: frame, to: event.location), frame: frame, lastPointer: event.location)
        let space = workspace(managed.workspace)
        if drag.kind == .move, !managed.floating, settings.mouse.dragPicture, settings.mouse.movePreview,
           [.tiling, .scrolling, .master].contains(space.kind), space.fullscreen == nil, !space.maximized.contains(id) {
            drag.picture = true
            dragPicture.start(
                window: id, windowSize: frame.size, pid: managed.info.pid, at: event.location, live: ThumbnailService.hasPermission && !managed.isPrivate)
        }
        modifierDrag = drag
        if drag.picture { relayout() }
        return true
    }

    private func continueDrag(_ start: ModifierDrag, to pointer: CGPoint) {
        var drag = start
        let delta = CGPoint(x: pointer.x - drag.startPointer.x, y: pointer.y - drag.startPointer.y)
        // Over the sidebar the window has no place in the layout: the sidebar shows where it goes.
        let overSidebar = drag.kind == .move && sidebarHover(drag.window, pointer)
        if overSidebar { clearDropPreview() }
        switch drag.kind {
        case .move where drag.picture:
            // Only the picture moves: the window waits out of sight, and its neighbours make room. On the sidebar its shadow
            // there takes the place of the picture.
            dragPicture.isHidden = overSidebar
            dragPicture.move(to: pointer)
            if !overSidebar { _ = updateDrop(of: drag.window, pointer: pointer, native: false) }
            modifierDrag = drag
            return
        case .move:
            drag.frame = drag.startFrame.offsetBy(dx: delta.x, dy: delta.y)
            if !overSidebar, !drag.floating, !updateDrop(of: drag.window, pointer: pointer, native: false) { showMovePreview(of: drag.window, pointer: pointer) }
        case .resize where drag.floating:
            drag.frame = MonitorGeometry.resized(drag.startFrame, edges: drag.edges, by: delta, minimum: Self.minimumDragSize)
        case .resize:
            // Tiled: the dividers follow the pointer, at most once per frame. A skipped step is not lost: the next one
            // measures from the last step that ran.
            let now = ProcessInfo.processInfo.systemUptime
            guard now - drag.lastStep >= 1.0 / 60 else { return }
            let step = CGPoint(x: pointer.x - drag.lastPointer.x, y: pointer.y - drag.lastPointer.y)
            if let managed = windows[drag.window] {
                let space = workspace(managed.workspace)
                let context = layoutContext(forWorkspace: managed.workspace)
                let horizontal = drag.edges.horizontal == .right ? step.x : -step.x
                let vertical = drag.edges.vertical == .down ? step.y : -step.y
                if horizontal != 0 { _ = space.engine.perform(.resizeEdge(drag.edges.horizontal, horizontal), focused: drag.window, in: context) }
                if vertical != 0 { _ = space.engine.perform(.resizeEdge(drag.edges.vertical, vertical), focused: drag.window, in: context) }
            }
            drag.lastPointer = pointer
            drag.lastStep = now
            modifierDrag = drag
            relayout(snapAll: true)
            return
        }
        if !overSidebar, drag.kind == .move, drag.floating { updateFloatDrop(of: drag.window, pointer: pointer, native: false) }
        modifierDrag = drag
        if drag.floating { setFloatFrame(drag.window, drag.frame) }
        animator.place(drag.window, at: drag.frame)
        applier.send([drag.window: drag.frame], windows: windows)
        updateBorder()
    }

    private func endDrag(_ drag: ModifierDrag, at pointer: CGPoint) {
        modifierDrag = nil
        movePreview.hide()
        if drag.kind == .move, sidebarHover(drag.window, pointer) {
            let from = drag.picture ? dragPicture.frame : drag.frame
            if drag.picture { dragPicture.stop() }
            returnFromSidebar(drag.window, from: from, floatStart: drag.floating ? drag.startFrame : nil)
            sidebarDrop(drag.window, pointer)
            endLayoutChange()
            return
        }
        if drag.kind == .move, drag.floating, finishFloatDrop(from: drag.frame) {
            endLayoutChange()
            return
        }
        let from = drag.picture ? dragPicture.frame : drag.frame
        if drag.picture { dragPicture.stop() }
        if finishDrop(from: from) {
            endLayoutChange()
            return
        }
        if drag.picture {
            // A drag that opened no space (the pointer never left the window): the window comes back from the picture.
            springBack(drag.window)
            animator.place(drag.window, at: from)
            relayout()
            endLayoutChange()
            return
        }
        // A tiled window that was moved and dropped on the tile of another window of its workspace swaps places with it.
        // Anywhere else it goes back to its tile.
        if drag.kind == .move, !drag.floating, let managed = windows[drag.window] {
            let other = windows.first { id, window in
                id != drag.window && window.workspace == managed.workspace && !window.floating && !window.isOutOfLayout
                    && currentFrame(of: id)?.contains(pointer) == true && workspace(managed.workspace).engine.tile(of: id) == id
            }?.key
            if let other { _ = swapWindows(drag.window, other) }
        }
        relayout()
        endLayoutChange()
    }
}
