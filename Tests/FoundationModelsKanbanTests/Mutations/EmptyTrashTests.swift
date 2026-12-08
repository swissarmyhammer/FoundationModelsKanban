import Foundation
import Synchronization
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

    /// The field of `emptyTrash` with an empty input: the whole Trash of the board.
    static let emptyTrashField = "emptyTrash(input: {}) \(payloadSelection)"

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
        "emptyTrash(input: { \(key): \(AddUpdateTaskTests.list(of: refs)) }) \(payloadSelection)"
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

    /// Runs one setup document, then `emptyTrash` with an empty input, on the fixture engine.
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

    @Test("emptyTrash with an empty input gives the count and the id of each node that it removed")
    func emptyInputGivesCountAndIDs() async throws {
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

    @Test("emptyTrash appends one purged record with the ref, the last event, and the transactions of each removed node")
    func appendsPurgedRecord() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let events = try BoardMutationTests.events(of: .task(fixture.task), inRepoAt: directory.url)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let node = try #require(PurgedNode(purging: events))
        let board = try BoardMutationTests.events(of: .board, inRepoAt: directory.url)
        #expect(PurgeRecord.nodes(in: board) == [.task(fixture.task): node])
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
        _ = try await CommentTests.run("trashTasks(input: { ids: \(AddUpdateTaskTests.list(of: refs)) }) { id }", on: fixture.graph)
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
        let move = #"moveTasks(input: { id: \#(AddUpdateTaskTests.list(of: refs)), column: "done" }) { id }"#
        _ = try await CommentTests.run(move, on: fixture.graph)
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

    // MARK: - Unknown, other-board, and repeated ids

    @Test("emptyTrash with an id that names no task gives NOT_FOUND and writes nothing")
    func unknownIDGivesNotFound() async throws {
        let unknown = "^zzzzzzz"
        let error = try await CommentTests.failure(of: Self.emptyTrashField(naming: [unknown]), in: TemporaryDirectory())
        #expect(error == .notFound(type: .task, reference: unknown))
    }

    @Test("emptyTrash with the id of a task of another board gives NOT_FOUND and writes nothing")
    func otherBoardIDGivesNotFound() async throws {
        let other = NodeURI(boardKey: CrossRepoReadTests.missingKey, ref: .task(ULID())).description
        let error = try await CommentTests.failure(of: Self.emptyTrashField(naming: [other]), in: TemporaryDirectory())
        #expect(error == .notFound(type: .task, reference: other))
    }

    @Test("emptyTrash with the same id two times removes the task one time")
    func repeatedIDRemovesOneTime() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let sigil = AddUpdateTaskTests.sigilRef(of: fixture.task)
        let field = Self.emptyTrashField(naming: [sigil, sigil])
        let response = try await KanbanGraphTests.runWithoutTransaction(field, on: fixture.graph)
        let id = Self.uri(of: .task(fixture.task))
        #expect(response == #"{"data":{"emptyTrash":{"count":1,"ids":["\#(id)"]}}}"#)
    }

    @Test("emptyTrash with the same id two times writes one node in the purged record")
    func repeatedIDWritesOneRecord() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let sigil = AddUpdateTaskTests.sigilRef(of: fixture.task)
        _ = try await CommentTests.run(Self.emptyTrashField(naming: [sigil, sigil]), on: fixture.graph)
        let board = try BoardMutationTests.events(of: .board, inRepoAt: directory.url)
        #expect(Array(PurgeRecord.nodes(in: board).keys) == [.task(fixture.task)])
    }

    // MARK: - A slug that a new node takes again

    /// The setups that add a column or a tag, and move it to the Trash, with the field that adds it again and its
    /// query.
    static let remadeNodes = [
        RemadeNode(
            setup: "\(ColumnActorTests.addColumnField(named: columnSlug)) trashColumn(input: { id: \"\(columnSlug)\" }) { id }",
            add: ColumnActorTests.addColumnField(named: columnSlug),
            query: #"{ board { column(id: "\#(columnSlug)") { trashedAt } } }"#,
            field: "column"
        ),
        RemadeNode(
            setup: "addTag(input: { name: \"\(tagSlug)\" }) { id } trashTag(input: { id: \"\(tagSlug)\" }) { id }",
            add: "addTag(input: { name: \"\(tagSlug)\" }) { id }",
            query: #"{ board { tag(id: "\#(tagSlug)") { trashedAt } } }"#,
            field: "tag"
        ),
    ]

    /// A column or a tag that a test purges and then adds again with the same slug.
    struct RemadeNode: Sendable, CustomTestStringConvertible {
        /// The setup that adds the node and moves it to the Trash.
        let setup: String

        /// The field that adds the node again.
        let add: String

        /// The query of the node on the board.
        let query: String

        /// The field of the board in the response of the query.
        let field: String

        /// The name of the case in the test output.
        var testDescription: String {
            field
        }
    }

    /// Reads whether a node of the board is live, on a new engine.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - directory: The temporary repo directory.
    /// - Returns: `true` when the board has the node and it is not in the Trash.
    static func isLiveOnNewEngine(_ node: RemadeNode, in directory: TemporaryDirectory) async throws -> Bool {
        let response = try await KanbanGraphTests.response(to: node.query, inRepoAt: directory.url)
        let object = try #require(KanbanGraphTests.object(named: "board", in: response)[node.field] as? [String: Any])
        return object["trashedAt"] is NSNull
    }

    @Test("A column or a tag that a new call adds again after emptyTrash is live after a load", arguments: remadeNodes)
    func remadeNodeIsLive(node: RemadeNode) async throws {
        let directory = try TemporaryDirectory()
        _ = try await Self.emptyTrash(after: AddUpdateTaskTests.mutation(of: node.setup), in: directory)
        _ = try await KanbanGraphTests.mutationResponse(of: node.add, inRepoAt: directory.url)
        #expect(try await Self.isLiveOnNewEngine(node, in: directory))
    }

    @Test(
        "A column or a tag that the same document adds again after emptyTrash is live after a load",
        arguments: remadeNodes
    )
    func remadeInSameDocumentIsLive(node: RemadeNode) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: node.setup), on: graph)
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: Self.emptyTrashField, node.add), on: graph)
        await graph.close()
        #expect(try await Self.isLiveOnNewEngine(node, in: directory))
    }

    @Test("A merge that brings the old lines of a purged tag into the file of a new tag keeps the new tag live")
    func mergedOldLinesKeepNewTagLive() async throws {
        let directory = try TemporaryDirectory()
        let node = try #require(Self.remadeNodes.last)
        let file = EventLog(repositoryAt: directory.url).fileURL(for: .tag(slug: Self.tagSlug))
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: node.setup), on: graph)
        let oldLines = try Data(contentsOf: file)
        _ = try await CommentTests.run(Self.emptyTrashField, on: graph)
        _ = try await CommentTests.run(node.add, on: graph)
        await graph.close()
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: oldLines)
        try handle.close()
        #expect(try await Self.isLiveOnNewEngine(node, in: directory))
    }

    // MARK: - The transactions

    /// Appends one event to the log of its node.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - txn: The transaction.
    ///   - files: The files of the transaction that the line records.
    ///   - ids: The source of the event id.
    ///   - log: The event log of the board.
    ///   - isWritten: `true` to append the line, `false` to only make the event, for a line that comes later.
    /// - Returns: The event.
    @discardableResult
    static func append(
        _ patch: PatchInput,
        in txn: ULID,
        recording files: TransactionFiles?,
        mintingFrom ids: inout FixedULIDSource,
        to log: EventLog,
        writing isWritten: Bool = true
    ) throws -> Event {
        let event = Event(
            id: ids.makeULID(), txn: txn, ops: [KanbanGraphTests.fixtureOperation], at: KanbanGraphTests.time,
            actor: ReplayTests.actor, files: files, patch: patch)
        if isWritten {
            try log.append(contentsOf: [event], toLogOf: patch.node)
        }
        return event
    }

    @Test("A transaction of an older version that records only a count still applies to a node that stays after a purge")
    func countTransactionWithPurgedFileApplies() async throws {
        let directory = try TemporaryDirectory()
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        let other = LocalRef.task(ids.makeULID())
        let txn = ids.makeULID()
        let title = KanbanGraphTests.laterTitle
        let purgedEvent = try Self.append(
            ReplayTests.titlePatch(setting: title, of: other), in: txn, recording: .count(2), mintingFrom: &ids, to: log)
        try Self.append(
            ReplayTests.titlePatch(setting: title, of: .task(task)), in: txn, recording: .count(2), mintingFrom: &ids,
            to: log)
        let node = try #require(PurgedNode(purging: [purgedEvent]))
        let record = try PatchInput(node: .board, set: [PropertyName.purged: PurgeRecord.value(of: [other: node])])
        try Self.append(record, in: ids.makeULID(), recording: nil, mintingFrom: &ids, to: log)
        try log.removeLog(of: other)
        let loaded = try await BoardLoader(reading: log).load()
        let state = try LiveGraphApplyTests.task(.task(task), in: loaded.graph)
        #expect(state.title == title)
    }

    @Test("A purge record whose transaction is not complete does not apply: the task stays")
    func heldPurgeRecordDoesNotApply() async throws {
        let directory = try TemporaryDirectory()
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        let events = try BoardMutationTests.events(of: .task(task), inRepoAt: directory.url)
        let node = try #require(PurgedNode(purging: events))
        let record = try PatchInput(node: .board, set: [PropertyName.purged: PurgeRecord.value(of: [.task(task): node])])
        let missing = LocalRef.actor(slug: Self.actorSlug)
        try Self.append(record, in: ids.makeULID(), recording: .named([.board, missing]), mintingFrom: &ids, to: log)
        let loaded = try await BoardLoader(reading: log).load()
        #expect(loaded.graph.slot(for: .task(task)).flatMap(loaded.graph.node(at:)) != nil)
    }

    @Test("emptyTrash is a transaction of its own: a document with trashTask and emptyTrash gives two changes")
    func emptyTrashIsOwnTransaction() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let trash = TaskOperationTests.taskField("trashTask", of: fixture.task)
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: trash, Self.emptyTrashField), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(
            "{ board { history(first: 2) { items { ops } } } }", on: fixture.graph)
        let items = #"[{"ops":["emptyTrash"]},{"ops":["trashTask"]}]"#
        #expect(response == #"{"data":{"board":{"history":{"items":\#(items)}}}}"#)
    }

    // MARK: - A removal that fails

    /// A log writer that writes the files, and cannot remove the file of one node.
    struct RefusingRemovalWriter: EventLogWriter {
        /// The node whose file the writer does not remove.
        let refused: LocalRef

        /// Appends events with the writer of production.
        ///
        /// - Parameters:
        ///   - events: The events.
        ///   - ref: The local ref of the node.
        ///   - log: The event log of the board.
        func append(contentsOf events: [Event], toLogOf ref: LocalRef, in log: EventLog) throws(EventLogError) {
            try FileEventLogWriter().append(contentsOf: events, toLogOf: ref, in: log)
        }

        /// Appends an abort record with the writer of production.
        ///
        /// - Parameters:
        ///   - txn: The transaction.
        ///   - ref: The local ref of the node.
        ///   - log: The event log of the board.
        func appendAbort(of txn: ULID, toLogOf ref: LocalRef, in log: EventLog) throws(EventLogError) {
            try FileEventLogWriter().appendAbort(of: txn, toLogOf: ref, in: log)
        }

        /// Removes the file of a node, except the file of ``refused``.
        ///
        /// - Parameters:
        ///   - ref: The local ref of the node.
        ///   - log: The event log of the board.
        func removeLog(of ref: LocalRef, in log: EventLog) throws(EventLogError) {
            guard ref != refused else {
                throw .fileSystem(path: log.fileURL(for: ref).path, detail: "The test refuses the removal.")
            }
            try log.removeLog(of: ref)
        }
    }

    @Test("emptyTrash succeeds when one file cannot be removed: the other files go, and the node stays purged")
    func failedRemovalKeepsNodePurged() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let writer = RefusingRemovalWriter(refused: .task(task))
        let graph = try KanbanGraphTests.makeGraph(at: directory.url, writingLogsWith: writer)
        let other = try await Self.addTask(on: graph)
        let refs = [AddUpdateTaskTests.sigilRef(of: task), Self.uri(of: other)]
        _ = try await CommentTests.run("trashTasks(input: { ids: \(AddUpdateTaskTests.list(of: refs)) }) { id }", on: graph)
        let response = try await CommentTests.run(Self.emptyTrashField, on: graph)
        await graph.close()
        let listed = try await KanbanGraphTests.response(
            to: #"{ board { tasks(filter: "is:trashed") { items { id } } } }"#, inRepoAt: directory.url)
        #expect(KanbanGraphTests.withoutTransaction(response).contains(#""count":2"#), "\(response)")
        #expect(!Self.hasLogFile(of: other, in: directory))
        #expect(try AddUpdateTaskTests.taskULIDs(in: listed).isEmpty, "\(listed)")
    }

    // MARK: - No update of a purged node

    @Test("The change of emptyTrash has no update of the purged task")
    func historyHasNoUpdateOfPurgedTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        let response = try await KanbanGraphTests.execute(
            "{ board { history(first: 1) { items { updates { id } } } } }", on: fixture.graph)
        #expect(!response.contains(Self.uri(of: .task(fixture.task))), "\(response)")
    }

    @Test("The changes of a document with trashTask and emptyTrash have no update of the purged task")
    func feedOfOneDocumentHasNoUpdateOfPurgedTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let stream = try await SubscriptionTests.subscribe("subscription { changes { ops updates { id } } }", on: fixture.graph)
        let trash = TaskOperationTests.taskField("trashTask", of: fixture.task)
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: trash, Self.emptyTrashField), on: fixture.graph)
        let events = try await SubscriptionTests.events(2, of: stream, afterChangeAt: directory.url)
        await fixture.graph.close()
        #expect(!events.joined().contains(Self.uri(of: .task(fixture.task))), "\(events)")
    }

    // MARK: - The second review

    /// The step of the time of an event that a second Mac writes after each event of the tests.
    private static let laterMacStep = 100_000

    /// Makes an event of one patch with ids from a source.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - ids: The source of the event id and of the transaction.
    ///   - files: The files of the transaction that the line records.
    /// - Returns: The event.
    static func event(
        of patch: PatchInput,
        mintingFrom ids: inout FixedULIDSource,
        recording files: TransactionFiles? = nil
    ) -> Event {
        Event(
            id: ids.makeULID(), txn: ids.makeULID(), ops: [KanbanGraphTests.fixtureOperation], at: KanbanGraphTests.time,
            actor: ReplayTests.actor, files: files, patch: patch)
    }

    @Test("A late edit of a purged task from a second Mac comes back by a merge, and the task stays purged")
    func lateEventOfPurgedTaskStaysPurged() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try await Self.trashedFixture(in: directory)
        let log = EventLog(repositoryAt: directory.url)
        let file = log.fileURL(for: .task(fixture.task))
        let secondMacLines = try Data(contentsOf: file)
        _ = try await CommentTests.run(Self.emptyTrashField, on: fixture.graph)
        await fixture.graph.close()
        var later = FixedULIDSource(at: ReplayTests.date(atStep: Self.laterMacStep))
        let edit = Self.event(
            of: try ReplayTests.titlePatch(setting: KanbanGraphTests.laterTitle, of: .task(fixture.task)),
            mintingFrom: &later)
        try secondMacLines.write(to: file)
        try log.append(contentsOf: [edit], toLogOf: .task(fixture.task))
        let loaded = try await BoardLoader(reading: log).load()
        #expect(loaded.graph.slot(for: .task(fixture.task)).flatMap(loaded.graph.node(at:)) == nil)
    }

    @Test("A held transaction of a purged task and a task that stays applies when its missing file comes")
    func heldTransactionOfPurgedTaskApplies() async throws {
        let directory = try TemporaryDirectory()
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        let stays = LocalRef.task(try KanbanGraphTests.writeTask(titled: "Stays", mintingFrom: &ids, to: log))
        let trash = Self.event(of: try PatchInput(node: .task(task), delete: true), mintingFrom: &ids)
        try log.append(contentsOf: [trash], toLogOf: .task(task))
        let missing = LocalRef.task(ids.makeULID())
        let files = TransactionFiles.named([.task(task), stays, missing])
        let txn = ids.makeULID()
        var lateLine: Event?
        for ref in [LocalRef.task(task), stays, missing] {
            let patch = try ReplayTests.titlePatch(setting: KanbanGraphTests.laterTitle, of: ref)
            let event = try Self.append(
                patch, in: txn, recording: files, mintingFrom: &ids, to: log, writing: ref != missing)
            lateLine = ref == missing ? event : lateLine
        }
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        _ = try await CommentTests.run(Self.emptyTrashField, on: graph)
        await graph.close()
        try log.append(contentsOf: [try #require(lateLine)], toLogOf: missing)
        let loaded = try await BoardLoader(reading: log).load()
        #expect(try LiveGraphApplyTests.task(stays, in: loaded.graph).title == KanbanGraphTests.laterTitle)
    }

    /// A log writer that writes until its first append to `board.jsonl`, and then fails each later append and each
    /// abort record, as a crash of the process after that append does.
    final class CrashAfterBoardWriter: EventLogWriter, Sendable {
        /// `true` after the first append to `board.jsonl`.
        private let hasWrittenBoard = Mutex(false)

        /// Appends events, or fails after the first append to `board.jsonl`.
        ///
        /// - Parameters:
        ///   - events: The events.
        ///   - ref: The local ref of the node.
        ///   - log: The event log of the board.
        func append(contentsOf events: [Event], toLogOf ref: LocalRef, in log: EventLog) throws(EventLogError) {
            guard !hasWrittenBoard.withLock({ $0 }) else {
                throw .fileSystem(path: log.fileURL(for: ref).path, detail: "The test crashes the process.")
            }
            try FileEventLogWriter().append(contentsOf: events, toLogOf: ref, in: log)
            if ref == .board {
                hasWrittenBoard.withLock { $0 = true }
            }
        }

        /// Fails: the process crashed, so it writes no abort record.
        ///
        /// - Parameters:
        ///   - txn: The transaction.
        ///   - ref: The local ref of the node.
        ///   - log: The event log of the board.
        func appendAbort(of txn: ULID, toLogOf ref: LocalRef, in log: EventLog) throws(EventLogError) {
            throw .fileSystem(path: log.fileURL(for: ref).path, detail: "The test crashes the process.")
        }
    }

    @Test("A crash after the first board line of a document with emptyTrash leaves no purge on the disk")
    func crashAfterBoardLineLeavesNoPurge() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url, writingLogsWith: CrashAfterBoardWriter())
        let document = AddUpdateTaskTests.mutation(
            of: #"updateBoard(input: { name: "\#(KanbanGraphTests.laterTitle)" }) { name }"#,
            TaskOperationTests.taskField("trashTask", of: task), Self.emptyTrashField)
        await #expect(throws: EventLogError.self) {
            try await KanbanGraphTests.execute(document, on: graph)
        }
        await graph.close()
        let loaded = try await BoardLoader(reading: EventLog(repositoryAt: directory.url)).load()
        #expect(loaded.graph.slot(for: .task(task)).flatMap(loaded.graph.node(at:)) != nil)
    }

    @Test("After trashTask and emptyTrash in one document, the commit reads no file as changed")
    func oneDocumentLeavesNoChangedFile() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        var session = try await CommitTests.makeSession(of: EventLog(repositoryAt: directory.url))
        let document = AddUpdateTaskTests.mutation(of: TaskOperationTests.taskField("trashTask", of: task), Self.emptyTrashField)
        _ = try await ColumnActorTests.result(of: document, in: &session)
        #expect(try session.live.changedRefs().isEmpty)
    }

    @Test("extensions.txn of emptyTrash of a related board is the txn of its change in the history of that board")
    func relatedBoardEmptyTrashGivesItsTransaction() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let app = try GitGraphFixture.makeGraph(at: repos.app)
        let task = try await CrossRepoWriteTests.addLibTask(on: app)
        _ = try await CommentTests.run(CommentTests.nodeField(MutationName.trashTask, naming: task), on: app)
        let lib = try CrossRepoWriteTests.libKey()
        let response = try await CommentTests.run(#"emptyTrash(input: { board: "\#(lib)" }) { count }"#, on: app)
        let history = try await KanbanGraphTests.execute(
            #"{ board(id: "\#(lib)") { history(first: 1) { items { txn } } } }"#, on: app)
        await app.close()
        let extensions = try #require(KanbanGraphTests.object(of: response)["extensions"] as? [String: Any])
        #expect(history.contains(#""txn":"\#(try #require(extensions["txn"] as? String))""#), "\(history)")
    }
}
