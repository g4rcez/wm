import AppKit
import Core

/// Keeps the texts that the user copies, for the palette, while `palette.clipboard_history` is on. macOS has no event for a copy,
/// so this looks at the number of changes, which does not read the clipboard.
@MainActor
final class ClipboardWatcher {
    private static let interval = 0.5

    private(set) var history = ClipboardHistory()
    private var timer: Timer?
    private var seen = 0
    var isOn: Bool { timer != nil }

    func configure(enabled: Bool) {
        guard enabled != isOn else { return }
        timer?.invalidate()
        timer = nil
        guard enabled else { return clear() }
        seen = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
    }

    func clear() { history.clear() }

    private func look() {
        let board = NSPasteboard.general
        guard board.changeCount != seen else { return }
        seen = board.changeCount
        guard ClipboardHistory.privateTypes.isDisjoint(with: (board.types ?? []).map(\.rawValue)),
              let text = board.string(forType: .string) else { return }
        history.add(text)
    }
}
