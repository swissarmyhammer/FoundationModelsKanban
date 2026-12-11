import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMultitool
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the "Get started" examples of `README.md` (^n1yhb0x).
///
/// Each test runs an example with the same code and the same GraphQL documents as the README, on a board in a
/// temporary git repo with no remote. The repo has one empty first commit with a new UUID in its message (see
/// ``ExampleBoard``). The folder of the repo has the name ``folderName``. The board key is `local/<root commit>` of
/// that commit, and each test has its own key. Each response must
/// have no `errors`. A response with no minted id and no transaction ULID must be the same text as a
/// ```` ```json ```` block of the README. The response of a call that writes has a new transaction ULID in
/// `extensions.txn` (divergence.md §19). The README shows ``readmeTransaction`` there, so the test puts that value in
/// place of the ULID of the call before it compares.
@Suite("README: the Get started examples", .watcherBudget)
struct ReadmeExamplesTests {
    /// The README, relative to the repository root.
    private static let readmePath = DocumentationTests.readmePath

    /// The name of the folder of the board of each test.
    private static let folderName = "my-project"

    /// The title of the task that example 2 adds.
    private static let taskTitle = "Fix the login bug"

    /// The mutation of example 2. It adds the actor `alice`, and a task with the tag `bug` that `alice` does.
    private static let addTaskMutation = """
        mutation($title: String!) {
          addActor(input: { id: "alice", name: "Alice" }) { name }
          addTask(input: { title: $title, tags: ["bug"], assignees: ["alice"] }) {
            title column { name } tags { name } assignees { name }
          }
        }
        """

    /// The person of the examples: the viewer of the line `let person = …` of example 2. Each mutation of the
    /// examples runs as this person, as the README shows (divergence.md §51).
    private static let person = GraphQLViewer(clientId: "mac", actor: GraphQLActor(id: "local/sam", name: "Sam"))

    /// The variables of ``addTaskMutation``.
    private static let addTaskVariables: [String: Map] = ["title": .string(taskTitle)]

    /// The transaction ULID that the README shows in `extensions.txn` of the response of ``addTaskMutation``.
    private static let readmeTransaction = "01JABCDEFGHJKMNPQRSTVWXYZ0"

    /// The Swift text of ``addTaskVariables`` in the README.
    private static let addTaskVariablesText = #"variables: ["title": "\#(taskTitle)"]"#

    /// The query of example 2 that reads the columns of the board.
    private static let columnsQuery = "{ board { columns { items { name } nextCursor } } }"

    /// The mutation of example 5. It adds a second task with the tag `bug`, so the subscription gets one event.
    private static let secondBugMutation = """
        mutation { addTask(input: { title: "Fix the logout bug", tags: ["bug"] }) { title } }
        """

    /// The instructions of the session of example 3.
    private static let sessionInstructions = "Use the graphql tool, group kanban, to read and change the task board."

    /// The name of the model tool of example 3 that runs a document of the group `kanban`.
    private static let graphQLToolName = CodeModeTests.graphQLToolName

    /// The response to ``DocumentationTests/nodeHistoryQuery`` on a board with no node whose short id is `01jabcd`.
    private static let noChangesResponse = #"{"data":{"board":{"history":{"items":[]}}}}"#

    /// The operations of the first transaction of the board: the two mutation fields of ``addTaskMutation``.
    private static let firstOperations = ["addActor", "addTask"]

    /// The operations of the transaction of ``secondBugMutation``.
    private static let secondBugOperations = ["addTask"]

    /// The kind of the update of a new node.
    private static let createdKind = UpdateKind.created.rawValue

    /// The call of example 6 that reads the board of a folder with no session.
    private static let readBoardCall = "try await host.readBoard(inFolder: folder)"

    /// The check of example 6 that compares the stamp of the board now with the stamp of the read.
    private static let stampCheck = "host.boardStamp(ofFolder: folder) == snapshot.stamp"

    /// The call of example 6 that starts the change stream of the board of a folder.
    private static let boardChangesCall = "try await host.boardChanges(inFolder: folder)"

    /// The call of example 6 that ends the loop that reads the change stream.
    private static let followerCancel = "follower.cancel()"

    /// Each GraphQL document of a Swift code block of the README.
    private static let swiftDocuments: Set = [
        addTaskMutation,
        columnsQuery,
        DocumentationTests.bugsOfAliceQuery,
        DocumentationTests.columnHistoryQuery,
        DocumentationTests.nodeHistoryQuery,
        DocumentationTests.bugOrCommentSubscription,
        secondBugMutation,
    ]

    /// The entries of `.kanban/` that the board can have: the log of the board, one directory for each other node
    /// type, the two git files, and the lock file (plan.md §5.2).
    private static let boardEntries = Set(
        [EventLog.boardFileName]
            + PatchNodeType.allCases.compactMap(\.logDirectoryName)
            + EventLog.gitFiles.keys
            + [EventLog.lockFileName]
    )

    // MARK: - Board

    /// A board of the examples, as example 1 opens it: a git repo with no remote in a folder with the name
    /// ``folderName``, and the engine of the folder. The tests of the kanban skill examples use the same board.
    struct ExampleBoard {
        /// The temporary directory that holds the folder. It removes the folder when the value ends.
        let directory: TemporaryDirectory

        /// The folder of the board.
        let root: URL

        /// The engine, as example 1 makes it.
        let graph: KanbanGraph

        /// Makes the folder, runs `git init` in it with ``GitSandbox/initializeRepo(at:withIdentity:)``, makes the first
        /// commit of the repo, and makes the engine of example 1. The repo gets the local config
        /// ``GitSandbox/identityConfig``: a name and an email of the author, and no commit signatures. The message of the
        /// first commit has a new UUID. Thus the board of each value has its own key: the key is the hash of the first
        /// commit, and an empty commit with the same message, the same author, and the same second gives the same hash.
        /// When two boards have one key, the engine of each test sees the other board as a copy of its own board, and an
        /// `undoChange` or a `redoChange` of one test can reverse the transaction of the other test.
        ///
        /// - Parameter actor: The name of the session actor of the engine, or `nil` for the user name of the process.
        /// - Throws: An error when the folder cannot be made, when `git init`, `git config`, or `git commit` fails, or
        ///   when the engine cannot be made.
        init(actor: String? = nil) async throws {
            directory = try TemporaryDirectory()
            root = try GitSandbox.makeFolder(named: ReadmeExamplesTests.folderName, in: directory.url)
            try await GitSandbox.initializeRepo(at: root)
            try await GitSandbox.runGit(
                withArguments: ["commit", "--quiet", "--allow-empty", "-m", "Example board \(UUID().uuidString)"],
                in: root
            )
            graph = try await KanbanHost.testProcess.session(workingDirectory: root, actor: actor)
        }

        /// The `.kanban/` directory of the board.
        var boardDirectory: URL {
            EventLog(repositoryAt: root).directory
        }
    }

    // MARK: - Helpers

    /// Reads each code block of one language of the README.
    ///
    /// - Parameter language: The language of the blocks.
    /// - Returns: The text of each block, in README order.
    /// - Throws: An error when the README cannot be read.
    private static func readmeBlocks(of language: CodeLanguage) throws -> [String] {
        try RepositoryFile.codeBlocks(of: language, at: readmePath)
    }

    /// Gives the value of each multi-line string literal of a Swift text, as Swift reads it: without the indent of the
    /// closing delimiter.
    ///
    /// - Parameter swift: The Swift text.
    /// - Returns: The value of each literal, in text order.
    private static func multilineStrings(in swift: String) -> [String] {
        swift.matches(of: #/"""\n(?<body>[\s\S]*?)\n(?<indent> *)"""/#).map { literal in
            literal.body
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { line in line.dropFirst(literal.indent.count) }
                .joined(separator: "\n")
        }
    }

    /// Checks that a response has no `errors`.
    ///
    /// - Parameter response: The response JSON text.
    /// - Throws: An error when the response is not a JSON object.
    private static func expectNoErrors(_ response: String) throws {
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
    }

    /// Checks that the README shows a response as the full text of one ```` ```json ```` block.
    ///
    /// - Parameter response: The response JSON text, with sorted keys.
    /// - Throws: An error when the README cannot be read.
    private static func expectReadmeShows(_ response: String) throws {
        let blocks = try readmeBlocks(of: .json)
        #expect(blocks.contains(response), "README.md must have the json block \(response); found \(blocks)")
    }

    /// Checks that the README has a text.
    ///
    /// - Parameter text: The text, for example one line of a Swift code block.
    /// - Throws: An error when the README cannot be read.
    static func expectReadmeContains(_ text: String) throws {
        #expect(try RepositoryFile.text(at: readmePath).contains(text), "README.md must contain \(text)")
    }

    /// Gives the snapshot of a read of the board of a folder.
    ///
    /// - Parameter read: The result of ``KanbanHost/readBoard(inFolder:)``.
    /// - Returns: The snapshot, or `nil` for ``BoardRead/noBoard``.
    private static func snapshot(of read: BoardRead) -> BoardSnapshot? {
        guard case .board(let snapshot) = read else {
            return nil
        }
        return snapshot
    }

    /// Gives the response of a call that writes as the README shows it: with ``readmeTransaction`` in place of the
    /// transaction ULID of the call in `extensions.txn` (divergence.md §19).
    ///
    /// - Parameter response: The response JSON text, with sorted keys and with no other `extensions` key.
    /// - Returns: The response text that the README shows.
    /// - Throws: An error when the response has no `extensions.txn`.
    private static func readmeForm(ofWrite response: String) throws -> String {
        let extensions = try #require(KanbanGraphTests.object(of: response)["extensions"] as? [String: Any])
        #expect(extensions.keys.sorted() == [KanbanContext.transactionKey], "\(response)")
        let data = String(KanbanGraphTests.withoutTransaction(response).dropLast())
        return data + #","extensions":{"\#(KanbanContext.transactionKey)":"\#(readmeTransaction)"}}"#
    }

    /// Runs one mutation of the examples as the person of the examples, as the README shows it.
    ///
    /// - Parameters:
    ///   - mutation: The mutation document.
    ///   - variables: The values of the variables of the document. The default is no variables.
    ///   - graph: The engine.
    /// - Returns: The response JSON text.
    private static func executeAsPerson(
        _ mutation: String,
        variables: [String: Map] = [:],
        on graph: KanbanGraph
    ) async throws -> String {
        try await graph.execute(query: mutation, variables: variables, operationName: nil, viewer: person)
    }

    /// Runs the mutation of example 2.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The response JSON text.
    private static func addFirstTask(on graph: KanbanGraph) async throws -> String {
        try await executeAsPerson(addTaskMutation, variables: addTaskVariables, on: graph)
    }

    /// Runs one query of the README on a board that has the task of example 2.
    ///
    /// - Parameter query: The query.
    /// - Returns: The example board, which keeps its folder until the value ends, and the `board` object of the
    ///   response.
    /// - Throws: An error when a response has `errors`, or no `board` object.
    private static func boardAfterFirstTask(
        answering query: String
    ) async throws -> (example: ExampleBoard, board: [String: Any]) {
        let example = try await ExampleBoard()
        try expectNoErrors(try await addFirstTask(on: example.graph))
        let response = try await KanbanGraphTests.execute(query, on: example.graph)
        await example.graph.close()
        try expectNoErrors(response)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        return (example, board)
    }

    /// Gives the prefix of the id of each task of a board: the scheme, the board key, and the `task` type.
    ///
    /// - Parameter root: The folder of the board. The repo of the folder must have its first commit.
    /// - Returns: The prefix, for example `kanban://local/c83fae4e58ce/task/`.
    /// - Throws: A ``BoardKeyError`` when the key of the board cannot be read.
    private static func taskIDPrefix(inBoardAt root: URL) async throws -> String {
        "kanban://\(try await BoardKey.read(fromRepoAt: root))/task/"
    }

    /// Reads the `updates` of one change as their `id` and `kind`.
    ///
    /// - Parameter change: The change object of a response.
    /// - Returns: The id and the kind of each update, in order.
    private static func idsAndKinds(of change: [String: Any]) -> [[String]] {
        let updates = change["updates"] as? [[String: Any]] ?? []
        return updates.map { update in [update["id"] as? String ?? "", update["kind"] as? String ?? ""] }
    }

    /// Reads the names of the tools of one entry of a session transcript.
    ///
    /// - Parameter entry: The entry.
    /// - Returns: The name of each tool of an instructions entry, or `nil` for each other entry.
    private static func toolNames(of entry: Transcript.Entry) -> [String]? {
        guard case .instructions(let instructions) = entry else {
            return nil
        }
        return instructions.toolDefinitions.map(\.name)
    }

    /// Writes a JSON value as JSON text with sorted keys, the form of each ```` ```json ```` block of the README and
    /// of the kanban skill.
    ///
    /// - Parameter text: The JSON text.
    /// - Returns: The same value as JSON text with sorted keys and no white space.
    /// - Throws: An error when the text is not JSON.
    static func sortedJSON(_ text: String) throws -> String {
        let value = try JSONSerialization.jsonObject(with: Data(text.utf8))
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Example 1: open a board in a folder

    @Test("The README names the default columns of DefaultColumn.all")
    func readmeNamesDefaultColumns() throws {
        let names = DefaultColumn.all.map { column in "`\(column.slug)` (\(column.name))" }
        let phrase = names.dropLast().joined(separator: ", ") + ", and " + (names.last ?? "")
        #expect(try RepositoryFile.text(at: Self.readmePath).contains(phrase), "README.md must name \(phrase)")
    }

    @Test("A query writes no file, and the first mutation makes .kanban/ with the default columns")
    func firstMutationMakesBoard() async throws {
        let board = try await ExampleBoard()
        try Self.expectNoErrors(try await KanbanGraphTests.execute(Self.columnsQuery, on: board.graph))
        let madeByQuery = FileManager.default.fileExists(atPath: board.boardDirectory.path)
        try Self.expectNoErrors(try await Self.addFirstTask(on: board.graph))
        let columns = try await KanbanGraphTests.execute(Self.columnsQuery, on: board.graph)
        await board.graph.close()
        let names = DefaultColumn.all.map { column in #"{"name":"\#(column.name)"}"# }.joined(separator: ",")
        #expect(!madeByQuery)
        #expect(FileManager.default.fileExists(atPath: board.boardDirectory.path))
        #expect(columns == #"{"data":{"board":{"columns":{"items":[\#(names)],"nextCursor":null}}}}"#)
        try Self.expectReadmeShows(columns)
    }

    // MARK: - Example 2: add and list tasks

    @Test("The addTask mutation with variables gives the response that the README shows")
    func addTaskGivesReadmeResponse() async throws {
        let board = try await ExampleBoard()
        let response = try await Self.addFirstTask(on: board.graph)
        await board.graph.close()
        let task = try KanbanGraphTests.object(named: "addTask", in: response)
        #expect(task["title"] as? String == Self.taskTitle)
        #expect(try RepositoryFile.text(at: Self.readmePath).contains(Self.addTaskVariablesText))
        try Self.expectReadmeShows(Self.readmeForm(ofWrite: response))
    }

    @Test("The tasks filter #bug && @alice lists the task of example 2")
    func bugsOfAliceListTask() async throws {
        let (example, board) = try await Self.boardAfterFirstTask(answering: DocumentationTests.bugsOfAliceQuery)
        let prefix = try await Self.taskIDPrefix(inBoardAt: example.root)
        let nodes = (board["tasks"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        #expect(nodes.map { node in node["title"] as? String } == [Self.taskTitle])
        #expect(nodes.allSatisfy { node in (node["id"] as? String)?.hasPrefix(prefix) == true })
    }

    @Test("The history filter type:column gives the column updates of the first mutation")
    func columnHistoryHasDefaultColumns() async throws {
        let (example, board) = try await Self.boardAfterFirstTask(answering: DocumentationTests.columnHistoryQuery)
        let key = try await BoardKey.read(fromRepoAt: example.root)
        let changes = (board["history"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        let columns = DefaultColumn.all.map { column in
            ["kanban://\(key)/column/\(column.slug)", Self.createdKind]
        }
        #expect(changes.map { change in change["ops"] as? [String] } == [Self.firstOperations])
        #expect(changes.map(Self.idsAndKinds(of:)) == [columns])
    }

    @Test("The history filter of a node that the board does not have gives no change")
    func nodeHistoryOfUnknownNodeIsEmpty() async throws {
        let board = try await ExampleBoard()
        try Self.expectNoErrors(try await Self.addFirstTask(on: board.graph))
        let response = try await KanbanGraphTests.execute(DocumentationTests.nodeHistoryQuery, on: board.graph)
        await board.graph.close()
        #expect(response == Self.noChangesResponse)
    }

    // MARK: - Example 3: give the board to a model

    @Test("A LanguageModelSession of the README has the tool graphql and no tool kanban")
    func sessionHasGraphQLToolAndNoKanbanTool() async throws {
        let board = try await ExampleBoard()
        let registry = try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: KanbanOperationTool.toolName, tool: try KanbanOperationTool(graph: board.graph))
            .buildRegistry()
        let session = LanguageModelSession(
            tools: try registry.makeSessionTools(selection: nil), instructions: Self.sessionInstructions)
        await board.graph.close()
        let names = session.transcript.compactMap(Self.toolNames(of:)).flatMap { names in names }
        #expect(names.contains(Self.graphQLToolName) && !names.contains(KanbanOperationTool.toolName), "\(names)")
        try Self.expectReadmeContains(Self.sessionInstructions)
    }

    // MARK: - Example 4: code mode

    @Test("The code mode script of the README adds a task, reads nextTask, and moves the task")
    func codeModeScriptMovesTask() async throws {
        let script = try #require(try Self.readmeBlocks(of: .js).first, "README.md must have a js block")
        let board = try await ExampleBoard()
        let output = try await CodeModeTests.run(script, on: board.graph)
        await board.graph.close()
        try Self.expectReadmeShows(try Self.sortedJSON(output))
    }

    // MARK: - Example 5: watch changes

    @Test("The subscription gets the change of a second bug task, and close() ends the stream")
    func subscriptionGetsSecondBug() async throws {
        let board = try await ExampleBoard()
        try Self.expectNoErrors(try await Self.addFirstTask(on: board.graph))
        let subscription = DocumentationTests.bugOrCommentSubscription
        let stream = try await SubscriptionTests.subscribe(subscription, on: board.graph)
        try Self.expectNoErrors(try await Self.executeAsPerson(Self.secondBugMutation, on: board.graph))
        let events = try await SubscriptionTests.events(
            SubscriptionTests.oneEvent, of: stream, afterChangeAt: board.boardDirectory
        )
        await board.graph.close()
        let rest = try await SubscriptionTests.allEvents(of: stream)
        let prefix = try await Self.taskIDPrefix(inBoardAt: board.root)
        let event = try #require(events.first, "the subscription must send one event")
        try Self.expectNoErrors(event)
        let change = try KanbanGraphTests.object(named: "changes", in: event)
        let updates = change["updates"] as? [[String: Any]] ?? []
        #expect(change["ops"] as? [String] == Self.secondBugOperations)
        #expect(updates.map { update in update["kind"] as? String } == [Self.createdKind])
        #expect(updates.allSatisfy { update in (update["id"] as? String)?.hasPrefix(prefix) == true })
        #expect(rest == [])
    }

    // MARK: - Example 6: read and watch a folder with no session

    @Test("readBoard(inFolder:) of a folder with no .kanban/ folder gives noBoard")
    func readOfFolderWithNoBoardGivesNoBoard() async throws {
        let directory = try TemporaryDirectory()
        let read = try await KanbanHost.testProcess.readBoard(inFolder: directory.url)
        #expect(read == .noBoard)
        try Self.expectReadmeContains(Self.readBoardCall)
    }

    @Test("After a read with no change of the board, the stamp of the folder is the stamp of the snapshot")
    func stampAfterReadWithNoChangeIsSnapshotStamp() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let read = try await KanbanHost.testProcess.readBoard(inFolder: directory.url)
        let snapshot = try #require(Self.snapshot(of: read), "the folder must have a board")
        #expect(KanbanHost.testProcess.boardStamp(ofFolder: directory.url) == snapshot.stamp)
        try Self.expectReadmeContains(Self.stampCheck)
    }

    @Test("A task that a session of a different host adds shows in the change stream of the folder")
    func newTaskShowsInFolderStream() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let changes = try await host.boardChanges(inFolder: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let uri = try await CrossRepoFixture.addTask(with: "", on: graph)
        let added = try BoardFolderChangesTests.taskID(ofURI: uri)
        let boardDirectory = EventLog(repositoryAt: directory.url).directory
        let shows = try await BoardFolderChangesTests.waitsForChange(of: changes, ofTask: added, at: boardDirectory)
        await graph.close()
        await host.close()
        #expect(shows)
        try Self.expectReadmeContains(Self.boardChangesCall)
    }

    @Test("A cancel of the task that reads the change stream ends its loop")
    func cancelEndsLoopOfFolderStream() async throws {
        let directory = try TemporaryDirectory()
        let changes = try await KanbanHost.testProcess.boardChanges(inFolder: directory.url)
        defer { withExtendedLifetime(directory) {} }
        let follower = Task {
            for await _ in changes {}
            return Task.isCancelled
        }
        follower.cancel()
        let ended = try await HostTasksTests.requireValue(
            of: follower, waitingFor: "the end of the loop over the change stream, after its cancel")
        #expect(ended)
        try Self.expectReadmeContains(Self.followerCancel)
    }

    // MARK: - Example 7: the layout of .kanban/

    @Test("The README layout of .kanban/ names each entry that a board can have")
    func readmeLayoutNamesBoardEntries() throws {
        let layout = try #require(try Self.readmeBlocks(of: .text).first, "README.md must have a text block")
        let lines = layout.split(separator: "\n").dropFirst()
        let entries = lines.compactMap { line in
            line.split(separator: " ").first?.split(separator: "/").first.map(String.init)
        }
        let unionLine = try #require(EventLog.gitFiles[EventLog.gitattributesFileName])
        #expect(Set(entries) == Self.boardEntries)
        #expect(layout.contains(unionLine.trimmingCharacters(in: .newlines)))
    }

    @Test("After the examples, each entry of .kanban/ is in the README layout")
    func boardEntriesAreInLayout() async throws {
        let board = try await ExampleBoard()
        try Self.expectNoErrors(try await Self.addFirstTask(on: board.graph))
        try Self.expectNoErrors(try await Self.executeAsPerson(Self.secondBugMutation, on: board.graph))
        await board.graph.close()
        let entries = try FileManager.default.contentsOfDirectory(atPath: board.boardDirectory.path)
        #expect(Set(entries).isSubset(of: Self.boardEntries), "\(entries)")
    }

    // MARK: - Each GraphQL document of the README

    @Test("Each Swift code block of the README runs only documents that this suite runs")
    func eachSwiftDocumentIsRun() throws {
        let documents = try Self.readmeBlocks(of: .swift).flatMap(Self.multilineStrings(in:))
        #expect(Set(documents) == Self.swiftDocuments)
    }

    @Test("Each graphql code block of the README runs with no errors on a board in a git repo with no remote")
    func eachGraphQLBlockRuns() async throws {
        let blocks = try Self.readmeBlocks(of: .graphql)
        let board = try await ExampleBoard()
        try Self.expectNoErrors(try await Self.addFirstTask(on: board.graph))
        for block in blocks {
            try Self.expectNoErrors(try await Self.response(to: block, on: board.graph, boardAt: board.boardDirectory))
        }
        await board.graph.close()
        #expect(!blocks.isEmpty)
        #expect(FileManager.default.fileExists(atPath: board.boardDirectory.path))
    }

    /// Runs one GraphQL document: a subscription with `subscribe`, and each other document with `execute`.
    ///
    /// A subscription gets one event: the change of ``secondBugMutation``.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - graph: The engine.
    ///   - board: The board folder of the engine. The failure message at the time limit of ``FolderEventWait`` names
    ///     it.
    /// - Returns: The response, or the first event of a subscription.
    /// - Throws: An error when a subscription sends no event, or ``FolderEventTimeout`` when the event does not come
    ///   before the time limit.
    private static func response(
        to document: String,
        on graph: KanbanGraph,
        boardAt board: URL
    ) async throws -> String {
        let operation = try #require(try parse(source: document).definitions.first as? OperationDefinition)
        guard operation.operation == .subscription else {
            return try await KanbanGraphTests.execute(document, on: graph)
        }
        let stream = try await SubscriptionTests.subscribe(document, on: graph)
        try expectNoErrors(try await executeAsPerson(secondBugMutation, on: graph))
        let events = try await SubscriptionTests.events(SubscriptionTests.oneEvent, of: stream, afterChangeAt: board)
        return try #require(events.first, "the subscription \(document) must send one event")
    }
}
