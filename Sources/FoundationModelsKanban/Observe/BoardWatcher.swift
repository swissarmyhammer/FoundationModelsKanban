import FolderWatch
import Foundation

/// Watches one directory, and each directory in it, with file-level FSEvents events (plan.md §5.6, watcher).
///
/// The watcher starts no FSEvents stream of its own. It watches its directory with the one ``FolderWatcher`` of its
/// host (``KanbanHost/folderWatcher``), so one stream serves each watcher of the host, and each other package of the
/// process that the host gives the same `FolderWatcher` (divergence.md §16).
///
/// FSEvents reports events in groups. The watcher gives the changed paths of each group in its directory as one batch
/// in ``batches``. Each path has the form that FSEvents gives (``FolderWatcher/eventPath(of:)``), for example
/// `/private/var/…` for `/var/…`. A batch whose ``FolderChanges/compareReason`` is not `nil` asks the receiver to
/// compare each file of the directory with its known state: the `FolderWatcher` proved the stream for the directory,
/// events are lost (FSEvents tells it, or the `FolderWatcher` found that the disk has the directory at a different
/// path), the system refused the marker of the directory, or the directory appeared. Such a batch holds the directory
/// itself as its last path, and each receiver compares each file of the directory for that path.
///
/// A watch of a different folder can start a new stream. A proved directory that keeps its proof then gets no marker
/// and no proof batch. A proved directory does not keep its proof, and it gets a marker and a compare as at its first
/// proof, when:
/// - a different folder is at its path, or the disk has the directory at a different path;
/// - its volume, or a volume that is mounted inside it, has no event log, or the system cannot list the mounted
///   volumes;
/// - the history of the new stream does not reach back to the last event that the old stream gave;
/// - its volume is in a silent stream of this watcher: a stream that watches it starts from now.
///
/// A directory that is gone at the start of the new stream keeps no proof either: it gets a batch with the directory,
/// and it waits on its ancestor. The rules are in ``FolderWatcher``, "The proofs that a new stream keeps"
/// (divergence.md §57).
///
/// A new stream can give nothing, not even the mark of the end of its history (a volume with an event log and no
/// history). The `FolderWatcher` then shows the proved directory as live until it finds the silence. It finds it when
/// the pauses of its markers reach 60 s over all streams, and 10 s for the running stream alone (about 78 s for one
/// stream with the default grouping latency). It finds it late when each add replaces the stream before it waited its
/// own 10 s: then only a stream that stays that long shows it. When it finds the silence, it takes each proof away,
/// replaces the stream with a stream from now, and gives a batch with the reason ``FolderCompareReason/eventsLost``.
/// The directory proves the new stream again, and gets a batch with ``FolderCompareReason/live``
/// (``FolderWatcher``, "A stream that gives nothing").
///
/// The `FolderWatcher` keeps no list of recent event ids, so the same path can come in two batches. Each receiver
/// compares the files with its known state, so the second batch of a path reads again and changes nothing.
///
/// The watcher runs until ``stop()``, or until nothing holds the watcher. Then ``batches`` ends.
actor BoardWatcher {
    /// The batches of the directory, in the order of the groups of events, and each compare that ``compareEachFile()``
    /// asks for. The stream ends when the watcher stops.
    nonisolated let batches: AsyncStream<FolderChanges>

    /// The folder watcher of the host that watches the directory. A moved watcher of a board uses the same watcher.
    nonisolated let folderWatcher: FolderWatcher

    /// The watch of the directory in ``folderWatcher``. The release of the watcher releases the watch, and that stops
    /// it.
    private let watched: WatchedFolder

    /// The continuation of ``batches``.
    private let continuation: AsyncStream<FolderChanges>.Continuation

    /// The task that gives each batch of ``watched`` to ``batches``. It ends when the watch stops.
    private let forwarding: Task<Void, Never>

    /// `true` until ``stop()``: the FSEvents stream watches the directory and can give a batch. A test reads it to
    /// prove that a watcher stopped, because a batch that does not come has no time after which it cannot come.
    private(set) var isRunning = true

    /// Starts to watch a directory. Only the events after the start come in ``batches``.
    ///
    /// - Parameters:
    ///   - directory: The directory. When it does not exist, the folder watcher waits for it, and its creation gives a
    ///     batch with ``FolderCompareReason/folderAppeared``.
    ///   - folderWatcher: The folder watcher of the host.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when FSEvents cannot make or start the stream.
    ///   ``FolderWatchError/stopped`` when the host package stopped the folder watcher (``FolderWatcher/stop()``):
    ///   a stopped folder watcher does not start again. ``FolderWatchError/cancelled`` when a cancel of the task ends
    ///   a wait of the call. Then the directory has no watcher.
    init(watching directory: URL, in folderWatcher: FolderWatcher) async throws(FolderWatchError) {
        self.init(of: try await folderWatcher.watch(directory), in: folderWatcher)
    }

    /// Starts to watch several directories with one start of the FSEvents stream (``FolderWatcher/watch(folders:)``).
    /// Each watcher is the same as a watcher of ``init(watching:in:)``.
    ///
    /// The start is "all or nothing": when FSEvents cannot make or start the stream, the call throws, and no
    /// directory of the list has a watcher.
    ///
    /// - Parameters:
    ///   - directories: The directories.
    ///   - folderWatcher: The folder watcher of the host.
    /// - Returns: One watcher for each directory, in the order of `directories`.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when FSEvents cannot make or start the stream.
    ///   ``FolderWatchError/stopped`` when the host package stopped the folder watcher (``FolderWatcher/stop()``):
    ///   a stopped folder watcher does not start again. ``FolderWatchError/cancelled`` when a cancel of the task ends
    ///   a wait of the call. Then no directory of the list has a watcher.
    static func watchers(
        watching directories: [URL],
        in folderWatcher: FolderWatcher
    ) async throws(FolderWatchError) -> [BoardWatcher] {
        try await folderWatcher.watch(folders: directories).map { watched in
            BoardWatcher(of: watched, in: folderWatcher)
        }
    }

    /// Makes the watcher of a watch that started.
    ///
    /// - Parameters:
    ///   - watched: The watch of the directory in `folderWatcher`.
    ///   - folderWatcher: The folder watcher of the host.
    private init(of watched: WatchedFolder, in folderWatcher: FolderWatcher) {
        let (batches, continuation) = AsyncStream<FolderChanges>.makeStream()
        // The task holds the changes of the watch, not the watch, so that the release of this watcher stops the watch.
        let changes = watched.changes
        forwarding = Task {
            for await batch in changes {
                continuation.yield(batch)
            }
        }
        self.batches = batches
        self.folderWatcher = folderWatcher
        self.watched = watched
        self.continuation = continuation
    }

    /// Gives one batch that asks the receiver to compare each file of the directory. After ``stop()``, the call gives
    /// nothing.
    ///
    /// FSEvents gives a folder only the events after the start of its watch. Thus a change between a read of the files
    /// and the start of the watch gives no event: for the receiver, that event is lost, and the batch has the reason
    /// ``FolderCompareReason/eventsLost``. The callers read the files before the watch, at the same time, or after it:
    /// - A board engine loads its board while its watch starts (``BoardEngine/load(_:)``). The load does not wait for
    ///   the watch, because each watch of a host waits for the one `FolderWatcher`.
    /// - A host reads git before it watches the folder that a path ref named, or the parent folder of a board outside
    ///   git.
    /// - A board folder feed (``BoardFolderFeed``) reads its board after the watch. Its compare is the first check of
    ///   each file of the board for an iCloud conflict version.
    ///
    /// The `FolderWatcher` also asks for a compare at the proof of the directory (``FolderCompareReason/live``). That
    /// compare does not cover each case: a second watch of a folder that is live already gets no proof batch.
    nonisolated func compareEachFile() {
        continuation.yield(FolderChanges(paths: [watched.folder], compareReason: .eventsLost))
    }

    /// Stops the watcher and ends ``batches``. After the call returns, the FSEvents stream of the host does not watch
    /// the directory for this watcher any more, and the task that forwards the batches has ended. A second call does
    /// nothing.
    func stop() async {
        guard isRunning else {
            return
        }
        isRunning = false
        await watched.stop()
        forwarding.cancel()
        await forwarding.value
        continuation.finish()
    }

    deinit {
        // The release of the watch after this body stops it, with no wait.
        forwarding.cancel()
        continuation.finish()
    }
}
