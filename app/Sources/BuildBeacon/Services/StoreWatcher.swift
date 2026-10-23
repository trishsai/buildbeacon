import BeaconCore
import CoreServices
import Foundation

/// FSEvents on the store: no polling while nothing changes.
final class StoreWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init(path: String, onChange: @escaping () -> Void) {
        self.onChange = onChange
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<StoreWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
        }
        stream = FSEventStreamCreate(nil, callback, &context, [path] as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}

/// Re-reads only the records whose file changed.
struct RecordCache {
    private var entries: [String: (stamp: String, record: RunRecord)] = [:]

    mutating func load(_ store: BeaconStore) -> [RunRecord] {
        var next: [String: (stamp: String, record: RunRecord)] = [:]
        for id in store.ids() {
            var st = stat()
            guard stat(store.recordURL(id).path, &st) == 0 else { continue }
            // Atomic writes replace the file, so the inode changes on every save.
            let stamp = "\(st.st_ino)-\(st.st_mtimespec.tv_sec).\(st.st_mtimespec.tv_nsec)-\(st.st_size)"
            if let old = entries[id], old.stamp == stamp {
                next[id] = old
            } else if let record = store.load(id) {
                next[id] = (stamp, record)
            }
        }
        entries = next
        return next.values.map(\.record).sorted { $0.startedAt > $1.startedAt }
    }
}
