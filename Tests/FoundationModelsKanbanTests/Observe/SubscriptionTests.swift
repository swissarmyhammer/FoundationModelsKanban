import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the change feed of the engine: `Subscription.changes` and `KanbanGraph.subscribe` (plan.md §6.7, §12 item
/// 17).
///
/// Each test reads the events of a subscription until the events that it expects come. A test that must show that a
/// change sends only one event makes a second change, and expects the event of the second change next. Each read of
/// the expected events has the time limit of ``FolderEventWait``. Each test closes each engine that it makes.
@Suite("Subscriptions: the change feed", .watcherBudget)
struct SubscriptionTests {
    /// The number of events that a test reads when it expects the event of one change.
    static let oneEvent = 1

    /// The number of events that a test reads when it expects the events of two changes.
    static let twoEvents = 2

    /// The number of lines of the log file of the task before the line of the branch in the merged file: the line of
    /// the fixture.
    private static let linesBeforeBranchLine = 1

    /// The selection of each event of the tests: the transaction, the operations, and the id and the kind of each
    /// update.
    static let selection = "{ txn ops updates { id kind } }"

    /// The arguments of a subscription to the task updates only. A mutation also writes the session actor, and this
    /// filter leaves out that update.
    static let taskArguments = #"(filter: "type:task")"#

    /// The query of the newest transaction of the current board.
    static let latestTxnQuery = "{ board { history(first: 1) { items { txn } } } }"

    /// The name of the public mutation of a title change.
    static let updateTask = "updateTask"

    /// One filter of a subscription to the fixture board, whether the test adds an other task before the title change
    /// of the fixture task, and what the case proves. For each case, the expected outcome is the same: the next event
    /// of the subscription is the event of the title change of the fixture task.
    struct TitleFilterCase: Sendable, CustomTestStringConvertible {
        /// Gives the filter text from the ULID of the fixture task.
        let filter: @Sendable (ULID) -> String

        /// `true` when the test adds an other task before the title change. The filter must leave out the change of
        /// that task.
        let addsOtherTaskFirst: Bool

        /// What the case proves.
        let proves: String

        /// The name of the case in the test output.
        var testDescription: String {
            proves
        }
    }

    /// The cases of ``filteredSubscriptionSendsTitleChange(filterCase:)``.
    static let titleFilterCases = [
        TitleFilterCase(
            filter: { task in AddUpdateTaskTests.sigilRef(of: task) },
            addsOtherTaskFirst: true,
            proves: "A change with no update that matches the ^id filter is not sent"
        ),
        TitleFilterCase(
            // The first mutation adds the session actor, so the `totalActors` of the board summary changes, and the
            // board also has an update. The filter leaves out the actor and the board.
            filter: { _ in "!type:actor && !type:board" },
            addsOtherTaskFirst: false,
            proves: "A subscription with a filter that does not name DONE sends the change of a done task"
        ),
    ]

    // MARK: - Helpers

    /// Makes a subscription document with ``selection``.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the `changes` field, for example `(filter: "type:task")`, or `""` for none.
    ///   - selection: The selection of each event. The default is ``selection``.
    /// - Returns: The document.
    static func subscription(_ arguments: String, selecting selection: String = selection) -> String {
        "subscription { changes\(arguments) \(selection) }"
    }

    /// Subscribes to a document with no variables and no operation name.
    ///
    /// - Parameters:
    ///   - document: The subscription document.
    ///   - graph: The engine.
    /// - Returns: The stream of the responses, one for each event.
    static func subscribe(
        _ document: String,
        on graph: KanbanGraph
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await graph.subscribe(query: document, variables: [:], operationName: nil)
    }

    /// Reads the next events of a stream. The read waits until the events come, or until the stream ends. The read
    /// has the time limit of ``FolderEventWait``.
    ///
    /// - Parameters:
    ///   - count: The number of events to read.
    ///   - stream: The stream of a subscription.
    ///   - path: The file or folder of the change that sends the events. For a change in this process, it is the
    ///     folder of the board of the engine. The failure message at the time limit names it.
    /// - Returns: The events, in the order of the stream. The list is shorter when the stream ends first.
    /// - Throws: ``FolderEventTimeout`` when the events do not come before the time limit, or the error of the stream.
    static func events(
        _ count: Int,
        of stream: AsyncThrowingStream<String, Error>,
        afterChangeAt path: URL
    ) async throws -> [String] {
        try await FolderEventWait.value(waitingFor: "\(count) events of the change feed", at: path.path) {
            try await stream.prefix(count).reduce(into: [String]()) { events, event in events.append(event) }
        }
    }

    /// Reads each event of a stream. The read waits until the stream ends, at most the time limit of
    /// ``FolderEventWait``.
    ///
    /// - Parameter stream: The stream of a subscription.
    /// - Returns: The events, in the order of the stream.
    /// - Throws: ``FolderEventTimeout`` when the stream does not end before the time limit, or the error of the
    ///   stream.
    static func allEvents(of stream: AsyncThrowingStream<String, Error>) async throws -> [String] {
        try await FolderEventWait.withinTimeLimit(
            waitingFor: "the end of a subscription stream", at: "the subscription"
        ) {
            try await stream.reduce(into: [String]()) { events, event in events.append(event) }
        }
    }

    /// Reads the first event of a stream. The read waits until the event comes, at most the time limit of
    /// ``FolderEventWait``.
    ///
    /// - Parameter stream: The stream of a subscription.
    /// - Returns: The first event, or `nil` when the stream ends with no event.
    /// - Throws: ``FolderEventTimeout`` when no event comes before the time limit, or the error of the stream.
    static func firstEvent(of stream: AsyncThrowingStream<String, Error>) async throws -> String? {
        try await FolderEventWait.withinTimeLimit(
            waitingFor: "the first event of a subscription stream", at: "the subscription"
        ) {
            try await stream.first { _ in true }
        }
    }

    /// Reads each event of a subscription that cannot start, and gives the code of the first error of its first
    /// event.
    ///
    /// - Parameter stream: The stream of the subscription.
    /// - Returns: The number of events before the stream ends, and the `extensions.code` of the first error of the
    ///   first event.
    /// - Throws: An error when the stream has no event, or when the first event has no error with `extensions`.
    static func errorCode(
        of stream: AsyncThrowingStream<String, Error>
    ) async throws -> (eventCount: Int, code: String?) {
        let events = try await allEvents(of: stream)
        let errors = try NameRewriteTests.errors(of: try #require(events.first))
        let extensions = try #require(errors.first?["extensions"] as? [String: Any])
        return (events.count, extensions["code"] as? String)
    }

    /// Gives the response of one event with ``selection``.
    ///
    /// - Parameters:
    ///   - txn: The transaction ULID text.
    ///   - operation: The one public mutation of the transaction.
    ///   - updates: The JSON objects of the updates, in order.
    /// - Returns: The response JSON text, with sorted keys.
    static func event(txn: String, operation: String, updates: [String]) -> String {
        let updateList = updates.joined(separator: ",")
        return #"{"data":{"changes":{"ops":["\#(operation)"],"txn":"\#(txn)","updates":[\#(updateList)]}}}"#
    }

    /// Gives the JSON object of one update of a node with ``selection``.
    ///
    /// - Parameters:
    ///   - node: The full URI of the node.
    ///   - kind: The kind of the update.
    /// - Returns: The JSON object, with sorted keys.
    static func update(ofNode node: String, kind: UpdateKind) -> String {
        #"{"id":"\#(node)","kind":"\#(kind.rawValue)"}"#
    }

    /// Gives the full URI of a task of the fixture board.
    ///
    /// - Parameter task: The ULID of the task.
    /// - Returns: The URI text.
    static func id(of task: ULID) -> String {
        NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
    }

    /// Gives the response of the event of a title change of the fixture task.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - txn: The transaction ULID text.
    ///   - operation: The one public mutation of the transaction.
    /// - Returns: The response JSON text.
    static func titleEvent(of task: ULID, txn: String, operation: String) -> String {
        patchEvent(of: task, kind: .updated, txn: txn, operation: operation)
    }

    /// Gives the response of an event with one update of a task from a patch line.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - kind: The kind of the update.
    ///   - txn: The transaction ULID text.
    ///   - operation: The one public mutation of the transaction.
    /// - Returns: The response JSON text.
    private static func patchEvent(of task: ULID, kind: UpdateKind, txn: String, operation: String) -> String {
        event(txn: txn, operation: operation, updates: [update(ofNode: id(of: task), kind: kind)])
    }

    /// Gives the newest transaction of the current board.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The transaction ULID text.
    /// - Throws: An error when the response has no transaction.
    static func latestTxn(on graph: KanbanGraph) async throws -> String {
        let response = try await KanbanGraphTests.execute(latestTxnQuery, on: graph)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["history"] as? [String: Any], "\(response)")
        let history = try #require(page["items"] as? [[String: Any]], "\(response)")
        return try #require(history.first?["txn"] as? String, "\(response)")
    }

    /// Changes the title of a task with an `updateTask` call, and gives the event that the call sends.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - title: The new title.
    ///   - graph: The engine.
    /// - Returns: The response JSON text of the event, with the transaction of the call.
    static func changeTitle(of task: ULID, to title: String, on graph: KanbanGraph) async throws -> String {
        let field = UndoTests.titleField(title, of: task)
        return try await runMutation(field, operation: updateTask, of: task, kind: .updated, on: graph)
    }

    /// Deletes a task with a `deleteTask` call, and gives the event that the call sends.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - graph: The engine.
    /// - Returns: The response JSON text of the event, with the transaction of the call.
    static func deleteTask(_ task: ULID, on graph: KanbanGraph) async throws -> String {
        let field = TaskOperationTests.taskField(MutationName.trashTask, of: task)
        return try await runMutation(field, operation: MutationName.trashTask, of: task, kind: .trashed, on: graph)
    }

    /// Runs one mutation field that changes one task, and gives the event that the call sends.
    ///
    /// - Parameters:
    ///   - field: The mutation field.
    ///   - operation: The public mutation of the field.
    ///   - task: The ULID of the task that the mutation changes.
    ///   - kind: The kind of the update of the task.
    ///   - graph: The engine.
    /// - Returns: The response JSON text of the event, with the transaction of the call.
    private static func runMutation(
        _ field: String,
        operation: String,
        of task: ULID,
        kind: UpdateKind,
        on graph: KanbanGraph
    ) async throws -> String {
        _ = try await CommentTests.run(field, on: graph)
        return patchEvent(of: task, kind: kind, txn: try await latestTxn(on: graph), operation: operation)
    }

    /// Gives the transaction ULID of the next event that ``KanbanGraphTests/append(_:mintingFrom:to:)`` writes with a
    /// ULID source. The append mints the event id first, and then the transaction ULID.
    ///
    /// - Parameter ids: The ULID source of the append.
    /// - Returns: The transaction ULID text.
    static func nextTxn(of ids: FixedULIDSource) -> String {
        var probe = ids
        _ = probe.makeULID()
        return probe.makeULID().ulidString
    }

    /// Makes the patch that moves a task to the `done` column, the last column of a new board.
    ///
    /// - Parameter task: The local ref of the task.
    /// - Returns: The patch.
    /// - Throws: An error when the list of the columns of a new board is empty.
    static func donePatch(of task: LocalRef) throws -> PatchInput {
        let done = try #require(DefaultColumn.all.last).slug
        return try ReplayTests.movePatch(of: task, to: .column(slug: done))
    }

    /// Writes the move of a task to the `done` column of a board, as a different process writes it.
    ///
    /// - Parameters:
    ///   - task: The full URI of the task.
    ///   - ids: The ULID source of the event id and the transaction id.
    ///   - log: The event log of the board of the task.
    /// - Throws: An error when the URI holds no ULID, or when the append fails.
    static func writeDoneMove(of task: String, mintingFrom ids: inout FixedULIDSource, in log: EventLog) throws {
        let patch = try donePatch(of: .task(AddUpdateTaskTests.firstTask(in: task)))
        try KanbanGraphTests.append(patch, mintingFrom: &ids, to: log)
    }

    // MARK: - Changes from this process

    @Test("A commit in this process sends one Change to a matching subscriber")
    func commitSendsOneChange() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(Self.taskArguments), on: graph)
        let first = try await Self.changeTitle(of: task, to: KanbanGraphTests.laterTitle, on: graph)
        let second = try await Self.changeTitle(of: task, to: KanbanGraphTests.taskTitle, on: graph)
        #expect(try await Self.events(Self.twoEvents, of: stream, afterChangeAt: directory.url) == [first, second])
        await graph.close()
    }

    @Test(
        "The next event of a filtered subscription is the title change of the fixture task",
        arguments: titleFilterCases
    )
    func filteredSubscriptionSendsTitleChange(filterCase: TitleFilterCase) async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let arguments = #"(filter: "\#(filterCase.filter(task))")"#
        let stream = try await Self.subscribe(Self.subscription(arguments), on: graph)
        if filterCase.addsOtherTaskFirst {
            _ = try await CrossRepoFixture.addTask(with: "", on: graph)
        }
        let expected = try await Self.changeTitle(of: task, to: KanbanGraphTests.laterTitle, on: graph)
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: directory.url) == [expected])
        await graph.close()
    }

    @Test("A subscription with a blank filter sends the same change as a subscription with no filter")
    func blankFilterSubscriptionIsNoFilter() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let blank = try await Self.subscribe(Self.subscription(#"(filter: " ")"#), on: graph)
        let plain = try await Self.subscribe(Self.subscription(""), on: graph)
        _ = try await Self.changeTitle(of: task, to: KanbanGraphTests.laterTitle, on: graph)
        let blankEvents = try await Self.events(Self.oneEvent, of: blank, afterChangeAt: directory.url)
        let plainEvents = try await Self.events(Self.oneEvent, of: plain, afterChangeAt: directory.url)
        #expect(blankEvents == plainEvents)
        #expect(!blankEvents.isEmpty)
        await graph.close()
    }

    @Test("An is:trashed subscription sends the change of a deleteTask, and not the change of an restoreTask")
    func deletedFilterLeavesOutUndelete() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(HistoryTests.deletedFilterArguments), on: graph)
        let firstDelete = try await Self.deleteTask(task, on: graph)
        _ = try await CommentTests.run(TaskOperationTests.taskField(MutationName.restoreTask, of: task), on: graph)
        let secondDelete = try await Self.deleteTask(task, on: graph)
        let events = try await Self.events(Self.twoEvents, of: stream, afterChangeAt: directory.url)
        #expect(events == [firstDelete, secondDelete])
        await graph.close()
    }

    // MARK: - Changes from other processes

    @Test("A log line that a different process appends sends one Change")
    func appendedLineSendsOneChange() async throws {
        let directory = try TemporaryDirectory()
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(Self.taskArguments), on: graph)
        let lineTxn = Self.nextTxn(of: ids)
        let log = EventLog(repositoryAt: directory.url)
        try BoardWatcherTests.writeLaterTitle(to: task, mintingFrom: &ids, in: log)
        let lineEvent = Self.titleEvent(of: task, txn: lineTxn, operation: KanbanGraphTests.fixtureOperation)
        let file = log.fileURL(for: .task(task))
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: file) == [lineEvent])
        let laterEvent = try await Self.changeTitle(of: task, to: KanbanGraphTests.taskTitle, on: graph)
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: directory.url) == [laterEvent])
        await graph.close()
    }

    @Test("A union merge that rewrites a log file sends only the new transactions")
    func rewrittenFileSendsOnlyNewTransactions() async throws {
        let directory = try TemporaryDirectory()
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(Self.taskArguments), on: graph)
        let ownEvent = try await Self.changeTitle(of: task, to: KanbanGraphTests.laterTitle, on: graph)
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: directory.url) == [ownEvent])
        let branch = try TemporaryDirectory()
        let branchTxn = Self.nextTxn(of: ids)
        try BoardWatcherTests.writeLaterTitle(to: task, mintingFrom: &ids, in: EventLog(repositoryAt: branch.url))
        let file = EventLog(repositoryAt: directory.url).fileURL(for: .task(task))
        let branchFile = EventLog(repositoryAt: branch.url).fileURL(for: .task(task))
        let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
        let branchLine = try String(contentsOf: branchFile, encoding: .utf8).split(separator: "\n")
        let mergedLines = lines.prefix(Self.linesBeforeBranchLine) + branchLine
            + lines.dropFirst(Self.linesBeforeBranchLine)
        let merged = mergedLines.map { line in "\(line)\n" }.joined()
        try merged.write(to: file, atomically: true, encoding: .utf8)
        let branchEvent = Self.titleEvent(of: task, txn: branchTxn, operation: KanbanGraphTests.fixtureOperation)
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: file) == [branchEvent])
        let laterEvent = try await Self.changeTitle(of: task, to: KanbanGraphTests.taskTitle, on: graph)
        #expect(try await Self.events(Self.oneEvent, of: stream, afterChangeAt: directory.url) == [laterEvent])
        await graph.close()
    }

    @Test("Two transactions that a different process writes give each Change only its own updates")
    func outsideTransactionsSendNoUpdateTwoTimes() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        _ = try await CommentTests.run(AddUpdateTaskTests.doneColumn, on: graph)
        let target = try await CrossRepoFixture.addTask(with: "", on: graph)
        let dependent = try await CrossRepoFixture.addTask(dependingOn: target, on: graph)
        let stream = try await Self.subscribe(Self.subscription(""), on: graph)
        let log = EventLog(repositoryAt: directory.url)
        var ids = GitGraphFixture.secondEngineIDs
        let titleTxn = Self.nextTxn(of: ids)
        try BoardWatcherTests.writeLaterTitle(to: task, mintingFrom: &ids, in: log)
        let doneTxn = Self.nextTxn(of: ids)
        try Self.writeDoneMove(of: target, mintingFrom: &ids, in: log)
        let doneUpdates = [target, ColumnActorTests.id(of: .board), dependent].map { node in
            Self.update(ofNode: node, kind: .updated)
        }
        let expected = [
            Self.titleEvent(of: task, txn: titleTxn, operation: KanbanGraphTests.fixtureOperation),
            Self.event(txn: doneTxn, operation: KanbanGraphTests.fixtureOperation, updates: doneUpdates),
        ]
        // FSEvents can give the two writes in one batch or in two batches, and two batches can come in either order.
        // Each Change has the same updates in each case, so the test compares the events and not their order.
        let events = try await Self.events(Self.twoEvents, of: stream, afterChangeAt: log.directory)
        #expect(events.sorted() == expected.sorted())
        await graph.close()
    }

    // MARK: - Related boards

    @Test("A task of a related board that becomes done sends a ready update to a subscriber on the dependent board")
    func doneTaskOfRelatedBoardSendsReadyUpdate() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let lib = try GitGraphFixture.makeGraph(at: repos.lib)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        await lib.close()
        let app = try GitGraphFixture.makeGraph(at: repos.app)
        let task = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        await app.close()
        let watcher = try GitGraphFixture.makeGraph(at: repos.app, mintingFrom: GitGraphFixture.secondEngineIDs)
        let fieldSelection = "{ txn ops updates { id kind fields { name before after } } }"
        let document = Self.subscription(Self.taskArguments, selecting: fieldSelection)
        let stream = try await Self.subscribe(document, on: watcher)
        var ids = GitGraphFixture.thirdEngineIDs
        let txn = Self.nextTxn(of: ids)
        let libLog = EventLog(repositoryAt: repos.lib)
        try Self.writeDoneMove(of: target, mintingFrom: &ids, in: libLog)
        let events = try await Self.events(Self.oneEvent, of: stream, afterChangeAt: libLog.directory)
        let event = try #require(events.first)
        #expect(event.contains(#""txn":"\#(txn)""#))
        #expect(event.contains(#""id":"\#(task)","kind":"\#(UpdateKind.updated.rawValue)""#))
        #expect(event.contains(#"{"after":true,"before":false,"name":"ready"}"#))
        await watcher.close()
    }

    // MARK: - Errors and close

    @Test("A subscription with a filter that does not parse gives one response with INVALID_QUERY, and ends")
    func invalidFilterGivesOneErrorAndEnds() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(#"(filter: "&&")"#), on: graph)
        let (eventCount, code) = try await Self.errorCode(of: stream)
        #expect(eventCount == Self.oneEvent)
        #expect(code == "INVALID_QUERY")
        await graph.close()
    }

    @Test("A subscription on a board with no repo directory gives one response with NOT_FOUND, and ends")
    func boardWithNoDirectoryGivesOneErrorAndEnds() async throws {
        let stream = try await PublicSchema().subscribe(
            to: Self.subscription(""),
            variables: [:],
            operationName: nil,
            nameHints: [:],
            formattedWith: .sortedKeys,
            context: GraphQLEngineTests.makeContext()
        )
        let (eventCount, code) = try await Self.errorCode(of: stream)
        #expect(eventCount == Self.oneEvent)
        #expect(code == "NOT_FOUND")
    }

    @Test("close() ends each subscription stream")
    func closeEndsStreams() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let stream = try await Self.subscribe(Self.subscription(""), on: graph)
        await graph.close()
        #expect(try await Self.allEvents(of: stream) == [])
    }
}
