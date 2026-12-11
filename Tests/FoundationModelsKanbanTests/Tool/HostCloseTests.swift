import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the public close of a ``KanbanHost`` at the exit of a process (card ^tz2k7k4): ``KanbanHost/close()`` returns
/// only after each watch task, each queued step of the watches, and each running call of the host ended; after it, a
/// folder event does no board work, and each new call, subscription, and session fails with ``KanbanHostClosedError``.
/// A second close waits for the first.
@Suite("KanbanHost: close at the exit of a process", .watcherBudget)
struct HostCloseTests {
    /// The actor of each session of the tests.
    static let actor = "Agent A"

    @Test("After close, the host watches no folder: no board, no git-init watch, and no change feed of a folder")
    func closeEndsEachWatch() async throws {
        let sandbox = try GitSandbox()
        let bare = try BareFolderBoardTests.makeBareFolder(in: sandbox)
        let feedFolder = try TemporaryDirectory()
        let host = HostFixture.makeGitHost(watchingWith: FolderWatcher(events: QuietFolderEvents()))
        _ = try await host.session(workingDirectory: bare, actor: Self.actor)
        let changes = try await host.boardChanges(inFolder: feedFolder.url)
        await host.close()
        #expect(host.watchedFolders.isEmpty)
        withExtendedLifetime((sandbox, changes)) {}
    }

    @Test("After close, a folder event of a board that a view holds starts no board work")
    func folderEventAfterCloseOfHeldBoardDoesNothing() async throws {
        let fixture = try await CloseFixture.make(closingViewFirst: false)
        #expect(try await fixture.eventAfterClose() == [])
    }

    @Test("After close, a folder event of a board that no view holds starts no board work")
    func folderEventAfterCloseOfUnheldBoardDoesNothing() async throws {
        let fixture = try await CloseFixture.make(closingViewFirst: true)
        #expect(try await fixture.eventAfterClose() == [])
    }

    @Test("A batch that a board receives before close, held in its conflict check, ends before the close returns")
    func heldBatchEndsBeforeCloseReturns() async throws {
        let fixture = try await CloseFixture.make(closingViewFirst: false)
        #expect(try await fixture.batchHeldAcrossClose().order == [CloseFixture.checkEnded, CloseFixture.closeReturned])
    }

    @Test("A batch held in its conflict check while the watch of its board stops applies nothing after the check")
    func heldBatchAppliesNothingAfterStop() async throws {
        let fixture = try await CloseFixture.make(closingViewFirst: false)
        let held = try await fixture.batchHeldAcrossClose()
        #expect(fixture.batches.appliedBatches.count == held.appliedAtHold, "\(fixture.batches.appliedBatches)")
    }

    @Test("The background embeddings of the search of a board have ended when the close returns")
    func closeWaitsForEmbeddings() async throws {
        let directory = try TemporaryDirectory()
        _ = try TaskSearchTests.writeFixture(inRepoAt: directory.url)
        let embedder = GatedEmbedder()
        defer { embedder.release() }
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe, embeddingWith: embedder)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            embedder.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        _ = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await embedder.waitForStart()
        let finishedAtReturn = Task {
            await host.close()
            return embedder.finishCount
        }
        await probe.closeStart.waitForArrival()
        embedder.release()
        #expect(
            try await HostTasksTests.requireValue(
                of: finishedAtReturn, waitingFor: "the close of the host, until its embeds ended")
                == embedder.startCount)
    }

    @Test("A close from inside a call of the host is refused at once, with the error that tells why")
    func closeInsideCallIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps the directory until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let probe = InsideCloseProbe(host: host)
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        let calling = Task { try await CrossRepoFixture.addTask(with: "", on: view) }
        defer { calling.cancel() }
        _ = try await HostTasksTests.requireValue(
            of: calling, waitingFor: "the call whose observer closes the host from inside the call")
        #expect(probe.refusals == [.insideHostWork])
    }

    @Test("A call that loads a related board after the close started fails with the closed error, and writes nothing")
    func relatedLoadAfterCloseStartFailsCall() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let probe = CloseStartProbe()
        let host = HostFixture.makeGitHost(observingLoadsWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(repos) {}
        }
        let lib = try await host.session(workingDirectory: repos.lib, actor: Self.actor)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        await lib.close()
        let calls = HeldCallProbe(recordingIn: EventOrder())
        defer { calls.start.release() }
        let app = try await UnheldBoardTests.makeProbedView(at: repos.app, on: host, reportingTo: calls)
        let before = try Design.PortabilityTests.logTexts(inRepoAt: repos.app)
        let calling = Task { try await CrossRepoFixture.addTask(dependingOn: target, on: app) }
        await calls.start.waitForArrival()
        let closing = Task { await host.close() }
        await probe.closeStart.waitForArrival()
        calls.start.release()
        await #expect(throws: KanbanHostClosedError.self) {
            try await HostTasksTests.requireValue(
                of: calling, waitingFor: "the call that started before the close, and loads a board after it")
        }
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the call ended")
        #expect(try Design.PortabilityTests.logTexts(inRepoAt: repos.app) == before)
    }

    @Test("A view that owns its host and closes inside host work, for example a change round, closes its host after it")
    func owningViewClosedInHostWorkClosesHost() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        // The host has a folder watcher of its own, so no host of a different test has a watch in it.
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let graph = try KanbanGraphTests.makeGraph(at: directory.url, watchingWith: watcher)
        _ = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        await graph.host.tasks.runAsWork {
            await graph.close()
        }
        await graph.waitForHostClose()
        #expect(graph.host.watchedFolders.isEmpty)
        await #expect(throws: KanbanHostClosedError.self) {
            try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        }
    }

    @Test("After close, a call of a session view of the host fails with the closed error")
    func callAfterCloseFails() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let view = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await host.close()
        await #expect(throws: KanbanHostClosedError.self) {
            try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: view)
        }
    }

    @Test("After close, a new session of the host fails with the closed error")
    func sessionAfterCloseFails() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        await host.close()
        await #expect(throws: KanbanHostClosedError.self) {
            try await host.session(workingDirectory: directory.url, actor: Self.actor)
        }
    }

    @Test("After close, a subscription of a session view of the host fails with the closed error")
    func subscriptionAfterCloseFails() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let view = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await host.close()
        let document = SubscriptionTests.subscription(SubscriptionTests.taskArguments)
        await #expect(throws: KanbanHostClosedError.self) {
            try await SubscriptionTests.subscribe(document, on: view)
        }
    }

    @Test("A close during a call returns only after the call ended")
    func closeDuringCallWaitsForCall() async throws {
        let order = try await Self.closesDuringHeldCall(withSecondClose: false)
        #expect(order == [CloseFixture.callEnded, CloseFixture.closeReturned])
    }

    @Test("Two closes at the same time each return only after the call that ran at the close ended")
    func twoClosesWaitForCall() async throws {
        let order = try await Self.closesDuringHeldCall(withSecondClose: true)
        #expect(order == [CloseFixture.callEnded, CloseFixture.closeReturned, CloseFixture.closeReturned])
    }

    /// Holds a call of a session view at its start, starts the close of the host, and waits until it started. With a
    /// second close, it starts that close too, and waits until it reached the host and waits for the first close
    /// (``BoardLoadObserver/hostCloseWillWaitForFirstClose()``). Then it lets the call go, and records the end of the
    /// call and the return of each close, in their order.
    ///
    /// - Parameter secondClose: `true` to start a second close while the first close waits for the call.
    /// - Returns: The recorded events, in their order.
    /// - Throws: An error when the board cannot load, or the error of the call.
    static func closesDuringHeldCall(withSecondClose secondClose: Bool) async throws -> [String] {
        let directory = try TemporaryDirectory()
        let closeStart = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: closeStart)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let order = EventOrder()
        let probe = HeldCallProbe(recordingIn: order)
        defer { probe.start.release() }
        let view = try await UnheldBoardTests.makeProbedView(at: directory.url, on: host, reportingTo: probe)
        let calling = Task { try await CrossRepoFixture.addTask(with: "", on: view) }
        await probe.start.waitForArrival()
        var closing = [Self.close(host, recordingIn: order)]
        await closeStart.closeStart.waitForArrival()
        if secondClose {
            closing.append(Self.close(host, recordingIn: order))
            await closeStart.secondClose.waitForArrival()
        }
        probe.start.release()
        _ = try await HostTasksTests.requireValue(of: calling, waitingFor: "the held call, after its release")
        for close in closing {
            try await HostTasksTests.requireEnd(of: close, waitingFor: "a close of the host, until the held call ended")
        }
        return order.events
    }

    /// Starts a close of a host in a task, and records its return.
    ///
    /// - Parameters:
    ///   - host: The host.
    ///   - order: Gets the return of the close.
    /// - Returns: The task of the close.
    static func close(_ host: KanbanHost, recordingIn order: EventOrder) -> Task<Void, Never> {
        Task {
            await host.close()
            order.record(CloseFixture.closeReturned)
        }
    }

}

// MARK: - Close fixture

/// A host with its own folder watcher over a fake events service, a board in a folder that a session view of the
/// host opened, and recorders of each callback of the host and of the engine of the board (card ^tz2k7k4).
struct CloseFixture {
    /// The event of the end of a conflict check that the test held.
    static let checkEnded = "the conflict check ended"

    /// The event of the return of a close of the host.
    static let closeReturned = "the close returned"

    /// The event of the end of a call of a session view.
    static let callEnded = "the call ended"

    /// The folder of the board.
    let directory: TemporaryDirectory

    /// The fake events service of the folder watcher of the host.
    let events: GivenFolderEvents

    /// The folder watcher of the host.
    let folderWatcher: FolderWatcher

    /// The host.
    let host: KanbanHost

    /// The session view of the board.
    let view: KanbanGraph

    /// Records each batch that the engine applies.
    let batches: BatchRecorder

    /// Records each conflict check of the engine, and holds a check when the test asks for it.
    let versions: HeldVersionSource

    /// Records the start of the close of the host.
    let closeProbe: CloseStartProbe

    /// The ULID source of the board, after the fixture task.
    let ids: FixedULIDSource

    /// Makes the fixture: the board, the host, and a session view of the board. When the view closes first, no view
    /// holds the board at the close of the host, and its watch stopped before the close.
    ///
    /// - Parameter closesView: `true` to close the view before the test closes the host.
    /// - Returns: The fixture.
    /// - Throws: An error when the board cannot load.
    static func make(closingViewFirst closesView: Bool) async throws -> CloseFixture {
        let directory = try TemporaryDirectory()
        let ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let events = GivenFolderEvents()
        let folderWatcher = FolderWatcher(events: events)
        let batches = BatchRecorder()
        let versions = HeldVersionSource()
        let closeProbe = CloseStartProbe()
        let host = HostFixture.makeHost(
            observingLoadsWith: closeProbe,
            observingBatchesWith: batches,
            watchingWith: folderWatcher,
            readingVersionsWith: versions
        )
        let view = try await host.session(workingDirectory: directory.url, actor: HostCloseTests.actor)
        if closesView {
            await view.close()
        }
        return CloseFixture(
            directory: directory,
            events: events,
            folderWatcher: folderWatcher,
            host: host,
            view: view,
            batches: batches,
            versions: versions,
            closeProbe: closeProbe,
            ids: ids
        )
    }

    /// Closes the host, checks that the folder watcher has no watch of the host any more, writes a new task file, gives
    /// its event to the folder watcher, and waits until a probe watcher of the same folder gets the event, so that the
    /// event was given out.
    ///
    /// - Returns: The callbacks of the engine after the close: each conflict check and each applied batch.
    /// - Throws: An error when the file cannot be written, or when the probe gets no event.
    func eventAfterClose() async throws -> [String] {
        await host.close()
        #expect(folderWatcher.states.isEmpty, "The host keeps no watch in the folder watcher after the close")
        let checksAtClose = versions.checkedFiles.count
        let log = EventLog(repositoryAt: directory.url)
        let probe = try await BoardWatcher(watching: log.directory, in: folderWatcher)
        var ids = ids
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &ids, to: log)
        let file = log.fileURL(for: .task(task))
        events.give(changeAt: file)
        let given = "the event of the new task file at the probe watcher"
        _ = try await FolderEventWait.value(waitingFor: given, at: file.path) {
            await probe.batches.first { _ in true }
        }
        await probe.stop()
        let checks = versions.checkedFiles.dropFirst(checksAtClose).map { file in "check \(file.lastPathComponent)" }
        return checks + batches.appliedBatches.map { batch in "batch \(batch.map(\.lastPathComponent))" }
    }

    /// Holds the conflict check of a batch of a new task file in the engine, closes the view so that the watch of the
    /// board stops, starts the close of the host, waits until the close started, and then lets the check go. The close
    /// must not return before the held batch ended.
    ///
    /// - Returns: The end of the check and the return of the close, in their order, and the number of the batches that
    ///   the engine applied when the check was held. While the check is held, the task of the watch applies no batch.
    /// - Throws: An error when the file cannot be written.
    func batchHeldAcrossClose() async throws -> (order: [String], appliedAtHold: Int) {
        let order = EventOrder()
        let log = EventLog(repositoryAt: directory.url)
        var ids = ids
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &ids, to: log)
        let file = log.fileURL(for: .task(task))
        let held = versions.holdCheck(of: file, recordingEndIn: order)
        defer { held.release() }
        events.give(changeAt: file)
        await held.waitForArrival()
        let appliedAtHold = batches.appliedBatches.count
        await view.close()
        let host = host
        defer { await HostTasksTests.closeAtEnd(of: host) }
        let closing = Task {
            await host.close()
            order.record(Self.closeReturned)
        }
        await closeProbe.closeStart.waitForArrival()
        held.release()
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the host, until the check ended")
        return (order.events, appliedAtHold)
    }
}

/// The events of a test in their order, behind a lock, because the events come from different tasks.
final class EventOrder: Sendable {
    /// The events.
    private let recorded = Mutex<[String]>([])

    /// The events, in their order.
    var events: [String] {
        recorded.withLock { events in events }
    }

    /// Records one event.
    ///
    /// - Parameter event: The event.
    func record(_ event: String) {
        recorded.withLock { events in events.append(event) }
    }
}

/// A store of conflict versions with no conflict version, which records each file that a conflict check reads and
/// holds the check of one file at a gate when the test asks for it.
final class HeldVersionSource: FileVersionSource {
    /// The file whose check waits, its gate, and the record of the end of the check, behind a lock.
    private let held = Mutex<(path: String, gate: TestGate, order: EventOrder)?>(nil)

    /// Each file that a conflict check read, in order, behind a lock.
    private let checked = Mutex<[URL]>([])

    /// Each file that a conflict check read, in order.
    var checkedFiles: [URL] {
        checked.withLock { files in files }
    }

    /// Makes the next check of a file wait at a gate, and records the end of that check.
    ///
    /// - Parameters:
    ///   - file: The file.
    ///   - order: Gets the end of the check.
    /// - Returns: The gate. The check records its arrival there, and waits until the test releases it.
    func holdCheck(of file: URL, recordingEndIn order: EventOrder) -> TestGate {
        let gate = TestGate(named: "the conflict check of \(file.lastPathComponent)")
        held.withLock { held in held = (file.canonicalPath, gate, order) }
        return gate
    }

    /// Records the check, waits at the gate when the test holds the check of the file, and gives no version.
    ///
    /// - Parameter file: The file.
    /// - Returns: No version.
    func conflictVersions(of file: URL) -> [URL] {
        checked.withLock { files in files.append(file) }
        if let held = held.withLock({ held in held?.path == file.canonicalPath ? held.take() : nil }) {
            held.gate.recordArrival()
            held.gate.blockUntilReleased()
            held.order.record(CloseFixture.checkEnded)
        }
        return []
    }

    /// Gives the version itself.
    ///
    /// - Parameter version: The version.
    /// - Returns: The version.
    func contentsURL(of version: URL) -> URL {
        version
    }

    /// Does nothing: the store has no version.
    ///
    /// - Parameters:
    ///   - versions: The versions.
    ///   - file: The file.
    func markResolved(_ versions: [URL], of file: URL) {}
}

/// Records the start of a close of the host (``BoardLoadObserver/hostCloseDidStart()``), and a second close that
/// waits for the first (``BoardLoadObserver/hostCloseWillWaitForFirstClose()``).
final class CloseStartProbe: BoardLoadObserver {
    /// The gate where a close records that it started.
    let closeStart = TestGate(named: "the start of the close of the host")

    /// The gate where a second close records that it reached the host and waits for the first close.
    let secondClose = TestGate(named: "a second close that waits for the first")

    /// Does nothing: the probe does not hold a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidStart(at root: URL) async {}

    /// Does nothing: the probe does not record a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidFinish(at root: URL) {}

    /// Records that a close started.
    func hostCloseDidStart() {
        closeStart.recordArrival()
    }

    /// Records that a second close waits for the first.
    func hostCloseWillWaitForFirstClose() {
        secondClose.recordArrival()
    }
}

/// Holds each call of a view at its start until the test releases ``start``, and records the end of each call.
final class HeldCallProbe: KanbanCallObserver {
    /// The gate of each call start. The release is permanent.
    let start = TestGate(named: "the start of a call")

    /// Gets the end of each call.
    private let order: EventOrder

    /// Makes the probe.
    ///
    /// - Parameter order: Gets the end of each call.
    init(recordingIn order: EventOrder) {
        self.order = order
    }

    /// Records the arrival of a call at ``start``, and waits until the test releases it.
    func callDidStart() async {
        start.recordArrival()
        // A cancel of the task of the call ends the hold.
        try? await start.waitUntilReleased()
    }

    /// Records the end of the call.
    func callDidFinish() {
        order.record(CloseFixture.callEnded)
    }
}

/// Calls the close of a host from inside the start of each call of a view, records each refusal and each close that
/// returned, and goes on. The close runs in the call itself, or in a `Task` that the call starts and awaits.
final class InsideCloseProbe: KanbanCallObserver {
    /// The host whose close the probe calls.
    private let host: KanbanHost

    /// `true` to call the close in a `Task` that the call starts and awaits.
    private let startsTask: Bool

    /// The result of each close, behind a lock, because the calls run on different threads.
    private let recorded = Mutex<[Result<Void, KanbanHostCloseError>]>([])

    /// Each refusal of a close, in order.
    var refusals: [KanbanHostCloseError] {
        recorded.withLock { results in
            results.compactMap { result in
                guard case .failure(let refusal) = result else {
                    return nil
                }
                return refusal
            }
        }
    }

    /// The number of closes that returned.
    var closeCount: Int {
        recorded.withLock { results in results.count { result in (try? result.get()) != nil } }
    }

    /// Makes the probe.
    ///
    /// - Parameters:
    ///   - host: The host whose close the probe calls.
    ///   - startsTask: `true` to call the close in a `Task` that the call starts and awaits.
    init(host: KanbanHost, inTask startsTask: Bool = false) {
        self.host = host
        self.startsTask = startsTask
    }

    /// Calls the close of the host from inside the call, and records its result.
    func callDidStart() async {
        let host = host
        let result = startsTask ? await Self.closeInTask(host) : await Self.close(host)
        guard let result else {
            return
        }
        recorded.withLock { results in results.append(result) }
    }

    /// Calls the close of a host in a `Task`, and waits for that task at most the time limit of
    /// ``HostTasksTests/ends(_:)``. A close that never ends records no result, so the test fails and does not hang.
    ///
    /// - Parameter host: The host.
    /// - Returns: The result of the close, or `nil` when the close did not end before the limit.
    private static func closeInTask(_ host: KanbanHost) async -> Result<Void, KanbanHostCloseError>? {
        let closing = Task { await Self.close(host) }
        guard await HostTasksTests.ends(closing) else {
            Issue.record(
                "The close of the host in a Task did not end before the time limit (\(FolderEventWait.timeLimit)).")
            return nil
        }
        return await closing.value
    }

    /// Calls the close of a host, and gives its result.
    ///
    /// - Parameter host: The host.
    /// - Returns: Success when the close returned, or its refusal.
    private static func close(_ host: KanbanHost) async -> Result<Void, KanbanHostCloseError> {
        do throws(KanbanHostCloseError) {
            try await host.closeOrRefuse()
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    /// Does nothing: the probe acts only at a start.
    func callDidFinish() {}
}
