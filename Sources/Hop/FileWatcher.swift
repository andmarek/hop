import CoreServices
import Foundation
import LauncherCore

/// Notices when files that search covers have changed. It only sets a flag: the rescan waits until Hop is next opened.
final class FileWatcher {
    private let root: String
    private var stream: FSEventStreamRef?
    private(set) var hasChanges = true

    init(root: String) {
        self.root = root
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        stream = FSEventStreamCreate(nil, { _, info, count, paths, _, _ in
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info!).takeUnretainedValue()
            guard !watcher.hasChanges else { return }
            let paths = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count {
                let path = String(cString: paths[i])
                let relative = path.hasPrefix(watcher.root) ? String(path.dropFirst(watcher.root.count)) : path
                if !FileIndex.isSkipped(relative) { watcher.hasChanges = true; return }
            }
        }, &context, [root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1,
           FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone))
        guard let stream else { return }
        FSEventStreamSetExclusionPaths(stream, [root + "/Library"] as CFArray)
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    func takeChanges() -> Bool {
        defer { if stream != nil { hasChanges = false } } // Without a stream, always rescan.
        return hasChanges
    }
}
