import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests `emptyTrash` (step T2 of the Trash, decision of the user, 2026-12-07): it removes the nodes in the Trash of one
/// board for good. It appends one `purged` record to the board log, and then removes the log file of each purged node.
///
/// Each test uses the fixture logs of ``KanbanGraphTests``: the board, the column `todo`, and one task in `todo`.
@Suite("Empty Trash: emptyTrash removes the nodes in the Trash for good", .watcherBudget)
struct EmptyTrashTests {
    /// The selection of the answer of `emptyTrash`.
    static let payloadSelection = "{ count ids }"

    /// The field of `emptyTrash` with no input.
    static let emptyTrashField = "emptyTrash \(payloadSelection)"

    /// The slug of the column that a test adds and moves to the Trash.
    private static let columnSlug = "qa"

    /// The slug of the tag that a test adds and moves to the Trash.
    private static let tagSlug = "bug"

    /// The slug of the actor that a test adds and moves to the Trash.
    private static let actorSlug = "alice"

    // MARK: - Helpers

    /// Makes a field of `emptyTrash` that names some nodes in its list field.
    ///
    /// - Parameters:
    ///   - refs: The refs of the nodes, as the call writes them.
    ///   - key: The name of the list field as the call writes it. The default is the canonical `ids`.
    /// - Returns: The field.
    static func emptyTrashField(naming refs: [String], key: String = "ids") -> String {
        let list = refs.map { ref in #""\#(ref)""# }.joined(separator: ", ")
        return "emptyTrash(input: { \(key): [\(list)] }) \(payloadSelection)"
    }

    /// Gives the full URI of a node of the fixture board.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The URI text.
    static func uri(of ref: LocalRef) -> String {
        NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: ref).description
    }

    /// Gives the local ref of a node from the full URI that a response gives.
    ///
    /// - Parameter text: The URI text.
    /// - Returns: The local ref.
    static func ref(ofURI text: String) throws -> LocalRef {
        try NodeURI(parsing: text).ref
    }

    /// Tells if the log file of a node is on the disk.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the node.
    ///   - directory: The temporary repo directory.
    /// - Returns: `true` when the file is there.
    static func hasLogFile(of ref: LocalRef, in directory: TemporaryDirectory) -> Bool {
        FileManager.default.fileExists(atPath: EventLog(repositoryAt: directory.url).fileURL(for: ref).path)
    }

    /// Makes the fixture engine, and moves the fixture task to the Trash.
    ///
    /// - Parameter directory: The temporary repo directory.
    /// - Returns: The engine and the fixture task.
    static func trashedFixture(in directory: TemporaryDirectory) async throws -> (graph: KanbanGraph, task: ULID) {
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        return fixture
    }

    /// Adds one task to a board, and gives its local ref.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The local ref of the new task.
    static func addTask(on graph: KanbanGraph) async throws -> LocalRef {
        try ref(ofURI: try await CrossRepoFixture.addTask(with: "", on: graph))
    }

    /// Adds a comment to a task, and gives its local ref.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - graph: The engine.
    /// - Returns: The local ref of the comment.
    static func addComment(to task: ULID, on graph: KanbanGraph) async throws -> LocalRef {
        let field = CommentTests.addComment(to: AddUpdateTaskTests.sigilRef(of: task))
        let response = try await CommentTests.run(field, on: graph)
        return try ref(ofURI: try #require(KanbanGraphTests.object(named: "addComment", in: response)["id"] as? String))
    }

    /// Runs one setup document, then `emptyTrash` with no input, on the fixture engine.
    ///
    /// - Parameters:
    ///   - setup: The setup mutation document.
    ///   - directory: The temporary repo directory.
    /// - Returns: The response of `emptyTrash`.
    static func emptyTrash(after setup: String, in directory: TemporaryDirectory) async throws -> String {
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        _ = try await KanbanGraphTests.execute(setup, on: graph)
        return try await CommentTests.run(emptyTrashField, on: graph)
    }

    // MARK: - The answer

    @Test("emptyTrash with no input gives the count and the id of each node that it removed")
    func noInputGivesCountAndIDs() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let response = try await KanbanGraphTests.runWithoutTransaction(Self.emptyTrashField, on: fixture.graph)
        let id = Self.uri(of: .task(fixture.task))
        #expect(response == #"{"data":{"emptyTrash":{"count":1,"ids":["\#(id)"]}}}"#)
    }

    @Test("emptyTrash with nothing in the Trash gives the count 0 and writes nothing")
    func emptyTrashWithNothingWritesNothing() async throws {
        let response = try await ColumnActorTests.respondWritingNothing(
            to: AddUpdateTaskTests.mutation(of: Self.emptyTrashField), in: try TemporaryDirectory())
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"emptyTrash":{"count":0,"ids":[]}}}"#)
    }

    // MARK: - The disk

    @Test("emptyTrash appends one purged record with the ref of each removed node to the board log")
    func appendsPurgedRecord() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let record = try PatchInput(node: .board, add: [PropertyName.purged: [.local(.task(fixture.task))]])
        #expect(try ColumnActorTests.patches(of: .board, in: directory).contains(record))
    }

    @Test("emptyTrash removes the log file of each task that it removes")
    func removesTaskLogFile() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        #expect(!Self.hasLogFile(of: .task(fixture.task), in: directory))
    }

    @Test("emptyTrash removes the log file of each comment of a task that it removes")
    func removesCommentsOfPurgedTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let comment = try await Self.addComment(to: fixture.task, on: fixture.graph)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        #expect(!Self.hasLogFile(of: comment, in: directory))
    }

    @Test("emptyTrash removes a comment in the Trash of a live task")
    func removesTrashedCommentOfLiveTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let comment = try await Self.addComment(to: fixture.task, on: fixture.graph)
        _ = try await CommentTests.run(
            CommentTests.nodeField("trashComment", naming: Self.uri(of: comment)), on: fixture.graph)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        #expect(!Self.hasLogFile(of: comment, in: directory))
    }

    @Test(
        "emptyTrash removes a column and a tag in the Trash that nothing references",
        arguments: [
            (
                "\(ColumnActorTests.addColumnField(named: columnSlug)) trashColumn(input: { id: \"\(columnSlug)\" }) { id }",
                LocalRef.column(slug: columnSlug)
            ),
            (
                "addTag(input: { name: \"\(tagSlug)\" }) { id } trashTag(input: { id: \"\(tagSlug)\" }) { id }",
                LocalRef.tag(slug: tagSlug)
            ),
        ]
    )
    func removesUnreferencedColumnAndTag(setup: String, ref: LocalRef) async throws {
        let directory = try TemporaryDirectory()
        _ = try await Self.emptyTrash(after: AddUpdateTaskTests.mutation(of: setup), in: directory)
        #expect(!Self.hasLogFile(of: ref, in: directory))
    }

    @Test("emptyTrash keeps a tag in the Trash that a live task still has")
    func keepsReferencedTag() async throws {
        let directory = try TemporaryDirectory()
        let task = AddUpdateTaskTests.sigilRef(of: try AddUpdateTaskTests.fixtureTask())
        let setup = AddUpdateTaskTests.mutation(
            of: #"tagTask(input: { id: "\#(task)", tags: ["\#(Self.tagSlug)"] }) { id }"#,
            #"trashTag(input: { id: "\#(Self.tagSlug)" }) { id }"#)
        _ = try await Self.emptyTrash(after: setup, in: directory)
        #expect(Self.hasLogFile(of: .tag(slug: Self.tagSlug), in: directory))
    }

    @Test("emptyTrash never removes an actor, also an actor in the Trash")
    func keepsTrashedActor() async throws {
        let directory = try TemporaryDirectory()
        let setup = AddUpdateTaskTests.mutation(
            of: #"addActor(input: { name: "\#(Self.actorSlug)" }) { id }"#,
            #"trashActor(input: { id: "\#(Self.actorSlug)" }) { id }"#)
        let response = try await Self.emptyTrash(after: setup, in: directory)
        #expect(Self.hasLogFile(of: .actor(slug: Self.actorSlug), in: directory), "\(response)")
    }

    // MARK: - The list of ids

    @Test("emptyTrash with ids removes only the tasks that the list names")
    func idsRemoveOnlyNamedTasks() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let other = try await Self.addTask(on: fixture.graph)
        let refs = [AddUpdateTaskTests.sigilRef(of: fixture.task), Self.uri(of: other)]
        let list = refs.map { ref in #""\#(ref)""# }.joined(separator: ", ")
        _ = try await CommentTests.run("trashTasks(input: { ids: [\(list)] }) { id }", on: fixture.graph)
        _ = try await CommentTests.run(Self.emptyTrashField(naming: [refs[0]]), on: fixture.graph)
        #expect(Self.hasLogFile(of: other, in: directory))
    }

    @Test("emptyTrash with the id of a live task gives NOT_IN_TRASH and writes nothing")
    func liveTaskGivesNotInTrash() async throws {
        let task = AddUpdateTaskTests.sigilRef(of: try AddUpdateTaskTests.fixtureTask())
        let error = try await CommentTests.failure(of: Self.emptyTrashField(naming: [task]), in: TemporaryDirectory())
        #expect(error == .notInTrash(references: [task]))
    }

    @Test("emptyTrash with a task in the Trash and a live task writes nothing")
    func trashedAndLiveTasksWriteNothing() async throws {
        let task = AddUpdateTaskTests.sigilRef(of: try AddUpdateTaskTests.fixtureTask())
        let setup = AddUpdateTaskTests.mutation(
            of: CommentTests.nodeField("trashTask", naming: task), AddUpdateTaskTests.addTask(with: ""))
        var live = ""
        let error = try await ColumnActorTests.failure(after: setup, in: TemporaryDirectory()) { setupResponse in
            live = try #require(KanbanGraphTests.object(named: "addTask", in: setupResponse)["id"] as? String)
            return AddUpdateTaskTests.mutation(of: Self.emptyTrashField(naming: [task, live]))
        }
        #expect(error == .notInTrash(references: [live]))
    }

    @Test("id is an alias of ids in the input of emptyTrash")
    func idReachesIds() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let field = Self.emptyTrashField(naming: [AddUpdateTaskTests.sigilRef(of: fixture.task)], key: "id")
        let response = try await CommentTests.run(field, on: fixture.graph)
        #expect(response.contains(#"{"from":"id","path":["emptyTrash","input","id"],"to":"ids"}"#), "\(response)")
    }

    @Test("emptyTrash with the key of the board in board empties the Trash of that board")
    func boardFieldNamesBoard() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let field = #"emptyTrash(input: { board: "\#(KanbanGraphTests.boardKey)" }) \#(Self.payloadSelection)"#
        _ = try await CommentTests.run(field, on: fixture.graph)
        #expect(!Self.hasLogFile(of: .task(fixture.task), in: directory))
    }

    // MARK: - The load

    @Test("A new engine of the board after emptyTrash has no purged task")
    func newEngineHasNoPurgedTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        await fixture.graph.close()
        let response = try await KanbanGraphTests.response(
            to: #"{ board { tasks(filter: "is:trashed") { items { id } } } }"#, inRepoAt: directory.url)
        #expect(try AddUpdateTaskTests.taskULIDs(in: response).isEmpty, "\(response)")
    }

    @Test("A log file of a purged task that comes back, for example by a merge, is read as purged")
    func purgedWinsOverReturnedFile() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let file = EventLog(repositoryAt: directory.url).fileURL(for: .task(fixture.task))
        let bytes = try Data(contentsOf: file)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        await fixture.graph.close()
        try bytes.write(to: file)
        let response = try await KanbanGraphTests.response(
            to: #"{ board { tasks(filter: "is:trashed") { items { id } } } }"#, inRepoAt: directory.url)
        #expect(try AddUpdateTaskTests.taskULIDs(in: response).isEmpty, "\(response)")
    }

    @Test("A transaction that wrote a purged task and a live task still applies to the live task after a load")
    func transactionWithPurgedFileStaysComplete() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let other = try await Self.addTask(on: fixture.graph)
        let refs = [AddUpdateTaskTests.sigilRef(of: fixture.task), Self.uri(of: other)]
        let list = refs.map { ref in #""\#(ref)""# }.joined(separator: ", ")
        _ = try await CommentTests.run(#"moveTasks(input: { id: [\#(list)], column: "done" }) { id }"#, on: fixture.graph)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        await fixture.graph.close()
        let response = try await KanbanGraphTests.response(
            to: #"{ board { tasks(filter: "column:done") { items { id } } } }"#, inRepoAt: directory.url)
        #expect(try AddUpdateTaskTests.taskULIDs(in: response).map(LocalRef.task) == [other], "\(response)")
    }

    // MARK: - The feed

    @Test("The change of emptyTrash in the history gives the id of each removed node in removed, with the actor")
    func historyGivesRemovedIDs() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let response = try await KanbanGraphTests.execute(
            "{ board { history(first: 1) { items { ops removed actor { name } } } } }", on: fixture.graph)
        let item = #"{"actor":{"name":"\#(KanbanGraphTests.actorName)"},"ops":["emptyTrash"],"removed":["\#(Self.uri(of: .task(fixture.task)))"]}"#
        #expect(response == #"{"data":{"board":{"history":{"items":[\#(item)]}}}}"#)
    }

    @Test("A subscriber of the changes gets the id of each node that emptyTrash removed in removed")
    func subscriptionGivesRemovedIDs() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let stream = try await SubscriptionTests.subscribe("subscription { changes { ops removed } }", on: fixture.graph)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let event = #"{"data":{"changes":{"ops":["emptyTrash"],"removed":["\#(Self.uri(of: .task(fixture.task)))"]}}}"#
        let events = try await SubscriptionTests.events(SubscriptionTests.oneEvent, of: stream, afterChangeAt: directory.url)
        #expect(events == [event])
        await fixture.graph.close()
    }

    // MARK: - Undo

    @Test("undoChange of the transaction of emptyTrash gives NOTHING_TO_UNDO: emptyTrash cannot be undone")
    func undoOfEmptyTrashIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let txn = try await SubscriptionTests.latestTxn(on: fixture.graph)
        let response = try await CommentTests.run(#"undoChange(input: { txn: "\#(txn)" }) { txn }"#, on: fixture.graph)
        #expect(try ViewerReachTests.errorCodes(of: response) == ["NOTHING_TO_UNDO"], "\(response)")
    }

    @Test("undoChange with no txn after emptyTrash does not reverse a transaction before it")
    func undoStopsAtEmptyTrash() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let response = try await CommentTests.run("undoChange(input: {}) { txn }", on: fixture.graph)
        #expect(try ViewerReachTests.errorCodes(of: response) == ["NOTHING_TO_UNDO"], "\(response)")
    }
}
