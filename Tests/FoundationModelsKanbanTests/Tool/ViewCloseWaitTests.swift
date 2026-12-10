import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the wait of ``KanbanGraph/close()`` (card ^jcjfgrf): the close returns only after the view released its
/// boards and their watches stopped. The wait also ends at a cancel of the caller, and when a call keeps the view open.
/// A close from inside work of the host does not wait for the operations of the view.
///
/// Each test holds an operation of the view, or a stop of the watches, at a gate with a time limit
/// (``TestGate/limit``). Each host watches with a folder watcher of its own, so its watched folders are only its own.
@Suite("KanbanGraph: the close of a session view waits for its release", .watcherBudget)
struct ViewCloseWaitTests {
    @Test("A close during a change round returns only after the watches of the board of the view stopped")
    func closeDuringRoundReturnsAfterWatchesStop() async throws {
        let held = try await HeldRound.make()
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        held.probe.rounds.round.release()
        #expect(await closing.value.isEmpty)
        await held.host.close()
    }

    @Test("A cancel of the caller ends a close that waits for a change round")
    func cancelEndsWaitingClose() async throws {
        let held = try await HeldRound.make()
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        closing.cancel()
        #expect(await HostTasksTests.ends(closing))
        held.probe.rounds.round.release()
        await held.host.close()
    }

    @Test("After a cancel ended a close, the view still lets go of its board when its change round ends")
    func cancelledCloseStillReleases() async throws {
        let held = try await HeldRound.make()
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        closing.cancel()
        try #require(await HostTasksTests.ends(closing))
        held.probe.rounds.round.release()
        // A second close waits for the release that the first close asked for.
        #expect(await held.closeRecordingWatches().value.isEmpty)
        await held.host.close()
    }

    @Test("A call that starts while a close waits keeps the view open, and the close returns")
    func callEndsWaitingClose() async throws {
        let held = try await HeldRound.make()
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        let view = held.view
        let calling = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view) }
        // The call waits for the gate of the board, which the held round has. The close returns before that.
        #expect(await HostTasksTests.ends(closing))
        held.probe.rounds.round.release()
        _ = try await calling.value
        #expect(!held.host.watchedFolders.isEmpty)
        await held.host.close()
    }

    @Test("A second close that comes while the first close stops the watches returns only after they stopped")
    func secondCloseWaitsForRelease() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let steps = WatchStepGate()
        let host = HostFixture.makeHost(observingLoadsWith: steps, watchingWith: UnheldBoardTests.quietWatcher())
        let probe = ViewCloseProbe()
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        steps.arm(holding: steps.stop)
        defer { steps.stop.release() }
        let first = Task { await view.close() }
        await steps.stop.waitForArrival()
        let second = Self.close(view, of: host, reportingTo: probe)
        await probe.closeWait.waitForArrival()
        steps.stop.release()
        #expect(await second.value.isEmpty)
        await first.value
        await host.close()
        withExtendedLifetime(directory) {}
    }

    @Test("A close from inside a call of the view returns at once, and the view lets go when the call ends")
    func closeInsideCallDoesNotWait() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost(watchingWith: UnheldBoardTests.quietWatcher())
        let probe = InsideViewCloseProbe()
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        probe.closeInNextCall(view)
        let calling = Task {
            _ = try? await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view)
        }
        try #require(await HostTasksTests.ends(calling))
        #expect(host.watchedFolders.isEmpty)
        await host.close()
        withExtendedLifetime(directory) {}
    }

    @Test("A close from inside a change round of the view returns at once, and the view lets go when the round ends")
    func closeInsideRoundDoesNotWait() async throws {
        let probe = InsideViewCloseProbe()
        let board = try await EventBoardView.make(reportingTo: probe)
        probe.closeInNextRound(board.view)
        try board.giveChange()
        await probe.closeReturned.waitForArrival()
        // A close inside the round that waits for the round never returns. Then the second close would never return.
        try #require(probe.closeReturned.arrivalCount == 1)
        // A second close waits for the release that the close inside the round asked for.
        await board.view.close()
        #expect(board.host.watchedFolders.isEmpty)
        await board.host.close()
    }

    /// Closes a view in a new task. The task records an arrival at the gate of the wait of the close after the close
    /// returned, so that a test that waits for that gate goes on also when the close did not wait.
    ///
    /// - Parameters:
    ///   - view: The view.
    ///   - host: The host of the view.
    ///   - probe: The observer of the view.
    /// - Returns: The task. Its value is each watched folder of the host when the close returned.
    static func close(
        _ view: KanbanGraph,
        of host: KanbanHost,
        reportingTo probe: ViewCloseProbe
    ) -> Task<[URL], Never> {
        Task {
            await view.close()
            let watched = Array(host.watchedFolders.keys)
            probe.closeWait.recordArrival()
            return watched
        }
    }
}

// MARK: - Fixtures

/// A view of a board of a host whose folder events a test gives.
private struct EventBoardView {
    /// The folder of the board. It stays until the test ends.
    let directory: TemporaryDirectory

    /// The host.
    let host: KanbanHost

    /// The view.
    let view: KanbanGraph

    /// The folder events of the host.
    let events: GivenFolderEvents

    /// The ULID source of the board.
    let ids: FixedULIDSource

    /// Makes the fixture board and a view of it.
    ///
    /// - Parameter probe: The observer of the view.
    /// - Returns: The view and its parts.
    /// - Throws: An error when the board cannot be made or loaded.
    static func make(reportingTo probe: any KanbanCallObserver) async throws -> EventBoardView {
        let directory = try TemporaryDirectory()
        let ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let events = GivenFolderEvents()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: events))
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        return EventBoardView(directory: directory, host: host, view: view, events: events, ids: ids)
    }

    /// Writes a new task to the board, and gives the event of its file to the watcher. The batch of the watcher starts
    /// a change round of the view.
    ///
    /// - Throws: An error when the log file cannot be written.
    func giveChange() throws {
        var source = ids
        let log = EventLog(repositoryAt: directory.url)
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &source, to: log)
        events.give(changeAt: log.fileURL(for: .task(task)))
    }
}

/// A view whose change round the test holds at ``ViewCloseProbe/rounds``.
private struct HeldRound {
    /// The view and its parts.
    let board: EventBoardView

    /// The observer of the view.
    let probe: ViewCloseProbe

    /// The host.
    var host: KanbanHost {
        board.host
    }

    /// The view.
    var view: KanbanGraph {
        board.view
    }

    /// Makes a view, starts a change round of it, and waits until the round is at its gate.
    ///
    /// - Returns: The view. The test releases the gate of the round.
    /// - Throws: An error when the board cannot be made or loaded.
    static func make() async throws -> HeldRound {
        let probe = ViewCloseProbe()
        let board = try await EventBoardView.make(reportingTo: probe)
        probe.rounds.arm()
        try board.giveChange()
        await probe.rounds.round.waitForArrival()
        return HeldRound(board: board, probe: probe)
    }

    /// Closes the view in a new task (``ViewCloseWaitTests/close(_:of:reportingTo:)``).
    ///
    /// - Returns: The task. Its value is each watched folder of the host when the close returned.
    func closeRecordingWatches() -> Task<[URL], Never> {
        ViewCloseWaitTests.close(view, of: host, reportingTo: probe)
    }
}

// MARK: - Probes

/// Holds each change round of a view after ``HeldRoundProbe/arm()`` of ``rounds``, and records each close of the view
/// that waits.
final class ViewCloseProbe: KanbanCallObserver {
    /// Holds the change rounds.
    let rounds = HeldRoundProbe()

    /// Records each close of the view that waits. No close waits at it.
    let closeWait = TestGate(named: "a close of the view that waits")

    /// Does nothing: the probe holds no call.
    func callDidStart() async {}

    /// Does nothing: the probe holds no call.
    func callDidFinish() {}

    /// Holds the round with ``rounds``.
    func changeRoundDidStart() async {
        await rounds.changeRoundDidStart()
    }

    /// Records the wait of a close.
    func closeWillWait() {
        closeWait.recordArrival()
    }
}

/// Calls the close of a view from inside its next call or its next change round, one time.
final class InsideViewCloseProbe: KanbanCallObserver {
    /// The view to close in the next call, and the view to close in the next change round.
    private struct Targets {
        /// The view that the next call closes, or `nil`.
        var inCall: KanbanGraph?

        /// The view that the next change round closes, or `nil`.
        var inRound: KanbanGraph?
    }

    /// Records the return of the close inside a change round.
    let closeReturned = TestGate(named: "the return of the close inside a change round")

    /// The targets, behind a lock, because the calls run on different threads.
    private let targets = Mutex(Targets())

    /// Makes the next call close a view.
    ///
    /// - Parameter view: The view.
    func closeInNextCall(_ view: KanbanGraph) {
        targets.withLock { targets in targets.inCall = view }
    }

    /// Makes the next change round close a view.
    ///
    /// - Parameter view: The view.
    func closeInNextRound(_ view: KanbanGraph) {
        targets.withLock { targets in targets.inRound = view }
    }

    /// Closes the view of ``closeInNextCall(_:)`` from inside the call.
    func callDidStart() async {
        let view = targets.withLock { targets in targets.inCall.take() }
        await view?.close()
    }

    /// Does nothing: the probe follows only the starts.
    func callDidFinish() {}

    /// Closes the view of ``closeInNextRound(_:)`` from inside the round, and records the return.
    func changeRoundDidStart() async {
        guard let view = targets.withLock({ targets in targets.inRound.take() }) else {
            return
        }
        await view.close()
        closeReturned.recordArrival()
    }
}
