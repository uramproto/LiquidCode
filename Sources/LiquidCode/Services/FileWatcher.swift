import Foundation
import CoreServices

/// Recursive FSEvents watcher with a short debounce, delivering on the main actor.
final class FileWatcher {
    private var stream: FSEventStreamRef?
    private let handler: @MainActor ([String]) -> Void
    private var pending = Set<String>()
    private var scheduled = false
    private let queue = DispatchQueue(label: "liquidcode.filewatcher")

    init(url: URL, handler: @escaping @MainActor ([String]) -> Void) {
        self.handler = handler
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            let array = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            watcher.receive(Array(array.prefix(count)))
        }
        stream = FSEventStreamCreate(nil, callback, &context, [url.path] as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25,
                                     UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, queue)
            FSEventStreamStart(stream)
        }
    }

    private func receive(_ paths: [String]) {
        pending.formUnion(paths)
        guard !scheduled else { return }
        scheduled = true
        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            let batch = Array(self.pending)
            self.pending.removeAll()
            self.scheduled = false
            let handler = self.handler
            DispatchQueue.main.async { MainActor.assumeIsolated { handler(batch) } }
        }
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }
}
