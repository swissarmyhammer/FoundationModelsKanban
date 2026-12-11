import FolderWatch
import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the engine actor: `execute`, the serial gate, and the board load (plan.md §5.4 steps 1 to 3, §7.2).
///
/// Each test uses a temporary repo directory, a fake board key, a fixed clock, and a fixed ULID source, so that each
/// response is deterministic (plan.md §11).
@Suite("KanbanGraph: execute, serial gate, and board load", .watcherBudget)
struct KanbanGraphTests {
    /// The fake key of the board. The text `kanban` stands in for the root commit. Only the test of a folder that is
    /// not a git repo runs git.
    static let boardKey = BoardKey(rootCommit: "kanban")

    /// The time of the fixed clock and of each fixture event.
    static let time = ReplayTests.time(atStep: .zero)

    /// The name of the board of the fixture logs.
    static let boardName = "Kanban"

    /// The ref of the column of the fixture task.
    static let todoColumn = LocalRef.column(slug: "todo")

    /// The name of the column of the fixture task.
    static let todoName = "Todo"

    /// The title of the fixture task.
    static let taskTitle = "Port the parser"

    /// The title of the task that a test writes after the first query.
    static let laterTitle = "Write the tests"

    /// The name of the repo directory of the empty-repo test.
    static let emptyRepoName = "empty-repo"

    /// The public mutation name that each fixture event records.
    static let fixtureOperation = "addTask"

    /// The time that the first call of the gate test waits after it starts. Without the gate, the second call starts
    /// in this time.
    static let firstCallDelay = Duration.milliseconds(100)

    /// The ULID source of the mutations of a test engine. Its ids sort after each id of the fixture logs, because its
    /// time is one step after the time of the fixture.
    static let mutationIDs = FixedULIDSource(at: ReplayTests.date(atStep: 1))

    /// The actor name of the session actor test.
    static let actorName = "Claude Code"

    /// The session actor of a test engine: the test actor, with ``actorName``.
    static let sessionActor = SessionActor(ref: ReplayTests.actor, name: actorName)

    /// A query that reads the board, its tasks, and the column of each task. The one column of the fixture is the
    /// terminal column, so its tasks are done. The query gives no filter, so it lists them.
    static let boardQuery = """
        { board { name key tasks {
            items { id shortId title column { name } } } } }
        """

    /// A query that reads the name of the board.
    static let nameQuery = "{ board { name } }"

    /// The response to ``nameQuery`` on the fixture logs.
    static let nameResponse = #"{"data":{"board":{"name":"\#(boardName)"}}}"#

    /// A query that reads the key of the board.
    static let keyQuery = "{ board { key } }"

    /// Gives the response to ``keyQuery``.
    ///
    /// - Parameter key: The key of the board.
    /// - Returns: The response JSON text.
    static func keyResponse(of key: BoardKey) -> String {
        #"{"data":{"board":{"key":"\#(key)"}}}"#
    }

    // MARK: - Fixture

    /// The fake key reader: it gives ``boardKey`` for each repo, and does not run git.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: ``boardKey``.
    @Sendable
    static func fakeKey(ofRepoAt root: URL) -> BoardKey {
        boardKey
    }

    /// The fake worktree top reader: the working directory is the top folder of its worktree, and git does not run.
    ///
    /// - Parameter directory: The working directory.
    /// - Returns: The working directory.
    @Sendable
    static func fakeTop(of directory: URL) -> URL {
        directory
    }

    /// Makes an engine for a repo, with the fixed clock, a session actor, and a fixed ULID source.
    ///
    /// - Parameters:
    ///   - root: The root directory of the repo.
    ///   - keyReader: Gives the key of the board. The default is ``fakeKey(ofRepoAt:)``.
    ///   - topReader: Gives the top folder of the worktree of a folder. The default is ``fakeTop(of:)``.
    ///   - clock: Gives the time of a change. The default always gives ``time``.
    ///   - actor: The session actor. The default is ``sessionActor``.
    ///   - ids: The source of the transaction ULIDs and the event ids. The default is ``mutationIDs``.
    ///   - locator: Finds the related boards. The default looks only in the parent directory of the repo.
    ///   - observer: Gets a call when each call starts and ends, or `nil` for no calls.
    ///   - batchObserver: Gets a call when the file watcher applies a batch, or `nil` for no calls.
    ///   - loadObserver: Gets a call at each load, each step of the watches, and the start of a close of the host, or
    ///     `nil` for no calls.
    ///   - writer: The writer of the appends of each commit. The default writes the log files.
    ///   - extend: Adds test fields to the public schema. The default adds no field.
    ///   - folderWatcher: The folder watcher of the host of the engine. The default is the watcher that the hosts of
    ///     the tests share (``FolderWatcher/testHosts``). A test that gives the events of its writes itself gives its
    ///     own `FolderWatcher(events: GivenFolderEvents())`.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files. The default is a fake store with
    ///     no conflict version, so that no test reads the iCloud Drive store of the machine.
    ///   - deriveMarks: Builds the table of the field marks of the engine, one time in the init. The default is
    ///     ``KanbanGraph/derivedFieldMarks()``.
    /// - Returns: The engine. The ``TestTeardown`` of the test closes it, and its host, at the end of the test.
    static func makeGraph(
        at root: URL,
        readingKeyWith keyReader: @escaping BoardKeyReader = fakeKey,
        findingTopWith topReader: @escaping WorktreeTopReader = fakeTop,
        timedBy clock: @escaping @Sendable () -> DateTime = { time },
        actingAs actor: SessionActor = sessionActor,
        mintingFrom ids: FixedULIDSource = mutationIDs,
        locatedBy locator: BoardLocator = .default,
        reportingTo observer: (any KanbanCallObserver)? = nil,
        observingBatchesWith batchObserver: (any LiveGraphObserver)? = nil,
        observingLoadsWith loadObserver: (any BoardLoadObserver)? = nil,
        writingLogsWith writer: any EventLogWriter = FileEventLogWriter(),
        extendingSchemaWith extend: SchemaExtension? = nil,
        watchingWith folderWatcher: FolderWatcher = .testHosts,
        readingVersionsWith fileVersions: any FileVersionSource = FakeFileVersionSource(conflicts: [:]),
        derivingMarksWith deriveMarks: @Sendable () -> GraphQLFieldMarks = KanbanGraph.derivedFieldMarks
    ) throws -> KanbanGraph {
        let graph = try KanbanGraph(
            root: root,
            readingKeyWith: keyReader,
            findingTopWith: topReader,
            timedBy: clock,
            actingAs: actor,
            mintingFrom: ids,
            locatedBy: locator,
            reportingTo: observer,
            observingBatchesWith: batchObserver,
            observingLoadsWith: loadObserver,
            writingLogsWith: writer,
            extendingSchemaWith: extend,
            watchingWith: folderWatcher,
            readingVersionsWith: fileVersions,
            derivingMarksWith: deriveMarks
        )
        return TestTeardown.closeAtEnd(graph)
    }

    /// Makes an empty repo directory with the name ``emptyRepoName`` in a temporary directory.
    ///
    /// - Parameter directory: The temporary directory.
    /// - Returns: The root directory of the repo. It has no `.kanban/` directory.
    static func makeEmptyRepo(in directory: TemporaryDirectory) throws -> URL {
        let root = directory.url.appending(path: emptyRepoName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    /// Gives the actor of the OS user: the slug and the name of the OS user name.
    ///
    /// - Returns: The actor.
    /// - Throws: ``KanbanError/invalidSlug(name:)`` when the OS user name gives an empty slug.
    static func osUserActor() throws -> SessionActor {
        let userName = NSUserName()
        return SessionActor(ref: .actor(slug: try Slug(columnOrActorName: userName).value), name: userName)
    }

    /// Runs one document with no operation name, as a tool call of a root model run
    /// (``TestCaller/asModelRun(_:)``): the call has no viewer and writes as the session actor, and the gate of the
    /// door knows its caller (divergence.md §51).
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document. The default is no variables.
    ///   - graph: The engine.
    /// - Returns: The response JSON text.
    static func execute(
        _ query: String,
        variables: [String: Map] = [:],
        on graph: KanbanGraph
    ) async throws -> String {
        try await TestCaller.asModelRun {
            try await graph.execute(query: query, variables: variables, operationName: nil)
        }
    }

    /// Runs one document with no operation name on a new engine of the board of a repo. Each suite that runs a
    /// document on a new engine of its fixture board calls it.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - root: The root directory of the repo.
    /// - Returns: The response JSON text.
    static func response(to document: String, inRepoAt root: URL) async throws -> String {
        try await execute(document, on: makeGraph(at: root))
    }

    /// Makes a mutation document from one field, and runs it on a new engine of the board of a repo. Each suite that
    /// runs one mutation field on a new engine of its fixture board calls it.
    ///
    /// - Parameters:
    ///   - field: The mutation field, with its selection.
    ///   - root: The root directory of the repo.
    /// - Returns: The response JSON text.
    static func mutationResponse(of field: String, inRepoAt root: URL) async throws -> String {
        try await response(to: AddUpdateTaskTests.mutation(of: field), inRepoAt: root)
    }

    /// Writes one patch as an event to the log of its node. The event ids come from the ULID source. The transaction of
    /// the event writes only that log file.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - ids: The ULID source of the event id and the transaction id.
    ///   - log: The event log of the board.
    static func append(_ patch: PatchInput, mintingFrom ids: inout FixedULIDSource, to log: EventLog) throws {
        let event = makeEvent(patch, id: ids.makeULID(), txn: ids.makeULID(), files: [patch.node])
        try log.append(contentsOf: [event], toLogOf: patch.node)
    }

    /// Makes the event of one patch with the fixture operation, the fixture time, and the test actor. It is the one
    /// builder of a fixture event.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - id: The event id.
    ///   - txn: The transaction.
    ///   - files: The local refs of the log files that the transaction writes.
    /// - Returns: The event.
    static func makeEvent(_ patch: PatchInput, id: ULID, txn: ULID, files: [LocalRef]) -> Event {
        Event(id: id, txn: txn, ops: [fixtureOperation], at: time, actor: ReplayTests.actor, files: files, patch: patch)
    }

    /// Writes a task in the `todo` column.
    ///
    /// - Parameters:
    ///   - title: The title of the task.
    ///   - ids: The ULID source of the task id and the event ids.
    ///   - log: The event log of the board.
    /// - Returns: The ULID of the task.
    static func writeTask(
        titled title: String,
        mintingFrom ids: inout FixedULIDSource,
        to log: EventLog
    ) throws -> ULID {
        let task = ids.makeULID()
        try writeTask(task, titled: title, mintingFrom: &ids, to: log)
        return task
    }

    /// Writes a task with a given ULID in the `todo` column.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - title: The title of the task.
    ///   - ids: The ULID source of the event ids.
    ///   - log: The event log of the board.
    static func writeTask(
        _ task: ULID,
        titled title: String,
        mintingFrom ids: inout FixedULIDSource,
        to log: EventLog
    ) throws {
        let patch = try PatchInput(
            node: .task(task),
            set: ["title": .json(.string(title)), "column": .ref(.local(todoColumn))]
        )
        try append(patch, mintingFrom: &ids, to: log)
    }

    /// Writes the fixture logs: the board, one column, and one task in the column.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: The ULID of the task, and the ULID source after the fixture, for more writes.
    static func writeFixture(inRepoAt root: URL) throws -> (task: ULID, ids: FixedULIDSource) {
        let log = EventLog(repositoryAt: root)
        var ids = FixedULIDSource(at: ReplayTests.date(atStep: .zero))
        try append(PatchInput(node: .board, set: ["name": .json(.string(boardName))]), mintingFrom: &ids, to: log)
        let column = try PatchInput(node: todoColumn, set: ["name": .json(.string(todoName)), "order": .json(0)])
        try append(column, mintingFrom: &ids, to: log)
        let task = try writeTask(titled: taskTitle, mintingFrom: &ids, to: log)
        return (task, ids)
    }

    /// Gives the JSON text of one task in the response to ``boardQuery``.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - title: The title of the task.
    /// - Returns: The JSON object of the task, with sorted keys.
    static func taskJSON(of task: ULID, titled title: String) -> String {
        let id = NodeURI(boardKey: boardKey.description, ref: .task(task)).description
        let node = #"{"column":{"name":"\#(todoName)"},"id":"\#(id)","shortId":"\#(ShortID(of: task).value)","#
        return #"\#(node)"title":"\#(title)"}"#
    }

    /// Gives the response to ``boardQuery`` on a board whose one task is in the `todo` column.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - title: The title of the task.
    /// - Returns: The response JSON text, with sorted keys.
    static func boardResponse(withTask task: ULID, titled title: String) -> String {
        let tasks = #"{"items":[\#(taskJSON(of: task, titled: title))]}"#
        let board = #"{"key":"\#(boardKey)","name":"\#(boardName)","tasks":\#(tasks)}"#
        return #"{"data":{"board":\#(board)}}"#
    }

    /// Gives a string as JSON text: in quotes, with each special character escaped.
    ///
    /// - Parameter text: The string.
    /// - Returns: The JSON string literal.
    static func jsonLiteral(of text: String) throws -> String {
        String(decoding: try JSONEncoder().encode(text), as: UTF8.self)
    }

    /// Reads a response as a JSON object.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The response as a JSON object.
    static func object(of response: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any])
    }

    /// Gives the `data` object of a response. Each suite that reads the `data` object of a response calls it.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The `data` object.
    /// - Throws: An error when the response has no `data` object.
    static func data(of response: String) throws -> [String: Any] {
        try #require(object(of: response)["data"] as? [String: Any])
    }

    /// Gives one named object of the `data` object of a response, for example the `board` object. Each suite that
    /// reads a named object of the `data` object of a response calls it.
    ///
    /// - Parameters:
    ///   - key: The name of the object in the `data` object, for example `board` or `addTask`.
    ///   - response: The response JSON text.
    /// - Returns: The named object.
    /// - Throws: An error that shows the response when the `data` object has no object with this name.
    static func object(named key: String, in response: String) throws -> [String: Any] {
        try #require(data(of: response)[key] as? [String: Any], "\(response)")
    }

    /// The `txn` key of the top-level `extensions` object with its ULID text, as a regular expression.
    private static let transactionPattern = #""txn":"[0-9A-Z]{26}""#

    /// The start of the top-level `extensions` object of a response.
    private static let extensionsStart = #""extensions":{"#

    /// Gives a response with no `extensions.txn` (divergence.md §19), so that a test of a call that writes can
    /// compare the rest of the response with fixed text. ``ResponseTransactionTests`` tests the transaction itself.
    /// The top-level `extensions` object is the last key of a response, so the function changes only the text from
    /// its start. An `extensions` object with no other key goes away. The other text does not change.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The response text with no transaction.
    static func withoutTransaction(_ response: String) -> String {
        guard let start = response.range(of: extensionsStart, options: .backwards) else {
            return response
        }
        let extensions = response[start.lowerBound...]
            .replacingOccurrences(of: ",\(transactionPattern)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\(transactionPattern),?", with: "", options: .regularExpression)
        let head = String(response[..<start.lowerBound])
        let empty = extensionsStart + "}"
        guard extensions.hasPrefix(empty) else {
            return head + extensions
        }
        return String(head.dropLast()) + extensions.dropFirst(empty.count)
    }

    /// Runs a mutation document with one field on an engine, and gives the response with no `extensions.txn`
    /// (``withoutTransaction(_:)``).
    ///
    /// - Parameters:
    ///   - field: The mutation field, with its selection.
    ///   - graph: The engine.
    /// - Returns: The response JSON text.
    static func runWithoutTransaction(_ field: String, on graph: KanbanGraph) async throws -> String {
        withoutTransaction(try await CommentTests.run(field, on: graph))
    }

    // MARK: - Tests

    /// The `txn` key of a sample `extensions` object, with a valid ULID text.
    private static let sampleTransaction = #""txn":"01K6Z3ABCDEFGHJKMNPQRSTVWX""#

    /// Each sample response of the test of ``withoutTransaction(_:)``, with the text that the function gives.
    private static let transactionSamples = [
        (#"{"data":{"a":1},"extensions":{\#(sampleTransaction)}}"#, #"{"data":{"a":1}}"#),
        (
            #"{"data":{"txn":"x"},"extensions":{"rewrites":[],\#(sampleTransaction)}}"#,
            #"{"data":{"txn":"x"},"extensions":{"rewrites":[]}}"#
        ),
        (
            #"{"data":{},"extensions":{\#(sampleTransaction),"warnings":[]}}"#,
            #"{"data":{},"extensions":{"warnings":[]}}"#
        ),
        (nameResponse, nameResponse),
    ]

    @Test(
        "withoutTransaction(_:) removes only extensions.txn, and an extensions object with no other key",
        arguments: transactionSamples
    )
    func withoutTransactionRemovesTransaction(response: String, expected: String) {
        #expect(Self.withoutTransaction(response) == expected)
    }

    @Test("object(named:in:) gives the named object of the data object of a response")
    func objectNamedGivesDataObject() throws {
        let board = try Self.object(named: "board", in: #"{"data":{"board":{"name":"app"}}}"#)
        #expect(board["name"] as? String == "app")
    }

    @Test("A query on fixture logs returns the expected JSON with sorted keys")
    func queryOnFixtureLogs() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.writeFixture(inRepoAt: directory.url).task
        let response = try await Self.execute(Self.boardQuery, on: Self.makeGraph(at: directory.url))
        #expect(response == Self.boardResponse(withTask: task, titled: Self.taskTitle))
    }

    @Test("A query on a repo with no .kanban/ returns an empty board with the repo directory name and writes no file")
    func queryOnEmptyRepo() async throws {
        let directory = try TemporaryDirectory()
        let root = try Self.makeEmptyRepo(in: directory)
        let query = "{ board { name created tasks { items { id } } } }"
        let response = try await Self.execute(query, on: Self.makeGraph(at: root))
        let board = #"{"created":"\#(Self.time.rfc3339)","name":"\#(Self.emptyRepoName)","tasks":{"items":[]}}"#
        #expect(response == #"{"data":{"board":\#(board)}}"#)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @Test("A read of an engine in a folder that is not a git repo gives the empty board, and makes no .kanban/")
    func boardInPlainFolder() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await KanbanHost.testProcess.session(workingDirectory: directory.url, actor: Self.actorName)
        let response = try await Self.execute("{ board { tasks { items { id } } } }", on: graph)
        await graph.close()
        #expect(response == #"{"data":{"board":{"tasks":{"items":[]}}}}"#)
        #expect(!FileManager.default.fileExists(atPath: EventLog(repositoryAt: directory.url).directory.path))
    }

    @Test("Two concurrent mutations on one KanbanGraph run one at a time")
    func concurrentCallsRunOneAtATime() async throws {
        let directory = try TemporaryDirectory()
        _ = try Self.writeFixture(inRepoAt: directory.url)
        let recorder = CallRecorder(delayingFirstCallBy: Self.firstCallDelay)
        let graph = try Self.makeGraph(at: directory.url, reportingTo: recorder)
        async let first = Self.execute(DirectDoorGateTests.addTask(titled: "First"), on: graph)
        async let second = Self.execute(DirectDoorGateTests.addTask(titled: "Second"), on: graph)
        let responses = try await [first, second]
        #expect(try responses.flatMap { response in try DirectDoorGateTests.codes(of: response) }.isEmpty)
        #expect(recorder.events == [.start, .finish, .start, .finish])
    }

    @Test("A call after the close of a view that owns its host fails with the closed error of the host")
    func callAfterOwnedHostCloseFails() async throws {
        let directory = try TemporaryDirectory()
        _ = try Self.writeFixture(inRepoAt: directory.url)
        let graph = try Self.makeGraph(at: directory.url)
        _ = try await Self.execute(Self.boardQuery, on: graph)
        await graph.close()
        await #expect(throws: KanbanHostClosedError.self) {
            try await Self.execute(Self.boardQuery, on: graph)
        }
    }

    @Test("A document with a syntax error gives a response with one error and no data, and execute does not throw")
    func syntaxErrorDoesNotThrow() async throws {
        let directory = try TemporaryDirectory()
        let response = try await Self.execute("{ board {", on: Self.makeGraph(at: directory.url))
        let object = try Self.object(of: response)
        let errors = try #require(object["errors"] as? [Any])
        #expect(errors.count == 1)
        #expect(object["data"] == nil)
    }

    @Test("The operation name selects one operation of a document, and the variables reach it")
    func operationNameSelectsOperation() async throws {
        let directory = try TemporaryDirectory()
        _ = try Self.writeFixture(inRepoAt: directory.url)
        let document = """
            query Names { board { name } }
            query Page($first: Int) {
                board { tasks(first: $first) {
                    items { title } } }
            }
            """
        let response = try await Self.makeGraph(at: directory.url).execute(
            query: document,
            variables: ["first": 0],
            operationName: "Page"
        )
        // A page size of 0 is not valid. So the error shows that the variable reached the operation.
        #expect(try NameRewriteTests.errorCodes(of: response) == ["INVALID_PAGE_SIZE"], "\(response)")
    }

    @Test("A call that fails to read the key throws, and the next call runs and loads the board")
    func failedCallReleasesGate() async throws {
        let directory = try TemporaryDirectory()
        _ = try Self.writeFixture(inRepoAt: directory.url)
        let reader = FailOnceKeyReader(giving: Self.boardKey)
        let graph = try Self.makeGraph(at: directory.url) { root throws(BoardKeyError) in
            try reader.key(ofRepoAt: root)
        }
        await #expect(throws: FailOnceKeyReader.failure) {
            try await Self.execute(Self.nameQuery, on: graph)
        }
        #expect(try await Self.execute(Self.nameQuery, on: graph) == Self.nameResponse)
    }

    @Test("The session actor is the actor with the slug of the actor name, and it keeps the name")
    func sessionActorIsSlugOfName() throws {
        let expected = SessionActor(ref: .actor(slug: "claude-code"), name: Self.actorName)
        #expect(try KanbanGraph.sessionActor(named: Self.actorName) == expected)
    }

    @Test("With no actor name, the session actor is the actor with the slug and the name of the OS user")
    func sessionActorFallsBackToUserName() throws {
        #expect(try KanbanGraph.sessionActor(named: nil) == Self.osUserActor())
    }

    @Test("The schema SDL has the board query and no patch mutation")
    func schemaSDLIsPublicSchema() throws {
        #expect(try SDLSignatures.ofPublicSchema().contains("board(id: String): Board"))
        #expect(!KanbanGraph.schemaSDL.contains("patch"))
    }

    @Test("The schema SDL is not empty, and it has the Query type and the Task type")
    func schemaSDLHasQueryAndTaskTypes() {
        #expect(!KanbanGraph.schemaSDL.isEmpty)
        #expect(KanbanGraph.schemaSDL.contains("type Query "))
        #expect(KanbanGraph.schemaSDL.contains("type Task "))
    }
}

// MARK: - Call recorder

/// Records the start and the end of each call of a ``KanbanGraph``. The first call waits after it starts, so that a
/// second call that does not wait for the gate starts before the first call ends.
final class CallRecorder: KanbanCallObserver {
    /// One recorded event.
    enum CallEvent: Equatable {
        /// A call started.
        case start

        /// A call ended.
        case finish
    }

    /// The time that the first call waits after it starts.
    private let delay: Duration

    /// The recorded events, behind a lock, because the calls can run on different threads.
    private let recorded = Mutex<[CallEvent]>([])

    /// Makes a recorder.
    ///
    /// - Parameter delay: The time that the first call waits after it starts.
    init(delayingFirstCallBy delay: Duration) {
        self.delay = delay
    }

    /// The recorded events, in the order that they occurred.
    var events: [CallEvent] {
        recorded.withLock { events in events }
    }

    /// Records a start. The first start waits for the delay.
    func callDidStart() async {
        let isFirst = recorded.withLock { events in
            events.append(.start)
            return events.count == 1
        }
        guard isFirst else {
            return
        }
        do {
            try await Task.sleep(for: delay)
        } catch {
            Issue.record(error)
        }
    }

    /// Records an end.
    func callDidFinish() {
        recorded.withLock { events in events.append(.finish) }
    }
}

// MARK: - Key reader

/// A fake key reader whose first read fails, as when git cannot make the first commit. Each later read gives the key.
final class FailOnceKeyReader: Sendable {
    /// The error of the first read.
    static let failure = BoardKeyError.gitFailed(message: "the branch cannot be set")

    /// The key of each read after the first.
    private let key: BoardKey

    /// `true` after the first read.
    private let didRead = Mutex(false)

    /// Makes a reader.
    ///
    /// - Parameter key: The key of each read after the first.
    init(giving key: BoardKey) {
        self.key = key
    }

    /// Reads the key of a repo.
    ///
    /// - Parameter root: The root directory of the repo. The reader does not read it.
    /// - Returns: The key.
    /// - Throws: ``failure`` on the first read.
    func key(ofRepoAt root: URL) throws(BoardKeyError) -> BoardKey {
        let isFirst = didRead.withLock { didRead in
            defer { didRead = true }
            return !didRead
        }
        guard !isFirst else {
            throw Self.failure
        }
        return key
    }
}
