import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the work of a ``KanbanHost`` that runs when its close starts (card ^tz2k7k4): the board load of a new session,
/// a step of the board watches, the embeddings of a retired engine, a call with a moved related board, and a change
/// round of a view that owns its host. ``KanbanHost/close()`` returns only after each of them ended, and no observer
/// gets a call and no task of the host runs after it. The tests also prove which close from inside host work the host
/// refuses.
@Suite("KanbanHost: the work that runs at the close", .watcherBudget)
struct HostCloseWorkTests {
    @Test("A session whose board load runs at the close fails with the closed error, and nothing runs after the close")
    func sessionLoadAtCloseFails() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let order = EventOrder()
        let probe = RecordingLoadProbe(holding: .load, recordingIn: order)
        defer { probe.held.release() }
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let opening = Task { try await host.session(workingDirectory: directory.url, actor: HostCloseTests.actor) }
        await probe.held.waitForArrival()
        let closing = HostCloseTests.close(host, recordingIn: order)
        await probe.closeStart.waitForArrival()
        probe.held.release()
        await #expect(throws: KanbanHostClosedError.self) {
            try await opening.value
        }
        await closing.value
        #expect(order.events.last == CloseFixture.closeReturned, "\(order.events)")
        #expect(host.tasks.runningCount == 0)
    }

    @Test("A step of the board watches that a view release queued before the close ends before the close returns")
    func releaseStepAtCloseEndsBeforeReturn() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let order = EventOrder()
        let probe = RecordingLoadProbe(holding: .stop, recordingIn: order)
        defer { probe.held.release() }
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let view = try await host.session(workingDirectory: directory.url, actor: HostCloseTests.actor)
        let closingView = Task { await view.close() }
        await probe.held.waitForArrival()
        let closing = HostCloseTests.close(host, recordingIn: order)
        await probe.closeStart.waitForArrival()
        probe.held.release()
        await closingView.value
        await closing.value
        #expect(order.events.last == CloseFixture.closeReturned, "\(order.events)")
        #expect(host.tasks.runningCount == 0)
    }

    @Test("The embeddings of a retired engine that no one keeps have ended when the close returns")
    func closeWaitsForEmbeddingsOfRetiredEngine() async throws {
        let directory = try TemporaryDirectory()
        _ = try TaskSearchTests.writeFixture(inRepoAt: directory.url)
        let embedder = GatedEmbedder()
        defer { embedder.release() }
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe, embeddingWith: embedder)
        try await Self.retireBoard(at: directory.url, on: host, embeddingWith: embedder)
        let finishedAtReturn = Task {
            await host.close()
            return embedder.finishCount
        }
        await probe.closeStart.waitForArrival()
        embedder.release()
        #expect(await finishedAtReturn.value == embedder.startCount)
    }

    /// Opens a session of a board, waits until the search of the board embeds, retires the engine of the board, and
    /// closes the view. After the method returns, nothing outside the host keeps the engine.
    ///
    /// - Parameters:
    ///   - folder: The folder of the board.
    ///   - host: The host.
    ///   - embedder: The embedder of the host. It holds each embed until the test releases it.
    /// - Throws: An error when the board cannot load.
    static func retireBoard(at folder: URL, on host: KanbanHost, embeddingWith embedder: GatedEmbedder) async throws {
        let view = try await host.session(workingDirectory: folder, actor: HostCloseTests.actor)
        await embedder.waitForStart()
        let held = try await host.engine(ofBoardAt: folder)
        await host.release(held.hold)
        await host.retire(held.engine)
        await view.close()
    }

    @Test("A close of a second host from inside a call of the first host returns")
    func closeOfOtherHostInsideCallReturns() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        let other = HostFixture.makeHost()
        let probe = InsideCloseProbe(host: other)
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        _ = try await CrossRepoFixture.addTask(with: "", on: view)
        #expect(probe.refusals.isEmpty)
        #expect(probe.closeCount == 1)
        await host.close()
    }

    @Test("A close of the host from a Task that a call of the same host started is refused at once")
    func closeInTaskOfCallIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        let probe = InsideCloseProbe(host: host, inTask: true)
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        _ = try await CrossRepoFixture.addTask(with: "", on: view)
        #expect(probe.refusals == [.insideHostWork])
        await host.close()
    }

    @Test("A call at the close whose related board moved fails with the closed error, and the view keeps the board")
    func movedRelatedBoardAtCloseFailsCall() async throws {
        let place = try ScanPlace.make()
        let outside = try TemporaryDirectory()
        let staging = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let reader = ScanKeyReader()
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(
            readingKeyWith: reader.keyReader,
            findingTopWith: reader.topReader,
            observingLoadsWith: probe
        )
        let calls = ArmedCallGate()
        defer { calls.start.release() }
        let view = try await UnheldBoardTests.makeProbedView(at: place.app, on: host, reportingTo: calls)
        _ = try await PathBoardKeyTests.addTask(inFolderAt: folder, on: view)
        calls.arm()
        let calling = Task { try await PathBoardKeyTests.addTask(inFolderAt: folder, on: view) }
        await calls.start.waitForArrival()
        _ = try PathRepo.moveAndMakeNewRepo(at: folder, movingOldRepoInto: staging.url, keyedBy: reader)
        let closing = Task { await host.close() }
        await probe.closeStart.waitForArrival()
        calls.start.release()
        await #expect(throws: KanbanHostClosedError.self) {
            try await calling.value
        }
        #expect(await view.relatedBoardPaths == [folder.canonicalPath])
        await closing.value
    }

    @Test("A view that owns its host and closes during a change round of its own closes its host")
    func owningViewClosedDuringChangeRoundClosesHost() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let folderEvents = OwnFolderEvents()
        let rounds = HeldRoundProbe()
        defer { rounds.round.release() }
        let probe = CloseStartProbe()
        let graph = try KanbanGraphTests.makeGraph(
            at: directory.url,
            reportingTo: rounds,
            observingLoadsWith: probe,
            watchingWith: folderEvents.watcher
        )
        _ = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        let log = EventLog(repositoryAt: directory.url)
        try #require(try await folderEvents.waitForStream(watching: log.directory))
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &ids, to: log)
        folderEvents.service.give(changeAt: log.fileURL(for: .task(task)))
        await rounds.round.waitForArrival()
        let closing = Task { await graph.close() }
        await probe.closeStart.waitForArrival()
        rounds.round.release()
        await closing.value
        #expect(graph.host.watchedFolders.isEmpty)
        await #expect(throws: KanbanHostClosedError.self) {
            try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        }
    }
}

// MARK: - Probes

/// Records each call of a load observer of the host in an ``EventOrder``, and holds one kind of call at a gate: the
/// start of each load, or each stop of the board watches.
final class RecordingLoadProbe: BoardLoadObserver {
    /// The kind of call that the probe holds.
    enum HeldCall {
        /// The start of each board load (``BoardLoadObserver/boardLoadDidStart(at:)``).
        case load

        /// Each stop of the board watches (``BoardLoadObserver/boardWatchesWillStop(at:)``).
        case stop
    }

    /// The gate of each held call. The release is permanent, so each later call goes on at once.
    let held = TestGate(named: "a held call of the load observer")

    /// The gate where a close records that it started.
    let closeStart = TestGate(named: "the start of the close of the host")

    /// The kind of call that the probe holds.
    private let heldCall: HeldCall

    /// Gets each call of the observer.
    private let order: EventOrder

    /// Makes the probe.
    ///
    /// - Parameters:
    ///   - heldCall: The kind of call that the probe holds.
    ///   - order: Gets each call of the observer.
    init(holding heldCall: HeldCall, recordingIn order: EventOrder) {
        self.heldCall = heldCall
        self.order = order
    }

    /// Records the start of a load, and holds it when the probe holds the loads.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidStart(at root: URL) async {
        order.record("load started")
        await hold(.load)
    }

    /// Records the end of a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidFinish(at root: URL) {
        order.record("load finished")
    }

    /// Records a merge of the events of a board.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardEventsWillMerge(at root: URL) async {
        order.record("events merge")
    }

    /// Records a change of a board that could not load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func unreadableBoardDidChange(at root: URL) {
        order.record("unreadable board changed")
    }

    /// Records a hold that waits for an earlier step.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardHoldWillWait(at root: URL) {
        order.record("hold waits")
    }

    /// Records a start of the watcher of a board.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatcherWillStart(at root: URL) async {
        order.record("watcher starts")
    }

    /// Records a stop of the board watches, and holds it when the probe holds the stops.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatchesWillStop(at root: URL) async {
        order.record("watches stop")
        await hold(.stop)
    }

    /// Records the start of a close.
    func hostCloseDidStart() {
        order.record("close started")
        closeStart.recordArrival()
    }

    /// Records a second close that waits for the first.
    func hostCloseWillWaitForFirstClose() {
        order.record("second close waits")
    }

    /// Records an arrival at ``held`` and waits until the test releases it, at most the time limit of the gate, when
    /// the probe holds this kind of call.
    ///
    /// - Parameter call: The kind of the call.
    private func hold(_ call: HeldCall) async {
        guard call == heldCall else {
            return
        }
        held.recordArrival()
        // A cancel of the task of the held work ends the hold.
        try? await held.waitUntilReleased()
    }
}

/// Holds each call of a view at its start, after the test arms it, until the test releases ``start``.
final class ArmedCallGate: KanbanCallObserver {
    /// The gate of each call start after the arm. The release is permanent.
    let start = TestGate(named: "the start of a call after the arm")

    /// `true` after ``arm()``.
    private let isArmed = Mutex(false)

    /// Makes each later call wait at ``start``.
    func arm() {
        isArmed.withLock { isArmed in isArmed = true }
    }

    /// Records the arrival of a call at ``start`` and waits until the test releases it, at most the time limit of the
    /// gate, after the arm.
    func callDidStart() async {
        guard isArmed.withLock({ isArmed in isArmed }) else {
            return
        }
        start.recordArrival()
        // A cancel of the task of the call ends the hold.
        try? await start.waitUntilReleased()
    }

    /// Does nothing: the gate acts only at a start.
    func callDidFinish() {}
}

/// Holds each change round of a view at its start until the test releases ``round``.
final class HeldRoundProbe: KanbanCallObserver {
    /// The gate of each change round. The release is permanent.
    let round = TestGate(named: "the start of a change round")

    /// Does nothing: the probe holds no call.
    func callDidStart() async {}

    /// Does nothing: the probe holds no call.
    func callDidFinish() {}

    /// Records the arrival of a change round at ``round`` and waits until the test releases it, at most the time limit
    /// of the gate.
    func changeRoundDidStart() async {
        round.recordArrival()
        // A cancel of the task of the round ends the hold.
        try? await round.waitUntilReleased()
    }
}
