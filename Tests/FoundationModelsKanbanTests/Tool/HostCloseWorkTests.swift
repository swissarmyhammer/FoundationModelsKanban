import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the work of a ``KanbanHost`` that runs when its close starts (card ^tz2k7k4): the board load of a new session,
/// a step of the board watches, the embeds of a retired engine, a change round with a moved related board, and a
/// change round of a view that owns its host. ``KanbanHost/close()`` returns only after each of them ended, and no observer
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
        TestTeardown.atEnd { probe.held.release() }
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let root = directory.url
        let opening = TestTeardown.track(
            Task { try await host.session(workingDirectory: root, actor: HostCloseTests.actor) })
        await probe.held.waitForArrival()
        let closing = HostCloseTests.close(host, recordingIn: order)
        await probe.closeStart.waitForArrival()
        probe.held.release()
        await #expect(throws: KanbanHostClosedError.self) {
            try await HostTasksTests.requireValue(
                of: opening, waitingFor: "the session open that the close of the host refuses")
        }
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the load ended")
        #expect(order.events.last == CloseFixture.closeReturned, "\(order.events)")
        #expect(host.tasks.runningWork.isEmpty)
    }

    @Test("A step of the board watches that a view release queued before the close ends before the close returns")
    func releaseStepAtCloseEndsBeforeReturn() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let order = EventOrder()
        let probe = RecordingLoadProbe(holding: .stop, recordingIn: order)
        TestTeardown.atEnd { probe.held.release() }
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let view = try await host.session(workingDirectory: directory.url, actor: HostCloseTests.actor)
        let closingView = TestTeardown.track(Task { await view.close() })
        await probe.held.waitForArrival()
        let closing = HostCloseTests.close(host, recordingIn: order)
        await probe.closeStart.waitForArrival()
        probe.held.release()
        try await HostTasksTests.requireEnd(of: closingView, waitingFor: "the close of the view, until the step ended")
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the held step ended")
        #expect(order.events.last == CloseFixture.closeReturned, "\(order.events)")
        #expect(host.tasks.runningWork.isEmpty)
    }

    @Test("The embeddings of a retired engine that no one keeps have ended when the close returns")
    func closeWaitsForEmbeddingsOfRetiredEngine() async throws {
        let directory = try TemporaryDirectory()
        _ = try TaskSearchTests.writeFixture(inRepoAt: directory.url)
        let embedder = GatedEmbedder()
        TestTeardown.atEnd { embedder.release() }
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe, embeddingWith: embedder)
        try await Self.retireBoard(at: directory.url, on: host, embeddingWith: embedder)
        let finishedAtReturn = TestTeardown.track(
            Task {
                await host.close()
                return embedder.finishCount
            })
        await probe.closeStart.waitForArrival()
        embedder.release()
        #expect(
            try await HostTasksTests.requireValue(
                of: finishedAtReturn, waitingFor: "the close of the host, until its embeds ended")
                == embedder.startCount)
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
        let calling = TestTeardown.track(Task { try await CrossRepoFixture.addTask(with: "", on: view) })
        _ = try await HostTasksTests.requireValue(
            of: calling, waitingFor: "the call whose observer closes the other host from inside the call")
        #expect(probe.refusals.isEmpty)
        #expect(probe.closeCount == 1)
    }

    @Test("A close of the host from a Task that a call of the same host started is refused at once")
    func closeInTaskOfCallIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        let probe = InsideCloseProbe(host: host, inTask: true)
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        let calling = TestTeardown.track(Task { try await CrossRepoFixture.addTask(with: "", on: view) })
        _ = try await HostTasksTests.requireValue(
            of: calling, waitingFor: "the call whose observer closes the host in a Task from inside the call")
        #expect(probe.refusals == [.insideHostWork])
    }

    @Test("A change round at the close whose related board moved logs nothing, and keeps the related board in the view")
    func movedRelatedBoardInRoundAtCloseIsKept() async throws {
        let fixture = try await MovedRoundFixture.make()
        let loggedRounds = await fixture.view.changeRoundCount
        let writing = try await fixture.startHeldRoundAndMoveRelatedBoard()
        let closing = TestTeardown.track(Task { await fixture.host.close() })
        await fixture.probe.closeStart.waitForArrival()
        fixture.rounds.round.release()
        _ = try await HostTasksTests.requireValue(
            of: writing, waitingFor: "the write of the second view, until the held round ended")
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the round ended")
        #expect(await fixture.view.changeRoundCount == loggedRounds)
        #expect(await fixture.view.relatedBoardPaths == [fixture.folder.canonicalPath])
    }

    @Test("A subscription on a related board that moved during a change round at the close stays open until the close")
    func subscriptionOnMovedRelatedBoardStaysOpenUntilClose() async throws {
        let fixture = try await MovedRoundFixture.make()
        let stream = try await SubscriptionTests.subscribe(
            ReplacedRepoTests.taskChanges(ofBoardAt: fixture.folder), on: fixture.view)
        let order = EventOrder()
        let reading = TestTeardown.track(
            Task {
                // The events of the stream do not matter here, only its end.
                _ = try? await stream.reduce(into: 0) { count, _ in count += 1 }
                order.record(Self.streamEnded)
            })
        // A call of a third view that the close waits for, so that the close stops no engine before the test says so.
        let other = try TemporaryDirectory()
        let calls = HeldCallProbe(recordingIn: EventOrder())
        TestTeardown.atEnd { calls.start.release() }
        let thirdView = try await UnheldBoardTests.makeProbedView(at: other.url, on: fixture.host, reportingTo: calls)
        let holding = TestTeardown.track(Task { try await CrossRepoFixture.addTask(with: "", on: thirdView) })
        await calls.start.waitForArrival()
        let writing = try await fixture.startHeldRoundAndMoveRelatedBoard()
        let closing = TestTeardown.track(Task { await fixture.host.close() })
        await fixture.probe.closeStart.waitForArrival()
        fixture.rounds.round.release()
        _ = try await HostTasksTests.requireValue(
            of: writing, waitingFor: "the write of the second view, until the held round ended")
        order.record(Self.callReleased)
        calls.start.release()
        _ = try await HostTasksTests.requireValue(of: holding, waitingFor: "the held call of the third view")
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the calls ended")
        try await HostTasksTests.requireEnd(of: reading, waitingFor: "the end of the subscription on the moved board")
        #expect(order.events == [Self.callReleased, Self.streamEnded])
    }

    /// The event of the end of the stream of a subscription.
    static let streamEnded = "subscription ended"

    /// The event of the release of the held call that keeps the close from stopping the engines.
    static let callReleased = "held call released"

    @Test("A retired engine refuses a new embed of its search, and the embedder of the host gets no call")
    func retiredEngineRefusesNewEmbed() async throws {
        let refusal = try await Self.refusalOfNewEmbed(retiring: true)
        #expect(refusal.error == .retiredBoard)
        #expect(refusal.newEmbeds == 0)
    }

    @Test("After the close, the search of a board refuses a new embed, and the embedder of the host gets no call")
    func closedHostRefusesNewEmbed() async throws {
        let refusal = try await Self.refusalOfNewEmbed(retiring: false)
        #expect(refusal.error == .closedHost)
        #expect(refusal.newEmbeds == 0)
    }

    /// Loads a board with an embedder, waits until its first embeddings ended, retires its engine or closes the host,
    /// and asks the embedder of the search of the engine for one more embed.
    ///
    /// - Parameter retires: `true` to retire the engine, `false` to close the host.
    /// - Returns: The refusal of the embed (or `nil` when the embed ran), and the number of the embeds of the embedder
    ///   of the host after the first embeddings.
    /// - Throws: An error when the board cannot load, or when the engine has no embedder.
    static func refusalOfNewEmbed(retiring retires: Bool) async throws -> (error: BoardEmbedRefusal?, newEmbeds: Int) {
        let directory = try TemporaryDirectory()
        _ = try TaskSearchTests.writeFixture(inRepoAt: directory.url)
        let embedder = GatedEmbedder()
        embedder.release()
        let host = HostFixture.makeHost(embeddingWith: embedder)
        let held = try await host.engine(ofBoardAt: directory.url)
        await held.engine.waitForEmbeddings()
        await host.release(held.hold)
        let embedsBefore = embedder.startCount
        if retires {
            await host.retire(held.engine)
        } else {
            await host.close()
        }
        let searchEmbedder = try #require(held.engine.searchEmbedder)
        var refusal: BoardEmbedRefusal?
        do {
            _ = try await searchEmbedder.embed(texts: [KanbanGraphTests.laterTitle])
        } catch let error as BoardEmbedRefusal {
            refusal = error
        }
        await host.close()
        return (refusal, embedder.startCount - embedsBefore)
    }

    @Test("A view that owns its host and closes during a change round of its own closes its host")
    func owningViewClosedDuringChangeRoundClosesHost() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let rounds = HeldRoundProbe()
        rounds.arm()
        let probe = CloseStartProbe()
        // The host has a folder watcher of its own, so that no host of a different test has a watch in it at the
        // check of the watched folders.
        let events = GivenFolderEvents()
        let graph = try KanbanGraphTests.makeGraph(
            at: directory.url,
            reportingTo: rounds,
            observingLoadsWith: probe,
            watchingWith: FolderWatcher(events: events)
        )
        TestTeardown.atEnd { rounds.round.release() }
        _ = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        let log = EventLog(repositoryAt: directory.url)
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &ids, to: log)
        // The load started the watch of the board, so the event reaches it.
        events.give(changeAt: log.fileURL(for: .task(task)))
        await rounds.round.waitForArrival()
        let closing = TestTeardown.track(Task { await graph.close() })
        await probe.closeStart.waitForArrival()
        rounds.round.release()
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the view, until the round ended")
        #expect(graph.host.watchedFolders.isEmpty)
        await #expect(throws: KanbanHostClosedError.self) {
            try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        }
    }
}

// MARK: - Moved related board in a change round

/// A view that holds a related board outside the scan places, and a second view of the same working directory whose
/// write sends a change round to the first view. The test holds that round at its start, moves the related board away
/// from its path, and closes the host.
struct MovedRoundFixture {
    /// The directory of the scan places, with the working directory of both views. The fixture keeps it, so it stays.
    let place: ScanPlace

    /// The directory of the related board, which the scan does not look in.
    let outside: TemporaryDirectory

    /// The directory that gets the old repo of the related board when it moves.
    let staging: TemporaryDirectory

    /// The folder of the related board.
    let folder: URL

    /// Gives the keys of the repos, so no test runs git.
    let reader: ScanKeyReader

    /// Gets the start of the close of the host.
    let probe: CloseStartProbe

    /// The host of both views.
    let host: KanbanHost

    /// Holds each change round of ``view`` after ``startHeldRoundAndMoveRelatedBoard()``.
    let rounds: HeldRoundProbe

    /// The view that holds the related board.
    let view: KanbanGraph

    /// The second view, whose writes send the change rounds.
    let writer: KanbanGraph

    /// Makes the places, the host, and both views, and loads the related board into the first view.
    ///
    /// - Returns: The fixture.
    /// - Throws: An error when a board cannot load.
    static func make() async throws -> MovedRoundFixture {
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
        let rounds = HeldRoundProbe()
        TestTeardown.atEnd { rounds.round.release() }
        let view = try await UnheldBoardTests.makeProbedView(at: place.app, on: host, reportingTo: rounds)
        _ = try await PathBoardKeyTests.addTask(inFolderAt: folder, on: view)
        let writer = try await host.session(workingDirectory: place.app, actor: KanbanHostTests.secondActor)
        return MovedRoundFixture(
            place: place,
            outside: outside,
            staging: staging,
            folder: folder,
            reader: reader,
            probe: probe,
            host: host,
            rounds: rounds,
            view: view,
            writer: writer
        )
    }

    /// Makes the write of the second view, which sends a change round to the first view, waits until the round is held
    /// at its start, and moves the related board away from its path.
    ///
    /// - Returns: The task of the write. It ends after the round ended.
    /// - Throws: An error when the move fails.
    func startHeldRoundAndMoveRelatedBoard() async throws -> Task<String, any Error> {
        rounds.arm()
        let writer = writer
        let writing = TestTeardown.track(Task { try await CrossRepoFixture.addTask(with: "", on: writer) })
        await rounds.round.waitForArrival()
        _ = try PathRepo.moveAndMakeNewRepo(at: folder, movingOldRepoInto: staging.url, keyedBy: reader)
        return writing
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

/// Holds each change round of a view at its start, after the test arms it, until the test releases ``round``.
final class HeldRoundProbe: KanbanCallObserver {
    /// The gate of each change round after the arm. The release is permanent.
    let round = TestGate(named: "the start of a change round")

    /// `true` after ``arm()``.
    private let isArmed = Mutex(false)

    /// Makes each later change round wait at ``round``.
    func arm() {
        isArmed.withLock { isArmed in isArmed = true }
    }

    /// Does nothing: the probe holds no call.
    func callDidStart() async {}

    /// Does nothing: the probe holds no call.
    func callDidFinish() {}

    /// Records the arrival of a change round at ``round`` and waits until the test releases it, at most the time limit
    /// of the gate, after the arm.
    func changeRoundDidStart() async {
        guard isArmed.withLock({ isArmed in isArmed }) else {
            return
        }
        round.recordArrival()
        // A cancel of the task of the round ends the hold.
        try? await round.waitUntilReleased()
    }
}
