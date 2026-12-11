import FolderWatch
import Foundation
import ULID

/// One change of the board of a folder that has no open session, in the stream of
/// ``KanbanHost/boardChanges(inFolder:)`` (TestudoApp D214).
///
/// The stream works for a folder that has no open session. It gives the changes of a session of this process, of a
/// different process (for example the `sah` tools), and of each other writer of the log files.
///
/// Each change holds the folder of the stream and the stamp of the board after the change, so that a caller that
/// follows many folders knows the folder of each change, and keeps the stamp to compare it later with
/// ``KanbanHost/boardStamp(ofFolder:)``.
public struct BoardFolderChange: Hashable, Sendable {
    /// The folder that the caller gave to ``KanbanHost/boardChanges(inFolder:)``, as the caller gave it.
    public let folder: URL

    /// The stamp of the board after the change (``KanbanHost/boardStamp(ofFolder:)``), or `nil` for
    /// ``Kind/boardRemoved``. The stream reads the stamp after the merge of the iCloud conflict versions of the batch,
    /// before and after it reads the changed log files, and reads again while a write came during the read. Thus the
    /// stamp is the stamp of a read that holds each write of the change, and when nothing changed after the change, it
    /// is equal to the stamp that ``KanbanHost/boardStamp(ofFolder:)`` gives now. When the stream cannot read a changed
    /// file, or `.kanban/` goes away during the read, the stamp is one that no read of the board gives, so a caller
    /// that keeps it reads the board again at its next check.
    public let stamp: BoardStamp?

    /// What changed.
    public let kind: Kind

    /// What changed in the board. Each id is the ULID text of a task, the same as ``BoardSnapshot/Task/id``.
    public enum Kind: Hashable, Sendable {
        /// The ids of the tasks that are new or that changed. A change of a comment of a task also gives the id of
        /// its task. Read the board again to get the new values of these tasks.
        case tasksChanged(Set<String>)

        /// The ids of the tasks that changed and that are not on the board now: the log file went away, or a
        /// `trashTask` made the task a tombstone.
        ///
        /// The list can have the id of a task that the caller does not know, and the same id can come again. For
        /// example, a task that is made and deleted in a short time gives only this change. The stream cannot know
        /// which tasks the caller read by itself, so it gives each such id. Remove the id when you know it, and ignore
        /// it when you do not.
        ///
        /// One removal gives no change: a tool made and removed the log file of a task before the stream read it, and
        /// the system named only the folder of the change. Nothing on the disk tells of that task. `trashTask` keeps
        /// the log file, so it always gives this change.
        case tasksRemoved(Set<String>)

        /// A column, a tag, an actor, or the board node changed. Read the board again.
        case boardChanged

        /// The `.kanban/` folder went away. The stream continues: when a new `.kanban/` folder comes, the stream
        /// gives ``boardChanged`` and ``tasksChanged(_:)`` with the id of each task of the new board.
        case boardRemoved
    }
}

// MARK: - Feed

/// The change stream of the board of one folder, with the file watcher that feeds it (TestudoApp D214).
///
/// The feed opens no session and makes no ``BoardEngine``. It keeps its own ``LiveGraph`` of the board, and runs no
/// git. Its only write is the merge of the iCloud conflict versions of a log file (TestudoApp D179), under the board
/// lock, as in a session (``BoardFolderReader/changes(after:)``). A board with no conflict version gets no lock and no
/// write. The watcher watches the folder that holds `.kanban/`, with the one ``FolderWatcher`` of the host, so that the
/// feed sees the remove and the return of `.kanban/` too.
struct BoardFolderFeed: Sendable {
    /// The changes of the board, in the order of the batches of the watcher. The stream ends when the watcher stops:
    /// when the caller cancels its loop, and when the host closes.
    let changes: AsyncStream<BoardFolderChange>

    /// The file watcher of the folder.
    let watcher: BoardWatcher

    /// The task that reads each batch of the watcher and gives its changes to ``changes``. It ends after the watcher
    /// stopped and the stream ended.
    let consumer: Task<Void, Never>

    /// Starts the watcher on a folder, loads the board of the folder, and starts the stream.
    ///
    /// The order is watch, load, compare. The watcher starts before the load, so each change after the start gives a
    /// batch, and a change that the stream loses before the proof of the folder comes with the compare of the proof
    /// (``FolderCompareReason/live``). After the load, the feed asks the watcher for one compare of each file
    /// (``BoardWatcher/compareEachFile()``), the same as ``BoardEngine`` does after its load. That compare is the first
    /// check of each file of the board for an iCloud conflict version, and it is the compare of the start when the
    /// folder is live already: a second watch of a live folder gets no proof batch.
    ///
    /// - Parameters:
    ///   - folder: The folder that holds `.kanban/`. It must exist. It does not have to hold `.kanban/` yet.
    ///   - folderWatcher: The folder watcher of the host.
    ///   - tasks: The tasks of the host, where the task of the stream starts, so that a close of the host waits for it.
    ///   - observer: Gets a call when each worker of the loader reads a file, or `nil` for no calls.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files.
    /// - Returns: The started feed.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``), also
    ///   ``FolderWatchError/cancelled`` when the caller cancels its task during the start.
    ///   ``EventLogError/incompatibleBoard(directory:)`` when `.kanban/` is a board of the old Rust kanban.
    ///   ``EventLogError/fileSystem(path:detail:)`` when a folder or a file is there and cannot be read.
    static func start(
        watching folder: URL,
        in folderWatcher: FolderWatcher,
        keepingTaskIn tasks: HostTasks,
        reportingTo observer: (any LoaderWorkerObserver)?,
        readingVersionsWith fileVersions: any FileVersionSource
    ) async throws -> BoardFolderFeed {
        let watcher = try await BoardWatcher(watching: folder, in: folderWatcher)
        let reader: BoardFolderReader
        do {
            reader = try await BoardFolderReader(
                readingFolder: folder,
                reportingTo: observer,
                readingVersionsWith: fileVersions
            )
        } catch {
            await watcher.stop()
            throw error
        }
        let feed = BoardFolderFeed(feeding: watcher, to: reader, keepingTaskIn: tasks)
        watcher.compareEachFile()
        return feed
    }

    /// Makes the stream and the task that gives each batch of a watcher to a reader.
    ///
    /// The task gives the reader the paths of each batch as FolderWatch gives them. A batch with a
    /// ``FolderChanges/compareReason`` holds the watched folder as its last path, and the reader then compares each
    /// file of the board.
    ///
    /// The end of the stream (a cancel of the loop of the caller) cancels the task. The task then stops the watcher,
    /// so that the FSEvents stream of the host does not watch the folder for this feed any more.
    ///
    /// - Parameters:
    ///   - watcher: The started watcher of the folder.
    ///   - reader: The reader of the board, after its load.
    ///   - tasks: The tasks of the host, where the task starts.
    private init(feeding watcher: BoardWatcher, to reader: BoardFolderReader, keepingTaskIn tasks: HostTasks) {
        let (changes, continuation) = AsyncStream<BoardFolderChange>.makeStream()
        let consumer = tasks.start(.folderChangeStream) {
            var reader = reader
            for await batch in watcher.batches {
                for change in await reader.changes(after: batch.paths) {
                    continuation.yield(change)
                }
            }
            await watcher.stop()
            continuation.finish()
        }
        continuation.onTermination = { _ in
            consumer.cancel()
        }
        self.changes = changes
        self.watcher = watcher
        self.consumer = consumer
    }
}

// MARK: - Reader

/// The board of one folder in memory, for the change stream of the folder: a ``LiveGraph``, or no board when the
/// folder has no `.kanban/` folder.
struct BoardFolderReader: Sendable {
    /// The folder that holds `.kanban/`: the folder that the watcher watches.
    private let folder: URL

    /// The event log of the board of the folder.
    private let log: EventLog

    /// Gets a call when each worker of the loader reads a file, or `nil` for no calls.
    private let observer: (any LoaderWorkerObserver)?

    /// The store of the iCloud conflict versions of the board files.
    private let fileVersions: any FileVersionSource

    /// The board in memory, or `nil` when the folder has no `.kanban/` folder.
    private var live: LiveGraph?

    /// `true` after a conflict check read each file of the board one time without an error: the check of the first
    /// batch that holds the board directory or the watched folder. After that, such a batch checks only the
    /// files that its compare finds changed, the same as ``BoardEngine``. With many boards, a check of each file of
    /// each board for each such batch is too slow.
    private var checkedEachFileForConflicts = false

    /// Loads the board of a folder, when the folder has a `.kanban/` folder.
    ///
    /// - Parameters:
    ///   - folder: The folder that holds `.kanban/`.
    ///   - observer: Gets a call when each worker of the loader reads a file, or `nil` for no calls.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files.
    /// - Throws: ``EventLogError/incompatibleBoard(directory:)`` when `.kanban/` is a board of the old Rust kanban.
    ///   ``EventLogError/fileSystem(path:detail:)`` when a folder or a file is there and cannot be read.
    init(
        readingFolder folder: URL,
        reportingTo observer: (any LoaderWorkerObserver)?,
        readingVersionsWith fileVersions: any FileVersionSource
    ) async throws(EventLogError) {
        self.folder = folder
        self.observer = observer
        self.fileVersions = fileVersions
        log = EventLog(repositoryAt: folder)
        live = try await Self.loadedBoard(of: log, reportingTo: observer)
    }

    /// Loads a board with the full parallel loader, when its `.kanban/` folder is there.
    ///
    /// - Parameters:
    ///   - log: The event log of the board.
    ///   - observer: Gets a call when each worker of the loader reads a file, or `nil` for no calls.
    /// - Returns: The board, or `nil` when the folder has no `.kanban/` folder.
    /// - Throws: ``EventLogError/incompatibleBoard(directory:)`` when `.kanban/` is a board of the old Rust kanban.
    ///   ``EventLogError/fileSystem(path:detail:)`` when a folder or a file is there and cannot be read.
    private static func loadedBoard(
        of log: EventLog,
        reportingTo observer: (any LoaderWorkerObserver)?
    ) async throws(EventLogError) -> LiveGraph? {
        guard hasBoardDirectory(log) else {
            return nil
        }
        try log.checkCompatibility()
        return try await LiveGraph.load(using: BoardLoader(reading: log, reportingTo: observer))
    }

    /// Tells if the `.kanban/` folder of a board is there. A regular file with that name is not a board, the same as
    /// for ``BoardStamp``.
    ///
    /// - Parameter log: The event log of the board.
    /// - Returns: `true` when `.kanban/` is a directory.
    private static func hasBoardDirectory(_ log: EventLog) -> Bool {
        FileStamp(ofItemAt: log.directory)?.isDirectory == true
    }

    /// Reads one batch of the watcher, and gives the changes of the board.
    ///
    /// The reader keeps only the paths of the board: a node log, the `.kanban/` folder, a node directory, and the
    /// watched folder (a batch that asks for a compare). Thus a batch with only the lock file, or only files outside
    /// `.kanban/`, reads no file and gives no change. A batch that cannot be read is recorded with swift-log and gives
    /// no change. The board in memory then does not change, and the compare of the next batch finds the change.
    ///
    /// The paths have the form that FSEvents gives (``FolderWatcher/eventPath(of:)``). The reader compares them by
    /// their canonical path (``Foundation/URL/canonicalPath``), which is the same for `/private/var/…` and `/var/…`. A
    /// path that comes in two batches is correct: the reader compares the signature of each file with the signature of
    /// its last read, so the second batch reads nothing again and gives no change.
    ///
    /// Before the read of the stamp, the reader merges the iCloud conflict versions of the changed files of the batch
    /// (``resolveConflicts(amongBoardPaths:)``). Thus the read gives the changes of the merged result, with the stamp
    /// after the merge.
    ///
    /// - Parameter paths: The changed paths of the batch.
    /// - Returns: The changes, or an empty list when the board did not change.
    mutating func changes(after paths: [URL]) async -> [BoardFolderChange] {
        let boardPaths = paths.filter(isBoardPath)
        guard !boardPaths.isEmpty else {
            return []
        }
        await resolveConflicts(amongBoardPaths: boardPaths)
        do {
            return try await changes(afterBoardPaths: boardPaths)
        } catch {
            Log.kanban.error(
                "The change stream of a board folder cannot read a batch of changed files",
                metadata: ["folder": "\(folder.path)", "paths": "\(boardPaths.map(\.path))", "error": "\(error)"]
            )
            return []
        }
    }

    /// Merges the iCloud conflict versions of the changed files of one batch, and marks them resolved (TestudoApp
    /// D179), with ``EventLog/resolveConflicts(ofFilesAt:scanningBoardDirectory:with:)``: the same call as a session.
    /// The call gets the board lock only when a file has a conflict version, so the merge is safe while a session of
    /// this process or of a different process writes the same board, and a board with no conflict gets no lock and no
    /// write.
    ///
    /// The watched folder stands for the board directory. The first batch that holds it checks each file of the board
    /// one time, the same as ``BoardEngine``. After that, such a batch checks only the files that its compare finds
    /// changed: the files that the apply reads again. While no board is in memory, such a batch checks each file, so
    /// that a new `.kanban/` folder gets its check before its load. A check that fails is recorded with swift-log, and
    /// the next batch of the file tries again.
    ///
    /// - Parameter paths: The changed paths of the board in the batch.
    private mutating func resolveConflicts(amongBoardPaths paths: [URL]) async {
        let checked = paths.map { path in path.canonicalPath == folder.canonicalPath ? log.directory : path }
        let holdsBoard = log.holdsBoardDirectory(checked)
        let scansBoard = holdsBoard && (live == nil || !checkedEachFileForConflicts)
        let isChecked = await resolveConflicts(
            in: checked,
            scanningBoardDirectory: scansBoard,
            addingChangedFiles: holdsBoard && !scansBoard
        )
        if scansBoard && isChecked {
            checkedEachFileForConflicts = true
        }
    }

    /// Merges the iCloud conflict versions of some changed files, and records a failure with swift-log
    /// (``EventLog/resolveConflicts(ofFilesAt:addingFiles:scanningBoardDirectory:with:recordingFailureAs:metadata:)``).
    ///
    /// - Parameters:
    ///   - paths: The changed paths, with the board directory in place of the watched folder.
    ///   - scansBoard: `true` when the board directory checks each file of the board.
    ///   - addsChangedFiles: `true` when the check also reads each file that the compare of the board in memory finds
    ///     changed.
    /// - Returns: `true` when the check ended with no error.
    private func resolveConflicts(
        in paths: [URL],
        scanningBoardDirectory scansBoard: Bool,
        addingChangedFiles addsChangedFiles: Bool
    ) async -> Bool {
        await log.resolveConflicts(
            ofFilesAt: paths,
            addingFiles: { () throws(EventLogError) in addsChangedFiles ? try changedFiles() : [] },
            scanningBoardDirectory: scansBoard,
            with: fileVersions,
            recordingFailureAs:
                "The change stream of a board folder cannot resolve a conflict of a board file in iCloud Drive",
            metadata: ["folder": "\(folder.path)"]
        )
    }

    /// Gives the log files that the compare of the board in memory finds changed: the files that the apply of a batch
    /// that holds the board directory reads again. The compare reads the signatures of the files, not their lines.
    ///
    /// - Returns: The log files, in the order of their refs. No files when no board is in memory.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    private func changedFiles() throws(EventLogError) -> [URL] {
        guard let live else {
            return []
        }
        return try live.changedRefs().sorted().map(log.fileURL(for:))
    }

    /// Reads one batch of paths of the board, and gives the changes of the board with the folder and the stamp.
    ///
    /// The reader reads the stamp entries of the board first (``BoardStamp/entries(ofBoardAt:)``), then the changed
    /// log files, then the stamp entries again. No entries tell that `.kanban/` is not there.
    ///
    /// A write between the two reads of the entries is in the files that the reader read, but not in the first stamp,
    /// and its own event later finds no change, because the reader read that file already. A subscriber that keeps
    /// the stamp and reads the board only when a stamp differs then shows old data (card ^82cjrrr). Thus, while the
    /// entries differ, the reader compares again the files whose entries differ, and reads the entries again. The
    /// changes then hold the stamp of the last read of the entries: the stamp of a read that no write came into. Each
    /// repeat needs a new write during the read before it, so the repeats end when the writes stop.
    ///
    /// - When `.kanban/` went away, the reader forgets the board and gives ``BoardFolderChange/Kind/boardRemoved``,
    ///   after the changes that it read before.
    /// - When `.kanban/` came, the reader loads the board and gives the changes of a new board.
    /// - Else the reader applies the changed files to the live graph, and compares the graph before and after.
    /// - When a repeat cannot read a file, the reader keeps the changes that it read before, and records the failure
    ///   with swift-log. Their stamp is not confirmed (``BoardStamp/init(digesting:confirmed:)``): it is never equal to
    ///   a stamp of the board, so a reader that keeps it reads the board again at its next check. The board in memory
    ///   keeps the old signature of that file, so the next event of the file gives its change too.
    /// - When `.kanban/` goes away during a repeat, the changes before have a stamp that is not confirmed too.
    ///
    /// - Parameter paths: The changed paths of the board.
    /// - Returns: The changes, or an empty list when the board did not change.
    /// - Throws: ``EventLogError`` when the first read of a folder or a file fails, or when a new `.kanban/` is a board
    ///   of the old Rust kanban.
    private mutating func changes(afterBoardPaths paths: [URL]) async throws(EventLogError) -> [BoardFolderChange] {
        guard var entries = BoardStamp.entries(ofBoardAt: folder) else {
            return forgetBoard().map { kind in BoardFolderChange(folder: folder, stamp: nil, kind: kind) }
        }
        var kinds = try await kinds(afterBoardPaths: paths)
        // `true` while the content of the reads holds each write of the last read of the entries.
        var isConfirmed = true
        while true {
            guard let next = BoardStamp.entries(ofBoardAt: folder) else {
                // `.kanban/` went away during the read: the changes before, then the remove. The content can be newer
                // than the entries of the read before, so their stamp is not confirmed.
                let stamp = BoardStamp(digesting: entries, confirmed: false)
                return kinds.map { kind in BoardFolderChange(folder: folder, stamp: stamp, kind: kind) }
                    + forgetBoard().map { kind in BoardFolderChange(folder: folder, stamp: nil, kind: kind) }
            }
            let changed = Self.changedPaths(from: entries, to: next, in: log)
            entries = next
            guard !changed.isEmpty else {
                break
            }
            do {
                kinds += try await self.kinds(afterBoardPaths: changed)
            } catch {
                Log.kanban.error(
                    "The change stream of a board folder cannot read again the files that changed during a read",
                    metadata: ["folder": "\(folder.path)", "paths": "\(changed.map(\.path))", "error": "\(error)"]
                )
                isConfirmed = false
                break
            }
        }
        let stamp = BoardStamp(digesting: entries, confirmed: isConfirmed)
        return kinds.map { kind in BoardFolderChange(folder: folder, stamp: stamp, kind: kind) }
    }

    /// Gives the paths whose stamp entries differ between two reads: each log file that is new, gone, or changed. A
    /// directory entry that differs (a directory that a tool replaced) gives the `.kanban/` directory, so that the
    /// reader compares each file.
    ///
    /// - Parameters:
    ///   - old: The entries of the first read.
    ///   - new: The entries of the second read.
    ///   - log: The event log of the board, for the paths.
    /// - Returns: The paths, or an empty list when the entries are the same.
    private static func changedPaths(
        from old: [String: FileStamp],
        to new: [String: FileStamp],
        in log: EventLog
    ) -> [URL] {
        let keys = Set(old.keys).union(new.keys).filter { key in !isSameEntry(old[key], new[key]) }
        if keys.contains(where: { key in old[key]?.isDirectory == true || new[key]?.isDirectory == true }) {
            return [log.directory]
        }
        return keys.sorted().map { key in log.directory.appending(path: key) }
    }

    /// Tells if two stamps of one key are of the same entry. A directory stays the same entry while it is the same
    /// item, also when a file in it is new or gone (``FileStamp/isSameEntry(as:)``): the files show that change.
    ///
    /// - Parameters:
    ///   - old: The stamp of the first read, or `nil` when the key was not there.
    ///   - new: The stamp of the second read, or `nil` when the key is not there.
    /// - Returns: `true` when the entry is the same.
    private static func isSameEntry(_ old: FileStamp?, _ new: FileStamp?) -> Bool {
        guard let old, let new else {
            return old == nil && new == nil
        }
        return new.isSameEntry(as: old)
    }

    /// Reads one batch of paths of a board whose `.kanban/` folder is there, and gives what changed.
    ///
    /// - Parameter paths: The changed paths of the board.
    /// - Returns: What changed, or an empty list when the board did not change.
    /// - Throws: ``EventLogError`` when a folder or a file cannot be read, or when a new `.kanban/` is a board of the
    ///   old Rust kanban.
    private mutating func kinds(afterBoardPaths paths: [URL]) async throws(EventLogError) -> [BoardFolderChange.Kind] {
        guard var current = live else {
            return try await loadNewBoard()
        }
        let before = current.graph
        let refs = paths.contains(where: isDirectory) ? try current.changedRefs() : try current.changedRefs(among: paths)
        guard !refs.isEmpty else {
            return BoardFolderDiff(before: before, after: before, naming: namedRefs(in: paths)).changes
        }
        _ = try await current.apply(changedPaths: refs.sorted().map(log.fileURL(for:)))
        _ = current.takeChanges()
        live = current
        return BoardFolderDiff(before: before, after: current.graph, naming: namedRefs(in: paths)).changes
    }

    /// Gives the refs whose log file a batch names and that is not there now. The file of a new task can go away before
    /// the reader reads it, and then only the path of the event tells of the task. A batch that names only a directory
    /// gives no such ref: nothing on the disk tells of that task.
    ///
    /// - Parameter paths: The changed paths of the board.
    /// - Returns: The refs.
    private func namedRefs(in paths: [URL]) -> Set<LocalRef> {
        Set(paths.filter { path in !FileManager.default.fileExists(atPath: path.path) }.compactMap(log.ref(ofFileAt:)))
    }

    /// Forgets the board after its `.kanban/` folder went away.
    ///
    /// - Returns: ``BoardFolderChange/Kind/boardRemoved``, or an empty list when the reader had no board.
    private mutating func forgetBoard() -> [BoardFolderChange.Kind] {
        guard live != nil else {
            return []
        }
        live = nil
        return [.boardRemoved]
    }

    /// Loads the board after a new `.kanban/` folder came.
    ///
    /// - Returns: ``BoardFolderChange/Kind/boardChanged``, ``BoardFolderChange/Kind/tasksChanged(_:)`` with the id of each
    ///   live task, and ``BoardFolderChange/Kind/tasksRemoved(_:)`` with the id of each tombstone.
    /// - Throws: ``EventLogError`` when a folder or a file cannot be read, or when `.kanban/` is a board of the old Rust
    ///   kanban.
    private mutating func loadNewBoard() async throws(EventLogError) -> [BoardFolderChange.Kind] {
        guard let loaded = try await Self.loadedBoard(of: log, reportingTo: observer) else {
            return []
        }
        live = loaded
        return BoardFolderDiff(before: Graph(), after: loaded.graph).changesOfEachNode
    }

    /// Tells if a changed path is a path of the board: a node log, or a directory whose files the reader compares.
    ///
    /// - Parameter path: The changed path.
    /// - Returns: `true` when the path is a path of the board.
    private func isBoardPath(_ path: URL) -> Bool {
        log.ref(ofFileAt: path) != nil || isDirectory(path)
    }

    /// Tells if a changed path is a directory whose files the reader compares: the `.kanban/` folder, a node directory
    /// in it (a tool moved the whole directory), or the watched folder (a batch that asks for a compare, or a real
    /// event of the folder itself).
    ///
    /// - Parameter path: The changed path.
    /// - Returns: `true` when the reader compares each file of the board for the path.
    private func isDirectory(_ path: URL) -> Bool {
        log.isBoardDirectory(at: path) || log.isNodeDirectory(at: path) || path.canonicalPath == folder.canonicalPath
    }
}

// MARK: - Diff

/// The changes between two graphs of one board, as ``BoardFolderChange/Kind`` values.
struct BoardFolderDiff {
    /// The graph before the change.
    let before: Graph

    /// The graph after the change.
    let after: Graph

    /// The refs that the batch names and whose log file is not there. A task of them that no graph has was made and went
    /// away before a read.
    var naming: Set<LocalRef> = []

    /// The changes, in this order: ``BoardFolderChange/Kind/boardChanged``, ``BoardFolderChange/Kind/tasksChanged(_:)``, and
    /// ``BoardFolderChange/Kind/tasksRemoved(_:)``. Each one is in the list only when it has content.
    ///
    /// The diff compares the two graphs with ``Graph/changedRefs(since:)``. When that compare cannot tell (a full
    /// reload builds the graph again with new slots), the diff compares each task ref of the two graphs: each live
    /// task of the new graph is changed, and the board is changed.
    var changes: [BoardFolderChange.Kind] {
        guard let refs = after.changedRefs(since: before) else {
            return changesOfEachNode
        }
        let boardChanged = refs.contains { ref in Self.isBoardRef(ref) }
        return kinds(boardChanged: boardChanged, changedRefs: refs.union(naming))
    }

    /// The changes when each node is changed: a new board, or a graph that a full reload built again.
    var changesOfEachNode: [BoardFolderChange.Kind] {
        kinds(boardChanged: true, changedRefs: allTaskRefs.union(naming))
    }

    /// Tells if a ref is a node of the board itself, and not a task or a comment: the board, a column, a tag, or an
    /// actor.
    ///
    /// - Parameter ref: The ref.
    /// - Returns: `true` when a change of the node gives ``BoardFolderChange/Kind/boardChanged``.
    private static func isBoardRef(_ ref: LocalRef) -> Bool {
        switch ref {
        case .board, .column, .tag, .actor: true
        case .task, .comment: false
        }
    }

    /// The ref of each task of the two graphs.
    private var allTaskRefs: Set<LocalRef> {
        Set([before, after].flatMap { graph in
            graph.allSlots.compactMap { slot in graph.node(at: slot, as: TaskNode.self)?.ref }
        })
    }

    /// Makes the list of what changed from the changed refs.
    ///
    /// - Parameters:
    ///   - boardChanged: `true` when a node of the board itself changed.
    ///   - refs: The changed refs.
    /// - Returns: The changes, in the order of ``changes``.
    private func kinds(boardChanged: Bool, changedRefs refs: Set<LocalRef>) -> [BoardFolderChange.Kind] {
        let removed = Set(refs.compactMap(removedTaskID))
        let changed = Set(refs.compactMap(changedTaskID)).subtracting(removed)
        let board: [BoardFolderChange.Kind] = boardChanged ? [.boardChanged] : []
        let tasks: [BoardFolderChange.Kind] = changed.isEmpty ? [] : [.tasksChanged(changed)]
        return board + tasks + (removed.isEmpty ? [] : [.tasksRemoved(removed)])
    }

    /// Gives the id of the task of a changed ref when that task is live after the change: the task of a task ref, or
    /// the task of a comment ref.
    ///
    /// - Parameter ref: The changed ref.
    /// - Returns: The ULID text of the task, or `nil` when the ref names no task that is live after the change.
    private func changedTaskID(of ref: LocalRef) -> String? {
        let task: ULID?
        switch ref {
        case .task(let id):
            task = id
        case .comment:
            task = taskOfComment(at: ref, in: after) ?? taskOfComment(at: ref, in: before)
        case .board, .column, .tag, .actor:
            task = nil
        }
        return task.flatMap { id in after.isLive(TaskNode.self, for: .task(id)) ? id.ulidString : nil }
    }

    /// Gives the id of a task ref whose task is not live after the change: its file went away, or it is a tombstone.
    ///
    /// The task does not have to be live before the change. A task can be made and deleted before the reader reads the
    /// first write, and a caller can know the task from a read of its own.
    ///
    /// - Parameter ref: The changed ref.
    /// - Returns: The ULID text of the task, or `nil` when the ref is not such a task.
    private func removedTaskID(of ref: LocalRef) -> String? {
        guard
            case .task(let id) = ref,
            !after.isLive(TaskNode.self, for: ref)
        else {
            return nil
        }
        return id.ulidString
    }

    /// Gives the task of a comment in a graph.
    ///
    /// - Parameters:
    ///   - ref: The ref of the comment.
    ///   - graph: The graph.
    /// - Returns: The ULID of the task, or `nil` when the graph has no such comment, or the comment has no task edge to
    ///   a task of this board.
    private func taskOfComment(at ref: LocalRef, in graph: Graph) -> ULID? {
        guard
            let slot = graph.slot(for: ref),
            let target = graph.node(at: slot, as: CommentNode.self)?.task
        else {
            return nil
        }
        switch target {
        case .slot(let taskSlot):
            return graph.node(at: taskSlot, as: TaskNode.self)?.id
        case .unresolved(.local(.task(let id))):
            return id
        case .unresolved:
            return nil
        }
    }
}
