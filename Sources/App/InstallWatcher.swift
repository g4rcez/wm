import Common
import Foundation

/// Tells when the program that this daemon runs from is replaced or deleted. `brew upgrade` puts the new version at the path of the
/// old one and deletes the old folder while the old daemon still runs, with its event taps on: the daemon must let go of the keys at
/// once and hand over to the new build, or the Mac holds every key and click for a process that has lost its files.
@MainActor
final class InstallWatcher {
    private let path: String?
    private let launched: FileIdentity?
    private let onChange: @MainActor (InstallChange) -> Void
    private var timer: Timer?

    /// `path` is the program of this daemon; `nil` (a build that does not run from a file) never reports a change.
    init(path: String? = Bundle.main.executableURL?.path, onChange: @escaping @MainActor (InstallChange) -> Void) {
        self.path = path
        self.launched = path.flatMap { FileIdentity.of(path: $0) }
        self.onChange = onChange
    }

    /// Checks each second, until the first change. It also runs while a menu is open or a window is dragged.
    func start() {
        guard timer == nil, launched != nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        guard let path else { return }
        let change = InstallChange.between(launched: launched, now: FileIdentity.of(path: path))
        guard change != .unchanged else { return }
        timer?.invalidate()
        timer = nil
        onChange(change)
    }
}
