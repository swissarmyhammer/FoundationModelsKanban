import FolderWatch
import Foundation
import FoundationModels
import FoundationModelsExtras
import Logging

/// The host of the kanban boards of one process: one engine for each board, and one session view for each working
/// directory (divergence.md §16).
///
/// One process runs many sessions at the same time, and each session has its own working directory. The host makes
/// each board load one time only: it keys each board by the file identity of the folder that holds `.kanban/` (its
/// device and its inode), not by the text of its path. A board that is the current board of one session and a related
/// board of another session is the same engine, with one live graph, one file watcher, one serial gate, one search,
/// and one change feed. Two sessions that open the same board at the same time wait for one load.
///
/// The boards are fully cached: a loaded board stays in memory until the process ends, also when its last session
/// closes. A read reads memory only. A write goes to the log files and to memory in the same commit, so each other
/// session sees it at once. The file watcher of each board brings the changes from outside the process into memory
/// while a session view holds the board: the board of the working directory of the view, and each related board that a
/// call of the view loaded. When the last view that holds a board closes, the file watches of the board stop, and the
/// board stays in memory. When a view holds it again, its watches start again, and the board reads again only the files
/// that changed while it was not watched (the ruling of 2026-12-09, "Keep in memory, stop watching", card ^r5v2k7m).
///
/// The host package of the process (FoundationModelsACPAgent) makes the one host, one time, with the one
/// ``FolderWatcher`` of the process, and gives it to each package and to the app that need it (divergence.md §50).
/// Each host loads its own copy of a board, so a second host loads each board a second time, and it logs a warning
/// (``init(watchingWith:)``). Get a session view with ``session(workingDirectory:actor:)``:
///
/// ```swift
/// // The host package:
/// let folderWatcher = FolderWatcher()
/// let host = KanbanHost(watchingWith: folderWatcher)
///
/// // Each user of the host:
/// let graph = try await host.session(workingDirectory: folder, actor: "Claude Code")
/// ```
public actor KanbanHost {
    /// The readers, the clock, the ULID source, the writer, and the observers of the boards of the host.
    nonisolated let configuration: HostConfiguration

    /// The one folder watcher of the host: one FSEvents stream for each folder that a file watcher of the host watches,
    /// the board directories, the scan places, the boards that could not load, and the folders that a path ref named
    /// (divergence.md §16). fseventsd can refuse a stream when a process has too many, so the host does not start one
    /// for each folder. The host package gives the same watcher to each other package of the process that watches
    /// folders.
    public nonisolated let folderWatcher: FolderWatcher

    /// Finds the related boards (plan.md §6.6). ``configure(locator:embedder:)`` can change it before the
    /// first session.
    private(set) var locator: BoardLocator

    /// The embedder of the search of each board, or `nil` for BM25 and trigram only.
    private var embedder: (any PooledEmbedding)?

    /// The engine of each board, by the identity of its repo directory: loaded, or loading.
    private var engines: [FolderIdentity: EngineSlot] = [:]

    /// The holds and the state of the file watches of each engine that a caller held, by the number of the engine
    /// (``BoardEngine/number``, card ^r5v2k7m). Each start and each stop of the watches of one engine runs as one step
    /// of its chain (``runWatchStep(of:)``), one after the other.
    private var watchControls: [UInt64: EngineWatchControl] = [:]

    /// The number of the last engine that the host loaded (``BoardEngine/number``). Each load gets the next number, so
    /// no number comes two times, also after a retired engine is gone.
    private var lastEngineNumber: UInt64 = 0

    /// The number of the last hold that the host gave (``EngineHold``). Each hold gets the next number.
    private var lastHoldNumber: UInt64 = 0

    /// Each engine that the host let go of because its folder moved away from its root path (divergence.md §16,
    /// Gap 6). The host does not keep an engine alive: a session view that still holds the engine keeps it until the
    /// view follows the move. ``close()`` closes each engine that is still alive, so that its subscriptions end.
    private var retiredEngines: [Weak<BoardEngine>] = []

    /// Each related board whose last load failed, by the identity of its repo directory (divergence.md Q7). A related
    /// load of such a board gives the same error again, with no read of a file, until the file watcher of the board
    /// sees a change.
    private var unloadableBoards: [FolderIdentity: UnloadableBoard] = [:]

    /// The index of the last scan of each list of scan places, and when it can serve a call with no new scan
    /// (plan.md §6.6, index life; divergence.md §16, Gap 1).
    private var scanCache = ScanCache()

    /// The scan of each list of scan places that runs now, by the canonical path of each place in scan order. A call
    /// that needs the index of the places while their scan runs waits for the index of that scan, and does not start
    /// a second scan.
    private var runningScans: [[String]: RunningScan] = [:]

    /// The users and the file watch of each scan place that a scan watched or that a session view used, by the
    /// canonical path of the place (card ^xgnsy06). Each start and each stop of the watch of a place runs as one step
    /// of its chain (``queuePlaceStep(of:)``), one after the other.
    private var scanPlaces: [String: ScanPlaceState] = [:]

    /// The scan places that each hold of the current board of a session view counts as a user, by the hold. The
    /// release of the hold takes away the same places.
    private var sessionPlaces: [EngineHold: [String]] = [:]

    /// What git told about each folder that a path ref named, and the file watcher that keeps it current, by the
    /// canonical path of the folder (divergence.md §16, Gap 1; divergence.md X4). A later call with the same path ref
    /// runs no `git`, and a later ref with the key of such a board resolves to it when the scan index has no copy with
    /// the key. A change that the watcher sees of the repo folder, its `.git` entry, or its git config removes the
    /// entry, the same as the scan index forgets the key of a repo.
    private var knownFolders: [String: KnownFolder] = [:]

    /// The session views that use each folder of ``knownFolders``, by the canonical path of the folder (card
    /// ^xgnsy06): the views whose calls named the folder by a path ref or by the key of its board. When the last of
    /// them lets go, the watch of the folder stops, and its record stays (``pausedFolders``).
    private var knownFolderUsers: [String: Set<ViewUseOwner>] = [:]

    /// The record of each folder that a path ref named and that no session view uses, by the canonical path of the
    /// folder (card ^xgnsy06). It has no watch. The next ref that names the folder, by its path or by the key of its
    /// board, starts the watch again first, and then compares the folder with the mark of the record
    /// (``resumedKnownFolder(at:usedBy:)``). When the watch cannot start, the record stays here.
    private var pausedFolders: [String: PathRefRecord] = [:]

    /// The session views that asked for each related board that did not load, by the identity of its repo directory
    /// (card ^xgnsy06). When the last of them lets go, the host forgets a board that it keeps as such, and stops its
    /// watch: the next load reads the files again.
    private var unloadableUsers: [FolderIdentity: Set<ViewUseOwner>] = [:]

    /// The file watcher of the parent folder of each current board of a session outside git, by the identity of the
    /// root directory of the board (divergence.md M9). A `git init` in the root directory shows in this watcher, and
    /// the host then gives the engine the git key. Thus a read runs no `git`.
    private var bareBoardWatches: [FolderIdentity: BoardWatch] = [:]

    /// The session views that get the changes of the boards, by their object identity. The host does not keep a view
    /// alive.
    private var views: [ObjectIdentifier: Weak<KanbanGraph>] = [:]

    /// The file watcher of each change stream of a board folder (``boardChanges(inFolder:)``). The host does not keep
    /// a watcher alive: the task of its stream keeps it until the stream ends. ``close()`` stops each watcher that is
    /// still alive, so that its stream ends, and the tasks of the host (``tasks``) hold the task of the stream.
    private var folderFeedWatchers: [Weak<BoardWatcher>] = []

    /// The tasks of the host and of its engines that run now (card ^tz2k7k4). ``close()`` waits until none runs.
    nonisolated let tasks = HostTasks()

    /// `true` after the start of ``close()``: no file watcher starts, no change round runs, and each new session, each
    /// call, and each hold fails with ``KanbanHostClosedError``.
    private var isClosed = false

    /// `true` after a close started the stop of each part of the host (``stopBoardWork()``).
    private var didStopBoardWork = false

    /// The number of calls of the session views of the host that run now (``callDidStart()``). ``close()`` waits
    /// until it is zero.
    private var runningCalls = 0

    /// The signal of each close that waits until no call runs (``waitForRunningCalls()``). The end of the last call
    /// finishes each of them.
    private var callEndSignals: [AsyncStream<Never>.Continuation] = []

    /// The number of closes that wait now until no call runs. A close that a cancel ends stops the parts of the host
    /// only when no other close waits for the calls.
    private var closesWaitingForCalls = 0

    /// `true` for a host of ``init(watchingWith:)``: the host is in ``liveAppHostCount``.
    private nonisolated let isAppHost: Bool

    /// Makes the one host of the process, with the default configuration: the git readers, the system clock, the
    /// system ULIDs, the default locator, no embedder, the log writer of the files, and the iCloud conflict versions.
    ///
    /// The host package of the process calls it one time, and gives the host to each package and to the app that
    /// need it. The host makes no ``FolderWatcher`` of its own. The host package makes one watcher for the process, and
    /// gives it to the host and to each other package of the process that watches folders, so that the process has
    /// one FSEvents stream.
    ///
    /// When a different host of this initializer is alive, the new host logs a warning on ``Log/kanban`` that names
    /// the fix: the rule is more than one live host of this initializer (divergence.md §50, the decision of
    /// 2026-12-09). The warning comes in each build, and it stops nothing.
    ///
    /// - Parameter folderWatcher: The one folder watcher of the process.
    public init(watchingWith folderWatcher: FolderWatcher) {
        self.init(configuration: HostConfiguration(), watchingWith: folderWatcher, warningTo: Log.kanban)
    }

    /// Makes a host with a configuration. A test makes its own host, so that it can give fake readers and close the
    /// host at the end. The host is in ``liveAppHostCount`` only when it gets a `warningTo:` logger.
    ///
    /// - Parameters:
    ///   - configuration: The readers, the clock, the ULID source, the writer, and the observers.
    ///   - folderWatcher: The folder watcher of the host. Hosts that share one watcher share one FSEvents stream. A
    ///     close of the host stops the watches of the host, and the watcher stays for its other users.
    ///   - logger: Gets the warning of a second live host of an app, or `nil` for a host that is not in
    ///     ``liveAppHostCount``. Only ``init(watchingWith:)`` and the tests of the count give a logger.
    init(configuration: HostConfiguration, watchingWith folderWatcher: FolderWatcher, warningTo logger: Logger? = nil) {
        self.configuration = configuration
        self.folderWatcher = folderWatcher
        locator = configuration.locator
        embedder = configuration.embedder
        isAppHost = logger != nil
        if let logger {
            LiveAppHosts.add(warningTo: logger)
        }
    }

    deinit {
        if isAppHost {
            LiveAppHosts.remove()
        }
    }

    /// Sets the locator of the related boards and the embedder of the search. Call it one time when the process starts,
    /// before the first session.
    ///
    /// - Parameters:
    ///   - locator: Finds the related boards: it holds the extra search roots (plan.md §6.6).
    ///   - embedder: The embedder of `searchTasks`, for example a `PooledEmbedder`, or `nil` for a search with BM25
    ///     and trigram only, which needs no model (plan.md §6.4).
    public func configure(locator: BoardLocator, embedder: (any PooledEmbedding)?) {
        precondition(engines.isEmpty, "Configure the kanban host before the first session loads a board")
        self.locator = locator
        self.embedder = embedder
    }

    /// Makes the session view of a working directory, and loads its board before it returns (divergence.md §16,
    /// Gap 2).
    ///
    /// The board of the session is the `.kanban/` directory of the top folder of the worktree of the working
    /// directory (``BoardKey/worktreeTop(of:)``). The host finds the engine of that board, or makes it and loads the
    /// board: the key of the repo (with a first commit when the repo has no commit), the file watcher, and the log
    /// files, at the same time. A second session on the same board waits for the same load. Outside git, the board is
    /// in the nearest folder, from the working directory up, that has a `.kanban/`, else in the working directory, and
    /// its key is its board ID (divergence.md M9).
    ///
    /// - Parameters:
    ///   - workingDirectory: The working directory of the session.
    ///   - actor: The name of the session actor: the actor of each change that the session writes. Give each session
    ///     its own actor, so that `undoChange(input: {})` stays in its session. `nil` gives the name of the OS user.
    /// - Returns: The session view. Its calls with no board go to the board of the working directory.
    /// - Throws: ``KanbanError/incompatibleBoard(directory:)`` when the `.kanban/` directory is a board of the old
    ///   Rust kanban (divergence.md Q6). ``KanbanError/invalidSlug(name:)`` when the actor name gives an empty slug.
    ///   An I/O fault when git cannot give the top folder or the key, when a log file cannot be read, or when the
    ///   file watcher cannot start. ``KanbanHostClosedError`` after the start of ``close()``, also when the close
    ///   starts during the load: then the session gets no view.
    public func session(workingDirectory: URL, actor: String?) async throws -> KanbanGraph {
        try callDidStart()
        defer { callDidFinish() }
        let view = try KanbanGraph(
            host: self,
            owningHost: false,
            workingDirectory: workingDirectory,
            actingAs: KanbanGraph.sessionActor(named: actor),
            locatedBy: locator
        )
        try await tasks.runAsWork {
            try await Self.mappingCallFailure {
                try await view.prepareBoard()
            }
        }
        return view
    }

    /// Reads the board of a folder that has no open session, for example to give its tasks to Spotlight (TestudoApp
    /// D214).
    ///
    /// The read opens no session, loads no engine, starts no file watcher, takes no lock, runs no git, and writes no
    /// file. Thus a git repo with no commit gets no first commit. The read is safe while a session writes the same
    /// board: a torn last line of a log file and a transaction that is not complete in all its log files do not show
    /// (divergence.md Q23).
    ///
    /// The read loads only this board. A dependency on a task of a different board gives the URI text of that task,
    /// and an assignee that is an actor of a different board is left out. The board key of the dependency markers
    /// is the key that the board log recorded at the last write, not the key that git gives now
    /// (``BoardSnapshot/Task/dependsOn``).
    ///
    /// The snapshot holds the stamp of the board at the start of the read (``BoardSnapshot/stamp``). Compare it with
    /// ``boardStamp(ofFolder:)`` to know if the board changed after the read.
    ///
    /// - Parameter folder: The folder that holds `.kanban/`. The read does not go up to a parent folder, and it does
    ///   not ask git for the top folder of the worktree.
    /// - Returns: ``BoardRead/noBoard`` when the folder has no `.kanban/` folder, else the snapshot of the board.
    /// - Throws: ``KanbanError/incompatibleBoard(directory:)`` when the `.kanban/` folder is a board of the old Rust
    ///   kanban, as for a session (divergence.md Q6). An I/O fault when a folder or a log file cannot be read.
    public nonisolated func readBoard(inFolder folder: URL) async throws -> BoardRead {
        try await Self.mappingCallFailure {
            try await BoardRead(readingFolder: folder, reportingTo: configuration.workerObserver)
        }
    }

    /// Gives a cheap stamp of the board of a folder, so that a reader that holds a ``BoardSnapshot`` reads the board
    /// again only after a change (TestudoApp D214). Compare the stamp with ``BoardSnapshot/stamp``.
    ///
    /// The call reads no log file: it lists the node directories and calls `stat` on each log file. It opens no
    /// session, takes no lock, runs no git, and writes no file. A change of a task, a column, or another node, a new
    /// log file, and a removed log file each change the stamp. The lock of a session does not change it.
    /// ``BoardStamp`` states the limit of the stamp.
    ///
    /// - Parameter folder: The folder that holds `.kanban/`. The call does not go up to a parent folder.
    /// - Returns: The stamp, or `nil` when the folder has no `.kanban/` folder (no board).
    public nonisolated func boardStamp(ofFolder folder: URL) -> BoardStamp? {
        BoardStamp(ofBoardAt: folder)
    }

    /// Gives the log files of the board of a folder that `emptyTrash` removed for good, but that are on the disk again,
    /// for example after a late sync from a second Mac (divergence.md §39). A doctor can call it and show one line for
    /// each file. The engine reads each event of such a file as purged, so the file changes nothing on the board.
    ///
    /// The call reads the board as ``readBoard(inFolder:)`` does: it opens no session, loads no engine, starts no file
    /// watcher, takes no lock, runs no git, and writes no file. It shows nothing and removes nothing.
    ///
    /// - Parameter folder: The folder that holds `.kanban/`. The call does not go up to a parent folder.
    /// - Returns: The URL of each such log file, sorted by the local ref of its node. A folder with no `.kanban/`
    ///   folder, and a board with no such file, give none.
    /// - Throws: ``KanbanError/incompatibleBoard(directory:)`` when the `.kanban/` folder is a board of the old Rust
    ///   kanban, as for a session (divergence.md Q6). An I/O fault when a folder or a log file cannot be read.
    public nonisolated func purgedFiles(inFolder folder: URL) async throws -> [URL] {
        try await Self.mappingCallFailure {
            guard BoardStamp(ofBoardAt: folder) != nil else {
                return []
            }
            let log = EventLog(repositoryAt: folder)
            try log.checkCompatibility()
            return try await BoardLoader(reading: log, reportingTo: configuration.workerObserver).returnedPurgedFiles()
        }
    }

    /// Gives a stream of the changes of the board of a folder that has no open session, for example to keep the tasks
    /// of the folder current in Spotlight (TestudoApp D214).
    ///
    /// The stream works for a folder with no open session. It opens no session, loads no engine, and runs no git. It
    /// keeps its own copy of the board in memory, and gets the changes from a file watcher on the folder, on the one
    /// FSEvents stream of the host. Thus it gives the changes of a session of this process, of a different process
    /// (for example the `sah` tools), and of each other writer of the log files. A write of the lock file only gives
    /// no change.
    ///
    /// The stream merges the iCloud conflict versions of a log file, the same as a session (TestudoApp D179): a board
    /// in iCloud Drive gets them when two Macs write the same log. This merge is the only write of the stream. It
    /// writes the merged log under the board lock, with the same code as a session, so it is safe while a session of
    /// this process or of a different process writes the same board. Before each read of a batch, the stream checks
    /// the changed files of the batch for conflict versions. The first check after the start checks each file of the
    /// board. A board with no conflict version gets no lock and no write. The stream then gives the changes of the
    /// merged result: ``BoardFolderChange/Kind/tasksChanged(_:)`` with the id of each task whose log got lines of a
    /// conflict version, with the stamp of the board after the merge. A merge that fails is recorded with swift-log,
    /// and the next change of the file tries again.
    ///
    /// Each change holds the folder (the URL that the caller gave) and the stamp of the board after the change
    /// (``BoardFolderChange/stamp``), or no stamp when `.kanban/` went away. When nothing changed after the change,
    /// the stamp is equal to the stamp that ``boardStamp(ofFolder:)`` gives now.
    ///
    /// The stream starts after the board read. It gives no change for the board as it is at the start: read the board
    /// with ``readBoard(inFolder:)`` first. When `.kanban/` goes away, the stream gives
    /// ``BoardFolderChange/Kind/boardRemoved`` and continues. When a new `.kanban/` comes, it gives
    /// ``BoardFolderChange/Kind/boardChanged`` and ``BoardFolderChange/Kind/tasksChanged(_:)`` with the id of each
    /// task. The stream ends when the caller cancels the task of its loop, and the file watcher then stops.
    ///
    /// - Parameter folder: The folder that holds `.kanban/`. It must exist, but it does not have to hold `.kanban/`
    ///   yet. The stream does not go up to a parent folder.
    /// - Returns: The stream of the changes.
    /// - Throws: ``KanbanError/incompatibleBoard(directory:)`` when the `.kanban/` folder is a board of the old Rust
    ///   kanban. An I/O fault when a folder or a log file cannot be read, or when the file watcher cannot start.
    ///   ``FolderWatchError/cancelled`` when the caller cancels its task while the file watcher starts.
    public func boardChanges(inFolder folder: URL) async throws -> AsyncStream<BoardFolderChange> {
        try await startBoardFolderFeed(inFolder: folder).changes
    }

    /// The state of each folder that the folder watcher of the host watches now (``FolderWatcher/states``): whether an
    /// event proved that the system gives the changes of the folder (``FolderWatchState``).
    ///
    /// The folders are the `.kanban/` folder of each loaded board (or its repo folder until `.kanban/` is there), the
    /// folder of each ``boardChanges(inFolder:)``, the folders that the host watches to find related boards, and each
    /// folder of each other package that shares ``folderWatcher``. Each path has the form that FSEvents gives
    /// (``FolderWatcher/eventPath(of:)``), for example `/private/tmp/…/` for `/tmp/…`.
    ///
    /// While a folder is not live, a change of a different process can be missing until the proof comes. To get the
    /// proof, the folder watcher sets the mode of the folder to its present mode. This is a write to a folder of the
    /// user: it changes the status change time of the folder, and nothing else. See ``FolderWatchState``.
    public nonisolated var watchedFolders: [URL: FolderWatchState] {
        folderWatcher.states
    }

    /// Gives ``watchedFolders`` now, and again after each change: a new folder, a folder that is not watched any more, or
    /// a different state.
    ///
    /// When the host starts to watch one more folder and a new stream starts for it, a live folder stays live only when
    /// the folder watcher can keep its proof. It cannot when no folder or a different folder is at its path, when the
    /// disk has the folder at a different path, when its volume or a volume that is mounted inside it has no event log,
    /// when the system cannot list the mounted volumes, or when the history of the new stream does not reach back to
    /// the last event that the old stream gave. Then the folder is not live until a new proof comes. No folder keeps
    /// its proof at a new stream that is not for a watch: after a stop of a watch, or after a change of the watched
    /// folders (``FolderWatcher``, "The proofs that a new stream keeps").
    ///
    /// - Returns: The states of all the watched folders. A slow reader gets only the newest states. The stream ends when
    ///   the caller cancels the task of its loop.
    public nonisolated func watchedFolderChanges() -> AsyncStream<[URL: FolderWatchState]> {
        folderWatcher.stateChanges()
    }

    /// Starts the change stream of the board of a folder (``boardChanges(inFolder:)``), and records its watcher, so
    /// that ``close()`` stops it.
    ///
    /// - Parameter folder: The folder that holds `.kanban/`.
    /// - Returns: The feed of the stream.
    /// - Throws: The errors of ``boardChanges(inFolder:)``. ``KanbanHostClosedError`` after the start of ``close()``:
    ///   then no watcher starts, or the watcher of a feed whose start ran during the close stops again.
    func startBoardFolderFeed(inFolder folder: URL) async throws -> BoardFolderFeed {
        try checkOpen()
        let feed = try await Self.mappingCallFailure {
            try await BoardFolderFeed.start(
                watching: folder,
                in: folderWatcher,
                keepingTaskIn: tasks,
                reportingTo: configuration.workerObserver,
                readingVersionsWith: configuration.fileVersions
            )
        }
        guard !isClosed else {
            await feed.watcher.stop()
            throw KanbanHostClosedError()
        }
        folderFeedWatchers.removeGoneObjects()
        folderFeedWatchers.append(Weak(object: feed.watcher))
        return feed
    }

    /// Runs the body of a public call, and gives each error of the body that the caller can correct as its
    /// ``KanbanError`` (``KanbanError/init(callFailure:)``). An I/O fault that the caller cannot correct stays as it
    /// is.
    ///
    /// - Parameter body: The work of the call.
    /// - Returns: The value of the body.
    /// - Throws: The ``KanbanError`` of the error of the body, else the error of the body.
    private nonisolated(nonsending) static func mappingCallFailure<Value>(
        _ body: nonisolated(nonsending) () async throws -> Value
    ) async throws -> Value {
        do {
            return try await body()
        } catch {
            throw KanbanError(callFailure: error) ?? error
        }
    }

    // MARK: - Engines

    /// Gives the engine of a board, and loads the board when no engine has it yet (divergence.md §16). The caller
    /// holds the engine until it releases the hold (``release(_:)``, card ^r5v2k7m).
    ///
    /// The host finds the engine by the identity of the repo directory, so each path to the folder gives the same
    /// engine. The host stores the load task in its table before it waits, so a second caller waits for the same
    /// load. The load runs outside the host, so boards load at the same time. A load that fails leaves no engine, and
    /// the next caller loads again.
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo of the board.
    ///   - knownKey: The key of the board when the caller knows it, or `nil` to read it from git.
    /// - Returns: The engine and the hold of the caller. The file watcher of the engine runs.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when the folder cannot be read. An error of the load.
    func engine(ofBoardAt root: URL, knownKey: BoardKey? = nil) async throws -> HeldEngine {
        try await engine(identifiedBy: try FolderIdentity(of: root), at: root, knownKey: knownKey)
    }

    /// Gives the engine of the current board of a session, as ``engine(ofBoardAt:knownKey:)`` does with no known key.
    /// When the key of the board is a board ID (a board outside git), the host also watches the folder of the board
    /// for a `git init` (``watchGitInit(of:)``, divergence.md M9).
    ///
    /// - Parameter root: The root directory of the board: the top folder of the worktree, or the folder of a board
    ///   outside git.
    /// - Returns: The engine and the hold of the caller.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when the folder cannot be read. An error of the load.
    func engine(ofSessionBoardAt root: URL) async throws -> HeldEngine {
        let held = try await engine(ofBoardAt: root)
        await usePlaces(around: root, by: held.hold)
        await watchGitInit(of: held.engine)
        return held
    }

    /// Gives the engine of a related board, as ``engine(ofBoardAt:knownKey:)`` does, and marks a board that cannot
    /// load (divergence.md Q7).
    ///
    /// When the load fails, the host keeps the error and starts a file watcher on the board. Each later related load
    /// of the board gives the same error with no read of a file, until the watcher sees a change of the board: the
    /// next load after the change reads the files again. An incompatible (Rust) board is not marked, because its error
    /// stops each call (divergence.md Q6). A cancel of the caller does not stop a load, which runs in a task of the
    /// host, so a cancelled call marks the board too.
    ///
    /// The host counts the session view of the call as a user of a board that does not load (``unloadableUsers``),
    /// before the load starts. When no session view uses the board any more, the host forgets it
    /// (``releaseUses(of:)``). When each such view let go before the host could mark the board, the host does not mark
    /// it.
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo of the board.
    ///   - knownKey: The key of the board when the caller knows it, or `nil` to read it from git.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    /// - Returns: The engine and the hold of the caller.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when the folder cannot be read. An error of the load, or
    ///   the kept error of the last load while the board did not change.
    func relatedEngine(
        ofBoardAt root: URL,
        knownKey: BoardKey?,
        usedBy owner: ViewUseOwner? = nil
    ) async throws -> HeldEngine {
        let identity = try FolderIdentity(of: root)
        if let owner {
            unloadableUsers[identity, default: []].insert(owner)
        }
        if engines[identity] == nil, let board = unloadableBoards[identity] {
            throw board.error
        }
        do {
            let held = try await engine(identifiedBy: identity, at: root, knownKey: knownKey)
            unloadableUsers[identity] = nil
            return held
        } catch {
            await markUnloadable(identity, at: root, failingWith: error, usedBy: owner)
            throw error
        }
    }

    /// Gives the engine of a board by the identity of its repo directory, loads the board when no engine has it yet,
    /// and holds the engine for the caller (``hold(_:)``).
    ///
    /// The folder of an engine that no view held can move while no watcher runs. Then the identity gives the engine,
    /// but its root path does not hold the folder any more: the host retires the engine (``retire(_:)``), and loads the
    /// folder again at its new path. Thus no engine reads the files at a path that holds a different folder.
    ///
    /// A caller that knows the key read it from git after the engine loaded: the scan, or a path ref whose record
    /// expired. When that key is not the key of the engine, the engine takes it (``BoardEngine/changeKey(to:)``,
    /// divergence.md M9). For example, a `git init` in the folder of a loaded board outside git gives the git key with
    /// no restart.
    ///
    /// - Parameters:
    ///   - identity: The identity of the root directory.
    ///   - root: The root directory of the repo of the board.
    ///   - knownKey: The key of the board when the caller knows it, or `nil` to read it from git.
    /// - Returns: The engine and the hold of the caller.
    /// - Throws: An error of the load. A ``FolderWatchError`` when the watcher of the engine cannot start again
    ///   (``BoardWatcher/init(watching:in:)``); then the caller holds nothing.
    private func engine(
        identifiedBy identity: FolderIdentity,
        at root: URL,
        knownKey: BoardKey?
    ) async throws -> HeldEngine {
        try checkOpen()
        var engine = try await lookUpEngine(identifiedBy: identity, at: root, knownKey: knownKey)
        if !engine.isAtRoot {
            await retire(engine)
            engine = try await lookUpEngine(identifiedBy: identity, at: root, knownKey: knownKey)
        }
        let hold = try await hold(engine)
        if let knownKey {
            await engine.changeKey(to: knownKey)
        }
        return HeldEngine(engine: engine, hold: hold)
    }

    /// Gives the engine of a board from the table: the loaded engine, the engine of the load that runs now, or the
    /// engine of a new load.
    ///
    /// - Parameters:
    ///   - identity: The identity of the root directory.
    ///   - root: The root directory of the repo of the board.
    ///   - knownKey: The key of the board when the caller knows it, or `nil` to read it from git.
    /// - Returns: The engine.
    /// - Throws: An error of the load.
    private func lookUpEngine(
        identifiedBy identity: FolderIdentity,
        at root: URL,
        knownKey: BoardKey?
    ) async throws -> BoardEngine {
        switch engines[identity] {
        case .loaded(let engine): engine
        case .loading(let load): try await load.value
        case nil: try await startLoad(ofBoardAt: root, identity: identity, knownKey: knownKey)
        }
    }

    /// Checks that the host is open.
    ///
    /// - Throws: ``KanbanHostClosedError`` after the start of ``close()``.
    func checkOpen() throws(KanbanHostClosedError) {
        guard !isClosed else {
            throw KanbanHostClosedError()
        }
    }

    /// Records the start of a call of a session view of the host, or of the board load of a new session (card
    /// ^tz2k7k4). ``close()`` waits until each call that started has ended (``callDidFinish()``).
    ///
    /// - Throws: ``KanbanHostClosedError`` after the start of ``close()``: then the call does not run.
    func callDidStart() throws(KanbanHostClosedError) {
        try checkOpen()
        runningCalls += 1
    }

    /// Records the end of a call of a session view, after the view let go of the holds of the call. When no call runs,
    /// each close that waits for the calls goes on.
    func callDidFinish() {
        runningCalls -= 1
        guard runningCalls == 0 else {
            return
        }
        for signal in callEndSignals {
            signal.finish()
        }
        callEndSignals = []
    }

    /// Waits until no call of a session view of the host runs, or until the waiting task is cancelled.
    private func waitForRunningCalls() async {
        while runningCalls > 0, !Task.isCancelled {
            let (callsEnded, signal) = AsyncStream<Never>.makeStream()
            callEndSignals.append(signal)
            // The loop has no element: it ends at the finish of the signal, or at a cancel of this task.
            for await _ in callsEnded {}
        }
    }

    // MARK: - Held boards

    /// Gives a new hold of an engine to a caller, and makes the file watches of the engine run (card ^r5v2k7m).
    ///
    /// The hold is in the table before the first wait, so a stop that runs later sees it. Then the hold runs one step of
    /// the chain of the engine (``runWatchStep(of:)``), and waits for it: after each earlier step, for example a stop
    /// of the watches that runs now. When the watches of the engine do not run, the step starts them
    /// (``BoardEngine/startWatching(in:)``). A closed host starts no watcher.
    ///
    /// A start of the watcher also compares the files of the board with memory, inside the gate of the board, before
    /// the step ends. Thus each read of the caller has each change of a file from the time when no watcher ran. The
    /// step can take that gate with no risk of a deadlock: a start comes only when no caller held the engine, and no
    /// call and no change round holds the gate of an engine that no caller holds.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: The hold. Give it to ``release(_:)`` when the caller does not use the engine any more.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``). Then the
    ///   caller holds nothing, and the next hold starts the watcher again. The start runs in a task of the host, so a
    ///   cancel of the caller does not end it. ``KanbanHostClosedError`` after the start of ``close()``, also when
    ///   the close started during the step: then the caller holds nothing. A hold after the start of the close queues
    ///   no step and calls no observer.
    private func hold(_ engine: BoardEngine) async throws -> EngineHold {
        try checkOpen()
        let key = engine.number
        lastHoldNumber += 1
        let hold = EngineHold(engine: key, number: lastHoldNumber)
        var control = watchControls[key] ?? EngineWatchControl(engine: engine, isWatching: !isClosed)
        control.holds.insert(hold.number)
        watchControls[key] = control
        if control.runningSteps > 0 {
            configuration.loadObserver?.boardHoldWillWait(at: engine.root)
        }
        if case .failure(let error) = await runWatchStep(of: key) {
            await release(hold)
            throw error
        }
        guard !isClosed else {
            await release(hold)
            throw KanbanHostClosedError()
        }
        return hold
    }

    /// Lets go of a hold of an engine (card ^r5v2k7m). When no hold of the engine is left, its file watches stop, and
    /// the board stays in memory: the release runs one step of the chain of the engine, and waits for it. A second
    /// release of the same hold, and a release of a hold of a retired engine, do nothing.
    ///
    /// A session view lets go of its holds only after its last call ended, and each write of a board runs inside a
    /// call of a view that holds the board. Thus no write of a view is in flight when the watches of the board stop.
    /// The step of a release waits for no serial gate, so a caller that holds a gate can release. After the start of
    /// ``close()``, a release only lets go of the hold: it queues no step, because the close stops each watch itself.
    ///
    /// - Parameter hold: The hold.
    func release(_ hold: EngineHold) async {
        await releasePlaces(of: hold)
        guard watchControls[hold.engine]?.holds.remove(hold.number) != nil, !isClosed else {
            return
        }
        _ = await runWatchStep(of: hold.engine)
    }

    /// Runs one step of the chain of the file watches of an engine, after each earlier step of the same engine, and
    /// waits for it (card ^r5v2k7m). The step reads the holds when it runs, not when it is queued, so it does what the
    /// holds of that time need (``performWatchStep(of:)``). Thus a start and a stop of one engine never run at the same
    /// time, and the last step leaves the watches as the last holds need them.
    ///
    /// - Parameter key: The number of the engine (``BoardEngine/number``).
    /// - Returns: The result of the step: a failure only when the step had to start the watcher and could not.
    private func runWatchStep(of key: UInt64) async -> Result<Void, FolderWatchError> {
        await queueStep(of: key, after: watchControls[key]?.lastStep).value
    }

    /// Queues one step of the chain of an engine.
    ///
    /// - Parameters:
    ///   - key: The number of the engine (``BoardEngine/number``).
    ///   - earlier: The step before it, or `nil` when the engine has no step yet.
    /// - Returns: The task of the step. It runs on the host.
    private func queueStep(
        of key: UInt64,
        after earlier: Task<Result<Void, FolderWatchError>, Never>?
    ) -> Task<Result<Void, FolderWatchError>, Never> {
        let step = tasks.start(.watchStep) {
            await self.runQueuedStep(of: key, after: earlier)
        }
        watchControls[key]?.lastStep = step
        watchControls[key]?.runningSteps += 1
        return step
    }

    /// Runs a queued step of the chain of an engine: it waits for the step before it, runs the step, and records its
    /// end.
    ///
    /// - Parameters:
    ///   - key: The number of the engine.
    ///   - earlier: The step before it, or `nil`.
    /// - Returns: The result of the step.
    private func runQueuedStep(
        of key: UInt64,
        after earlier: Task<Result<Void, FolderWatchError>, Never>?
    ) async -> Result<Void, FolderWatchError> {
        _ = await earlier?.value
        let result = await performWatchStep(of: key)
        watchControls[key]?.runningSteps -= 1
        return result
    }

    /// Runs one step for an engine: it starts the watches when the engine has a hold and its watches do not run, and
    /// it stops them when the engine has no hold and its watches run. Else it does nothing. After the start of
    /// ``close()``, a step does nothing: the close stops each watch itself, and no observer gets a call.
    ///
    /// - Parameter key: The number of the engine (``BoardEngine/number``).
    /// - Returns: A failure when the start of the watcher failed. Then the watches do not run, and the next step starts
    ///   them again.
    private func performWatchStep(of key: UInt64) async -> Result<Void, FolderWatchError> {
        guard !isClosed, let control = watchControls[key] else {
            return .success(())
        }
        let needsWatches = !control.holds.isEmpty && !isClosed
        if needsWatches, !control.isWatching {
            return await startWatches(of: control.engine)
        }
        if !needsWatches, control.isWatching {
            await stopWatches(of: control.engine)
        }
        return .success(())
    }

    /// Starts the file watcher of an engine again: a step of its chain.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: The result of the start.
    private func startWatches(of engine: BoardEngine) async -> Result<Void, FolderWatchError> {
        await configuration.loadObserver?.boardWatcherWillStart(at: engine.root)
        do {
            try await engine.startWatching(in: folderWatcher)
        } catch {
            return .failure(error)
        }
        watchControls[engine.number]?.isWatching = true
        return .success(())
    }

    /// Stops the file watches of an engine that no caller holds: a step of its chain. The watch of a `git init` in its
    /// folder (``watchGitInit(of:)``) and the file watcher of the engine (``BoardEngine/stopWatching()``) stop. The
    /// engine stays in the table, with its live graph. The `git init` watch of a different engine of the same folder
    /// stays.
    ///
    /// The stops do not wait for the tasks of the watches, because a caller of the chain can hold a serial gate.
    ///
    /// - Parameter engine: The engine.
    private func stopWatches(of engine: BoardEngine) async {
        await configuration.loadObserver?.boardWatchesWillStop(at: engine.root)
        watchControls[engine.number]?.isWatching = false
        if isLoaded(engine) {
            await bareBoardWatches.removeValue(forKey: engine.identity)?.stop()
        }
        await engine.stopWatching()
    }

    /// Tells whether a caller holds an engine.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: `true` when the engine has at least one hold.
    private func isHeld(_ engine: BoardEngine) -> Bool {
        !(watchControls[engine.number]?.holds.isEmpty ?? true)
    }

    /// Starts the load of a board, stores the load task, and waits for it.
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo of the board.
    ///   - identity: The identity of the root directory.
    ///   - knownKey: The key of the board when the caller knows it, or `nil` to read it from git.
    /// When ``close()`` started during the load, the engine closes, and the method does nothing more: it lets go of no
    /// board that could not load, and retires no engine.
    ///
    /// - Returns: The engine.
    /// - Throws: An error of the load. Then the table has no engine for the board. ``KanbanHostClosedError`` when the
    ///   close started during the load.
    private func startLoad(
        ofBoardAt root: URL,
        identity: FolderIdentity,
        knownKey: BoardKey?
    ) async throws -> BoardEngine {
        lastEngineNumber += 1
        let request = EngineLoad(
            root: root,
            identity: identity,
            number: lastEngineNumber,
            knownKey: knownKey,
            configuration: configuration,
            embedder: embedder.map { embedder in BoardEmbedder(embeddingWith: embedder, keepingTasksIn: tasks) },
            startsWatcher: !isClosed,
            folderWatcher: folderWatcher,
            publish: { [weak self] changed in await self?.publish(changed) },
            reportRetirement: { [weak self] engine in await self?.retire(engine) },
            tasks: tasks
        )
        let load = tasks.start(.boardLoad, throwing: { try await BoardEngine.load(request) })
        engines[identity] = .loading(load)
        do {
            let engine = try await load.value
            engines[identity] = .loaded(engine)
            guard !isClosed else {
                await engine.close()
                throw KanbanHostClosedError()
            }
            unloadableUsers[identity] = nil
            await unloadableBoards.removeValue(forKey: identity)?.watch.end()
            await retireEngines(replacedBy: engine)
            return engine
        } catch {
            engines[identity] = nil
            throw error
        }
    }

    // MARK: - Replaced repos

    /// Lets go of each loaded engine whose folder is not at its root path any more, because a new engine loaded the
    /// folder that is now at that path (divergence.md §16, Gap 6). For example, a user moved the repo away and made a
    /// new repo at the same path.
    ///
    /// The host takes each such engine out of its tables first (``takeOutOfTables(_:)``), and then stops them. Other
    /// calls run during each stop, and such a call finds none of these engines.
    ///
    /// - Parameter engine: The engine of the folder that is now at the path.
    private func retireEngines(replacedBy engine: BoardEngine) async {
        let path = engine.canonicalRoot
        let replaced = loadedEngines.filter { other in
            other.identity != engine.identity && other.canonicalRoot == path && !other.isAtRoot
        }
        let taken = replaced.map { other in (engine: other, gitInitWatch: takeOutOfTables(other)) }
        for (other, gitInitWatch) in taken {
            await stopRetired(other, and: gitInitWatch)
        }
    }

    /// Lets go of an engine whose folder is not at its root path any more (divergence.md §16, Gap 6). The host takes
    /// the engine out of its table, and the engine stops its file watcher with ``BoardEngine/retire()``. Thus no engine
    /// of the host reads the files of the new folder at the path except the engine of that folder. A later load of
    /// the old folder at its new path makes a new engine with the new root path.
    ///
    /// Each session view that still holds the engine puts the engine of the path in its place at its next call or
    /// change, and moves its subscribers to it (``KanbanGraph``). The feed of the retired engine stays open for that
    /// move.
    ///
    /// The engine calls this method while it holds its serial gate, so the method waits for no serial gate:
    /// ``BoardEngine/retire()`` does not wait for the task of the watch. It waits only for a move or a stop of the
    /// watcher that runs, with the stream start of that move, and neither waits for a serial gate (card ^aq41nrr). A
    /// second call only waits again. The watch of a `git init` in the folder of the engine stops too
    /// (``watchGitInit(of:)``). The watch of a newer engine of the same folder stays.
    ///
    /// The host keeps a retired engine only weakly. Each embed of its search runs in the tasks of the host, so
    /// ``close()`` waits for an embed that runs, also when no one keeps the engine any more, and the retired engine
    /// refuses each new embed (``BoardEmbedder``).
    ///
    /// - Parameter engine: The engine whose folder moved away from its root path.
    func retire(_ engine: BoardEngine) async {
        await stopRetired(engine, and: takeOutOfTables(engine))
    }

    /// Takes an engine to retire out of the tables of the host, in one step of the host with no wait. An engine that
    /// is not the loaded engine of its folder, for example one that is retired already, changes no entry of its
    /// folder.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: The watch of a `git init` in the folder of the engine, which the caller stops, or `nil` when the
    ///   engine has no such watch.
    private func takeOutOfTables(_ engine: BoardEngine) -> BoardWatch? {
        watchControls[engine.number] = nil
        guard isLoaded(engine) else {
            return nil
        }
        engines[engine.identity] = nil
        retiredEngines.removeGoneObjects()
        retiredEngines.append(Weak(object: engine))
        return bareBoardWatches.removeValue(forKey: engine.identity)
    }

    /// Stops an engine that is out of the tables of the host (``takeOutOfTables(_:)``).
    ///
    /// - Parameters:
    ///   - engine: The engine.
    ///   - gitInitWatch: The watch of a `git init` in the folder of the engine, or `nil`.
    private func stopRetired(_ engine: BoardEngine, and gitInitWatch: BoardWatch?) async {
        await gitInitWatch?.stop()
        await engine.retire()
    }

    // MARK: - Boards that cannot load

    /// Marks a related board whose load failed, and starts a file watcher on it, so that each later related load
    /// gives the same error until the board changes (divergence.md Q7). A closed host starts no watcher, so it marks
    /// nothing. When the watcher cannot start, the board is not marked, and the host records it with swift-log.
    /// The host can run other calls while the watcher starts. Thus the host checks the state again after the start,
    /// and stops the new watcher when a close, a parallel mark, or a load came first, or when each session view that
    /// asked for the board let go of it.
    ///
    /// - Parameters:
    ///   - identity: The identity of the repo directory of the board.
    ///   - root: The root directory of the repo of the board.
    ///   - error: The error of the load.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    private func markUnloadable(
        _ identity: FolderIdentity,
        at root: URL,
        failingWith error: any Error,
        usedBy owner: ViewUseOwner?
    ) async {
        guard !isClosed, unloadableBoards[identity] == nil, KanbanError(callFailure: error) == nil else {
            return
        }
        let watch: BoardWatch
        do {
            watch = try await makeUnloadableWatch(of: root, identity)
        } catch {
            Self.logWatchFailure(
                "The host cannot watch a board that could not load, so each call loads the board again",
                path: root.path,
                error: error
            )
            return
        }
        let isUsed = owner == nil || unloadableUsers[identity] != nil
        guard !isClosed, unloadableBoards[identity] == nil, engines[identity] == nil, isUsed else {
            await watch.end()
            return
        }
        unloadableBoards[identity] = UnloadableBoard(error: error, watch: watch)
    }

    /// Makes the watch of a board that could not load: a file watcher on the watched directory of the board
    /// (``BoardWatcher/watchedDirectory(ofBoardAt:)``), and a task that gives each batch to
    /// ``unloadableBoardDidChange(_:at:)``. The task holds the host weakly.
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo of the board.
    ///   - identity: The identity of the repo directory of the board.
    /// - Returns: The watch.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    private func makeUnloadableWatch(
        of root: URL,
        _ identity: FolderIdentity
    ) async throws(FolderWatchError) -> BoardWatch {
        try await makeFolderWatch(of: BoardWatcher.watchedDirectory(ofBoardAt: root)) { host, _ in
            await host.unloadableBoardDidChange(identity, at: root)
        }
    }

    /// Forgets the mark of a board that could not load, because its file watcher saw a change: the next related load
    /// of the board reads its files again. The watcher then stops.
    ///
    /// Each batch is a change, also a batch that asks for a compare: the next load reads the files, and finds what
    /// changed. A path that comes in two batches is correct: the first batch forgets the mark, and the second finds no
    /// mark.
    ///
    /// - Parameters:
    ///   - identity: The identity of the repo directory of the board.
    ///   - root: The root directory of the repo of the board.
    private func unloadableBoardDidChange(_ identity: FolderIdentity, at root: URL) async {
        guard let board = unloadableBoards.removeValue(forKey: identity) else {
            return
        }
        unloadableUsers[identity] = nil
        configuration.loadObserver?.unreadableBoardDidChange(at: root)
        await board.watch.watcher.stop()
    }

    /// The number of loaded boards. A test reads it to prove that each board loads one time.
    var engineCount: Int {
        loadedEngines.count
    }

    /// The number of loaded boards whose file watcher runs. A test reads it to prove that each board has one watcher.
    var runningWatcherCount: Int {
        get async {
            var count = 0
            for engine in loadedEngines where await engine.activeWatch != nil {
                count += 1
            }
            return count
        }
    }

    /// Gives the copy of each loaded board with a key, for `undo` and `redo` of a transaction that changed a board with
    /// that key (plan.md §6.5, many boards; divergence.md X5). Each worktree of a repo has its own board with the same
    /// key, so one key can give more than one copy. A board that is still loading is not in the list. An engine whose
    /// folder moved away from its root path, or was replaced, while no watcher ran (card ^r5v2k7m) is not in the list:
    /// the host retires it (``retire(_:)``), so no key of a different repo goes to the board that is now at that path.
    ///
    /// - Parameter key: The key, with the host in lowercase. Each name of a board matches (``BoardNames``,
    ///   divergence.md M9), so an old git key in the `boards` value of an old event still finds its board.
    /// - Returns: The copies, in the sort order of the path of their root directory.
    func loadedCopies(withKey key: String) async -> [BoardCopy] {
        var copies: [BoardCopy] = []
        for engine in loadedEngines {
            guard engine.isAtRoot else {
                await retire(engine)
                continue
            }
            let copy = await engine.session.copy(at: engine.root)
            if copy.names.contains(key) {
                copies.append(copy)
            }
        }
        return copies.sorted { lhs, rhs in lhs.directory.canonicalPath < rhs.directory.canonicalPath }
    }

    /// The engine of each loaded board.
    private var loadedEngines: [BoardEngine] {
        engines.values.compactMap { slot in
            guard case .loaded(let engine) = slot else {
                return nil
            }
            return engine
        }
    }

    // MARK: - Scan

    /// Gives the index of the last scan of the places around a repo, current or not, or `nil` before the first scan
    /// (plan.md §6.6, index life). A ref that this index has resolves with no scan.
    ///
    /// - Parameter root: The top folder of the worktree of the current board of a session.
    /// - Returns: The index.
    func scanIndex(around root: URL) -> BoardIndex? {
        scanCache.index(ofPlaces: Self.placesKey(of: locator.places(around: root)))
    }

    /// Gives the current index of the places around a repo, and scans only when the index is not current
    /// (divergence.md §16, Gap 1).
    ///
    /// The index is current after a scan while the file watcher of each place runs, until the watcher sees a new or
    /// removed repo folder, a new `.git`, a changed git config, or a new board in a folder that the index has no copy
    /// of. A changed board log of a copy keeps the index current: the index reads the names and the enabled state of
    /// that copy again (``BoardIndex/forgetting(expiredBy:)``). Thus a ref that names no
    /// board of a current index is not found, with no scan and no `git`. A new scan reuses each key that no change
    /// made unknown, and does not read again a key whose read failed.
    ///
    /// One scan of the places runs at a time. A call that needs the index while a scan of the same places runs, for
    /// example a parallel request of the same GraphQL call, waits for that scan and uses its index. When that scan
    /// gives no index, for example because a cancel stopped it, the waiting call checks the index again, and scans
    /// when the index is still not current.
    ///
    /// - Parameter root: The top folder of the worktree of the current board of a session.
    /// - Returns: The current index.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during a scan, or during the
    ///   wait for a running scan. Then the host keeps the earlier index.
    func currentScanIndex(around root: URL) async throws(BoardKeyError) -> BoardIndex {
        let places = locator.places(around: root)
        let key = Self.placesKey(of: places)
        while true {
            if isWatching(key), let index = scanCache.currentIndex(ofPlaces: key) {
                return index
            }
            guard let running = runningScans[key] else {
                return try await rescan(around: root, inPlaces: places)
            }
            if let index = try await index(of: running, inPlaces: places) {
                return index
            }
        }
    }

    /// Waits for the index of a scan of the places that runs now.
    ///
    /// - Parameters:
    ///   - running: The scan that runs now.
    ///   - places: The places of the scan, in scan order.
    /// - Returns: The index of the scan, or `nil` when the scan gave no index.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the wait. The scan goes
    ///   on for the other calls.
    private func index(of running: RunningScan, inPlaces places: [URL]) async throws(BoardKeyError) -> BoardIndex? {
        configuration.scanObserver?.scanWaitDidStart(inPlaces: places)
        if let index = await running.index() {
            return index
        }
        guard !Task.isCancelled else {
            throw .cancelled
        }
        return nil
    }

    /// Scans the places around a repo for repos, and records the new index. While the scan runs, each other call
    /// that needs the index of the places waits for it (``runningScans``).
    ///
    /// - Parameters:
    ///   - root: The top folder of the worktree of the current board of a session.
    ///   - places: The places of the scan, in scan order.
    /// - Returns: The new index.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the scan. Then the host
    ///   keeps the earlier index.
    private func rescan(around root: URL, inPlaces places: [URL]) async throws(BoardKeyError) -> BoardIndex {
        let key = Self.placesKey(of: places)
        let running = RunningScan()
        runningScans[key] = running
        let outcome = await scanOutcome(around: root, inPlaces: places)
        runningScans[key] = nil
        running.finish(giving: try? outcome.get())
        return try outcome.get()
    }

    /// Runs one scan of the places around a repo, and records the new index in the scan cache. The file watcher of
    /// each place starts before the scan, so a change during the scan is not lost.
    ///
    /// - Parameters:
    ///   - root: The top folder of the worktree of the current board of a session.
    ///   - places: The places of the scan, in scan order.
    /// - Returns: The new index, or ``BoardKeyError/cancelled`` when the task is cancelled during the
    ///   scan. Then the cache keeps the earlier index.
    private func scanOutcome(around root: URL, inPlaces places: [URL]) async -> Result<BoardIndex, BoardKeyError> {
        let key = Self.placesKey(of: places)
        await watch(places)
        configuration.scanObserver?.scanDidStart(inPlaces: places)
        let earlier = scanCache.beginScan(ofPlaces: key)
        do {
            let scanned = try await locator.scan(
                around: root,
                reusing: earlier,
                readingKeysWith: configuration.boardKeyReader
            )
            return .success(scanCache.finishScan(scanned, ofPlaces: key, isWatched: isWatching(key)))
        } catch {
            scanCache.abandonScan(ofPlaces: key)
            return .failure(error)
        }
    }

    /// Starts the file watcher of each place that has none, and waits until the step of the chain of each such place
    /// ends (``queuePlaceStep(of:)``). When a start fails, the place has no watcher after the call. A closed host
    /// starts no watcher.
    ///
    /// The watchers of all the new places start with one start of the FSEvents stream
    /// (``StartedWatcher/started(watching:in:)``), not with one start for each place in turn. When a step of a place
    /// runs now for another call, the step of this call comes after it, so that one place never gets two watchers.
    ///
    /// The call waits for the start, because the scan after it must read the places only when each watcher runs. A
    /// change before the start of a watcher gives no event, and FolderWatch gives no compare batch to a second watch
    /// of a folder that is live already. Thus a scan that ran while its watchers started could lose a change and still
    /// record its index as current.
    ///
    /// - Parameter places: The places.
    private func watch(_ places: [URL]) async {
        await settlePlaces(at: updatePlaces(places) { state in state.scan() })
    }

    /// Changes the state of each place of a list, and makes the state of a place that has none yet.
    ///
    /// - Parameters:
    ///   - places: The places.
    ///   - change: The change of the state of one place.
    /// - Returns: The canonical path of each place, in the order of `places`.
    private func updatePlaces(_ places: [URL], with change: (inout ScanPlaceState) -> Void) -> [String] {
        places.map { place in
            let path = place.canonicalPath
            change(&scanPlaces[path, default: ScanPlaceState(of: place)])
            return path
        }
    }

    /// Runs one step of the chain for the places whose watch is not as their state needs it, and waits for it. When
    /// each watch is as needed, and after the start of ``close()``, the call does nothing.
    ///
    /// - Parameter paths: The canonical path of each place.
    private func settlePlaces(at paths: [String]) async {
        let unsettled = paths.filter { path in scanPlaces[path]?.isSettled == false }
        guard !isClosed, !unsettled.isEmpty else {
            return
        }
        await queuePlaceStep(of: unsettled).value
    }

    /// Queues one step of the chain of some scan places (card ^xgnsy06). The step runs after the last step of each of
    /// the places, and reads their state when it runs, not when it is queued (``performPlaceStep(of:)``). Thus a start
    /// and a stop of the watch of one place never run at the same time, and the last step leaves the watch as the last
    /// uses and releases need it.
    ///
    /// - Parameter paths: The canonical path of each place.
    /// - Returns: The task of the step. It runs on the host.
    private func queuePlaceStep(of paths: [String]) -> Task<Void, Never> {
        let earlier = paths.compactMap { path in scanPlaces[path]?.lastStep }
        if paths.contains(where: { path in scanPlaces[path]?.runningSteps ?? 0 > 0 }) {
            configuration.scanObserver?.placeStepWillWait(inPlaces: paths)
        }
        let step = tasks.start(.placeWatchStep) {
            for task in earlier {
                await task.value
            }
            await self.performPlaceStep(of: paths)
        }
        for path in paths {
            scanPlaces[path]?.lastStep = step
            scanPlaces[path]?.runningSteps += 1
        }
        return step
    }

    /// Runs one step for some scan places: it stops the watch of each place that needs none, and starts the watch of
    /// each place that needs one and has none. After the start of ``close()``, a step starts and stops nothing: the
    /// close stops each watch itself.
    ///
    /// - Parameter paths: The canonical path of each place.
    private func performPlaceStep(of paths: [String]) async {
        if !isClosed {
            await stopUnneededWatches(ofPlaces: paths)
            await startNeededWatches(ofPlaces: paths)
        }
        for path in paths {
            scanPlaces[path]?.runningSteps -= 1
        }
    }

    /// Stops the watch of each place that no session view uses any more, and keeps its scan index. The next watch of
    /// the place compares it first (``ScanPlaceState/needsCompare``). The stop does not wait for the task of the watch:
    /// the task is in the tasks of the host, and ``close()`` waits for it.
    ///
    /// - Parameter paths: The canonical path of each place.
    private func stopUnneededWatches(ofPlaces paths: [String]) async {
        for path in paths {
            guard let state = scanPlaces[path], !state.needsWatch, let watch = state.watch else {
                continue
            }
            scanPlaces[path]?.watch = nil
            scanPlaces[path]?.needsCompare = true
            await watch.stop()
        }
    }

    /// Starts the file watchers of the places that need one and have none, with one start of the FSEvents stream, and
    /// keeps each watcher (``keepPlaceWatch(_:at:)``).
    ///
    /// The start is "all or nothing" (``FolderWatcher/watch(folders:)``). When it fails, no place of the list gets a
    /// watcher. This is also true for a place that a start of its own can watch. The indexes of these places are then
    /// never current, so each call that needs more than the index scans again, and tries the start again. The host
    /// compares each such place with the marks of its scan index now, and keeps its mark
    /// (``ScanPlaceState/needsCompare``), so that each later use compares it again. The host records the failure with
    /// swift-log one time for each place of the list, with the error of the list.
    ///
    /// - Parameter paths: The canonical path of each place.
    private func startNeededWatches(ofPlaces paths: [String]) async {
        let places = paths.compactMap { path -> URL? in
            guard let state = scanPlaces[path], state.needsWatch, state.watch == nil else {
                return nil
            }
            return state.place
        }
        guard !places.isEmpty else {
            return
        }
        do {
            for (watch, place) in zip(try await makePlaceWatches(of: places), places) {
                await keepPlaceWatch(watch, at: place.canonicalPath)
            }
        } catch {
            for place in places {
                scanPlaces[place.canonicalPath]?.needsCompare = true
                compareScanPlace(at: place.canonicalPath)
                Self.logWatchFailure(
                    "The host cannot watch a scan place, so a board ref that names no board scans again",
                    path: place.path,
                    error: error
                )
            }
        }
    }

    /// Keeps the file watcher of a scan place that started, and compares the place with the marks of its scan index
    /// when no watcher ran for a time. The host does both in one step, so no call reads an index as current between
    /// them.
    ///
    /// A close can come during the start, or the last session view that used the place can let go. Then the host stops
    /// the new watcher, so that no watcher runs for a place with no user, and the next watch of the place compares it.
    /// The scan observer gets a call before the stop of a watcher with no user, and no call after the start of
    /// ``close()``.
    ///
    /// - Parameters:
    ///   - watch: The watch that started.
    ///   - path: The canonical path of the place.
    private func keepPlaceWatch(_ watch: BoardWatch, at path: String) async {
        guard !isClosed, scanPlaces[path]?.needsWatch == true else {
            scanPlaces[path]?.needsCompare = true
            if !isClosed {
                await configuration.scanObserver?.latePlaceWatchWillEnd(atPlace: path)
            }
            await watch.stop()
            return
        }
        scanPlaces[path]?.watch = watch
        if scanPlaces[path]?.needsCompare == true {
            scanPlaces[path]?.needsCompare = false
            compareScanPlace(at: path)
        }
    }

    /// Compares a scan place with the marks of its scan indexes, as a compare batch of its watcher does
    /// (``ScanMarks/changes(inPlaceAt:)``): the index forgets each repo whose files changed while no watcher ran, and a
    /// new or removed repo folder makes the index out of date. Each other key stays, so the next scan reads git only
    /// for those repos.
    ///
    /// - Parameter path: The canonical path of the place.
    private func compareScanPlace(at path: String) {
        scanCache.apply(.place(path), inPlace: path)
    }

    /// Makes the watch of each scan place of a list: a file watcher on the place, and a task that gives each of its
    /// batches to ``placeDidChange(_:in:)``. All the watchers start with one start of the FSEvents stream, "all or
    /// nothing". Each task holds the host weakly, so a watcher does not keep the host alive.
    ///
    /// - Parameter places: The places.
    /// - Returns: One watch for each place, in the order of `places`.
    /// - Throws: A ``FolderWatchError`` when the watchers cannot start (``BoardWatcher/watchers(watching:in:)``).
    ///   Then no place has a watcher.
    private func makePlaceWatches(of places: [URL]) async throws(FolderWatchError) -> [BoardWatch] {
        let started = try await StartedWatcher.started(watching: places, in: folderWatcher)
        return zip(started, places).map { watcher, place in
            let watched = WatchedPlace(watching: place)
            return BoardWatch(of: watcher, heldWeaklyBy: self, keepingTaskIn: tasks) { host, paths in
                await host.placeDidChange(watched, in: paths)
            }
        }
    }

    /// Applies the changes of one batch of the file watcher of a scan place to the scan indexes.
    ///
    /// A batch that asks for a compare holds the place itself
    /// (``BoardWatch/init(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)``), and that change makes each index of the
    /// place out of date. The place reads each path in the form that FSEvents
    /// gives (``WatchedPlace``). A path that comes in two batches is correct: the second change makes the index out of
    /// date again, which costs one more scan and loses no change.
    ///
    /// - Parameters:
    ///   - place: The place.
    ///   - paths: The changed paths of the batch.
    private func placeDidChange(_ place: WatchedPlace, in paths: [URL]) {
        for change in place.changes(in: paths) {
            scanCache.apply(change, inPlace: place.path)
            configuration.scanObserver?.scanPlaceDidChange(change)
        }
    }

    /// Tells if each place of a list of scan places has a running file watcher, so that a change reaches the cache.
    ///
    /// - Parameter places: The canonical path of each place.
    /// - Returns: `true` when each place has a watcher.
    private func isWatching(_ places: [String]) -> Bool {
        places.allSatisfy { place in scanPlaces[place]?.watch != nil }
    }

    /// Gives the key of a list of scan places in the table of the scan indexes.
    ///
    /// - Parameter places: The places, in scan order.
    /// - Returns: The canonical path of each place, in scan order.
    private static func placesKey(of places: [URL]) -> [String] {
        places.map(\.canonicalPath)
    }

    // MARK: - Uses of the session views

    /// Counts the hold of the current board of a session view as a user of each scan place around the root of the
    /// board (card ^xgnsy06). A place whose watch stopped because no session view used it starts its watch again
    /// first, and then the host compares the place with the marks of its scan index (``compareScanPlace(at:)``). Both
    /// end before the hold returns to the view, so the first read of the index after the hold has each change. When a
    /// step of a place runs now for another view, the call waits for it too.
    ///
    /// When the watch cannot start, the host compares the place one time, and each later use tries the start and
    /// compares the place again. A place that no scan watched gets no watch from a use.
    ///
    /// - Parameters:
    ///   - root: The root directory of the current board of the session view.
    ///   - hold: The hold of the view on that board.
    private func usePlaces(around root: URL, by hold: EngineHold) async {
        let paths = updatePlaces(locator.places(around: root)) { state in state.addUser() }
        sessionPlaces[hold] = paths
        await settlePlaces(at: paths)
    }

    /// Takes away a hold of the current board of a session view from the users of each of its scan places. A place
    /// that no session view uses any more stops its watch, and its scan index stays. A start of a watch that runs now
    /// for such a place stops its new watcher when it ends (``keepPlaceWatch(_:at:)``), and the call does not wait for
    /// it.
    ///
    /// - Parameter hold: The hold. A hold of a related board counts in no place, and changes nothing.
    private func releasePlaces(of hold: EngineHold) async {
        guard let paths = sessionPlaces.removeValue(forKey: hold) else {
            return
        }
        for path in paths {
            scanPlaces[path]?.removeUser()
        }
        await settlePlaces(at: paths.filter { path in scanPlaces[path]?.users == 0 })
    }

    /// Takes away a session view from the users of each folder that a path ref named and of each board that could not
    /// load (card ^xgnsy06). A folder that no session view uses any more stops its watch, and keeps its record
    /// (``pausedFolders``). A board that could not load and that no session view uses any more goes away with its
    /// watch: the next load reads its files again.
    ///
    /// The host takes each such watch out of its tables first (``takeUnusedWatches(afterRemoving:)``), and then stops
    /// the watches. Other calls run during each stop. Such a call finds no watch that is about to stop: it starts a
    /// watch of its own, and the release does not stop that one.
    ///
    /// Each watch stops with no wait for its task: the task is in the tasks of the host, and ``close()`` waits for it.
    /// After the start of ``close()``, the call does nothing.
    ///
    /// - Parameter owner: The identity of the session view for the holds that it let go.
    func releaseUses(of owner: ViewUseOwner) async {
        guard !isClosed else {
            return
        }
        for watch in takeUnusedWatches(afterRemoving: owner) {
            await configuration.scanObserver?.unusedWatchWillStop(watching: watch.directory)
            await watch.stop()
        }
    }

    /// Takes a session view away from the users of each folder and each unloadable board, and takes the watch of each
    /// one that then has no user out of the tables of the host. The record of such a folder becomes paused, and such a
    /// board goes away. All of this is one step of the host, with no wait, so no call can start to use a folder or a
    /// board between the check of its users and the removal of its watch.
    ///
    /// - Parameter owner: The session view.
    /// - Returns: The watches. The caller stops them.
    private func takeUnusedWatches(afterRemoving owner: ViewUseOwner) -> [BoardWatch] {
        let folderWatches = Self.unusedKeys(afterRemoving: owner, from: &knownFolderUsers).compactMap { path in
            let known = knownFolders.removeValue(forKey: path)
            if let known {
                pausedFolders[path] = known.record
            }
            return known?.watch
        }
        let boardWatches = Self.unusedKeys(afterRemoving: owner, from: &unloadableUsers).compactMap { identity in
            unloadableBoards.removeValue(forKey: identity)?.watch
        }
        return folderWatches + boardWatches
    }

    /// Takes a session view away from each set of users of a table, and removes each set that is then empty.
    ///
    /// - Parameters:
    ///   - owner: The session view.
    ///   - users: The users of each key.
    /// - Returns: Each key whose last user was the view.
    private static func unusedKeys<Key: Hashable>(
        afterRemoving owner: ViewUseOwner,
        from users: inout [Key: Set<ViewUseOwner>]
    ) -> [Key] {
        var unused: [Key] = []
        for key in Array(users.keys) where users[key]?.remove(owner) != nil {
            if users[key]?.isEmpty == true {
                users[key] = nil
                unused.append(key)
            }
        }
        return unused
    }

    // MARK: - Folders that a path ref named

    /// Gives what git tells about the folder that a path ref names: from memory after the first call with the folder,
    /// so that a later call runs no `git` (divergence.md §16, Gap 1).
    ///
    /// The first call reads the mark of the folder (``RepoMark``), then reads git with
    /// ``BoardLocator/board(ofFolderAt:readingKeysWith:findingTopsWith:)``, and records the result with
    /// ``recordBoard(_:ofFolderAt:folderMark:usedBy:)``. The mark comes before the read of git, so that a change
    /// during the read makes the record out of date. A board that it records also resolves by its key in a later ref
    /// (``pathCopy(namedBy:usedBy:)``, divergence.md X4).
    ///
    /// The host counts the session view of the call as a user of the folder (``knownFolderUsers``). When no session
    /// view uses the folder any more, its watch stops and its record stays (``releaseUses(of:)``). The next ref that
    /// names the folder starts the watch again first, and then compares the folder with the mark of the record
    /// (``resumedKnownFolder(at:usedBy:)``): a folder whose repo changed reads git again. When each user let go while
    /// the call read git or started the watch, the host stops the new watch and keeps the record.
    ///
    /// - Parameters:
    ///   - folder: The folder, from ``BoardLocator/folder(namedBy:currentRoot:)``.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    /// - Returns: The board of the folder (a board in a git repo, or a board outside git), or
    ///   ``FolderBoard/unreadableKey(top:)``.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during a read of git. Each
    ///   other ``BoardKeyError`` of the read of the top folder. The host records no result then.
    func board(ofFolderAt folder: URL, usedBy owner: ViewUseOwner? = nil) async throws(BoardKeyError) -> FolderBoard {
        let path = folder.canonicalPath
        if let owner {
            knownFolderUsers[path, default: []].insert(owner)
        }
        if let known = knownFolders[path] {
            return known.record.board
        }
        if let resumed = await resumedKnownFolder(at: path, usedBy: owner) {
            return resumed.board
        }
        let mark = RepoMark(ofRepoAt: folder)
        let board = try await BoardLocator.board(
            ofFolderAt: folder,
            readingKeysWith: configuration.boardKeyReader,
            findingTopsWith: configuration.topReader
        )
        await recordBoard(board, ofFolderAt: folder, folderMark: mark, usedBy: owner)
        return board
    }

    /// Starts the watch of a folder that a path ref named and that no session view used for a time (card ^xgnsy06),
    /// and then compares the folder with the mark of its record. The watch starts first, so a change after the compare
    /// gives an event. The record stays paused until the watch is kept, so a call that comes during the start finds
    /// it.
    ///
    /// - Parameters:
    ///   - path: The canonical path of the folder.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    /// - Returns: The record, kept again with its new watch, or the record of a parallel call that came first. `nil`
    ///   when the folder has no paused record, when the files of its repo changed (then the host forgets the record,
    ///   and the caller reads git again), when the watch cannot start (then the record stays paused, and the caller
    ///   reads git again), or when the host closed.
    private func resumedKnownFolder(at path: String, usedBy owner: ViewUseOwner?) async -> PathRefRecord? {
        guard !isClosed, let record = pausedFolders[path] else {
            return nil
        }
        let repo = URL(filePath: record.repo, directoryHint: .isDirectory)
        let watch: BoardWatch
        do {
            watch = try await makeKnownFolderWatch(of: path, watchingRepoAt: repo)
        } catch {
            Self.logWatchFailure(
                "The host cannot watch a folder that a path ref named, so each call with the path ref reads git",
                path: repo.path,
                error: error
            )
            return nil
        }
        if let known = knownFolders[path] {
            await watch.end()
            return known.record
        }
        guard !record.isExpired(by: .repo(record.repo)) else {
            pausedFolders[path] = nil
            await watch.end()
            return nil
        }
        await keepKnownFolder(KnownFolder(record: record, watch: watch), at: path, usedBy: owner)
        return record
    }

    /// Records what git told about a folder that a path ref named. A path can name a folder outside the scan places,
    /// and the scan index does not have such a folder.
    ///
    /// The record starts a file watcher on the parent folder of the watched repo
    /// (``FolderBoard/watchedRepo(ofFolderAt:)``). The host forgets the record when the watcher sees a change that makes
    /// it out of date (``PathRefRecord/isExpired(by:)``): for example a `git init` in the folder, or a new `origin`.
    /// Thus the next call reads git again. A late event of files that did not change since the record keeps the
    /// record. The watcher sees only the watched repo: a new repo in a folder between the named folder and the top
    /// folder of its worktree, or in a parent folder of a folder that is not in a git repo, does not show.
    ///
    /// The mark of the record is `mark` when the watched repo is the folder itself. Else the watched repo is the top
    /// folder of the worktree, which is known only after the read of git, and the record reads its mark now
    /// (``PathRefRecord/init(board:ofFolderAt:folderMark:)``).
    ///
    /// A second record of the same folder with the same watched repo replaces the result and its mark, and keeps the
    /// watcher. A record with a different watched repo replaces the watcher too. A closed host records nothing, because
    /// no watcher can keep the result current. When the watcher cannot start, the host records nothing, and it records
    /// the failure with swift-log. The host can run other calls while the watcher starts, so it checks the state again
    /// after the start (``keepKnownFolder(_:at:usedBy:)``). Then the new watcher gives one compare batch, so the record
    /// compares the mark of its watched repo one time: a change between the read of git and the start of the watcher
    /// gives no event, and the compare finds it (``BoardWatcher/compareEachFile()``).
    ///
    /// - Parameters:
    ///   - board: What git told about the folder.
    ///   - folder: The folder that the path ref named.
    ///   - mark: The mark of the folder, read before the read of git.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    private func recordBoard(
        _ board: FolderBoard,
        ofFolderAt folder: URL,
        folderMark mark: RepoMark?,
        usedBy owner: ViewUseOwner?
    ) async {
        let path = folder.canonicalPath
        let record = PathRefRecord(board: board, ofFolderAt: folder, folderMark: mark)
        if knownFolders[path]?.record.repo == record.repo {
            knownFolders[path]?.record = record
            return
        }
        let repo = board.watchedRepo(ofFolderAt: folder)
        let replaced = knownFolders.removeValue(forKey: path)
        if !isClosed {
            do {
                let watch = try await makeKnownFolderWatch(of: path, watchingRepoAt: repo)
                await keepKnownFolder(KnownFolder(record: record, watch: watch), at: path, usedBy: owner)
                watch.watcher.compareEachFile()
            } catch {
                Self.logWatchFailure(
                    "The host cannot watch a folder that a path ref named, so each call with the path ref reads git",
                    path: repo.path,
                    error: error
                )
            }
        }
        await replaced?.watch.end()
    }

    /// Keeps what git told about a folder that a path ref named, with its file watcher that started. A close or a
    /// parallel record can come during the start. After a close, the host stops the new watcher and records nothing.
    /// After a parallel record, the new record replaces it, and the host stops the watcher of the replaced record.
    ///
    /// Each session view that used the folder can also let go during the start. Then no user is left, so the host
    /// stops the new watcher at once, and keeps the record as paused (``pausedFolders``).
    ///
    /// - Parameters:
    ///   - known: The record and its watcher.
    ///   - path: The canonical path of the folder that the path ref named.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    private func keepKnownFolder(_ known: KnownFolder, at path: String, usedBy owner: ViewUseOwner?) async {
        guard !isClosed else {
            await known.watch.end()
            return
        }
        guard owner == nil || knownFolderUsers[path] != nil else {
            pausedFolders[path] = known.record
            await known.watch.end()
            return
        }
        pausedFolders[path] = nil
        await knownFolders.updateValue(known, forKey: path)?.watch.end()
    }

    /// Makes the watch of a folder that a path ref named: a file watcher on the parent folder of its watched repo, and a
    /// task that gives each batch to ``knownFolderDidChange(_:in:at:)``. The task holds the host weakly.
    ///
    /// - Parameters:
    ///   - path: The canonical path of the folder that the path ref named.
    ///   - repo: The watched repo folder.
    /// - Returns: The watch.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    private func makeKnownFolderWatch(
        of path: String,
        watchingRepoAt repo: URL
    ) async throws(FolderWatchError) -> BoardWatch {
        try await makeParentWatch(ofRepoAt: repo) { host, parent, paths in
            await host.knownFolderDidChange(path, in: parent, at: paths)
        }
    }

    /// Forgets what git told about a folder that a path ref named, when one batch of its file watcher makes it out of
    /// date. The watcher then stops.
    ///
    /// A batch that asks for a compare holds the watched parent folder, and the record compares the mark of its watched
    /// repo (``PathRefRecord/isExpired(by:)``). A path that comes in two batches is correct: the record compares the
    /// mark of the repo with its own mark, so the second batch finds the same answer, or no record after the first.
    ///
    /// - Parameters:
    ///   - path: The canonical path of the folder that the path ref named.
    ///   - parent: The watched parent folder of the watched repo.
    ///   - paths: The changed paths of the batch.
    private func knownFolderDidChange(_ path: String, in parent: WatchedPlace, at paths: [URL]) async {
        guard let known = knownFolders[path],
            let change = parent.changes(in: paths).first(where: { change in
                known.record.isExpired(by: change)
            })
        else {
            return
        }
        knownFolders[path] = nil
        configuration.scanObserver?.pathRefDidChange(change)
        await known.watch.watcher.stop()
    }

    /// Finds the copy that a key ref names among the boards that calls reached by a path (divergence.md X4), also
    /// the boards of the folders that no session view uses now (``pausedFolders``). Copies with the same key obey the
    /// rule of the scan: the key gives the first copy in a fixed order, here the sort order of the canonical path of
    /// the top folder of its worktree (plan.md §6.6, many copies of one repo). A copy whose folder is not there any
    /// more is not a match. Each name of a board matches (divergence.md M9). The record of a folder keeps no file
    /// watcher on the board log, so the match reads the names from the board log now: a board ID that a later write
    /// added matches too.
    ///
    /// A folder is a candidate when its record has a copy with the name (``candidateFolders(holding:)``). A folder
    /// whose record has no such copy is not asked: the record stays as it is, and the session view of the call does
    /// not become a user of the folder, so no paused folder starts a watch for a name that its record cannot hold.
    /// (The record of a watched folder follows its repo, and the record of a paused folder is compared the next time
    /// a ref names the folder.) The host gives the match of a candidate through ``board(ofFolderAt:usedBy:)``. Thus
    /// the session view of the call is a user of the folder, a paused folder starts its watch and compares its files
    /// first, and a folder whose repo changed reads git again. When the folder then has no board with the key, the
    /// next copy in the order can match.
    ///
    /// - Parameters:
    ///   - reference: The board ref: a name of a board, or the URI of a board. White space at the two ends is
    ///     ignored.
    ///   - owner: The session view of the call, or `nil` for a caller that is no session view.
    /// - Returns: The copy, or `nil` when the ref is not a key, or when no copy has the name.
    /// - Throws: The errors of ``board(ofFolderAt:usedBy:)``.
    func pathCopy(
        namedBy reference: String,
        usedBy owner: ViewUseOwner? = nil
    ) async throws(BoardKeyError) -> BoardCopy? {
        guard let key = BoardIndex.boardKey(in: reference.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        for folder in candidateFolders(holding: key) {
            let url = URL(filePath: folder.path, directoryHint: .isDirectory)
            let found = try await board(ofFolderAt: url, usedBy: owner)
            if let copy = Self.copy(of: found, named: key) {
                return copy
            }
        }
        return nil
    }

    /// Gives the folders of the host whose record has a copy with a name, in the order of the match: the repo, then the
    /// canonical path (plan.md §6.6, many copies of one repo). Watched and paused folders are both there.
    ///
    /// - Parameter key: The name, with the host in lowercase.
    /// - Returns: The path and the record of each candidate. The test of the board log of a folder runs when the
    ///   caller reaches the folder, so a match before the end reads no later log.
    private func candidateFolders(holding key: String) -> some Sequence<(path: String, record: PathRefRecord)> {
        let watched = knownFolders.map { path, known in (path: path, record: known.record) }
        let paused = pausedFolders.map { path, record in (path: path, record: record) }
        return (watched + paused)
            .sorted { lhs, rhs in (lhs.record.repo, lhs.path) < (rhs.record.repo, rhs.path) }
            .lazy
            .filter { folder in Self.copy(of: folder.record.board, named: key) != nil }
    }

    /// Gives the copy of the board of a folder when its folder is there and it has a name.
    ///
    /// - Parameters:
    ///   - board: What git told about the folder.
    ///   - key: The name, with the host in lowercase.
    /// - Returns: The copy, or `nil` when the folder has no copy with the name.
    private static func copy(of board: FolderBoard, named key: String) -> BoardCopy? {
        guard
            let copy = board.copy,
            FileManager.default.fileExists(atPath: copy.directory.path),
            BoardNames.read(fromRepoAt: copy.directory, key: copy.key).contains(key)
        else {
            return nil
        }
        return copy
    }

    // MARK: - Current boards outside git

    /// Watches the folder of the current board of a session outside git for a `git init`, so that the board takes the
    /// git key with no restart, and a read runs no `git` (divergence.md M9).
    ///
    /// The watch is a file watcher on the parent folder of the root directory of the board
    /// (``bareBoardDidChange(_:in:at:)``). After the start, the watcher gives one compare batch, so a `git init`
    /// between the key read of the load and the start of the watcher shows too.
    ///
    /// The host watches only an engine whose key is a board ID, and it starts one watcher for each engine. A closed
    /// host starts no watcher. When the watcher cannot start, the board keeps its board ID key after a `git init`, and
    /// the host records the failure with swift-log. The host can run other calls while the watcher starts, so it
    /// checks the state again after the start. It stops the new watcher when a close, a parallel start, a retire, or
    /// the release of the last view that held the engine came first.
    ///
    /// - Parameter engine: The engine of the current board of a session.
    private func watchGitInit(of engine: BoardEngine) async {
        guard !isClosed, bareBoardWatches[engine.identity] == nil, await engine.key.isBoardID else {
            return
        }
        let identity = engine.identity
        let watch: BoardWatch
        do {
            watch = try await makeParentWatch(ofRepoAt: engine.root) { host, parent, paths in
                await host.bareBoardDidChange(identity, in: parent, at: paths)
            }
        } catch {
            Self.logWatchFailure(
                "The host cannot watch the folder of a board outside git, so a git init does not change its key",
                path: engine.root.path,
                error: error
            )
            return
        }
        guard !isClosed, bareBoardWatches[identity] == nil, isLoaded(engine), isHeld(engine) else {
            await watch.end()
            return
        }
        bareBoardWatches[identity] = watch
        watch.watcher.compareEachFile()
    }

    /// Gives the current board of a session outside git the key that git gives now, after one batch of the watcher of
    /// its parent folder (divergence.md M9).
    ///
    /// The host reads the key only when the batch can show a `git init` in the root directory of the board
    /// (``gitInitChange(in:ofBoardAt:inside:)``), and the root directory has a `.git` entry now. A change of a
    /// different folder in the parent folder runs no `git`. When git gives a git key, the engine takes it
    /// (``BoardEngine/changeKey(to:)``), the watcher stops, and the scan observer gets the change. When git still gives
    /// a board ID, or the read fails, the watcher stays, so that a later change reads the key again.
    ///
    /// The method runs in the task of the watch, so it stops the watcher with no wait for the end of that task
    /// (``BoardWatch/stop()``).
    ///
    /// A batch that asks for a compare holds the watched parent folder, and reads the key when the root directory has a
    /// `.git` entry. A path that comes in two batches is correct: after the key change, the watch is gone, and before
    /// it, the second read of the key gives the same answer.
    ///
    /// - Parameters:
    ///   - identity: The identity of the root directory of the board.
    ///   - parent: The watched parent folder of the root directory.
    ///   - paths: The changed paths of the batch.
    private func bareBoardDidChange(_ identity: FolderIdentity, in parent: WatchedPlace, at paths: [URL]) async {
        guard
            bareBoardWatches[identity] != nil,
            case .loaded(let engine) = engines[identity],
            let change = Self.gitInitChange(in: parent.changes(in: paths), ofBoardAt: engine.root, inside: parent),
            BoardLocator.hasGitEntry(engine.root),
            let key = await gitKey(ofBoardAt: engine.root)
        else {
            return
        }
        await engine.changeKey(to: key)
        await bareBoardWatches.removeValue(forKey: identity)?.stop()
        configuration.scanObserver?.bareBoardDidChange(change)
    }

    /// Gives the first change of a batch that can show a `git init` in the root directory of a board: a change of the
    /// root directory, of its `.git` entry, or of its git config, or a change of the parent folder itself (for
    /// example the compare batch after the start of the watcher).
    ///
    /// - Parameters:
    ///   - changes: The changes of the batch.
    ///   - root: The root directory of the board.
    ///   - parent: The watched parent folder of the root directory.
    /// - Returns: The change, or `nil` when no change of the batch can show a `git init` in the root directory.
    private static func gitInitChange(
        in changes: [ScanChange],
        ofBoardAt root: URL,
        inside parent: WatchedPlace
    ) -> ScanChange? {
        changes.first { change in change == .repo(root.canonicalPath) || change == .place(parent.path) }
    }

    /// Reads the key of a board outside git again, after a change of its folder.
    ///
    /// - Parameter root: The root directory of the board.
    /// - Returns: The git key, or `nil` when git gives no git key: the folder is still outside git, or the read failed.
    ///   The host records a failed read with swift-log.
    private func gitKey(ofBoardAt root: URL) async -> BoardKey? {
        do {
            let key = try await configuration.boardKeyReader(root)
            return key.isBoardID ? nil : key
        } catch {
            Log.kanban.warning(
                "The host cannot read the git key of a board outside git, so the board keeps its board ID key",
                metadata: ["path": "\(root.path)", "error": "\(error)"]
            )
            return nil
        }
    }

    /// Tells whether an engine is the loaded engine of its folder in the table of the host.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: `true` when the table has this engine, loaded, for the identity of its folder.
    private func isLoaded(_ engine: BoardEngine) -> Bool {
        guard case .loaded(let loaded) = engines[engine.identity] else {
            return false
        }
        return loaded === engine
    }

    // MARK: - File watches

    /// Starts a file watcher on the parent folder of a repo folder, and makes its watch: the watcher of a folder that a
    /// path ref named, or of the folder of a current board outside git. Each batch goes to a receiver with the watched
    /// parent folder, so that the receiver can read the changes of the batch (``WatchedPlace/changes(in:)``). The
    /// watch holds the host weakly.
    ///
    /// - Parameters:
    ///   - repo: The repo folder.
    ///   - receive: Gets the host, the watched parent folder, and the changed paths of each batch.
    /// - Returns: The watch.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    private func makeParentWatch(
        ofRepoAt repo: URL,
        sendingBatchesTo receive: @escaping @Sendable (KanbanHost, WatchedPlace, [URL]) async -> Void
    ) async throws(FolderWatchError) -> BoardWatch {
        let parent = repo.deletingLastPathComponent()
        let watched = WatchedPlace(watching: parent)
        return try await makeFolderWatch(of: parent) { host, paths in
            await receive(host, watched, paths)
        }
    }

    /// Starts a file watcher on one folder, and makes its watch with
    /// ``BoardWatch/init(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)``. The watch holds the host weakly.
    ///
    /// These watches come from here: of a board that could not load, of a folder that a path ref named, and of the
    /// folder of a board outside git (for a `git init`). A call starts each of them, and the host keeps it after the
    /// call. A cancel of a call ends a wait of a watch (``FolderWatchError/cancelled``), so the start runs in a task
    /// of the host: the cancel must not end it.
    ///
    /// The other watches that the host keeps do not come from here. They also start in their own tasks of the host:
    /// the watch of a scan place in a step of the scan places (``queuePlaceStep(of:)``), and the watch of an engine in
    /// the load of its board, in a step of the watches of the engine (``queueStep(of:after:)``), or in its watch task
    /// when the watch moves (``BoardEngine``).
    ///
    /// - Parameters:
    ///   - folder: The folder to watch.
    ///   - receive: Gets the host and the changed paths of each batch.
    /// - Returns: The watch.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    private func makeFolderWatch(
        of folder: URL,
        sendingBatchesTo receive: @escaping @Sendable (KanbanHost, [URL]) async -> Void
    ) async throws(FolderWatchError) -> BoardWatch {
        let watcher = folderWatcher
        let start = tasks.start(.hostWatchStart) { () async -> Result<StartedWatcher, FolderWatchError> in
            do throws(FolderWatchError) {
                return .success(try await StartedWatcher(watching: folder, in: watcher))
            } catch {
                return .failure(error)
            }
        }
        let started = try await start.value.get()
        return BoardWatch(of: started, heldWeaklyBy: self, keepingTaskIn: tasks, sendingBatchesTo: receive)
    }

    /// Records with swift-log that a file watcher of the host cannot start.
    ///
    /// - Parameters:
    ///   - message: What the host cannot do, and the result of the failure.
    ///   - path: The path of the folder that the watcher was to watch.
    ///   - error: The error of the start.
    private static func logWatchFailure(_ message: Logger.Message, path: String, error: any Error) {
        Log.kanban.warning(message, metadata: ["path": "\(path)", "error": "\(error)"])
    }

    // MARK: - Views

    /// Records a session view, so that it gets the changes of the boards. A view records itself when it finds its
    /// board and when a subscription of the view starts. A second record of a view changes nothing.
    ///
    /// - Parameter view: The view.
    func register(_ view: KanbanGraph) {
        views[ObjectIdentifier(view)] = Weak(object: view)
    }

    /// Forgets a session view: it gets no more changes.
    ///
    /// - Parameter view: The view.
    func unregister(_ view: KanbanGraph) {
        views[ObjectIdentifier(view)] = nil
    }

    /// Tells whether a session view gets the changes of the boards. A test reads it to prove that a subscription
    /// registers its view before it adds its subscriber.
    ///
    /// - Parameter view: The view.
    /// - Returns: `true` when the host has the view registered.
    func hasView(_ view: KanbanGraph) -> Bool {
        views[ObjectIdentifier(view)]?.object === view
    }

    /// Puts the changes of some boards into the change log of each loaded board one time (plan.md §6.7, KANBAN-7). The
    /// caller holds the serial gate of each board that changed.
    ///
    /// Each session view logs the changes of the boards that it loaded and that no view before it logged. Other
    /// publishes run at each wait, and a view can register during the round: the round goes to each view that is
    /// registered when the round ends, also a view that registered after the round started.
    ///
    /// An engine whose changes no view logged gets a new change log, so a cursor of the old log gives
    /// `RESYNC_REQUIRED` and no client misses those changes with no word. An engine has changes in the round only when
    /// its board changed, or when its derived fields can read a board that changed (``BoardEngine/readsOtherBoards``).
    /// The log of a board that did not change and that names no other board stays, so its cursors stay valid.
    ///
    /// The round runs in a task of its own, which a cancel of the caller does not reach (divergence.md §58). The changes
    /// are committed, so each view must log them, also when its round must read git or scan for boards.
    ///
    /// - Parameter changed: The changes of each board that changed, by the canonical path of its repo directory.
    func publish(_ changed: [String: BoardChanges]) async {
        guard !changed.isEmpty, !isClosed else {
            return
        }
        await Task { await self.runRound(of: changed) }.value
    }

    /// Runs one round of ``publish(_:)``.
    ///
    /// - Parameter changed: The changes of each board that changed, by the canonical path of its repo directory.
    private func runRound(of changed: [String: BoardChanges]) async {
        let changedEngines = Set(changed.values.map(\.identity))
        var published: Set<ObjectIdentifier> = []
        var logged: Set<FolderIdentity> = []
        while let (id, view) = nextView(notIn: published) {
            published.insert(id)
            logged.formUnion(await view.publish(changed, skipping: logged))
        }
        for engine in loadedEngines where !logged.contains(engine.identity) {
            let hasChanges = changedEngines.contains(engine.identity) ? true : await engine.readsOtherBoards
            if hasChanges {
                await engine.restartLog()
            }
        }
    }

    /// Gives a registered session view that is still alive and that did not get the round yet.
    ///
    /// - Parameter published: The views that got the round.
    /// - Returns: The view and its key in ``views``, or `nil` when each view got the round.
    private func nextView(notIn published: Set<ObjectIdentifier>) -> (ObjectIdentifier, KanbanGraph)? {
        views.removeGoneObjects()
        for (id, view) in views where !published.contains(id) {
            if let object = view.object {
                return (id, object)
            }
        }
        return nil
    }

    // MARK: - Close

    /// Stops all board work of the host, for example at the exit of the process (card ^tz2k7k4), and returns only after
    /// each task of that work has ended. Call it before the other libraries of the process stop, so that no folder
    /// change and no call starts board work after them. The close does not stop the ``folderWatcher``: the host package
    /// owns it, and other packages of the process share it.
    ///
    /// At its start, the host is closed: a new session (``session(workingDirectory:actor:)``), each new call and each
    /// new subscription of a session view, each new change stream of a folder (``boardChanges(inFolder:)``), and each
    /// hold of a board (also a related board in a call), throw ``KanbanHostClosedError``. A hold or a release of a
    /// board queues no step of the board watches and calls no observer, and a step that runs does nothing. Then the
    /// close does these things, in this order:
    ///
    /// 1. It waits until each call of a session view of the host that runs now, and the board load of each new session
    ///    that runs now, has ended. Such a call ends as usual, or it throws ``KanbanHostClosedError`` at its next hold
    ///    of a board, and then it writes nothing. A related board that moved and that the call cannot follow because of
    ///    the close stays in the view. A session whose load ends after the start of the close closes the new engine,
    ///    and throws ``KanbanHostClosedError``.
    /// 2. It starts these stops, each in a task of the host: of the watch of each scan place, of each board that could
    ///    not load, of each folder that a path ref named, and of the folder of each current board outside git; the close
    ///    of each engine (also the engine of a load that runs now, and each retired engine), which stops its watcher,
    ///    ends its subscriptions, and waits for the embeddings of its search (``BoardEngine/close()``); and the stop of
    ///    the watcher of each change stream of a board folder.
    /// 3. It waits until each task of the host and of its engines has ended (``tasks``): each of these stops, the task
    ///    of each watch (also of each watch that a step stopped before), each step of the watches, each load, each
    ///    change stream of a folder, each relay of a subscription, and each call of the embedder of a search
    ///    (``BoardEmbedder``), also of a retired engine that no one keeps. From the start of the close, each new call of
    ///    the embedder is refused, and the search ranks by the keyword signals. The close waits again for each task
    ///    that a task started during the wait, until no task runs.
    ///
    /// After the close returns, no task of the host or of its engines runs, and the observers get no call. A read of a
    /// folder with no session (``readBoard(inFolder:)``, ``boardStamp(ofFolder:)``, ``purgedFiles(inFolder:)``) still
    /// works: it holds no watch and no engine, and it does its work in the call of its caller.
    ///
    /// A second close waits for the same calls and tasks as the first. The boards stay in memory until the host is
    /// gone. A closed host stays closed: make a new host to load the boards again.
    ///
    /// A cancel of the task of a caller ends the close of that caller early (card ^xgnsy06): its waits for the running
    /// calls and for the tasks of the host end at once, also while a load, an embed, or a call never ends. The close
    /// records with swift-log the work of each task of the host that still runs (``HostWork``), and returns. The host
    /// stays closed, and each task that still runs goes on until it ends. The cancel ends no wait of a different caller:
    /// a close that no cancel ended returns only after each call and each task ended. When a cancel ends the wait for
    /// the running calls and no other close waits for them, the stops of step 2 start at once.
    ///
    /// Do not await the close from inside work of this host: a call of a session view, the board load of a new session,
    /// a serial gate, a load, a step of the watches, a batch, or a call of an observer. The close waits for that work,
    /// so it would never return. Such a close stops the process at once with a precondition failure that tells this
    /// (``KanbanHostCloseError``). A `Task` that such work starts is work of this host too, because Swift copies the
    /// task-local mark of the work into it (``HostTasks``). The host cannot know whether the work awaits that task, so
    /// it refuses a close from it too: a close that the work awaits would never return. To close the host from inside
    /// its work, start the close with `Task.detached`, and do not await it there. A close of a different host from
    /// inside this work runs as usual.
    public func close() async {
        do {
            try await closeOrRefuse()
        } catch {
            preconditionFailure("\(error)")
        }
    }

    /// Runs ``close()``, or refuses a close that comes from inside work of this host (``HostTasks/isInsideWork``).
    ///
    /// - Throws: ``KanbanHostCloseError/insideHostWork`` when the caller runs inside work of this host. Then the close
    ///   does nothing.
    func closeOrRefuse() async throws(KanbanHostCloseError) {
        guard !tasks.isInsideWork else {
            throw .insideHostWork
        }
        if isClosed {
            configuration.loadObserver?.hostCloseWillWaitForFirstClose()
        } else {
            startClose()
        }
        closesWaitingForCalls += 1
        await waitForRunningCalls()
        closesWaitingForCalls -= 1
        // A cancelled close leaves the stops to a close that still waits for the calls.
        if !Task.isCancelled || closesWaitingForCalls == 0 {
            stopBoardWork()
        }
        let left = await tasks.waitUntilEmpty()
        if !left.isEmpty {
            Log.kanban.warning(
                "A cancel ended the close of the host while tasks of the host still run",
                metadata: ["tasks": "\(left)"]
            )
        }
    }

    /// Closes the host: from now on it gives no new session, call, or hold, and starts no new embed.
    private func startClose() {
        isClosed = true
        tasks.refuseGuardedWork()
        configuration.loadObserver?.hostCloseDidStart()
    }

    /// Starts the stop of each part of the host, each in a task of the host: each watch of the host, each engine of the
    /// table (also the engine of each load that runs now), each retired engine that is still alive, and the watcher of
    /// each change stream of a board folder. A second call does nothing.
    ///
    /// The method waits for none of them, because a stop can wait for a load, an embed, or a call that never ends. Each
    /// close waits for the tasks with ``HostTasks/waitUntilEmpty()``, which a cancel ends.
    private func stopBoardWork() {
        guard !didStopBoardWork else {
            return
        }
        didStopBoardWork = true
        for watch in takeHostWatches() {
            tasks.start(.closeStop) { await watch.stop() }
        }
        for slot in engines.values {
            switch slot {
            case .loaded(let engine):
                tasks.start(.closeStop) { await engine.close() }
            case .loading(let load):
                tasks.start(.closeStop) { await (try? load.value)?.close() }
            }
        }
        for engine in retiredEngines.compactMap(\.object) {
            tasks.start(.closeStop) { await engine.close() }
        }
        retiredEngines = []
        for watcher in folderFeedWatchers.compactMap(\.object) {
            tasks.start(.closeStop) { await watcher.stop() }
        }
        folderFeedWatchers = []
        for key in watchControls.keys {
            watchControls[key]?.isWatching = false
        }
    }

    /// Takes the watch of each scan place, of each board that could not load, of each folder that a path ref named, and
    /// of the folder of each current board outside git away from the host. The caller stops them.
    ///
    /// - Returns: The watches.
    private func takeHostWatches() -> [BoardWatch] {
        let watches =
            scanPlaces.values.compactMap(\.watch) + unloadableBoards.values.map(\.watch)
            + knownFolders.values.map(\.watch) + Array(bareBoardWatches.values)
        for path in scanPlaces.keys {
            scanPlaces[path]?.watch = nil
        }
        unloadableBoards = [:]
        knownFolders = [:]
        bareBoardWatches = [:]
        return watches
    }
}

// MARK: - Configuration

/// The parts of a ``KanbanHost`` that a test can change: the readers of git, the clock, the ULID source, the
/// locator, the embedder, the writer of the logs, the observers, the size of the change logs, and the store of the
/// iCloud conflict versions. The folder watcher is a parameter of ``KanbanHost`` itself.
struct HostConfiguration: Sendable {
    /// Reads the key of the board of a repo.
    let keyReader: BoardKeyReader

    /// Reads the top folder of the worktree of a folder.
    let topReader: WorktreeTopReader

    /// The clock that gives the time of a change.
    let clock: @Sendable () -> DateTime

    /// The source of the transaction ULIDs and the event ids of each board.
    let ids: any ULIDSource

    /// Finds the related boards.
    let locator: BoardLocator

    /// The embedder of the search of each board, or `nil` for BM25 and trigram only.
    let embedder: (any PooledEmbedding)?

    /// Gets a call when a file watcher applies a batch, or `nil` for no calls.
    let batchObserver: (any LiveGraphObserver)?

    /// The writer of the appends of each commit.
    let logWriter: any EventLogWriter

    /// Gets a call when the file load of a board starts and ends, or `nil` for no calls.
    let loadObserver: (any BoardLoadObserver)?

    /// Gets a call when each worker of a loader reads a file, or `nil` for no calls.
    let workerObserver: (any LoaderWorkerObserver)?

    /// Gets a call when a scan for the related boards starts, when the file watcher of a scan place sees a change,
    /// when the host forgets what git told about a folder that a path ref named, and when a current board outside git
    /// gets its git key, or `nil` for no calls.
    let scanObserver: (any BoardScanObserver)?

    /// The store of the iCloud conflict versions of the board files (TestudoApp D179). The engine of each board and
    /// each change stream of a folder (``KanbanHost/boardChanges(inFolder:)``) merge the conflict versions that it
    /// gives. A test gives a store of plain files, because only a ubiquitous item has real conflict versions.
    let fileVersions: any FileVersionSource

    /// The board IDs that the host gave to the boards outside git whose log has no board ID yet (divergence.md M9).
    let bareBoardIDs = BareBoardIDs(mintingFrom: SystemULIDSource())

    /// Reads the key of the board of a root directory: the git key from ``keyReader``, or the board ID of a board
    /// outside git when git tells that the folder is not in a git repo (divergence.md M9). The engine, the scan, and
    /// the path refs read each key with it.
    var boardKeyReader: BoardKeyReader {
        { [keyReader, bareBoardIDs] root throws(BoardKeyError) in
            do throws(BoardKeyError) {
                return try await keyReader(root)
            } catch .notARepo {
                return bareBoardIDs.key(ofBoardAt: root)
            }
        }
    }

    /// Makes a configuration. Each default is the value of the process: git, the system clock, random ULIDs, and the
    /// log files.
    ///
    /// - Parameters:
    ///   - keyReader: Reads the key of the board of a repo.
    ///   - topReader: Reads the top folder of the worktree of a folder.
    ///   - clock: The clock that gives the time of a change.
    ///   - ids: The source of the transaction ULIDs and the event ids.
    ///   - locator: Finds the related boards.
    ///   - embedder: The embedder of the search, or `nil` for BM25 and trigram only.
    ///   - batchObserver: Gets a call when a file watcher applies a batch, or `nil` for no calls.
    ///   - logWriter: The writer of the appends of each commit.
    ///   - loadObserver: Gets a call when the file load of a board starts and ends, or `nil` for no calls.
    ///   - workerObserver: Gets a call when each worker of a loader reads a file, or `nil` for no calls.
    ///   - scanObserver: Gets a call when a scan starts, when the file watcher of a scan place sees a change, when the
    ///     host forgets what git told about a folder that a path ref named, and when a current board outside git gets
    ///     its git key, or `nil` for no calls.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files.
    init(
        keyReader: @escaping BoardKeyReader = BoardKey.read(fromRepoAt:),
        topReader: @escaping WorktreeTopReader = BoardKey.worktreeTop(of:),
        clock: @escaping @Sendable () -> DateTime = { DateTime(Date()) },
        ids: any ULIDSource = SystemULIDSource(),
        locator: BoardLocator = .default,
        embedder: (any PooledEmbedding)? = nil,
        batchObserver: (any LiveGraphObserver)? = nil,
        logWriter: any EventLogWriter = FileEventLogWriter(),
        loadObserver: (any BoardLoadObserver)? = nil,
        workerObserver: (any LoaderWorkerObserver)? = nil,
        scanObserver: (any BoardScanObserver)? = nil,
        fileVersions: any FileVersionSource = ICloudFileVersions()
    ) {
        self.keyReader = keyReader
        self.topReader = topReader
        self.clock = clock
        self.ids = ids
        self.locator = locator
        self.embedder = embedder
        self.batchObserver = batchObserver
        self.logWriter = logWriter
        self.loadObserver = loadObserver
        self.workerObserver = workerObserver
        self.scanObserver = scanObserver
        self.fileVersions = fileVersions
    }
}

// MARK: - Table entries

/// The engine of one board in the table of a ``KanbanHost``.
private enum EngineSlot {
    /// The board loads. Each caller waits for this task.
    case loading(Task<BoardEngine, Error>)

    /// The board is loaded.
    case loaded(BoardEngine)
}

/// One hold of an engine by a caller (card ^r5v2k7m). A release of the hold (``KanbanHost/release(_:)``) lets go of
/// this hold only, so a later hold of the same caller stays.
struct EngineHold: Hashable, Sendable {
    /// The number of the engine (``BoardEngine/number``).
    fileprivate let engine: UInt64

    /// The number of the hold. The host gives each hold the next number.
    fileprivate let number: UInt64
}

/// An engine and the hold of the caller that got it (card ^r5v2k7m).
struct HeldEngine: Sendable {
    /// The engine.
    let engine: BoardEngine

    /// The hold of the caller.
    let hold: EngineHold
}

/// The holds of one engine and the state of its file watches, in the table of a ``KanbanHost`` (card ^r5v2k7m).
private struct EngineWatchControl {
    /// The engine.
    let engine: BoardEngine

    /// The number of each hold that a caller did not release yet.
    var holds: Set<UInt64> = []

    /// `true` when the last step of the chain left the watches running: the file watcher of the engine, and the watch
    /// of a `git init` in its folder when the engine has one.
    var isWatching: Bool

    /// The last step of the chain, or `nil` before the first step. A new step waits for it.
    var lastStep: Task<Result<Void, FolderWatchError>, Never>?

    /// The number of steps of the chain that are queued or run now.
    var runningSteps = 0

    /// Makes the control of an engine with no hold.
    ///
    /// - Parameters:
    ///   - engine: The engine.
    ///   - isWatching: `true` when the watches of the engine run now.
    init(engine: BoardEngine, isWatching: Bool) {
        self.engine = engine
        self.isWatching = isWatching
    }
}

/// The users and the file watch of one scan place, in the table of a ``KanbanHost`` (card ^xgnsy06). A scan asks for a
/// watch of its places. The release of the last session view that uses a place takes the need for the watch away, and
/// the next use or scan gives it again.
private struct ScanPlaceState {
    /// The folder of the place.
    let place: URL

    /// The number of the holds of session views that use the place (``KanbanHost/engine(ofSessionBoardAt:)``).
    private(set) var users = 0

    /// `true` after the first scan of the place. A use alone starts no watch.
    private var isScanned = false

    /// `true` from the release of the last user until the next use or scan.
    private var isReleased = false

    /// The file watch of the place while it runs.
    var watch: BoardWatch?

    /// `true` when the scan indexes of the place can miss a change, because no watcher ran for a time or a watcher
    /// could not start. The next watch of the place compares the place with the marks of its indexes.
    var needsCompare = false

    /// The last step of the chain of the place, or `nil` before the first step. A new step waits for it.
    var lastStep: Task<Void, Never>?

    /// The number of steps of the chain of the place that are queued or run now.
    var runningSteps = 0

    /// Makes the state of a place with no user and no scan.
    ///
    /// - Parameter place: The folder of the place.
    init(of place: URL) {
        self.place = place
    }

    /// `true` while the place must have a watch: a scan watched it, and the release of a last user did not come after
    /// the last use or scan.
    var needsWatch: Bool {
        isScanned && !isReleased
    }

    /// `true` when the place has a watch exactly when it needs one.
    var isSettled: Bool {
        needsWatch == (watch != nil)
    }

    /// Records a scan of the place: the place needs a watch.
    mutating func scan() {
        isScanned = true
        isReleased = false
    }

    /// Records one more user of the place. A place that a scan watched before needs its watch again.
    mutating func addUser() {
        users += 1
        isReleased = false
    }

    /// Records that one user let go of the place. After the last user, the place needs no watch.
    mutating func removeUser() {
        users -= 1
        isReleased = users == 0
    }
}

/// A related board that could not load (divergence.md Q7): the error of its last load, and the file watcher whose
/// first batch makes the host load the board again.
private struct UnloadableBoard {
    /// The error of the last load of the board.
    let error: any Error

    /// The file watcher of the `.kanban/` directory of the board, or of its repo directory.
    let watch: BoardWatch
}

/// A folder that a path ref named (divergence.md §16, Gap 1; divergence.md X4): what git told about it, and the file
/// watcher whose change of the watched repo makes the host forget it.
private struct KnownFolder {
    /// What git told about the folder, its watched repo, and the mark of its watched repo.
    var record: PathRefRecord

    /// The file watcher of the parent folder of the watched repo folder.
    let watch: BoardWatch
}

/// An object that the host does not keep alive: a session view, or a retired engine (divergence.md §16, Gap 6).
private struct Weak<Object: AnyObject> {
    /// The object, or `nil` after the object is gone.
    weak var object: Object?

    /// `true` while the object is alive.
    var isAlive: Bool {
        object != nil
    }
}

extension Array {
    /// Removes each entry whose object is gone, so that the list of objects that the host does not keep alive does
    /// not grow with dead entries.
    fileprivate mutating func removeGoneObjects<Object>() where Element == Weak<Object> {
        removeAll { entry in !entry.isAlive }
    }
}

extension Dictionary {
    /// Removes each entry whose object is gone, so that the table of objects that the host does not keep alive does
    /// not grow with dead entries.
    fileprivate mutating func removeGoneObjects<Object>() where Value == Weak<Object> {
        self = filter { _, entry in entry.isAlive }
    }
}
