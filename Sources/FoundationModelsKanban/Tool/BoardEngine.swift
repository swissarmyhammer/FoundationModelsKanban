import FolderWatch
import Foundation
import FoundationModels
import FoundationModelsExtras

/// Sends the changes of the live graphs of some boards to the session views of the process (plan.md §6.7,
/// divergence.md §16). The changes are by the canonical path of the repo directory of each board.
typealias ChangePublisher = @Sendable ([String: BoardChanges]) async -> Void

/// Tells the host that an engine retired because its folder moved away from its root path, so that the host lets go
/// of the engine (divergence.md §16, Gap 6). The call does not wait for the serial gate of an engine.
typealias EngineRetirement = @Sendable (BoardEngine) async -> Void

/// Gets a call when the file load of a board starts and when it ends.
///
/// A test uses it to count the loads of a board, to prove that the key read and the file load run at the same time
/// (divergence.md §16, L1), and to make a load slow, so that it can prove that two related boards load at the same
/// time (divergence.md §16, L5).
protocol BoardLoadObserver: Sendable {
    /// Tells that the file load of a board started. The load waits until this method returns.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidStart(at root: URL) async

    /// Tells that the file load of a board ended.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidFinish(at root: URL)

    /// Tells that the merge of the event lists of a loaded board starts. The merge waits until this method returns.
    ///
    /// A test uses it to hold the merge, so that it can prove that the search update starts before the merge ends
    /// (divergence.md §16, L4).
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardEventsWillMerge(at root: URL) async

    /// Tells that the file watcher of a board that could not load saw a change, so the next call that reaches the
    /// board loads it again (divergence.md Q7).
    ///
    /// A test uses it to wait for the change, and then for its effect.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func unreadableBoardDidChange(at root: URL)

    /// Tells that a hold of a board waits for an earlier step of the chain of the file watches of the board, for
    /// example a stop that runs now (card ^r5v2k7m).
    ///
    /// A test uses it to know that the hold is queued after a stop that the test holds.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardHoldWillWait(at root: URL)

    /// Tells that a step of the chain of the file watches of a board starts the file watcher again, because a caller
    /// holds the board again (card ^r5v2k7m). The start waits until this method returns.
    ///
    /// A test uses it to hold the start, so that a different hold or release comes during the start.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatcherWillStart(at root: URL) async

    /// Tells that a step of the chain of the file watches of a board stops the watches, because no caller holds the
    /// board (card ^r5v2k7m). The stop waits until this method returns.
    ///
    /// A test uses it to hold the stop, so that a hold comes during the stop.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatchesWillStop(at root: URL) async

    /// Tells that a move of the file watcher of a board to its `.kanban/` directory started the new watcher, and now
    /// stops the old one (plan.md §5.6, card ^aq41nrr). The stop waits until this method returns.
    ///
    /// A test uses it to hold the move, so that a stop of the engine comes during the move.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardMoveWillStopOldWatcher(at root: URL) async

    /// Tells that a stop of the watcher of a board waits for a move or for a start of the watcher that runs now (card
    /// ^aq41nrr).
    ///
    /// A test uses it to know that the stop waits before the test lets the held change go.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardStopWillWaitForWatcher(at root: URL)

    /// Tells that a close of the host started (``KanbanHost/close()``, card ^tz2k7k4): the host is closed, and the
    /// close now waits for each running call, each step of the watches, and each watch task.
    ///
    /// A test uses it to know that a close runs, so that it can let a held call, a held start, or a held batch go
    /// during the close.
    func hostCloseDidStart()

    /// Tells that a close reached a host that an earlier close closed already (``KanbanHost/close()``, card ^tz2k7k4).
    /// The new close then waits for the same calls and tasks as the earlier one.
    ///
    /// A test uses it to know that a second close called the host before the test lets held work go.
    func hostCloseWillWaitForFirstClose()
}

extension BoardLoadObserver {
    /// Does nothing. An observer that records only the file loads does not hold the merge.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardEventsWillMerge(at root: URL) async {}

    /// Does nothing. An observer that records only the file loads does not wait for a change of a board that could
    /// not load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func unreadableBoardDidChange(at root: URL) {}

    /// Does nothing. An observer that records only the file loads does not wait for a queued hold.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardHoldWillWait(at root: URL) {}

    /// Does nothing. An observer that records only the file loads does not hold a start of a watcher.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatcherWillStart(at root: URL) async {}

    /// Does nothing. An observer that records only the file loads does not hold a stop of the watches.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatchesWillStop(at root: URL) async {}

    /// Does nothing. An observer that records only the file loads does not hold a move of a watcher.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardMoveWillStopOldWatcher(at root: URL) async {}

    /// Does nothing. An observer that records only the file loads does not follow a stop that waits.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardStopWillWaitForWatcher(at root: URL) {}

    /// Does nothing. An observer that records only the file loads does not follow a close.
    func hostCloseDidStart() {}

    /// Does nothing. An observer that records only the file loads does not follow a second close.
    func hostCloseWillWaitForFirstClose() {}
}

/// The engine of one board in a process: its live graph and commit path, its file watcher, its serial gate, its
/// search, and its change feed (plan.md §5.4, §5.6, §6.4, §6.7, divergence.md §16).
///
/// The ``KanbanHost`` makes one engine for each board, and gives it to each session view whose current board or
/// related board it is. The engine owns its watcher: the watcher starts when the engine loads, stops when no session
/// view holds the board (``stopWatching()``) or when the engine closes, and starts again when a view holds the board
/// again (``startWatching(in:)``, card ^r5v2k7m). A board with no `.kanban/` directory yet has a watcher on its repo
/// directory; the watcher moves to `.kanban/` when the directory appears (X13).
///
/// The board stays in memory until the host closes. A session view that reads the board reads ``readSession()``: the
/// session with the cursor of the change log of the board; it reads no file. A call that writes holds ``gate``, runs
/// on a copy of the session, and gives the new session back with ``replaceSession(with:)`` while it still holds the
/// gate (write through). The watcher brings each change from outside the process into memory, inside the gate.
///
/// A user can move the repo away and make a new repo at the same path. The folder at ``root`` then is not the folder
/// of the engine (``isAtRoot``), and the engine reads and writes no file at the path: it retires (``retire()``), and
/// the host lets go of it (divergence.md §16, Gap 6).
actor BoardEngine {
    /// The identity of the repo directory of the board: the key of the engine in the host.
    nonisolated let identity: FolderIdentity

    /// The tasks of the host (``HostTasks``, card ^tz2k7k4): the task of each watch of the engine and the relay task of
    /// each subscriber of its feed start there, so that a close of the host waits for them.
    nonisolated let tasks: HostTasks

    /// The number that the host gave to the engine at its load (card ^r5v2k7m). The host gives each engine the next
    /// number, so two engines of one host never have the same number, also after a retired engine is gone. The host
    /// keys the holds and the steps of the file watches of the engine by it.
    nonisolated let number: UInt64

    /// The root directory of the repo of the board, as the first load found it.
    nonisolated let root: URL

    /// The canonical path of ``root`` (`URL.canonicalPath`): the key of the board in the change rounds and in the
    /// session views. The engine calculates it one time, at its start, because each calculation is a `realpath(3)` call
    /// of the file system, and each write of each board reads the key of each engine that a session view holds. The
    /// path does not change when the folder is removed, so the stored value stays correct.
    nonisolated let canonicalRoot: String

    /// The gate that lets one operation of the board run at a time: a mutation or the start of a subscription of a
    /// session view, or a batch of the watcher. A query holds no gate (divergence.md §59).
    nonisolated let gate = SerialGate()

    /// The change log of the board and its subscribers (plan.md §6.7, KANBAN-7): one log for the engine, which each
    /// session view of the board reads.
    nonisolated let feed: ChangeFeed

    /// The live graph of the board and its commit path.
    private(set) var session: CommitSession

    /// The gate that lets one write of the change log run at a time: an append of the changes of a round, or a new
    /// log. Thus ``newestCursor`` follows the writes of the log in their order.
    private let logGate = SerialGate()

    /// The cursor of the newest change of the change log, as the last write of the log left it (KANBAN-7).
    private var newestCursor: String

    /// The session of the board as the change log holds it, with its cursor (KANBAN-7): each change of the board in
    /// this session is in the log at or before the cursor, and each change of the board after the cursor is not in
    /// this session. ``readSession()`` gives it.
    private var loggedSession: CommitSession

    /// `true` from the take of the changes of an operation (``takeLiveChanges()``) until the operation has put them
    /// into the change log (``finishLogging()``). ``loggedSession`` then stays the session before the operation.
    private var isLogging = false

    /// The state of the file watcher of the board.
    private var watchState: EngineWatchState

    /// The gate that lets one move or stop of a watcher of the engine run at a time. Each stop of the engine waits at
    /// it, so a stop returns only after a move that runs has ended (card ^aq41nrr). A holder waits for no serial
    /// gate of a board, so a caller that holds ``gate`` can wait at it.
    private let watcherGate = SerialGate()

    /// The gate that ``startWatching(in:)`` holds while it starts a watcher, so that ``close()`` can wait for the
    /// start. A holder waits for no serial gate of a board.
    private let startGate = SerialGate()

    /// `true` while a move of the watcher holds ``watcherGate``.
    private var isMovingWatcher = false

    /// `true` while a start of the watcher holds ``startGate``.
    private var isStartingWatcher = false

    /// Gets a call when the watcher applies a batch, or `nil` for no calls.
    private let batchObserver: (any LiveGraphObserver)?

    /// The store of the iCloud conflict versions of the board files (``HostConfiguration/fileVersions``).
    private let fileVersions: any FileVersionSource

    /// Sends the changes of a batch of the watcher to the session views.
    private let publish: ChangePublisher

    /// Tells the host that the engine retired.
    private let reportRetirement: EngineRetirement

    /// Gets a call at the steps of the watcher of the engine, or `nil` for no calls.
    private let watchObserver: (any BoardLoadObserver)?

    /// The embedder of the search of the board, or `nil` for BM25 and trigram only. A retired engine makes it refuse
    /// each new embed (``retire()``). A test reads it to prove the refusal.
    nonisolated let searchEmbedder: BoardEmbedder?

    /// Makes the engine of a loaded board.
    ///
    /// - Parameters:
    ///   - identity: The identity of the repo directory of the board.
    ///   - number: The number that the host gives to the engine.
    ///   - root: The root directory of the repo of the board.
    ///   - session: The loaded session of the board.
    ///   - tasks: The tasks of the host, where the task of each watch and each relay of the engine starts.
    ///   - searchEmbedder: The embedder of the search of the board, or `nil` for BM25 and trigram only.
    ///   - batchObserver: Gets a call when the watcher applies a batch, or `nil` for no calls.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files.
    ///   - watchObserver: Gets a call at the steps of the watcher of the engine, or `nil` for no calls.
    ///   - publish: Sends the changes of a batch of the watcher to the session views.
    ///   - reportRetirement: Tells the host that the engine retired.
    private init(
        identity: FolderIdentity,
        number: UInt64,
        root: URL,
        session: CommitSession,
        keepingTasksIn tasks: HostTasks,
        embeddingWith searchEmbedder: BoardEmbedder?,
        observingBatchesWith batchObserver: (any LiveGraphObserver)?,
        readingVersionsWith fileVersions: any FileVersionSource,
        observingWatchesWith watchObserver: (any BoardLoadObserver)?,
        publishingTo publish: @escaping ChangePublisher,
        reportingRetirementTo reportRetirement: @escaping EngineRetirement
    ) async {
        let feed = ChangeFeed(keepingTasksIn: tasks)
        let cursor = await feed.cursor
        self.identity = identity
        self.number = number
        self.tasks = tasks
        self.searchEmbedder = searchEmbedder
        self.root = root
        canonicalRoot = root.canonicalPath
        self.session = session
        self.feed = feed
        newestCursor = cursor
        loggedSession = session.read(atCursor: cursor)
        self.batchObserver = batchObserver
        self.fileVersions = fileVersions
        self.watchObserver = watchObserver
        self.publish = publish
        self.reportRetirement = reportRetirement
        watchState = .unwatched
    }

    /// `true` while the folder at ``root`` is the folder of the engine. When a user moved the repo away and made a
    /// new repo at the same path, the folder at the path has a different identity, or the path holds no folder. The
    /// engine then must not read or write a file at the path (divergence.md §16, Gap 6). The check reads the identity
    /// of the folder with one `stat`.
    nonisolated var isAtRoot: Bool {
        (try? FolderIdentity(of: root)) == identity
    }

    /// The file watcher of the board while it runs, or `nil` when the board has no watcher. A test reads it to prove
    /// which directory the engine watches, and that a close stopped the watcher.
    var activeWatch: BoardWatch? {
        guard case .watching(let watch) = watchState else {
            return nil
        }
        return watch
    }

    // MARK: - Load

    /// Loads a board: it starts the file watcher, and reads the key and the log files of the board, all at the same
    /// time (divergence.md §16, L1). The log does not store the key, so the file load does not wait for it.
    ///
    /// The load does not wait for the start of the watcher. Each watch of the host waits for the one
    /// ``FolderWatcher``, and each start of its stream is a synchronous FSEvents call that can take a long time. Thus a
    /// load that waits for its watcher also waits for the watcher starts of the other loads, and the boards do not load
    /// at the same time. A change during the load is not lost: after the load and the start, the watcher gives one
    /// batch that asks for a compare (``BoardWatcher/compareEachFile()``), so the engine compares each file of the
    /// board with the signatures of the load. A change after the start gives its own batch, which waits until the
    /// engine is made. The stream can lose a change directly after its start. Thus, when the directory is not live yet
    /// at the start of the watch, the engine compares each file one more time at the batch with
    /// ``FolderCompareReason/live``, which comes when the directory becomes live (``FolderWatchState``). A directory
    /// that is live already gets no such batch.
    ///
    /// The load checks first that the `.kanban/` directory is not a board of the old Rust kanban (divergence.md Q6),
    /// so the engine reads and writes nothing of an incompatible board. When the load fails, the watcher stops. When
    /// the watcher cannot start, the load fails.
    ///
    /// The function is not isolated to an actor, so the host does not wait for it, and boards load at the same time
    /// (divergence.md §16, L6).
    ///
    /// - Parameter request: What to load, and the parts of the host that the engine uses.
    /// - Returns: The engine, with the board in memory and its search updated.
    /// - Throws: ``EventLogError/incompatibleBoard(directory:)`` when the `.kanban/` directory has Rust files. An
    ///   ``EventLogError`` when a file cannot be read, a ``BoardKeyError`` when git cannot give the key, or a
    ///   ``FolderWatchError`` when the watcher cannot start.
    static func load(_ request: EngineLoad) async throws -> BoardEngine {
        async let starting = startedWatcher(for: request)
        let session: CommitSession
        do {
            session = try await request.session()
        } catch {
            await (try? await starting)?.watcher.stop()
            throw error
        }
        let started = try await starting
        let engine = await BoardEngine(
            identity: request.identity,
            number: request.number,
            root: request.root,
            session: session,
            keepingTasksIn: request.tasks,
            embeddingWith: request.embedder,
            observingBatchesWith: request.configuration.batchObserver,
            readingVersionsWith: request.configuration.fileVersions,
            observingWatchesWith: request.configuration.loadObserver,
            publishingTo: request.publish,
            reportingRetirementTo: request.reportRetirement
        )
        if let started {
            await engine.consume(started)
            started.watcher.compareEachFile()
        }
        return engine
    }

    /// Starts the file watcher of a board that loads, when the load starts a watcher.
    ///
    /// - Parameter request: What to load, and the parts of the host that the engine uses.
    /// - Returns: The started watcher, or `nil` when the load starts no watcher.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    private static func startedWatcher(for request: EngineLoad) async throws(FolderWatchError) -> StartedWatcher? {
        guard request.startsWatcher else {
            return nil
        }
        return try await BoardWatcher.started(onBoardAt: request.root, in: request.folderWatcher)
    }

    // MARK: - Session

    /// Gives the new session of the board after a call. The caller must hold ``gate``. The new session keeps the
    /// current key of the board, because ``changeKey(to:)`` does not wait for the gate: a call that started before a
    /// key change gives a session with the key before the change.
    ///
    /// - Parameter newSession: The session after the call.
    func replaceSession(with newSession: CommitSession) {
        storeKeepingKey(newSession)
    }

    /// Gives the board the key that git gives now, when it is not the current key (divergence.md M9). For example, a
    /// `git init` in the folder of a board outside git changes its key from its board ID to the git key, and the host
    /// then reads the new key from git with no restart. The next write records the key before the change as a name of
    /// the board (``CommitSession/changeKey(to:)``).
    ///
    /// The change does not wait for ``gate``: a caller can hold the gate of this engine while it loads a related
    /// board. A call or a batch that runs now keeps the change when it gives back its session
    /// (``replaceSession(with:)``).
    ///
    /// - Parameter key: The key that git gives now.
    func changeKey(to key: BoardKey) {
        session.changeKey(to: key)
        loggedSession.changeKey(to: key)
    }

    /// The current key of the board: the git key, or the board ID of a board outside git (divergence.md M9).
    var key: BoardKey {
        session.key
    }

    /// Gives the session of the board for a read that does not hold ``gate``, with the cursor of the change log at the
    /// same point (KANBAN-7): the session that the log holds, and the cursor of the newest change of the log. A query
    /// document reads its board with this call (divergence.md §59), and a call reads each related board whose gate it
    /// does not hold with it.
    ///
    /// The engine keeps the two as one value, and the read takes it with no wait, so no change goes into the log
    /// between the read of the session and the read of the cursor. While an operation of the board puts its changes
    /// into the log, the read gives the session and the cursor from before the operation. Thus `changes(after:)` with
    /// the cursor gives each change of the board after the read, with none lost and none repeated.
    ///
    /// The read holds its cursor in the change log until its call ends (``ReadScope``, card ^w7qcgdy): the caller can
    /// subscribe after the cursor, and the log keeps each change after it until then.
    ///
    /// - Returns: The session, with the cursor of the read.
    func readSession() -> CommitSession {
        ReadScope.hold(loggedSession.changeCursor, in: feed)
        return loggedSession
    }

    /// Gives the session of the board for a read that holds ``gate``, with the cursor of the newest change of the
    /// change log (KANBAN-7). Each change of the board goes into the log inside the gate, so the log holds each change
    /// of the session when the holder starts. A change that the holder makes later is after the cursor. The read holds
    /// its cursor in the change log until its call ends, as ``readSession()`` does.
    ///
    /// - Returns: The newest session, with the cursor of the read.
    func readSessionHoldingGate() -> CommitSession {
        ReadScope.hold(newestCursor, in: feed)
        return session.read(atCursor: newestCursor)
    }

    /// Puts the changes of one round into the change log of the board
    /// (``ChangeFeed/append(_:readingNodesOf:resolvingIn:)``). The writes of the log run one at a time.
    ///
    /// - Parameters:
    ///   - changes: The changes, each of one transaction, in the order of their transactions.
    ///   - view: The read view of the board after the round. The filter of each subscriber tests its nodes.
    ///   - board: The board that the resolvers of the changes read.
    func log(_ changes: [Change], readingNodesOf view: BoardView, resolvingIn board: EventBoard) async {
        await writeLog { feed in
            await feed.append(changes, readingNodesOf: view, resolvingIn: board)
        }
    }

    /// Puts a new, empty change log in the place of the log of the board, when no session view could log the changes
    /// of a round (``ChangeFeed/restart()``). A cursor of the old log then gives `RESYNC_REQUIRED`.
    func restartLog() async {
        await writeLog { feed in
            feed.restart()
        }
    }

    /// Tells whether the derived fields of the board can read another board: its graph names a board of a
    /// cross-board dependency or of an assignee. A board that names no other board and did not change has no change
    /// in a round, so its log need not restart when no session view logged the round.
    var readsOtherBoards: Bool {
        !RelatedBoards.loadable.crossBoardRequests(of: session.live.graph, inBoard: key.description).isEmpty
    }

    /// Records that an operation of the board put the changes that it took into the change log, or that no session
    /// view could log them and the log restarted. A read that does not hold ``gate`` then gets the session of the
    /// operation, with the cursor of the newest change of the log. The caller must hold ``gate``.
    func finishLogging() {
        isLogging = false
        loggedSession = session.read(atCursor: newestCursor)
    }

    /// Runs one write of the change log while it holds ``logGate``, and then records the cursor of the newest change
    /// of the log.
    ///
    /// - Parameter write: The write: it gets the feed of the board.
    private func writeLog(_ write: @Sendable (ChangeFeed) async -> Void) async {
        let feed = feed
        await logGate.run {
            await write(feed)
            await self.recordNewest(await feed.cursor)
        }
    }

    /// Records the cursor of the newest change of the change log after a write. While no operation of the board puts
    /// its changes into the log, the session that the log holds stays, and a read gets the new cursor: only an
    /// operation of the board changes the session, and it takes its changes before it puts them into the log.
    ///
    /// - Parameter cursor: The cursor of the newest change of the log.
    private func recordNewest(_ cursor: String) {
        newestCursor = cursor
        guard !isLogging else {
            return
        }
        loggedSession = loggedSession.read(atCursor: cursor)
    }

    /// Stores a new session of the board with the key and the former keys of the current session, so that a key
    /// change during the call or the batch that made the new session stays. The stored session holds no cursor:
    /// ``readSession()`` and ``readSessionHoldingGate()`` give the cursor of each read.
    ///
    /// - Parameter newSession: The new session.
    private func storeKeepingKey(_ newSession: CommitSession) {
        var kept = newSession.read(atCursor: nil)
        kept.takeKey(of: session)
        session = kept
    }

    /// Takes the changes of the live graph that added events since the last take, and forgets them. The caller must
    /// hold ``gate``. When the board changed, the caller puts the changes into the change log and then calls
    /// ``finishLogging()``; until then ``readSession()`` gives the session from before the changes. When the board did
    /// not change, the log holds each change of the session, and ``readSession()`` gives the session now.
    ///
    /// - Returns: The changes, or `nil` when the board did not change.
    func takeLiveChanges() -> BoardChanges? {
        let changes = session.takeLiveChanges()
        guard let taken = BoardChanges(of: session, changes: changes, madeBy: identity) else {
            if !isLogging {
                finishLogging()
            }
            return nil
        }
        isLogging = true
        return taken
    }

    /// Stops the file watcher, ends each subscription of the board, and waits until the task of the watch that runs now
    /// and the embeddings of the search of the board have ended (card ^tz2k7k4). The call also waits for a move and
    /// for a start of the watcher that runs now (card ^aq41nrr), so after the call returns, no watcher of the engine
    /// runs. The task of each watch that the engine stopped before with no wait is in the tasks of the host
    /// (``HostTasks``), and the close of the host waits for it. After the call returns, a batch that still reaches the
    /// engine applies nothing. The board and its search stay in memory. A second call only waits again. A retired
    /// engine closes too: its subscriptions end.
    ///
    /// The caller must hold no serial gate of the engine: a task of a watch can wait for the gate to give its batch.
    /// A cancel does not end the waits of the call. Thus the close of the host runs it in a task of the host, and waits
    /// for that task with a wait that a cancel ends (``HostTasks/waitUntilEmpty()``).
    func close() async {
        feed.finish()
        let watch = activeWatch
        watchState = .closed
        await stopAfterMove(watch)
        await waitForStartOfWatcher()
        await watch?.consumer.value
        await waitForEmbeddings()
    }

    /// Waits until the background embeddings of the search of the board have ended (card ^tz2k7k4).
    func waitForEmbeddings() async {
        await session.source.search.waitForEmbeddings()
    }

    /// Stops the file watcher, because no session view holds the board (card ^r5v2k7m). The board stays in memory,
    /// with its live graph, its search, and its change feed, so the cursors of its change log stay valid. When the
    /// watcher moves to `.kanban/` at the time of the call, the call returns only after the move ended, and the new
    /// watcher stops too (card ^aq41nrr). After the call returns, the folder watcher of the host does not watch the
    /// board directory for this engine, and a change of a file applies nothing until ``startWatching(in:)``. An engine
    /// with no running watcher stays as it is, and the call only waits for a move or a stop that runs.
    ///
    /// The host runs each stop and each start of the watcher of one engine one after the other. The call does not wait
    /// for a start of ``startWatching(in:)`` that runs. It does wait for a move, with the stream start of that move.
    ///
    /// The caller can hold a serial gate, and the task of the watch can wait for a gate to give a batch. Thus the
    /// engine does not wait for the end of that task (``BoardWatch/stop()``, not ``BoardWatch/end()``). A batch that
    /// the task still gives applies nothing, because the engine has no active watch.
    func stopWatching() async {
        let watch = activeWatch
        if watch != nil {
            watchState = .paused
        }
        await stopAfterMove(watch)
    }

    /// Starts the file watcher again after ``stopWatching()``, because a session view holds the board again (card
    /// ^r5v2k7m), and then compares each file of the board with the signatures in memory, inside the serial gate of the
    /// board. The engine reads again only the files that changed, were added, or were removed while no watcher ran, and
    /// sends the changes to the session views, the same as a batch of the watcher. The host waits for this call before
    /// it gives the hold to its caller, so each read of the board comes after the compare.
    ///
    /// The watcher starts first, so a change after its start gives its own batch and is not lost. Each apply reads
    /// only the files whose signature differs from memory, so a change in the compare and in a batch is read one time.
    ///
    /// The host runs each stop and each start of the watcher of one engine one after the other. An engine whose
    /// watcher runs, a closed engine, a retired engine, and an engine of a closed host (with no watcher) stay as they
    /// are. When ``close()`` or ``retire()`` comes during the start of the watcher, the new watcher stops, and the
    /// engine stays closed or retired. ``close()`` waits for that stop. ``retire()`` does not wait for the start.
    ///
    /// The caller must hold no serial gate of this board. The host starts a watcher again only when the first caller
    /// holds the board after a time with no hold, and no call and no change round holds the gate of a board that no
    /// caller holds.
    ///
    /// - Parameter folderWatcher: The folder watcher of the host.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``). Then
    ///   the engine has no watcher, and the next start tries again.
    func startWatching(in folderWatcher: FolderWatcher) async throws(FolderWatchError) {
        let resumed = await startGate.run {
            await self.resumeWatch(in: folderWatcher)
        }
        if let watch = try resumed.get() {
            await receive([watch.directory])
        }
    }

    /// Starts the watcher of ``startWatching(in:)``, and stores its watch. The caller must hold ``startGate``.
    ///
    /// - Parameter folderWatcher: The folder watcher of the host.
    /// - Returns: The stored watch, or `nil` when the engine is not paused before the start or after it. A
    ///   ``FolderWatchError`` when the watcher cannot start.
    private func resumeWatch(in folderWatcher: FolderWatcher) async -> Result<BoardWatch?, FolderWatchError> {
        guard case .paused = watchState else {
            return .success(nil)
        }
        isStartingWatcher = true
        defer { isStartingWatcher = false }
        do {
            let started = try await BoardWatcher.started(onBoardAt: root, in: folderWatcher)
            guard case .paused = watchState else {
                await started.watcher.stop()
                return .success(nil)
            }
            let watch = self.watch(of: started)
            watchState = .watching(watch)
            return .success(watch)
        } catch {
            return .failure(error)
        }
    }

    /// Stops the file watcher of an engine whose folder is not at its root path any more (divergence.md §16, Gap 6).
    /// When the watcher moves to `.kanban/` at the time of the call, the call returns only after the move ended, and
    /// the new watcher stops too (card ^aq41nrr). After the call returns, a change of a file at the path applies
    /// nothing. The feed stays open: each session view that holds the engine moves its subscribers to the engine of the
    /// folder that is now at the path, or ends them. A closed or retired engine stays as it is, and the call only waits
    /// for a move or a stop that runs. An engine whose watcher ``stopWatching()`` stopped retires too, and then starts
    /// no watcher again.
    ///
    /// The call does not wait for a start of ``startWatching(in:)`` that runs: that start stops its new watcher when it
    /// ends. The call does wait for a move, with the stream start of that move. Thus a slow start of a stream in a move
    /// holds the host, which retires an engine during a load, and a slow start of ``startWatching(in:)`` does not.
    ///
    /// The caller can hold ``gate``, and the task of the watch can wait for the gate to give a batch. Thus the engine
    /// does not wait for the end of that task (``BoardWatch/stop()``, not ``BoardWatch/end()``).
    func retire() async {
        searchEmbedder?.refuseNewWork()
        let watch = activeWatch
        switch watchState {
        case .closed, .retired:
            break
        case .unwatched, .watching, .paused:
            watchState = .retired
        }
        await stopAfterMove(watch)
    }

    /// Stops a watch of the engine after each move and each stop of a watcher that runs now, with no wait for the task
    /// of the watch (card ^aq41nrr). The caller stores the new ``watchState`` before the call, so a move that runs
    /// keeps no watch (``adopt(_:)``).
    ///
    /// - Parameter watch: The watch, or `nil` to only wait.
    private func stopAfterMove(_ watch: BoardWatch?) async {
        if isMovingWatcher {
            watchObserver?.boardStopWillWaitForWatcher(at: root)
        }
        await watcherGate.run {
            await watch?.stop()
        }
    }

    /// Waits until a start of the watcher that runs now has ended (card ^aq41nrr). The caller stores the new
    /// ``watchState`` before the call, so that start stops its new watcher.
    private func waitForStartOfWatcher() async {
        if isStartingWatcher {
            watchObserver?.boardStopWillWaitForWatcher(at: root)
        }
        await startGate.run {}
    }

    // MARK: - File watcher

    /// Starts the task that gives each batch of a watcher to ``receive(_:)``. The task holds the engine weakly, so
    /// the watcher does not keep the engine alive.
    ///
    /// - Parameter started: The started watcher and its directory.
    private func consume(_ started: StartedWatcher) {
        guard case .unwatched = watchState else {
            return
        }
        watchState = .watching(watch(of: started))
    }

    /// Makes the watch of a started watcher of the board: the engine is its owner, its task starts in the tasks of
    /// the host, and each batch goes to ``receive(_:)``. Each watch of the engine comes from here.
    ///
    /// - Parameter started: The started watcher and its directory.
    /// - Returns: The watch.
    private func watch(of started: StartedWatcher) -> BoardWatch {
        BoardWatch(of: started, heldWeaklyBy: self, keepingTaskIn: tasks, sendingBatchesTo: Self.batchDidArrive)
    }

    /// Gives one batch of the watcher of an engine to ``receive(_:)``. It is the receiver of each watch of an engine,
    /// for ``BoardWatch/init(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)``.
    ///
    /// - Parameters:
    ///   - engine: The engine.
    ///   - paths: The changed paths of the batch.
    private static func batchDidArrive(in engine: BoardEngine, changing paths: [URL]) async {
        await engine.receive(paths)
    }

    /// `true` after a conflict check read each file of the board one time without an error: the check of the first
    /// batch that holds the board directory, after the start of the watcher. A later batch that holds the board
    /// directory, for example after a change of the FSEvents stream of the host, checks only the files that its
    /// compare found changed. With many boards, a check of each file of each board for each such batch is too slow.
    private var checkedEachFileForConflicts = false

    /// Gives one batch of the watcher to the serial gate (plan.md §5.6, batch). A batch that cannot apply is recorded
    /// with swift-log. The live graph then does not change, and the commit check still finds the change.
    ///
    /// A stopped engine (closed, retired, or with no watcher after ``stopWatching()``) does nothing with the batch: no
    /// conflict check, no apply, and no publish (card ^tz2k7k4). The engine checks the stop at the start, after the
    /// first conflict check, inside the gate before the apply, and before the second conflict check, so a stop that
    /// comes during a batch ends the batch at its next step.
    ///
    /// Before the apply, the engine merges the iCloud conflict versions of the changed files of the batch
    /// (``resolveConflicts(in:scanningBoardDirectory:)``). A batch that holds the board directory checks each file of
    /// the board only one time. After that, such a batch checks the files that its apply read again.
    ///
    /// A batch that asks for a compare holds the watched directory
    /// (``BoardWatch/init(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)``), and the apply then compares each file
    /// of the board. The paths have the form that FSEvents gives, and the board log compares them by their canonical
    /// path (``Foundation/URL/canonicalPath``), which is the same for `/private/var/…` and `/var/…`. A path that comes
    /// in two batches is correct: the apply reads only the files whose signature differs from the live graph, so the
    /// second batch reads nothing again, and the conflict check merges only a file that has a conflict version.
    ///
    /// - Parameter paths: The changed paths of the batch.
    private func receive(_ paths: [URL]) async {
        guard !isStopped else {
            return
        }
        let holdsBoard = session.live.log.holdsBoardDirectory(paths)
        let scansBoard = holdsBoard && !checkedEachFileForConflicts
        let checked = await resolveConflicts(in: paths, scanningBoardDirectory: scansBoard)
        if scansBoard && checked {
            checkedEachFileForConflicts = true
        }
        guard !isStopped else {
            return
        }
        let applied: [URL]
        do {
            applied = try await gate.run {
                try await self.applyPublishing(paths)
            }
        } catch {
            Log.kanban.error(
                "The file watcher cannot apply a batch of changed files",
                metadata: ["paths": "\(paths.map(\.path))", "error": "\(error)"]
            )
            return
        }
        if holdsBoard && !scansBoard && !applied.isEmpty, !isStopped {
            await resolveConflicts(in: applied, scanningBoardDirectory: false)
        }
    }

    /// Merges the iCloud conflict versions of the changed files of one batch, before the apply (TestudoApp D179). A
    /// person must never resolve a conflict of a board in iCloud Drive. The merge runs outside the serial gate: it gets
    /// only the board lock, the same as a commit, so it waits for no gate while it holds the lock. The write of a merge
    /// gives a new batch, and that batch applies the merged log. A merge that fails is recorded with swift-log, and the
    /// next batch of the file tries again
    /// (``EventLog/resolveConflicts(ofFilesAt:addingFiles:scanningBoardDirectory:with:recordingFailureAs:metadata:)``).
    ///
    /// - Parameters:
    ///   - paths: The changed paths of the batch.
    ///   - scansBoard: `true` when the board directory checks each file of the board.
    /// - Returns: `true` when the check ended with no error.
    @discardableResult
    private func resolveConflicts(in paths: [URL], scanningBoardDirectory scansBoard: Bool) async -> Bool {
        await session.live.log.resolveConflicts(
            ofFilesAt: paths,
            scanningBoardDirectory: scansBoard,
            with: fileVersions,
            recordingFailureAs: "A conflict of a board file in iCloud Drive cannot be resolved"
        )
    }

    /// Applies one batch inside the serial gate, and then sends the changes of the board to the session views. The
    /// changes go out also when the apply throws, because the apply can change the live graph before it fails.
    ///
    /// The batch observer gets its call after the change log holds the changes, so a read of the board that does not
    /// hold the gate (``readSession()``) then sees the batch.
    ///
    /// - Parameter paths: The changed paths of the batch.
    /// - Returns: The node files that the apply read again (``apply(_:)``).
    /// - Throws: A ``FolderWatchError`` when the watcher cannot move, or an ``EventLogError`` when a file cannot be
    ///   read.
    @discardableResult
    private func applyPublishing(_ paths: [URL]) async throws -> [URL] {
        guard !isStopped else {
            return []
        }
        let applied: [URL]
        do {
            applied = try await apply(paths)
        } catch {
            await publishChanges()
            throw error
        }
        await publishChanges()
        guard !applied.isEmpty else {
            return []
        }
        batchObserver?.didApply(changedPaths: applied)
        return applied
    }

    /// Sends the changes of the live graph since the last take to the session views, which put them into the change
    /// log of the board, and then records that the log holds them (``finishLogging()``).
    private func publishChanges() async {
        guard let changes = takeLiveChanges() else {
            return
        }
        await publish([canonicalRoot: changes])
        finishLogging()
    }

    /// Moves the watcher to `.kanban/` when `.kanban/` appeared, and then applies one batch to the session of the
    /// board (plan.md §5.6). The move stores the new watch before the apply, so the new watch stays also when the
    /// apply fails.
    ///
    /// When the watcher moved, the batch also holds the `.kanban/` directory, so that it compares each file of the
    /// board.
    ///
    /// A stop of the engine (``close()``, ``retire()``, ``stopWatching()``) can come during each wait of the apply.
    /// After each wait, a stopped engine stores nothing: it keeps no moved watch and no applied session, so a change
    /// applies nothing after the stop.
    ///
    /// The apply reads files at the root path only while the folder of the engine is at that path, before the read and
    /// after it (divergence.md §16, Gap 6). When a new repo is at the path, the engine retires and stores nothing.
    ///
    /// - Parameter paths: The changed paths of the batch.
    /// - Returns: The node files that the apply read again, in the sort order of their refs. The list is empty when the
    ///   engine stored nothing.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot move, or an ``EventLogError`` when a file cannot be
    ///   read.
    private func apply(_ paths: [URL]) async throws -> [URL] {
        guard activeWatch != nil, await readsRoot() else {
            return []
        }
        let isMoved = try await moveWatch()
        guard !isStopped else {
            return []
        }
        var updated = session
        let boardDirectory = updated.live.log.directory
        let applied = try await updated.apply(watchedPaths: isMoved ? paths + [boardDirectory] : paths)
        guard await readsRoot() else {
            return []
        }
        storeKeepingKey(updated)
        return applied
    }

    /// Tells whether the engine still reads the files at its root path: the engine is not stopped, and its folder is
    /// still at the path. An engine whose folder moved away tells the host, which lets go of the engine and retires it
    /// (divergence.md §16, Gap 6). Then the engine retires, also when no host holds it; a second retire does nothing.
    /// The host lets go of the engine before the watcher stops, so no caller sees a stopped watch of an engine that
    /// the host still holds. The caller holds ``gate``; the host does not wait for the serial gate of an engine.
    ///
    /// - Returns: `true` when the engine reads the files at its root path.
    private func readsRoot() async -> Bool {
        guard !isStopped else {
            return false
        }
        guard isAtRoot else {
            await reportRetirement(self)
            await retire()
            return false
        }
        return true
    }

    /// Stores the watch that a move of the watcher made, when the engine is not stopped. A stopped engine (closed,
    /// retired, or paused) keeps no watch: it stops the moved watch, so that no watcher runs after the stop.
    ///
    /// The caller holds ``gate``, and the task of the moved watch can wait for the gate to give a batch. Thus a stopped
    /// engine does not wait for the end of that task (``BoardWatch/stop()``, not ``BoardWatch/end()``). The task
    /// gets the gate after the caller, and its batch applies nothing, because the engine is stopped.
    ///
    /// - Parameter moved: The new watch.
    /// - Returns: `true` when the engine keeps the watch, or `false` when the engine is stopped.
    @discardableResult
    func adopt(_ moved: BoardWatch) async -> Bool {
        guard !isStopped else {
            await moved.stop()
            return false
        }
        watchState = .watching(moved)
        return true
    }

    /// `true` after ``close()`` or ``retire()``, and after ``stopWatching()`` until ``startWatching(in:)``: the engine
    /// applies no batch and keeps no watch.
    private var isStopped: Bool {
        switch watchState {
        case .closed, .retired, .paused:
            true
        case .unwatched, .watching:
            false
        }
    }

    /// Moves the watcher from the repo directory to the `.kanban/` directory, when the watcher watches the repo
    /// directory and `.kanban/` is there now (plan.md §5.6, a repo with no `.kanban/` yet). The move holds
    /// ``watcherGate``, so each stop of the engine that comes during the move waits for its end (card ^aq41nrr).
    ///
    /// - Returns: `true` when a new watcher started. The engine keeps it only when it is not stopped (``adopt(_:)``).
    /// - Throws: A ``FolderWatchError`` when the new watcher cannot start (``BoardWatcher/init(watching:in:)``). Then
    ///   the old watcher stays.
    private func moveWatch() async throws -> Bool {
        try await watcherGate.run {
            try await self.moveWatchInsideGate()
        }
    }

    /// Does the move of ``moveWatch()``. The caller must hold ``watcherGate``. The new watcher starts before the old
    /// one stops, so no change is lost.
    ///
    /// - Returns: `true` when a new watcher started.
    /// - Throws: A ``FolderWatchError`` when the new watcher cannot start.
    private func moveWatchInsideGate() async throws(FolderWatchError) -> Bool {
        guard
            let watch = activeWatch,
            watch.directory == root,
            let boardDirectory = BoardWatcher.existingBoardDirectory(ofBoardAt: root)
        else {
            return false
        }
        isMovingWatcher = true
        defer { isMovingWatcher = false }
        let started = try await StartedWatcher(watching: boardDirectory, in: watch.watcher.folderWatcher)
        let moved = self.watch(of: started)
        await watchObserver?.boardMoveWillStopOldWatcher(at: root)
        await watch.watcher.stop()
        await adopt(moved)
        return true
    }
}

// MARK: - Load request

/// What a ``BoardEngine`` loads, and the parts of the host that the engine uses.
struct EngineLoad: Sendable {
    /// The root directory of the repo of the board.
    let root: URL

    /// The identity of the root directory.
    let identity: FolderIdentity

    /// The number that the host gives to the engine (``BoardEngine/number``).
    let number: UInt64

    /// The key of the board when the caller knows it (a board of the scan), or `nil` to read it from git.
    let knownKey: BoardKey?

    /// The readers, the clock, the ULID source, the writer, and the observers of the host.
    let configuration: HostConfiguration

    /// The embedder of the search of the board, or `nil` for BM25 and trigram only. Each of its calls runs in the
    /// tasks of the host.
    let embedder: BoardEmbedder?

    /// `true` when the engine starts a file watcher. A closed host loads a board with no watcher.
    let startsWatcher: Bool

    /// The one folder watcher of the host, which watches the directory of the board (divergence.md §16).
    let folderWatcher: FolderWatcher

    /// Sends the changes of a batch of the watcher to the session views.
    let publish: ChangePublisher

    /// Tells the host that the engine retired because its folder moved away from its root path.
    let reportRetirement: EngineRetirement

    /// The tasks of the host, where the load, the task of each watch, and each relay of the engine start.
    let tasks: HostTasks

    /// Gives the key of the board: the known key, the key that git gives (with the first commit of a repo with no
    /// commit, divergence.md §16 M8), or the board ID of a board outside git (divergence.md M9).
    ///
    /// - Returns: The key.
    /// - Throws: A ``BoardKeyError`` when git cannot give the key.
    func key() async throws(BoardKeyError) -> BoardKey {
        if let knownKey {
            return knownKey
        }
        return try await configuration.boardKeyReader(root)
    }

    /// Loads the session of the board. The key read and the file load run at the same time (divergence.md §16, L1).
    ///
    /// When the task nodes are joined, the search update starts at the same time as the merge of the event lists
    /// (divergence.md §16, L4). The session is ready when the graph, the event list, and the keyword index (BM25 and
    /// trigram) are ready. The embeddings finish in the background.
    ///
    /// - Returns: The session, with the board in memory and its keyword index updated.
    /// - Throws: ``EventLogError/incompatibleBoard(directory:)`` when the `.kanban/` directory has Rust files. An
    ///   ``EventLogError`` when a file cannot be read, or a ``BoardKeyError`` when git cannot give the key.
    func session() async throws -> CommitSession {
        async let key = key()
        let joined = try await joinedGraph()
        async let live = liveGraph(mergingEventsOf: joined)
        let boardKey = try await key
        let search = TaskSearch(embeddingWith: embedder)
        await search.update(from: BoardView(of: joined.graph, inBoard: boardKey.description))
        return CommitSession(
            of: await live,
            inBoard: boardKey,
            mintingFrom: configuration.ids,
            timedBy: configuration.clock,
            searchingWith: search,
            writingWith: configuration.logWriter
        )
    }

    /// Checks that the `.kanban/` directory is not a Rust board, and reads and joins the log files of the board with
    /// the parallel loader (plan.md §5.3). The event lists of the files are not merged yet.
    ///
    /// The load observer gets the end of each load that started, also of a load that fails.
    ///
    /// - Returns: The joined board.
    /// - Throws: ``EventLogError/incompatibleBoard(directory:)`` when the `.kanban/` directory has Rust files.
    ///   ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    private func joinedGraph() async throws(EventLogError) -> LiveGraph.Joined {
        let log = EventLog(repositoryAt: root)
        try log.checkCompatibility()
        await configuration.loadObserver?.boardLoadDidStart(at: root)
        defer { configuration.loadObserver?.boardLoadDidFinish(at: root) }
        return try await LiveGraph.join(using: BoardLoader(reading: log, reportingTo: configuration.workerObserver))
    }

    /// Merges the event lists of a joined board into the global event list, and makes the live graph. The load
    /// observer gets a call before the merge.
    ///
    /// - Parameter joined: The joined board.
    /// - Returns: The live graph.
    private func liveGraph(mergingEventsOf joined: LiveGraph.Joined) async -> LiveGraph {
        await configuration.loadObserver?.boardEventsWillMerge(at: root)
        return joined.merged()
    }
}

// MARK: - Watch

/// The state of the file watcher of a ``BoardEngine``.
private enum EngineWatchState {
    /// The engine has no watcher: the host loaded it after it closed, or the watcher did not start yet.
    case unwatched

    /// The watcher runs.
    case watching(BoardWatch)

    /// ``BoardEngine/stopWatching()`` stopped the watcher, because no session view holds the board (card ^r5v2k7m).
    /// A batch that comes now changes nothing. ``BoardEngine/startWatching(in:)`` starts a new watcher.
    case paused

    /// ``BoardEngine/close()`` stopped the watcher. No watcher starts again, and a batch that comes now changes
    /// nothing.
    case closed

    /// ``BoardEngine/retire()`` stopped the watcher, because the folder of the board moved away from its root path
    /// (divergence.md §16, Gap 6). No watcher starts again, and a batch that comes now changes nothing. The change
    /// feed stays open until ``BoardEngine/close()``.
    case retired
}

/// A file watcher that started before its engine exists, and the directory that it watches. Its batches wait in the
/// stream of the watcher until the engine reads them.
struct StartedWatcher: Sendable {
    /// The watcher.
    let watcher: BoardWatcher

    /// The watched directory: the `.kanban/` directory of the board, or the repo directory until `.kanban/` appears.
    let directory: URL
}

extension StartedWatcher {
    /// Starts a file watcher on one directory.
    ///
    /// - Parameters:
    ///   - directory: The directory to watch.
    ///   - folderWatcher: The folder watcher of the host.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    init(watching directory: URL, in folderWatcher: FolderWatcher) async throws(FolderWatchError) {
        self.init(watcher: try await BoardWatcher(watching: directory, in: folderWatcher), directory: directory)
    }

    /// Starts a file watcher on each directory of a list with one start of the FSEvents stream
    /// (``BoardWatcher/watchers(watching:in:)``). The start is "all or nothing": when it fails, no directory of the
    /// list has a watcher.
    ///
    /// - Parameters:
    ///   - directories: The directories to watch.
    ///   - folderWatcher: The folder watcher of the host.
    /// - Returns: One started watcher for each directory, in the order of `directories`.
    /// - Throws: A ``FolderWatchError`` when the watchers cannot start (``BoardWatcher/watchers(watching:in:)``).
    static func started(
        watching directories: [URL],
        in folderWatcher: FolderWatcher
    ) async throws(FolderWatchError) -> [StartedWatcher] {
        let watchers = try await BoardWatcher.watchers(watching: directories, in: folderWatcher)
        return zip(watchers, directories).map { watcher, directory in
            StartedWatcher(watcher: watcher, directory: directory)
        }
    }
}

extension BoardWatcher {
    /// Starts a file watcher on a board, on its watched directory (``watchedDirectory(ofBoardAt:)``).
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo of the board.
    ///   - folderWatcher: The folder watcher of the host.
    /// - Returns: The started watcher.
    /// - Throws: A ``FolderWatchError`` when the watcher cannot start (``BoardWatcher/init(watching:in:)``).
    static func started(
        onBoardAt root: URL,
        in folderWatcher: FolderWatcher
    ) async throws(FolderWatchError) -> StartedWatcher {
        try await StartedWatcher(watching: watchedDirectory(ofBoardAt: root), in: folderWatcher)
    }

    /// Gives the directory that the watcher of a board watches: its `.kanban/` directory, or the repo directory when
    /// `.kanban/` is not there.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    /// - Returns: The directory to watch.
    static func watchedDirectory(ofBoardAt root: URL) -> URL {
        existingBoardDirectory(ofBoardAt: root) ?? root
    }

    /// Gives the `.kanban/` directory of a board when it is there.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    /// - Returns: The `.kanban/` directory, or `nil` when the repo has no `.kanban/` directory yet.
    static func existingBoardDirectory(ofBoardAt root: URL) -> URL? {
        let boardDirectory = EventLog(repositoryAt: root).directory
        guard FileManager.default.fileExists(atPath: boardDirectory.path) else {
            return nil
        }
        return boardDirectory
    }
}

/// The file watcher of one directory, and the task that gives its batches to their receiver (plan.md §5.6): the engine
/// of a loaded board, the host for a scan place (divergence.md §16, Gap 1), or the host for a board that could not
/// load (divergence.md Q7).
struct BoardWatch: Sendable {
    /// The watcher.
    let watcher: BoardWatcher

    /// The watched directory: the `.kanban/` directory of a board, the repo directory of a board until `.kanban/`
    /// appears, or a scan place.
    let directory: URL

    /// The task that gives each batch of the watcher to its receiver. It ends when the batches of the watcher end.
    let consumer: Task<Void, Never>

    /// Stops the watcher, and waits until the task ends. After the call returns, the watch applies no batch.
    ///
    /// A caller that holds the serial gate of the engine of the watch must use ``stop()``: the task can wait for the
    /// same gate, so this wait never ends.
    func end() async {
        await stop()
        await consumer.value
    }

    /// Stops the watcher and cancels the task, with no wait for the end of the task. The watcher gives no more
    /// batches, but the task can still give a batch that it has to its receiver.
    func stop() async {
        await watcher.stop()
        consumer.cancel()
    }
}

extension BoardWatch {
    /// Makes the watch of a started watcher for its owner: the watcher, and a task that gives each of its batches to a
    /// receiver, with the owner. This is the only place that wires a watcher to its owner: the engine of a board, or
    /// the host. The task holds the owner weakly, so the watcher does not keep the owner alive. After the owner is
    /// gone, the task gives no batch. The task ends when the batches of the watcher end.
    ///
    /// The task gives each receiver the paths of each batch as FolderWatch gives them. A batch with a
    /// ``FolderChanges/compareReason`` holds the watched directory as its last path, and each receiver compares each
    /// file of the directory for that path. Each receiver also compares a path with its own known state, so a path
    /// that comes in two batches changes nothing the second time.
    ///
    /// The task starts in the tasks of the host (``HostTasks``), so a close of the host waits for it, also after a
    /// stop of the watch that did not wait for it (``stop()``).
    ///
    /// - Parameters:
    ///   - started: The started watcher and its directory.
    ///   - owner: The owner of the watch.
    ///   - tasks: The tasks of the host, where the task of the watch starts.
    ///   - receive: Gets the owner and the changed paths of each batch.
    init<Owner: AnyObject & Sendable>(
        of started: StartedWatcher,
        heldWeaklyBy owner: Owner,
        keepingTaskIn tasks: HostTasks,
        sendingBatchesTo receive: @escaping @Sendable (Owner, [URL]) async -> Void
    ) {
        let batches = started.watcher.batches
        let consumer = tasks.start(.fileWatch) { [weak owner] in
            for await batch in batches {
                guard let owner else {
                    continue
                }
                await receive(owner, batch.paths)
            }
        }
        self.init(watcher: started.watcher, directory: started.directory, consumer: consumer)
    }
}
