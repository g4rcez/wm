import AppKit
import Core

/// Puts text in the app in front: it types it, or it pastes it. The events carry `EventTap.ownEventTag`, so wm does not read them as
/// keys of the user. The waits let the main thread run, because the events go through the tap that runs on it.
@MainActor
public enum TextInjector {
    private static let backspace = 51, returnKey = 36, left = 123
    /// macOS cuts the text of one key event after 20 units.
    private nonisolated static let unitsPerEvent = 20
    /// Tells clipboard managers that this text is not something the user copied. See nspasteboard.org.
    private static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Deletes `count` characters before the cursor.
    public static func delete(_ count: Int, options: ExpandOptions) async { await press(backspace, count, options) }

    public static func moveLeft(_ count: Int, options: ExpandOptions) async { await press(left, count, options) }

    private static func press(_ keyCode: Int, _ count: Int, _ options: ExpandOptions) async {
        for _ in 0..<count {
            EventTap.post(keyCode: keyCode, flags: [])
            await wait(options.keyDelay)
        }
    }

    public static func type(_ text: String, options: ExpandOptions) async {
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            if index > 0 { await press(returnKey, 1, options) }
            for piece in pieces(of: line) {
                EventTap.post(text: piece)
                await wait(options.injectDelay)
            }
        }
    }

    /// Cuts `text` so that no character is split between two events. A character that is longer than one event stays whole.
    nonisolated static func pieces(of text: Substring) -> [String] {
        var pieces: [String] = []
        for character in text {
            if let last = pieces.last, last.utf16.count + character.utf16.count <= unitsPerEvent {
                pieces[pieces.count - 1].append(character)
            } else {
                pieces.append(String(character))
            }
        }
        return pieces
    }

    /// What to paste.
    public enum Content: Sendable {
        case text(String)
        case html(String, plain: String)
        case image(path: String)
    }

    /// Gives the clipboard back what it had, some time after a paste.
    private static var restore: Task<Void, Never>?

    /// The text that the user copied. A replacement that was just pasted is not that.
    public static func clipboard() async -> String {
        await restore?.value
        return NSPasteboard.general.string(forType: .string) ?? ""
    }

    /// Pastes with Cmd-V. It returns when the next key can come: the clipboard gets its content back later. `false`: there is no such picture.
    public static func paste(_ content: Content, options: ExpandOptions) async -> Bool {
        let board = NSPasteboard.general
        // The picture is read first, so that a wrong path changes nothing.
        let item = NSPasteboardItem()
        switch content {
        case .text(let text): item.setString(text, forType: .string)
        case .html(let html, let plain):
            item.setString(html, forType: .html)
            item.setString(plain, forType: .string)
        case .image(let path):
            guard let image = NSImage(contentsOfFile: path), let data = image.tiffRepresentation else { return false }
            item.setData(data, forType: .tiff)
        }
        item.setString("", forType: transient)
        // The app may still read the last replacement, and the content to keep is not back yet.
        await restore?.value
        let saved = options.preserveClipboard ? copy(of: board) : nil
        board.clearContents()
        board.writeObjects([item])
        let ours = board.changeCount
        await wait(options.prePasteDelay)
        EventTap.post(keyCode: KeyTranslator.keyCode(typing: "v") ?? 9, flags: .maskCommand)
        restore = Task {
            await wait(options.restoreClipboardDelay)
            // Something else was copied in the meantime: that is the clipboard now.
            guard let saved, board.changeCount == ours else { return }
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
        }
        await wait(options.pasteDelay)
        return true
    }

    /// Copies `text` as the user would, and pastes it: it stays on the clipboard.
    public static func copyAndPaste(_ text: String, options: ExpandOptions) async {
        await restore?.value
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        await wait(options.prePasteDelay)
        EventTap.post(keyCode: KeyTranslator.keyCode(typing: "v") ?? 9, flags: .maskCommand)
    }

    /// The items of a pasteboard are gone when it is cleared, so this copies their data.
    private static func copy(of board: NSPasteboard) -> [NSPasteboardItem] {
        (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }

    public static func wait(_ seconds: Double) async {
        if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
    }
}
