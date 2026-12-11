import FolderWatch
import FolderWatchTestSupport
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests that a stop of the watcher of a board engine returns only after a change of the watcher that runs has ended
/// (card ^aq41nrr): a move of the watcher from the repo directory to a new `.kanban/` directory, or a start of the
/// watcher after a time with no hold.
///
/// Each test holds the change at a gate and then runs the stop. The stop either waits for the change, and the engine
/// tells its observer so, or it returns during the change. Both record an arrival at one gate, so the test knows which
/// came first with no wait for a time to pass.
@Suite("BoardEngine: a stop returns only after a change of the watcher has ended", .watcherBudget)
struct WatcherChangeStopTests {
    /// The actor of the session of the tests.
    static let actor = "Agent A"

    @Test("A close of the view during a move of the watcher returns when `.kanban/` is not watched")
    func viewCloseDuringMoveLeavesBoardUnwatched() async throws {
        let directory = try TemporaryDirectory()
        let move = try await HeldMove.start(in: directory)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            move.gate.oldWatcherStop.release()
            await HostTasksTests.closeAtEnd(of: move.host)
            withExtendedLifetime(directory) {}
        }
        let watched = try await move.watchedAfter { await move.view.close() }
        #expect(!watched.contains(move.boardDirectory))
        try await HostTasksTests.requireClose(
            of: move.host, waitingFor: "the close of the host, after the close of the view during a move")
    }

    @Test("A retire of the engine during a move of the watcher returns when `.kanban/` is not watched")
    func retireDuringMoveLeavesBoardUnwatched() async throws {
        let directory = try TemporaryDirectory()
        let move = try await HeldMove.start(in: directory)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            move.gate.oldWatcherStop.release()
            await HostTasksTests.closeAtEnd(of: move.host)
            withExtendedLifetime(directory) {}
        }
        let held = try await move.host.engine(ofBoardAt: move.root)
        let watched = try await move.watchedAfter { await move.host.retire(held.engine) }
        #expect(!watched.contains(move.boardDirectory))
        try await HostTasksTests.requireClose(
            of: move.host, waitingFor: "the close of the host, after the retire during a move")
    }

    @Test("A close of the engine during a start of its watcher returns when `.kanban/` is not watched")
    func closeDuringStartLeavesBoardUnwatched() async throws {
        let gate = WatcherChangeGate()
        let (host, engine, start) = try await UnheldBoardTests.holdDuringHeldStart(observingLoadsWith: gate)
        defer { await HostTasksTests.closeAtEnd(of: host) }
        defer { start.block.release() }
        let watched = try await gate.watchedPaths(of: start.folderWatcher, after: { await engine.close() }) {
            start.block.release()
        }
        #expect(!watched.contains(EventLog(repositoryAt: engine.root).directory.canonicalPath))
        try await HostTasksTests.requireEnd(
            of: start.task, waitingFor: "the hold of the board, after the close of the engine")
        try await HostTasksTests.requireClose(
            of: host, waitingFor: "the close of the host, after the close of the engine")
    }
}

/// A new board whose watcher moves to its new `.kanban/` directory, with the move held at the stop of the old watcher:
/// the new watcher runs, and the engine does not have it yet.
private struct HeldMove: Sendable {
    /// The root directory of the repo of the board.
    let root: URL

    /// The folder watcher of the host.
    let folderWatcher: FolderWatcher

    /// The observer that holds the move.
    let gate: WatcherChangeGate

    /// The host of the board.
    let host: KanbanHost

    /// The one session view that holds the board.
    let view: KanbanGraph

    /// The canonical path of the `.kanban/` directory of the board.
    var boardDirectory: String {
        EventLog(repositoryAt: root).directory.canonicalPath
    }

    /// Makes a repo with no `.kanban/` directory, writes the first task of its board, and gives the change of the new
    /// `.kanban/` directory to the watcher on the repo directory. Then it waits until the move arrives at the stop of
    /// the old watcher.
    ///
    /// - Parameter directory: The temporary directory of the repo. The caller keeps it until its end.
    /// - Returns: The held move. The caller releases ``WatcherChangeGate/oldWatcherStop`` and closes the host.
    /// - Throws: An error when the repo, the session, or the write fails.
    static func start(in directory: TemporaryDirectory) async throws -> HeldMove {
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let events = GivenFolderEvents()
        let folderWatcher = FolderWatcher(events: events)
        let gate = WatcherChangeGate()
        let host = HostFixture.makeHost(observingLoadsWith: gate, watchingWith: folderWatcher)
        let view = try await host.session(workingDirectory: root, actor: WatcherChangeStopTests.actor)
        _ = try await CrossRepoFixture.addTask(with: "", on: view)
        events.give(changeAt: EventLog(repositoryAt: root).directory)
        await gate.oldWatcherStop.waitForArrival()
        return HeldMove(
            root: root,
            folderWatcher: folderWatcher,
            gate: gate,
            host: host,
            view: view
        )
    }

    /// Runs a stop during the held move, and lets the move go when the stop waits for it or returned.
    ///
    /// - Parameter stop: The stop.
    /// - Returns: The canonical paths of the folders that the folder watcher watched when the stop returned.
    /// - Throws: An error when the stop did not return before the time limit of ``HostTasksTests/ends(_:)``.
    func watchedAfter(_ stop: @escaping @Sendable () async -> Void) async throws -> [String] {
        try await gate.watchedPaths(of: folderWatcher, after: stop) { gate.oldWatcherStop.release() }
    }
}

/// An observer that holds each move of a watcher at the stop of the old watcher, and records each stop that waits for a
/// change of the watcher. It also runs a stop during a held change (``watchedPaths(of:after:lettingGo:)``).
private final class WatcherChangeGate: BoardLoadObserver {
    /// The gate of the stop of the old watcher during a move.
    let oldWatcherStop = TestGate(named: "the stop of the old watcher during a move")

    /// Records each stop that waits for a change of the watcher. A test also records there the return of its stop. No
    /// call waits at it for a release.
    let stopAtWaitOrReturn = TestGate(named: "a stop that waits for a change of the watcher, or that returned")

    /// Runs a stop during a held change of the watcher, and lets the change go when the stop waits for it or returned.
    ///
    /// - Parameters:
    ///   - folderWatcher: The folder watcher of the host.
    ///   - stop: The stop.
    ///   - letGo: Lets the held change go.
    /// - Returns: The canonical paths of the folders that the folder watcher watched when the stop returned.
    /// - Throws: An error when the stop did not return before the time limit of ``HostTasksTests/ends(_:)``.
    func watchedPaths(
        of folderWatcher: FolderWatcher,
        after stop: @escaping @Sendable () async -> Void,
        lettingGo letGo: () -> Void
    ) async throws -> [String] {
        let closing = Task {
            await stop()
            let watched = folderWatcher.states.keys.map(\.canonicalPath)
            stopAtWaitOrReturn.recordArrival()
            return watched
        }
        await stopAtWaitOrReturn.waitForArrival()
        letGo()
        return try await HostTasksTests.requireValue(
            of: closing, waitingFor: "the stop of the watcher, until the held change ended")
    }

    /// Does nothing: the gate does not hold a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidStart(at root: URL) async {}

    /// Does nothing: the gate does not record a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidFinish(at root: URL) {}

    /// Records the move at ``oldWatcherStop``, and waits until the test releases it, at most the time limit of the
    /// gate.
    ///
    /// A cancel does not end the hold, the same as a cancel does not end the stop of a watcher: a stop of the old watch
    /// cancels the task that runs the move. Thus the wait runs in a task of its own, which the cancel does not reach.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardMoveWillStopOldWatcher(at root: URL) async {
        oldWatcherStop.recordArrival()
        // The wait throws only at a cancel, and no code cancels this task.
        await Task { [oldWatcherStop] in try? await oldWatcherStop.waitUntilReleased() }.value
    }

    /// Records a stop that waits for a change of the watcher.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardStopWillWaitForWatcher(at root: URL) {
        stopAtWaitOrReturn.recordArrival()
    }
}
