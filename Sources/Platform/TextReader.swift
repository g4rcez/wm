import AppKit
import ApplicationServices
import Core
import PrivateApi

/// What `ElementReader.text` finds on a display.
public struct ScreenText: Sendable {
    /// The words that the Accessibility API gives. `window` of a word is an index into `windows`.
    public var words: [TextWord]
    /// The part of each window that is on the display, the window in front first.
    public var windows: [CGRect]
}

/// The text of the windows of a display, word by word, for the select mode.
extension ElementReader {
    private static let textRoles: Set<String> = ["AXStaticText", "AXTextField", "AXTextArea"]
    /// Controls that draw their title in the middle.
    private static let centeredTitleRoles: Set<String> = ["AXButton", "AXRadioButton", "AXMenuBarItem", "AXTab"]
    /// The most words that one read gives: each word is a call to its app.
    private static let maxWords = 3000
    /// Text in a fixed-width font looks too wide for its letters: after this many checks in a window that find no blank
    /// space, no more are made, as each one is a call to the app.
    private static let maxBlankChecks = 40
    /// A window that shows less than this on the display is not read.
    private static let minWindowSide: CGFloat = 40

    /// The words of every window that shows on `display` (a frame in screen coordinates).
    public func text(on display: CGRect) async -> ScreenText {
        await thread.run { [self] in readText(on: display) }
    }

    private func readText(on display: CGRect) -> ScreenText {
        let own = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        // The list is in order, the window in front first.
        let shown = list.compactMap { entry -> (id: CGWindowID, pid: pid_t, frame: CGRect)? in
            guard (entry[kCGWindowLayer as String] as? Int) == 0, let pid = entry[kCGWindowOwnerPID as String] as? Int, pid_t(pid) != own,
                  let id = entry[kCGWindowNumber as String] as? Int, let bounds = entry[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            let visible = frame.intersection(display)
            guard visible.width >= Self.minWindowSide, visible.height >= Self.minWindowSide else { return nil }
            return (CGWindowID(id), pid_t(pid), visible)
        }
        // Only a window that the Accessibility API knows counts: an app can have a clear window over the whole display.
        var elements: [CGWindowID: AXUIElement] = [:]
        for pid in Set(shown.map(\.pid)) {
            let windows: [AXUIElement] = attribute(application(pid), kAXWindowsAttribute) ?? []
            for window in windows {
                var id: CGWindowID = 0
                if _AXUIElementGetWindow(window, &id) == .success { elements[id] = window }
            }
        }
        var words: [TextWord] = []
        var frames: [CGRect] = []
        for window in shown {
            // A window that is all behind another one has nothing to read.
            guard let element = elements[window.id], !frames.contains(where: { $0.contains(window.frame) }) else { continue }
            let index = frames.count
            frames.append(window.frame)
            let count = words.count
            walkWithWebContent(pid: window.pid) {
                words.removeSubrange(count...)
                budget = Self.maxNodes
                blankChecks = Self.maxBlankChecks
                visitText(element, clip: window.frame, depth: 0, window: index, into: &words)
            }
        }
        return ScreenText(words: words, windows: frames)
    }

    private func visitText(_ element: AXUIElement, clip: CGRect, depth: Int, window: Int, into words: inout [TextWord]) {
        guard budget > 0, depth <= Self.maxDepth, words.count < Self.maxWords else { return }
        budget -= 1
        let node = read(element)
        // The text of a password field is not for the screen.
        if node.role == "AXMenu" || node.subrole == "AXSecureTextField" { return }
        var childClip = clip
        if let frame = node.frame, !frame.isEmpty {
            if !frame.intersects(clip) { return }
            if Self.scrollRoles.contains(node.role) { childClip = clip.intersection(frame) }
        }
        // The children of a text element repeat its text (the lines of a paragraph in Chromium), so the walk stops here.
        if Self.textRoles.contains(node.role), !node.value.isEmpty {
            addWords(of: node.value, in: element, node: node, measured: true, clip: clip, window: window, into: &words)
            return
        }
        if node.children.isEmpty, !node.title.isEmpty {
            addWords(of: node.title, in: element, node: node, measured: false, clip: clip, window: window, into: &words)
        }
        for child in node.children { visitText(child, clip: childClip, depth: depth + 1, window: window, into: &words) }
    }

    /// The words of an element that show in `clip`. `measured`: the app is asked for the frame of each word. When it does not
    /// answer, or for a title, the frame of the element is cut in proportion to the letters: right for one line of text only.
    private func addWords(
        of text: String, in element: AXUIElement, node: Node, measured: Bool, clip: CGRect, window: Int, into words: inout [TextWord]
    ) {
        let string = text as NSString
        var range = NSRange(location: 0, length: string.length)
        // A text area can hold a whole file: only the part that shows is read.
        if node.role == "AXTextArea", let visible = visibleRange(of: element) { range = NSIntersectionRange(range, visible) }
        guard range.length > 0 else { return }
        let parts = TextPage.wordRanges(of: string, in: range, limit: Self.maxWords - words.count)
        // For a title, only the element has a frame, and a control has room around its text.
        let titleBox = measured ? nil : node.frame.map { Self.titleBox(of: text, role: node.role, in: $0) }
        var measured = measured
        // Made at the first word that needs it: most apps give the frame of each word.
        var shares: ((Int) -> CGFloat)?
        for (index, part) in parts.enumerated() {
            var frame = measured ? bounds(of: part, in: element).map { trimmed($0, of: part, in: string, element: element) } : nil
            if frame == nil {
                // Only the first word decides: a later word without a frame is off the screen.
                if measured, index > 0 { continue }
                measured = false
                guard let whole = titleBox ?? node.frame else { return }
                shares = shares ?? TextMetrics.shares(of: string.substring(with: range))
                frame = shares.map { Self.cut(whole, from: $0(part.location - range.location), to: $0(NSMaxRange(part) - range.location)) }
            }
            guard let frame, frame.width >= 1, frame.height >= 1, clip.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
            let word = string.substring(with: part)
            words.append(TextWord(word, frame: frame, window: window, edges: TextMetrics.fractions(of: word)))
        }
    }

    /// The part of the frame of an element that its title covers.
    static func titleBox(of title: String, role: String, in frame: CGRect) -> CGRect {
        let size = min(TextMetrics.controlSize, TextMetrics.size(lineHeight: frame.height))
        let width = TextMetrics.width(of: title, size: size)
        guard width < frame.width else { return frame }
        // Else the text starts as far from the left as from the top.
        let padding = max(frame.height - size * 1.2, 0) / 2
        let inset = centeredTitleRoles.contains(role) ? (frame.width - width) / 2 : min(padding, frame.width - width)
        return CGRect(x: frame.minX + inset, y: frame.minY, width: width, height: frame.height)
    }

    /// The part of `whole` between two shares of its width.
    static func cut(_ whole: CGRect, from start: CGFloat, to end: CGFloat) -> CGRect {
        CGRect(x: whole.minX + whole.width * start, y: whole.minY, width: whole.width * (end - start), height: whole.height)
    }

    /// Some apps give the frame of a word with blank space before it. A frame that is much wider than its letters is made to
    /// start where its first letter does.
    private func trimmed(_ frame: CGRect, of part: NSRange, in string: NSString, element: AXUIElement) -> CGRect {
        let word = string.substring(with: part)
        let expected = TextMetrics.width(of: word, size: TextMetrics.size(lineHeight: frame.height))
        guard blankChecks > 0, frame.width - expected > expected / CGFloat(max(word.count, 1)) else { return frame }
        guard let first = bounds(of: string.rangeOfComposedCharacterSequence(at: part.location), in: element),
              first.minX > frame.minX, first.minX < frame.maxX, first.height <= frame.height * 1.5 else {
            blankChecks -= 1
            return frame
        }
        return CGRect(x: first.minX, y: frame.minY, width: frame.maxX - first.minX, height: frame.height)
    }

    private func visibleRange(of element: AXUIElement) -> NSRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXVisibleCharacterRangeAttribute as CFString, &value) == .success, let value,
              CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.length > 0 else { return nil }
        return NSRange(location: range.location, length: range.length)
    }

    /// The frame of a range of the text of an element on the screen, or `nil` when the app does not give it.
    private func bounds(of range: NSRange, in element: AXUIElement) -> CGRect? {
        var wanted = CFRange(location: range.location, length: range.length)
        guard let parameter = AXValueCreate(.cfRange, &wanted) else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, parameter, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(value as! AXValue, .cgRect, &rect), !rect.isEmpty else { return nil }
        return rect
    }
}
