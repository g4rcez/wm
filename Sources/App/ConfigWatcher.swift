import CoreServices
import Foundation
import Scripting

/// Calls `onChange` (debounced) when a file changes anywhere in the config folder, including its subfolders, so
/// edits to modules loaded with `require` reload the config too. FSEvents sees atomic saves (rename over the file).
/// It also follows the YAML files outside the folder that the `match` folder imports or links to.
final class ConfigWatcher: @unchecked Sendable {
    private let onChange: @Sendable () -> Void
    private let fileURL: URL
    private let queue = DispatchQueue(label: "wm.config-watch")
    private var stream: FSEventStreamRef?
    private var outside: [any DispatchSourceFileSystemObject] = []

    init(fileURL: URL, onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        self.fileURL = fileURL
        queue.async { [weak self] in self?.watchOutside() }
        let folder = fileURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            Unmanaged<ConfigWatcher>.fromOpaque(info!).takeUnretainedValue().changed()
        }
        // The latency (seconds) merges a burst of saves into one callback.
        guard let stream = FSEventStreamCreate(
            nil, callback, &context, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
        ) else { return }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    deinit {
        outside.forEach { $0.cancel() }
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func changed() {
        onChange()
        watchOutside()
    }

    /// Not FSEvents: it watches whole folders, and the folder of an imported file is often the home folder. Each change opens the files
    /// again, because an editor puts a new file in the place of the old one.
    private func watchOutside() {
        outside.forEach { $0.cancel() }
        outside = outsideMatchPaths(nextTo: fileURL).compactMap { path in
            let descriptor = open(path, O_EVTONLY)
            guard descriptor >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: queue)
            source.setCancelHandler { close(descriptor) }
            source.setEventHandler { [weak self] in
                guard let self else { return }
                outside.forEach { $0.cancel() }
                outside = []
                // The new file is in its place by then.
                queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.changed() }
            }
            source.resume()
            return source
        }
    }
}
