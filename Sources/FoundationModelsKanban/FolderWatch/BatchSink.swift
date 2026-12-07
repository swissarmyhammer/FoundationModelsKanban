import Foundation

/// Gives the paths of each group of events in one directory as one batch.
final class BatchSink: Sendable {
    /// The watched directory.
    let directory: URL

    /// The continuation of the batches of the watcher.
    private let continuation: AsyncStream<[URL]>.Continuation

    /// Makes the sink of a watcher.
    ///
    /// - Parameters:
    ///   - directory: The watched directory.
    ///   - continuation: The continuation of the batches of the watcher.
    init(watching directory: URL, feeding continuation: AsyncStream<[URL]>.Continuation) {
        self.directory = directory
        self.continuation = continuation
    }

    /// Gives the paths of one group of events in the directory as one batch. When events of the directory are lost,
    /// the batch also holds the watched directory, so that the receiver compares each file of the directory.
    ///
    /// - Parameters:
    ///   - paths: The changed paths in the directory.
    ///   - isLost: `true` when FSEvents tells that events of the directory are lost.
    func receive(_ paths: [String], losingEvents isLost: Bool) {
        let changed = paths.map { path in URL(filePath: path) }
        continuation.yield(isLost ? changed + [directory] : changed)
    }

    /// Ends the batches.
    func finish() {
        continuation.finish()
    }
}

/// An error of the start of a folder watch.
enum FolderWatchError: Error, Hashable, Sendable {
    /// FSEvents cannot make or start the stream of a directory.
    case streamNotStarted(path: String)
}
