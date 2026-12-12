import Foundation
import FoundationModelsExtras
import Graphiti
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests that a query document runs on a snapshot of the board and holds no serial gate (divergence.md §59, card
/// ^zn36fq4).
///
/// A test holds a query in the middle of its run with a test field (``QueryHold``), and then runs other calls on the
/// board. Each test waits for an event that it knows (an arrival at a gate, or the end of a task), so no test reads a
/// clock: a call that waits for the gate of the held query ends only at the time limit of the wait, and the test fails
/// with the name of that wait.
@Suite("KanbanGraph: a query runs on a snapshot of the board and holds no gate", .watcherBudget)
struct QuerySnapshotTests {
    /// The title of the task that the board has before the held query starts.
    static let keptTitle = "Kept task"

    /// The title of the task that a write adds while a query is held.
    static let addedTitle = "Added task"

    /// The title of the task that a held mutation adds.
    static let heldTitle = "Held task"

    /// The name of the session actor of the views of the tests.
    static let actor = "Agent A"

    /// The query that reads the title of each task, and the cursor of the read.
    static let titlesAndCursor = "{ cursor board { tasks { items { title } } } }"

    /// The query that the test holds in the middle of its run: the test field `hold`, and then the read of
    /// ``titlesAndCursor``. The field and the reads belong to one document, so the reads run on the board as it was at
    /// the start of the document, also when they run after the hold.
    static let heldQuery = "{ hold cursor board { tasks { items { title } } } }"

    // MARK: - Helpers

    /// Makes a view of a folder on a host, and finds its board.
    ///
    /// - Parameters:
    ///   - folder: The working directory.
    ///   - host: The host.
    ///   - probe: Gets the calls of the view, or `nil` for no calls.
    ///   - extend: Adds test fields to the public schema, or `nil` for no field.
    /// - Returns: The view.
    /// - Throws: An error when the board cannot load.
    static func makeView(
        at folder: URL,
        on host: KanbanHost,
        reportingTo probe: (any KanbanCallObserver)? = nil,
        extendingSchemaWith extend: SchemaExtension? = nil
    ) async throws -> KanbanGraph {
        let view = try KanbanGraph(
            host: host,
            owningHost: false,
            workingDirectory: folder,
            actingAs: KanbanGraph.sessionActor(named: actor),
            locatedBy: await host.locator,
            reportingTo: probe,
            extendingSchemaWith: extend
        )
        try await view.prepareBoard()
        return view
    }

    /// Runs a document as a person.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - view: The view.
    /// - Returns: The response JSON text.
    static func run(_ document: String, on view: KanbanGraph) async throws -> String {
        try await view.execute(query: document, variables: [:], operationName: nil, viewer: TestCaller.person)
    }

    /// Runs a document in a task of the teardown of the test, and requires that the task ends before the time limit.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - view: The view.
    ///   - wait: What the test waits for. The failure message names it.
    /// - Returns: The response JSON text.
    /// - Throws: ``TaskEndTimeout`` when the call does not end before the time limit.
    static func requireRun(_ document: String, on view: KanbanGraph, waitingFor wait: String) async throws -> String {
        let call = TestTeardown.track(Task { try await run(document, on: view) })
        return try await HostTasksTests.requireValue(of: call, waitingFor: wait)
    }

    /// Gives the title of each task of a response of ``titlesAndCursor``.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The titles, in the order of the board.
    static func titles(in response: String) throws -> [String] {
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["tasks"] as? [String: Any], "\(response)")
        let items = try #require(page["items"] as? [[String: Any]], "\(response)")
        return items.compactMap { item in item["title"] as? String }
    }

    /// Gives the cursor of a response of ``titlesAndCursor``.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The cursor.
    static func cursor(in response: String) throws -> String {
        try #require(KanbanGraphTests.data(of: response)["cursor"] as? String, "\(response)")
    }

    /// Makes an empty repo, a host with the fake readers, and a view with no test field that adds the first task.
    ///
    /// - Parameter directory: The temporary directory of the test.
    /// - Returns: The folder of the board, the host, and the view.
    static func makeBoard(in directory: TemporaryDirectory) async throws -> (URL, KanbanHost, KanbanGraph) {
        let folder = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let host = HostFixture.makeHost()
        let view = try await makeView(at: folder, on: host)
        let response = try await run(BoardFixture.addTask(titled: keptTitle), on: view)
        try #require(try BoardFixture.codes(of: response).isEmpty, "\(response)")
        return (folder, host, view)
    }

    // MARK: - Held query: other calls do not wait

    @Test("A write on another view of the board does not wait for a query that is held in the middle of its run")
    func writeDoesNotWaitForHeldQuery() async throws {
        let directory = try TemporaryDirectory()
        let (folder, host, writer) = try await Self.makeBoard(in: directory)
        let hold = QueryHold()
        let reader = try await Self.makeView(at: folder, on: host, extendingSchemaWith: hold.extend)
        _ = TestTeardown.track(Task { try await Self.run(Self.heldQuery, on: reader) })
        await hold.arrived.waitForArrival()

        let response = try await Self.requireRun(
            BoardFixture.addTask(titled: Self.addedTitle), on: writer,
            waitingFor: "the write on another view, while a query is held")
        #expect(try BoardFixture.codes(of: response).isEmpty, "\(response)")
    }

    @Test("A second query on the same view does not wait for a query that is held in the middle of its run")
    func secondQueryDoesNotWaitForHeldQuery() async throws {
        let directory = try TemporaryDirectory()
        let (folder, host, _) = try await Self.makeBoard(in: directory)
        let hold = QueryHold()
        let reader = try await Self.makeView(at: folder, on: host, extendingSchemaWith: hold.extend)
        _ = TestTeardown.track(Task { try await Self.run(Self.heldQuery, on: reader) })
        await hold.arrived.waitForArrival()

        let response = try await Self.requireRun(
            Self.titlesAndCursor, on: reader, waitingFor: "the second query, while the first query is held")
        #expect(try Self.titles(in: response) == [Self.keptTitle])
    }

    @Test("A query does not wait for a mutation that holds the gate of the board")
    func queryDoesNotWaitForHeldMutation() async throws {
        let directory = try TemporaryDirectory()
        let (folder, host, reader) = try await Self.makeBoard(in: directory)
        let probe = HoldNextCallProbe()
        let writer = try await Self.makeView(at: folder, on: host, reportingTo: probe)
        probe.arm()
        let held = TestTeardown.track(
            Task { try await Self.run(BoardFixture.addTask(titled: Self.heldTitle), on: writer) })
        await probe.start.waitForArrival()
        TestTeardown.atEnd { probe.start.release() }

        let response = try await Self.requireRun(
            Self.titlesAndCursor, on: reader, waitingFor: "the query, while a mutation holds the gate")
        #expect(try Self.titles(in: response) == [Self.keptTitle])
        probe.start.release()
        _ = try await HostTasksTests.requireValue(of: held, waitingFor: "the held mutation, after its release")
    }

    // MARK: - Held query: the snapshot

    /// What the board gave while a query was held, and what the held query answered after its release.
    struct HeldRun {
        /// The view that wrote and that read while the query was held.
        let writer: KanbanGraph

        /// The folder of the board.
        let folder: URL

        /// The cursor that a read gave before the held query started.
        let cursorBeforeHold: String

        /// The response of the write that ran while the query was held.
        let write: String

        /// The response of a query that ran after the write, while the first query was still held.
        let readDuringHold: String

        /// The response of the held query, after its release.
        let held: String

        /// The stream of the subscriber that holds the change log (`holdingTheLog`), or `nil`. The test keeps it while
        /// it resumes.
        let holder: AsyncThrowingStream<String, Error>?

        /// What the `whileHeld` step of ``QuerySnapshotTests/runHeldQuery(in:holdingTheLog:whileHeld:)`` gave, read
        /// after the write and before the release of the held query.
        let observedWhileHeld: [String]
    }

    /// The step that a test runs on the held run, after the write and before the release of the held query: the
    /// view that wrote, the folder of the board, and the cursor that a read gave before the held query started. It
    /// gives the events that it observed.
    typealias WhileHeld = (_ writer: KanbanGraph, _ folder: URL, _ cursorBeforeHold: String) async throws -> [String]

    /// Runs a query that is held in the middle of its run, writes one task on another view, reads on that view, and
    /// then releases the held query.
    ///
    /// - Parameters:
    ///   - directory: The temporary directory of the test.
    ///   - holdingTheLog: `true` to keep a live subscriber that holds the cursor of the change log from before the
    ///     query: the log keeps each change after it (card ^w7qcgdy).
    ///   - whileHeld: A step that runs after the write and the read, while the query is still held. The default
    ///     step observes nothing.
    /// - Returns: The responses.
    /// - Throws: ``TaskEndTimeout`` when a call does not end before the time limit.
    static func runHeldQuery(
        in directory: TemporaryDirectory,
        holdingTheLog: Bool = false,
        whileHeld: WhileHeld = { _, _, _ in [] }
    ) async throws -> HeldRun {
        let (folder, host, writer) = try await makeBoard(in: directory)
        let holder = holdingTheLog ? try await ChangeCursorTests.holdLog(on: writer) : nil
        let hold = QueryHold()
        let reader = try await makeView(at: folder, on: host, extendingSchemaWith: hold.extend)
        let cursorBeforeHold = try cursor(in: try await run(titlesAndCursor, on: writer))
        TestTeardown.atEnd { hold.released.release() }
        let held = TestTeardown.track(Task { try await run(heldQuery, on: reader) })
        await hold.arrived.waitForArrival()
        let write = try await requireRun(
            BoardFixture.addTask(titled: addedTitle), on: writer,
            waitingFor: "the write on another view, while a query is held")
        let readDuringHold = try await requireRun(
            titlesAndCursor, on: writer, waitingFor: "the read on another view, while a query is held")
        let observed = try await whileHeld(writer, folder, cursorBeforeHold)
        hold.released.release()
        let answer = try await HostTasksTests.requireValue(of: held, waitingFor: "the held query, after its release")
        return HeldRun(
            writer: writer, folder: folder, cursorBeforeHold: cursorBeforeHold, write: write,
            readDuringHold: readDuringHold, held: answer, holder: holder, observedWhileHeld: observed)
    }

    @Test("A query that a write passes while it runs answers with the tasks of its start")
    func heldQueryAnswersFromItsStart() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory())
        #expect(try Self.titles(in: run.held) == [Self.keptTitle])
    }

    @Test("The cursor of a query that a write passes while it runs is the cursor of its start")
    func heldQueryCursorIsTheCursorOfItsStart() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory())
        #expect(try Self.cursor(in: run.held) == run.cursorBeforeHold)
    }

    @Test("A query that starts after the write, while the first query is held, sees the write")
    func queryAfterTheWriteSeesIt() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory())
        #expect(try Self.titles(in: run.readDuringHold) == [Self.keptTitle, Self.addedTitle])
    }

    @Test("The cursor of a query that starts after the write is not the cursor before the write")
    func cursorAfterTheWriteIsNew() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory())
        #expect(try Self.cursor(in: run.readDuringHold) != run.cursorBeforeHold)
    }

    @Test("A subscription after the cursor of the held query gets the write that passed it, while a subscriber is live")
    func subscriptionAfterHeldCursorGetsTheWrite() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory(), holdingTheLog: true)
        let txn = try await SubscriptionTests.latestTxn(on: run.writer)
        let stream = try await ChangeCursorTests.subscribe(after: try Self.cursor(in: run.held), on: run.writer)
        let events = try await SubscriptionTests.events(1, of: stream, afterChangeAt: run.folder)
        #expect(try ChangeCursorTests.text("txn", of: events[0]) == txn)
        withExtendedLifetime(run.holder) {}
    }

    // MARK: - Held query: the cursor of the read in flight (the trim, card ^w7qcgdy)

    @Test("While a query is held, a subscription after its cursor gets the write that passed it, with no live subscriber")
    func heldQueryKeepsTheChangesAfterItsCursor() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory()) { writer, folder, cursorBeforeHold in
            let stream = try await ChangeCursorTests.subscribe(after: cursorBeforeHold, on: writer)
            return try await SubscriptionTests.events(1, of: stream, afterChangeAt: folder)
        }
        let txn = try await SubscriptionTests.latestTxn(on: run.writer)
        #expect(try ChangeCursorTests.text("txn", of: run.observedWhileHeld[0]) == txn)
    }

    @Test("After a held query ended, its cursor gives RESYNC_REQUIRED when no subscriber is live")
    func endedQueryHoldsNoChange() async throws {
        let run = try await Self.runHeldQuery(in: try TemporaryDirectory())
        let stream = try await ChangeCursorTests.subscribe(after: try Self.cursor(in: run.held), on: run.writer)
        try await ChangeCursorTests.expectReadAgain(endingWith: stream)
    }

    // MARK: - After the write

    @Test("A query that starts after a write call returned sees the write, with a newer cursor")
    func queryAfterWriteCallSeesIt() async throws {
        let (folder, host, writer) = try await Self.makeBoard(in: try TemporaryDirectory())
        let reader = try await Self.makeView(at: folder, on: host)
        let before = try await Self.run(Self.titlesAndCursor, on: reader)
        _ = try await Self.run(BoardFixture.addTask(titled: Self.addedTitle), on: writer)
        let after = try await Self.run(Self.titlesAndCursor, on: reader)
        #expect(try Self.titles(in: before) == [Self.keptTitle])
        #expect(try Self.titles(in: after) == [Self.keptTitle, Self.addedTitle])
        #expect(try Self.cursor(in: after) != Self.cursor(in: before))
    }

    // MARK: - Related boards

    @Test("A query that reads a related board does not wait for the gate of that board, and reads it as the log holds it")
    func relatedBoardReadHoldsNoGate() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let host = HostFixture.makeGitHost()
        let probe = HoldNextCallProbe()
        let lib = try await Self.makeView(at: repos.lib, on: host, reportingTo: probe)
        let app = try await Self.makeView(at: repos.app, on: host)
        let first = try await Self.run(BoardFixture.addTask(titled: Self.keptTitle), on: lib)
        try #require(try BoardFixture.codes(of: first).isEmpty, "\(first)")
        probe.arm()
        let held = TestTeardown.track(
            Task { try await Self.run(BoardFixture.addTask(titled: Self.heldTitle), on: lib) })
        await probe.start.waitForArrival()
        TestTeardown.atEnd { probe.start.release() }

        let response = try await Self.requireRun(
            #"{ board(id: "\#(repos.lib.path)") { tasks { items { title } } } }"#, on: app,
            waitingFor: "the query of a related board, while a mutation holds the gate of that board")
        #expect(try Self.titles(in: response) == [Self.keptTitle])
        probe.start.release()
        _ = try await HostTasksTests.requireValue(of: held, waitingFor: "the held mutation, after its release")
    }

    // MARK: - A query that writes

    @Test("A query document whose field writes runs again inside the gate, and the write is committed")
    func queryThatWritesCommitsInTheGate() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(
            at: directory.url, extendingSchemaWith: SneakyWrite.extend(retitling: task))
        let response = try await Self.run("{ sneak }", on: graph)
        #expect(try BoardFixture.codes(of: response).isEmpty, "\(response)")
        #expect(try await BoardFixture.titles(on: graph) == [SneakyWrite.title])
    }
}

// MARK: - Test fields and probes

/// The test field `hold` of the root query type: it records its arrival, and then waits until the test releases
/// ``released``. A query that selects it is held in the middle of its run, after the engine read the board.
final class QueryHold: Sendable {
    /// Records each arrival of a held field.
    let arrived = TestGate(named: "the arrival of a held query field")

    /// Holds each field until the test releases it. The release is permanent.
    let released = TestGate(named: "the release of a held query field")

    /// The text that the field gives.
    static let answer = "held"

    /// The step that adds the field to the public schema.
    var extend: SchemaExtension {
        { builder in
            builder.addQuery {
                Field("hold", at: { (_: KanbanResolver) in
                    { (_: KanbanContext, _: NoArguments) async throws -> String in
                        self.arrived.recordArrival()
                        try await self.released.waitUntilReleased()
                        return Self.answer
                    }
                })
            }
        }
    }
}

/// Holds the next call of a view at its start, inside the serial gate of its board, after ``arm()``. Each other call
/// goes on.
final class HoldNextCallProbe: KanbanCallObserver {
    /// The gate of the held call. The release is permanent.
    let start = TestGate(named: "the start of the held call")

    /// `true` from ``arm()`` until the next call starts.
    private let isArmed = Mutex(false)

    /// Makes the next call that starts wait at ``start``.
    func arm() {
        isArmed.withLock { armed in armed = true }
    }

    /// Records the arrival of the armed call at ``start``, and waits until the test releases it. A cancel of the task
    /// of the call ends the hold.
    func callDidStart() async {
        let holds = isArmed.withLock { armed in
            defer { armed = false }
            return armed
        }
        guard holds else {
            return
        }
        start.recordArrival()
        try? await start.waitUntilReleased()
    }

    /// Does nothing.
    func callDidFinish() {}
}

/// The test field `sneak` of the root query type: a field of a query that writes, which no field of the schema does.
/// The engine must not drop the write of such a field.
enum SneakyWrite {
    /// The title that the field gives to the task.
    static let title = KanbanGraphTests.laterTitle

    /// Makes the step that adds the field to the public schema.
    ///
    /// - Parameter task: The ULID of the task that the field retitles.
    /// - Returns: The step.
    static func extend(retitling task: ULID) -> SchemaExtension {
        { builder in
            builder.addQuery {
                Field("sneak", at: { (_: KanbanResolver) in
                    { (context: KanbanContext, _: NoArguments) async throws -> String in
                        let patch = try ReplayTests.titlePatch(setting: title, of: .task(task))
                        let time = context.clock()
                        try await context.store.runField(as: nil) { work throws(EventError) in
                            try work.apply(patch, at: time)
                        }
                        return title
                    }
                })
            }
        }
    }
}
