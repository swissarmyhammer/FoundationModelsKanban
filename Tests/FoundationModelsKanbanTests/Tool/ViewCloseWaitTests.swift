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
/// A test that holds an operation of the view, or a stop of the watches, holds it at a gate with a time limit
/// (``TestGate/limit``). Each wait for a close, or for a call that can wait for a close, has the time limit of
/// ``HostTasksTests/ends(_:)``. Each host watches with a folder watcher of its own, so its watched folders are only its
/// own.
@Suite("KanbanGraph: the close of a session view waits for its release", .watcherBudget)
struct ViewCloseWaitTests {
    /// The number of waits of a close in the test with two closes of one view: one wait of each close.
    static let waitsOfBothCloses = 2

    @Test("A close during a change round returns only after the watches of the board of the view stopped")
    func closeDuringRoundReturnsAfterWatchesStop() async throws {
        let held = try await HeldRound.make()
        defer { await HostTasksTests.closeAtEnd(of: held.host) }
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        held.probe.rounds.round.release()
        let watches = try await HostTasksTests.requireValue(
            of: closing, waitingFor: "the close of the view, until the held round ended")
        #expect(watches.isEmpty)
        try await HostTasksTests.requireClose(
            of: held.host, waitingFor: "the close of the host, after the close of the view")
    }

    @Test("A cancel of the caller ends a close that waits for a change round")
    func cancelEndsWaitingClose() async throws {
        let held = try await HeldRound.make()
        defer { await HostTasksTests.closeAtEnd(of: held.host) }
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        closing.cancel()
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the view, after its cancel")
        held.probe.rounds.round.release()
        try await HostTasksTests.requireClose(
            of: held.host, waitingFor: "the close of the host, after the cancelled close")
    }

    @Test("After a cancel ended a close, the view still lets go of its board when its change round ends")
    func cancelledCloseStillReleases() async throws {
        let held = try await HeldRound.make()
        defer { await HostTasksTests.closeAtEnd(of: held.host) }
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        closing.cancel()
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the view, after its cancel")
        held.probe.rounds.round.release()
        // A second close waits for the release that the first close asked for.
        let watches = try await HostTasksTests.requireValue(
            of: held.closeRecordingWatches(), waitingFor: "the second close of the view, after the cancelled close")
        #expect(watches.isEmpty)
        try await HostTasksTests.requireClose(
            of: held.host, waitingFor: "the close of the host, after the second close of the view")
    }

    @Test("A call that starts while a close waits keeps the view open, and the close returns")
    func callEndsWaitingClose() async throws {
        let held = try await HeldRound.make()
        defer { await HostTasksTests.closeAtEnd(of: held.host) }
        defer { held.probe.rounds.round.release() }
        let closing = held.closeRecordingWatches()
        await held.probe.closeWait.waitForArrival()
        let view = held.view
        let calling = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view) }
        // The call waits for the gate of the board, which the held round has. The close returns before that.
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the view, while a call waits")
        held.probe.rounds.round.release()
        _ = try await HostTasksTests.requireValue(
            of: calling, waitingFor: "the call that waits for the gate of the board")
        #expect(!held.host.watchedFolders.isEmpty)
        try await HostTasksTests.requireClose(of: held.host, waitingFor: "the close of the host, after the call")
    }

    @Test("A second close that comes while the first close stops the watches returns only after they stopped")
    func secondCloseWaitsForRelease() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let steps = WatchStepGate()
        let host = HostFixture.makeHost(observingLoadsWith: steps, watchingWith: UnheldBoardTests.quietWatcher())
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let probe = ViewCloseProbe()
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        steps.arm(holding: steps.stop)
        defer { steps.stop.release() }
        let first = Task { await view.close() }
        await steps.stop.waitForArrival()
        let second = Self.close(view, of: host, reportingTo: probe)
        await probe.closeWait.waitForArrival()
        steps.stop.release()
        let watches = try await HostTasksTests.requireValue(
            of: second, waitingFor: "the second close of the view, until the stop of the watches")
        #expect(watches.isEmpty)
        try await HostTasksTests.requireEnd(
            of: first, waitingFor: "the first close of the view, until the stop of the watches")
        try await HostTasksTests.requireClose(
            of: host, waitingFor: "the close of the host, after the two closes of the view")
    }

    @Test("A close from inside a call of the view returns at once, and the view lets go when the call ends")
    func closeInsideCallDoesNotWait() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost(watchingWith: UnheldBoardTests.quietWatcher())
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let probe = InsideViewCloseProbe()
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        probe.closeInNextCall(view)
        let calling = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view) }
        let response = try await HostTasksTests.requireValue(
            of: calling, waitingFor: "the call that closes its view from inside")
        #expect(response == KanbanHostTests.countResponse(of: 1))
        #expect(host.watchedFolders.isEmpty)
        try await HostTasksTests.requireClose(
            of: host, waitingFor: "the close of the host, after the close from inside a call")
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
        try await HostTasksTests.requireClose(
            of: board.view, waitingFor: "the second close of the view, after the close inside the round")
        #expect(board.host.watchedFolders.isEmpty)
        try await HostTasksTests.requireClose(
            of: board.host, waitingFor: "the close of the host, after the close inside the round")
    }

    @Test("A close from inside a call that holds a gate does not wait for a later call that needs that gate")
    func closeInsideCallDoesNotWaitForLaterCall() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let steps = WatchStepGate()
        let host = HostFixture.makeGitHost(observingLoadsWith: steps, watchingWith: UnheldBoardTests.quietWatcher())
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(repos) {}
        }
        let lib = try await host.session(workingDirectory: repos.lib, actor: UnheldBoardTests.actor)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        try await HostTasksTests.requireClose(of: lib, waitingFor: "the close of the lib view")
        // The closed view holds the boards of app and lib. The other view holds only the board of app. Thus the release
        // of the closed view stops only the watches of lib, and the test holds the release at that stop.
        let probe = ViewCloseProbe()
        let view = try await UnheldBoardTests.makeProbedView(at: repos.app, on: host, reportingTo: probe)
        _ = try await CrossRepoFixture.addTask(dependingOn: target, on: view)
        let inside = InsideViewCloseProbe()
        let other = try await UnheldBoardTests.makeProbedView(at: repos.app, on: host, reportingTo: inside)
        steps.arm(holding: steps.stop)
        defer { steps.stop.release() }

        // First event: a call of the other view holds the gate of the board of app, and closes the view.
        inside.closeInNextCall(view)
        let holding = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: other) }
        // A cancel ends a close that waits with no end, so that a failed test leaves no deadlock.
        defer { holding.cancel() }
        await steps.stop.waitForArrival()
        // Second event: before the release ends, a call of the view starts. It needs the gate of the board of app.
        let earlierCalls = probe.startedCalls.arrivalCount
        let queued = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view) }
        await probe.startedCalls.waitForArrival(count: earlierCalls + 1)
        // Third event: before the release ends, a second close closes the view again.
        let second = Task { await view.close() }
        await probe.closeWait.waitForArrival(count: Self.waitsOfBothCloses)
        steps.stop.release()

        await inside.closeReturned.waitForArrival()
        try #require(inside.closeReturned.arrivalCount == 1)
        _ = try await HostTasksTests.requireValue(
            of: holding, waitingFor: "the call of the other view that closes the view from inside")
        _ = try await HostTasksTests.requireValue(
            of: queued, waitingFor: "the call of the closed view that needs the gate of the board")
        try await HostTasksTests.requireEnd(
            of: second, waitingFor: "the second close of the view, until the stop of the watches")
        try await HostTasksTests.requireClose(
            of: host, waitingFor: "the close of the host, after the two closes of the view")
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

/// The observer of the tests of a close: it records each close of the view that waits and each call of the view that
/// starts. It holds each change round after the ``HeldRoundProbe/arm()`` of ``rounds``. A probe that holds calls also
/// holds each call at its start, inside the serial gate, until the test releases ``start``.
final class ViewCloseProbe: KanbanCallObserver {
    /// Holds the change rounds.
    let rounds = HeldRoundProbe()

    /// The gate of each call start. The release is permanent, so each later call goes on at once.
    let start = TestGate(named: "the start of a call")

    /// Records each call and each subscription start of the view, before it takes the serial gate. No call waits at
    /// it.
    let startedCalls = TestGate(named: "a call of the view that starts")

    /// Records each close of the view that waits. No close waits at it.
    let closeWait = TestGate(named: "a close of the view that waits")

    /// Makes a probe.
    ///
    /// - Parameter holdsCalls: `true` to hold each call at its start until the test releases ``start``.
    init(holdingCalls holdsCalls: Bool = false) {
        if !holdsCalls {
            start.release()
        }
    }

    /// Records the start of a call.
    func callWillTakeGate() {
        startedCalls.recordArrival()
    }

    /// Records the arrival of a call at ``start``, and waits until the release of that gate, at most its time limit.
    func callDidStart() async {
        start.recordArrival()
        // A cancel of the task of the call ends the hold.
        try? await start.waitUntilReleased()
    }

    /// Does nothing: the probe follows only the starts.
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

    /// Records the return of each close inside a call or a change round.
    let closeReturned = TestGate(named: "the return of a close inside work of the host")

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

    /// Closes the view of ``closeInNextCall(_:)`` from inside the call, and records the return.
    func callDidStart() async {
        await close(targets.withLock { targets in targets.inCall.take() })
    }

    /// Does nothing: the probe follows only the starts.
    func callDidFinish() {}

    /// Closes the view of ``closeInNextRound(_:)`` from inside the round, and records the return.
    func changeRoundDidStart() async {
        await close(targets.withLock { targets in targets.inRound.take() })
    }

    /// Closes a view, and records the return.
    ///
    /// - Parameter view: The view, or `nil` to do nothing.
    private func close(_ view: KanbanGraph?) async {
        guard let view else {
            return
        }
        await view.close()
        closeReturned.recordArrival()
    }
}
