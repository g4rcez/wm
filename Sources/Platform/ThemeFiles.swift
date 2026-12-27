import Core
import Foundation

/// Writes the colors of the theme for other apps: the files of `theme.apps` go to `folder`, and
/// those of `theme.templates` where the config says. A file that would not change is not written, and its app not told.
public final class ThemeFiles: Sendable {
    /// One write after another, in the order of the reloads.
    private let queue = DispatchQueue(label: "wm.theme-files")
    private let run: @Sendable (_ command: String) -> Void
    private let problem: @Sendable (_ message: String) -> Void

    private let folder: URL
    /// The outputs of `theme.templates` that wm wrote: any other file there is of the user, and gets a copy first.
    private var writtenURL: URL { folder.appendingPathComponent("written.txt") }

    public init(folder: URL, run: @escaping @Sendable (String) -> Void, problem: @escaping @Sendable (String) -> Void) {
        self.folder = folder
        self.run = run
        self.problem = problem
    }

    /// Without a theme, the files of the apps are empty, so that their own colors come back, and the others stay as they are.
    public func update(_ settings: ThemeFileSettings, theme: ColorTheme?) {
        guard !settings.apps.isEmpty || !settings.templates.isEmpty else { return }
        queue.async { [self] in
            for app in settings.apps {
                attempt("the colors of \(app.rawValue)") {
                    let url = folder.appendingPathComponent(app.fileName)
                    if try write(theme?.fill(app.template) ?? "", to: url) { reload(app, url) }
                }
            }
            guard let theme else { return }
            for template in settings.templates {
                attempt(template.input) {
                    let text = try theme.fill(String(contentsOfFile: template.input, encoding: .utf8))
                    // A link stays a link: the file that it names is written.
                    let url = URL(fileURLWithPath: template.output).resolvingSymlinksInPath()
                    try keepCopy(of: url, unless: text)
                    if try write(text, to: url), let command = template.run { run(command) }
                }
            }
        }
    }

    /// Waits for the writes that were asked for.
    func finish() { queue.sync {} }

    private func attempt(_ what: String, _ body: () throws -> Void) {
        do { try body() } catch { problem("theme: \(what): \((error as? ThemeTemplateError)?.description ?? error.localizedDescription)") }
    }

    /// `false` when the file has this text already.
    private func write(_ text: String, to url: URL) throws -> Bool {
        let data = Data(text.utf8)
        guard (try? Data(contentsOf: url)) != data else { return false }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        return true
    }

    private func keepCopy(of url: URL, unless text: String) throws {
        let written = ((try? String(contentsOf: writtenURL, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        guard !written.contains(url.path) else { return }
        let copy = url.appendingPathExtension("before-wm")
        if let old = try? Data(contentsOf: url), old != Data(text.utf8), !FileManager.default.fileExists(atPath: copy.path) {
            try FileManager.default.copyItem(at: url, to: copy)
        }
        _ = try write((written + [url.path]).joined(separator: "\n") + "\n", to: writtenURL)
    }

    /// Neovim watches the file itself.
    private func reload(_ app: ThemeApp, _ url: URL) {
        switch app {
        case .ghostty: ProcessSignal.send(SIGUSR2, toProcessesNamed: "ghostty")
        case .kitty: ProcessSignal.send(SIGUSR1, toProcessesNamed: "kitty")
        case .tmux:
            guard let tmux = TabReader.tmuxPath else { return }
            // It fails when no server runs; a new one reads the file itself.
            Task { _ = await Subprocess.output(tmux, ["source-file", url.path]) }
        case .neovim: break
        }
    }
}
