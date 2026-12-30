import CoreServices
import Foundation

/// Calls back when another process writes in a folder. This process's own writes are left out by
/// the system, so answering a change with a write can't set off the next one.
final class PluginWatch {
    private var stream: FSEventStreamRef?
    private let changed: () -> Void

    /// Seconds in which changes are gathered into one call: a single edit runs several hooks.
    private static let latency = 0.2

    init?(folder: String, queue: DispatchQueue, changed: @escaping () -> Void) {
        self.changed = changed
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<PluginWatch>.fromOpaque(info).takeUnretainedValue().changed()
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagIgnoreSelf | kFSEventStreamCreateFlagNoDefer
        guard let stream = FSEventStreamCreate(nil, callback, &context, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                               Self.latency, FSEventStreamCreateFlags(flags)) else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else { return nil }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }
}
