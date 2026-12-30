import AppKit

/// Starts an app by its bundle id or its name, for `wm focus app <name> --launch`.
public enum AppLauncher {
    /// Safari is in the last one: the link to it in /Applications is hidden.
    private static var folders: [URL] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", "/System/Cryptexes/App/System/Applications"]
            .map { URL(fileURLWithPath: $0) } + [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")]
    }

    /// The `.app` for a bundle id (a name with a dot is tried as one first), or the one called `name` in the usual folders,
    /// compared in lower case.
    public static func locate(_ name: String) -> URL? {
        if name.contains("."), let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) { return url }
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            if let found = items.first(where: { $0.pathExtension == "app" && $0.deletingPathExtension().lastPathComponent.caseInsensitiveCompare(name) == .orderedSame }) {
                return found
            }
        }
        return nil
    }

    /// The apps of the usual folders and of the folders in them (such as Chrome Apps), by the name that Finder shows.
    public static func installed() -> [(name: String, url: URL)] {
        func items(_ folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        }
        var seen = Set<String>()
        // In steps: Swift 6.3 cannot check the types of one long chain in time.
        let found: [URL] = folders.flatMap(items).flatMap { (item: URL) -> [URL] in
            if item.pathExtension == "app" { return [item] }
            return item.hasDirectoryPath ? items(item) : []
        }
        return found.filter { $0.pathExtension == "app" && seen.insert($0.path).inserted }
            .map { url in
                // Finder shows the extension when the user asked for it.
                let shown = FileManager.default.displayName(atPath: url.path)
                return (shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown, url)
            }
    }

    /// Opens the app (an app that runs without a window gets a new one or the focus). `false` when there is no such app.
    @MainActor public static func launch(_ name: String) -> Bool {
        guard let url = locate(name) else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
