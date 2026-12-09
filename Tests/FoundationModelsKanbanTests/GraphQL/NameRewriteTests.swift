import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the name rewrite of a parsed document (plan.md §4.5, §12 items 14 and 16): each position of a name, the
/// response key, ties, the root move, the root query verbs, the verbs for the noun `board`, and the archive and restore
/// verbs.
///
/// The position tests run the rewriter on the public schema and read the text that it gives. The other tests run the
/// document through the public schema or an engine.
@Suite("Name rewrite of a document", .watcherBudget)
struct NameRewriteTests {
    /// A forgiving ref of a task. The position tests do not run the document, so the ref names no task.
    private static let taskRef = "^aaaaaaa"

    /// The selection of the root query tests: the fields of a task list.
    private static let taskListSelection = " { items { id title } nextCursor }"

    /// The key of the `board` field that the rewrite adds around the first moved root field.
    private static let firstMoveKey = "_kanbanRoot0"

    /// A query with the root field `tasks` in an inline fragment on the query type.
    private static let inlineFragmentQuery = "{ ... on Query { columns { items { name } } } }"

    /// A query with the root field `columns` in a fragment definition on the query type.
    private static let fragmentDefinitionQuery = "{ ...Q } fragment Q on Query { columns { items { name } } }"

    /// A filter that does not parse.
    static let invalidFilter = "&&"

    /// The selection of a task field that gives the names of its tags.
    private static let tagNamesSelection = "{ tags { name } }"

    // MARK: - Helpers

    /// Gives the end of a response that has one rewrite in `extensions.rewrites`.
    ///
    /// - Parameter rewrite: The JSON object text of the rewrite.
    /// - Returns: The text after `data` in the response.
    private static func extensionsSuffix(rewrite: String) -> String {
        #","extensions":{"rewrites":[\#(rewrite)]}}"#
    }

    /// Runs the rewriter of the public schema with the kanban name rules on a document.
    ///
    /// - Parameter document: The GraphQL document.
    /// - Returns: The rewritten document.
    /// - Throws: A `GraphQLError` when the document does not parse.
    static func rewritten(from document: String) throws -> RewrittenDocument {
        try DocumentRewriter(for: PublicSchema().schema.schema, rules: .kanban).rewrittenDocument(from: document)
    }

    /// Gives the text that the rewrite makes for one changed name of a selection field: the name of the caller as
    /// the alias, and the canonical name.
    ///
    /// - Parameters:
    ///   - written: The name that the caller wrote.
    ///   - canonical: The canonical name.
    /// - Returns: The field text, for example `taskAdd: addTask`.
    private static func aliased(_ written: String, as canonical: String) -> String {
        "\(written): \(canonical)"
    }

    /// Makes a mutation field that adds a task with ``AddUpdateTaskTests/title``, with a different mutation name.
    ///
    /// - Parameter name: The mutation name that the caller writes, for example `taskAdd`.
    /// - Returns: The field, with the selection ``AddUpdateTaskTests/idSelection``.
    private static func addTaskField(named name: String) -> String {
        name + AddUpdateTaskTests.addTask(with: "").dropFirst(MutationName.addTask.count)
    }

    /// Runs one `addTask` field with a mutation name on the fixture repo.
    ///
    /// - Parameter name: The mutation name that the caller writes.
    /// - Returns: The keys of `data` in the response, and the last patch of the added task.
    private static func addedTask(byMutationNamed name: String) async throws -> (keys: [String], patch: PatchInput?) {
        let directory = try TemporaryDirectory()
        let mutation = AddUpdateTaskTests.mutation(of: addTaskField(named: name))
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let patch = try AddUpdateTaskTests.lastPatch(of: AddUpdateTaskTests.firstTask(in: response), in: directory)
        return (try KanbanGraphTests.data(of: response).keys.sorted(), patch)
    }

    /// Gives the `errors` list of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The errors.
    /// - Throws: An error when the response has no `errors` list.
    static func errors(of response: String) throws -> [[String: Any]] {
        try #require(KanbanGraphTests.object(of: response)["errors"] as? [[String: Any]])
    }

    /// Gives the `extensions.code` of each error of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The codes, in the order of the errors.
    /// - Throws: An error when the response has no `errors` list.
    static func errorCodes(of response: String) throws -> [String] {
        try errors(of: response).compactMap { error in
            (error["extensions"] as? [String: Any])?["code"] as? String
        }
    }

    /// Gives the message of the first error of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The message.
    private static func firstErrorMessage(of response: String) throws -> String {
        try #require(errors(of: response).first?["message"] as? String)
    }

    /// Runs a document and a reference document on one ``QueryFixture``, and expects the same `data` from both.
    ///
    /// - Parameters:
    ///   - document: The document under test.
    ///   - reference: The document that gives the expected result.
    ///   - key: The key of the expected result in the `data` of the reference, or `nil` for all of `data`.
    ///   - search: The task search of the two calls. The default search has no task.
    /// - Returns: The `data` of the document under test.
    /// - Throws: An error when a response has no `data` object, or the reference has no object at `key`.
    @discardableResult
    private static func expectSameData(
        of document: String,
        as reference: String,
        under key: String? = nil,
        searchingWith search: TaskSearch = TaskSearch(embeddingWith: nil)
    ) async throws -> [String: Any] {
        let fixture = try QueryFixture()
        let actual = try await KanbanGraphTests.data(of: fixture.respond(to: document, searchingWith: search))
        var expected = try await KanbanGraphTests.data(of: fixture.respond(to: reference, searchingWith: search))
        if let key {
            expected = try #require(expected[key] as? [String: Any])
        }
        #expect(NSDictionary(dictionary: actual).isEqual(to: expected))
        return actual
    }

    /// Runs task mutations in sequence on the task of a fixture repo, through `execute`, and examines the delete
    /// flag of the last patch of the task.
    ///
    /// - Parameters:
    ///   - names: The mutation names, in the sequence that they run.
    ///   - isDelete: The delete flag that the last patch must have.
    /// - Returns: `true` when the last patch of the task has the delete flag `isDelete`.
    /// - Throws: An error when the fixture repo cannot be made, or a mutation cannot run.
    private static func lastPatch(afterRunning names: [String], isDelete: Bool) async throws -> Bool {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        for name in names {
            _ = try await CommentTests.run(TaskOperationTests.taskField(name, of: fixture.task), on: fixture.graph)
        }
        return try ColumnActorTests.lastPatch(of: .task(fixture.task), isDelete: isDelete, in: directory)
    }

    // MARK: - Top-level mutation

    @Test(
        "A top-level mutation name in a different case, style, number, word order, or spelling gets the canonical name",
        arguments: [("AddTask", "addTask"), ("add_task", "addTask"), ("addTasks", "addTask"), ("taskAdd", "addTask"),
                    ("addTsk", "addTask"), ("createTask", "addTask")]
    )
    func topLevelMutationGetsCanonicalName(written: String, canonical: String) throws {
        let rewritten = try Self.rewritten(from: #"mutation { \#(written)(input: { title: "t" }) { id } }"#)
        let field = Self.aliased(written, as: canonical)
        #expect(rewritten.text == #"mutation { \#(field)(input: { title: "t" }) { id } }"#)
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: canonical, path: [written])])
    }

    @Test("A mutation that the caller gave an alias keeps the alias")
    func callerAliasIsKept() throws {
        let rewritten = try Self.rewritten(from: #"mutation { x: taskAdd(input: { title: "t" }) { id } }"#)
        #expect(rewritten.text == #"mutation { x: addTask(input: { title: "t" }) { id } }"#)
        #expect(rewritten.rewrites == [NameRewrite(from: "taskAdd", to: "addTask", path: ["x"])])
    }

    // MARK: - Field in a selection

    @Test(
        "A selection field in a different case, style, number, alias, or spelling gets the canonical name",
        arguments: [("Title", "title"), ("short_id", "shortId"), ("tag", "tags"), ("desc", "body"), ("titl", "title"),
                    ("label", "tags"), ("labels", "tags")]
    )
    func selectionFieldGetsCanonicalName(written: String, canonical: String) throws {
        let rewritten = try Self.rewritten(from: #"{ board { task(id: "\#(Self.taskRef)") { \#(written) } } }"#)
        let field = Self.aliased(written, as: canonical)
        #expect(rewritten.text == #"{ board { task(id: "\#(Self.taskRef)") { \#(field) } } }"#)
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: canonical, path: ["board", "task", written])])
    }

    @Test("A selection field that the caller gave an alias keeps the alias")
    func selectionAliasIsKept() throws {
        let rewritten = try Self.rewritten(from: "{ board { label: Name } }")
        #expect(rewritten.text == "{ board { label: name } }")
        #expect(rewritten.rewrites == [NameRewrite(from: "Name", to: "name", path: ["board", "label"])])
    }

    @Test("A field in an inline fragment gets the canonical name of the type of the fragment")
    func inlineFragmentFieldGetsCanonicalName() throws {
        let rewritten = try Self.rewritten(from: #"{ node(id: "\#(Self.taskRef)") { ... on Task { Title } } }"#)
        #expect(rewritten.text == #"{ node(id: "\#(Self.taskRef)") { ... on Task { Title: title } } }"#)
    }

    // MARK: - Argument and input field

    @Test(
        "An argument in a different case, style, number, alias, or spelling gets the canonical name",
        arguments: [("tasks", "Filter", "filter"), ("task", "task_id", "id"), ("tasks", "filters", "filter"),
                    ("tasks", "filtr", "filter")]
    )
    func argumentGetsCanonicalName(field: String, written: String, canonical: String) throws {
        let rewritten = try Self.rewritten(from: #"{ board { \#(field)(\#(written): "x") { __typename } } }"#)
        #expect(rewritten.text == #"{ board { \#(field)(\#(canonical): "x") { __typename } } }"#)
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: canonical, path: ["board", field, written])])
    }

    @Test(
        "An input field in a different case, style, number, alias, or spelling gets the canonical name",
        arguments: [("Title", "title"), ("depends_on", "dependsOn"), ("tag", "tags"), ("desc", "body"),
                    ("titl", "title"), ("label", "tags"), ("labels", "tags")]
    )
    func inputFieldGetsCanonicalName(written: String, canonical: String) throws {
        let rewritten = try Self.rewritten(from: #"mutation { addTask(input: { \#(written): "x" }) { id } }"#)
        #expect(rewritten.text == #"mutation { addTask(input: { \#(canonical): "x" }) { id } }"#)
        let path = ["addTask", "input", written]
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: canonical, path: path)])
    }

    @Test("The task_id and status input fields of moveTask get id and column")
    func moveTaskInputAliases() throws {
        let rewritten = try Self.rewritten(
            from: #"mutation { moveTask(input: { task_id: "a", status: "b" }) { id } }"#
        )
        #expect(rewritten.text == #"mutation { moveTask(input: { id: "a", column: "b" }) { id } }"#)
    }

    // MARK: - Enum value

    @Test(
        "An enum value in a different case, number, or spelling gets the canonical value",
        arguments: [("task", "TASK"), ("Comment", "COMMENT"), ("Comments", "COMMENT"), ("COMENT", "COMMENT")]
    )
    func enumValueGetsCanonicalValue(written: String, canonical: String) throws {
        let rewriter = DocumentRewriter(for: try Self.enumArgumentSchema(), rules: .kanban)
        let rewritten = try rewriter.rewrittenDocument(from: "fragment F on Query { nodes(type: [\(written)]) }")
        #expect(rewritten.text == "fragment F on Query { nodes(type: [\(canonical)]) }")
        let path = ["F", "nodes", "type", written]
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: canonical, path: path)])
    }

    /// Makes a schema with one enum argument. The public schema has no enum argument, so the enum value test uses
    /// this schema: the query field `nodes` takes `type: [NodeType]`, with the values of the `NodeType` output enum.
    ///
    /// - Returns: The schema.
    /// - Throws: An error from GraphQL when a type is not valid.
    private static func enumArgumentSchema() throws -> GraphQLSchema {
        let nodeType = try GraphQLEnumType(
            name: "NodeType",
            values: [
                "BOARD": GraphQLEnumValue(value: "BOARD"),
                "COLUMN": GraphQLEnumValue(value: "COLUMN"),
                "TASK": GraphQLEnumValue(value: "TASK"),
                "TAG": GraphQLEnumValue(value: "TAG"),
                "ACTOR": GraphQLEnumValue(value: "ACTOR"),
                "COMMENT": GraphQLEnumValue(value: "COMMENT"),
            ]
        )
        let nodes = GraphQLField(type: GraphQLString, args: ["type": GraphQLArgument(type: GraphQLList(nodeType))])
        return try GraphQLSchema(query: GraphQLObjectType(name: "Query", fields: ["nodes": nodes]))
    }

    // MARK: - Root query field

    @Test(
        "A root query field that only Board has moves into board",
        arguments: [("columns", "columns", " { name }"), ("Columns", "columns", " { name }"),
                    ("next_task", "nextTask", " { id }"), ("summaries", "summary", " { total }"),
                    ("description", "body", ""), ("colunns", "columns", " { name }"),
                    ("history", "history", " { txn }"), ("getColumn", "column", #"(id: "todo") { name }"#),
                    ("listColumns", "columns", " { name }"), ("next", "nextTask", " { id }")]
    )
    func rootFieldMovesIntoBoard(written: String, canonical: String, selection: String) throws {
        let rewritten = try Self.rewritten(from: "{ \(written)\(selection) }")
        let field = written == canonical ? written : Self.aliased(written, as: canonical)
        #expect(rewritten.text == "{ \(Self.firstMoveKey): board { \(field)\(selection) } }")
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: "board.\(canonical)", path: [written])])
    }

    @Test(
        "The root fields of the noun task stay at the root (divergence.md §36)",
        arguments: ["{ tasks { nextCursor } }", #"{ task(id: "x") { title } }"#,
                    #"{ searchTasks(query: "x", first: 1) { nextCursor } }"#]
    )
    func taskRootFieldStaysAtRoot(document: String) throws {
        let rewritten = try Self.rewritten(from: document)
        #expect(rewritten.text == document)
        #expect(rewritten.rewrites.isEmpty)
    }

    @Test(
        "A root query field in an inline fragment or a fragment definition on the query type moves into board",
        arguments: [
            (Self.inlineFragmentQuery,
             "{ ... on Query { \(Self.firstMoveKey): board { columns { items { name } } } } }", ["columns"]),
            ("{ ... { columns { items { name } } } }",
             "{ ... { \(Self.firstMoveKey): board { columns { items { name } } } } }", ["columns"]),
            (Self.fragmentDefinitionQuery,
             "{ ...Q } fragment Q on Query { \(Self.firstMoveKey): board { columns { items { name } } } }",
             ["Q", "columns"]),
        ]
    )
    func fragmentRootFieldMovesIntoBoard(document: String, text: String, path: [String]) throws {
        let rewritten = try Self.rewritten(from: document)
        #expect(rewritten.text == text)
        #expect(rewritten.rewrites == [NameRewrite(from: "columns", to: "board.columns", path: path)])
    }

    @Test(
        "A root query field in a fragment on the query type gives the same result as at the root, under data.columns",
        arguments: [Self.inlineFragmentQuery, Self.fragmentDefinitionQuery]
    )
    func fragmentRootFieldGivesRootResult(document: String) async throws {
        let fragmentData = try await Self.expectSameData(of: document, as: "{ columns { items { name } } }")
        #expect(fragmentData.keys.sorted() == ["columns"])
    }

    @Test(
        "Two moved root fields with one response key give the merged result of board { tasks }, under data.tasks",
        arguments: ["{ tasks { nextCursor } ... on Query { tasks { items { id } } } }",
                    "{ tasks { nextCursor } tasks { items { id } } }"]
    )
    func sameKeyRootFieldsGiveMergedResult(document: String) async throws {
        try await Self.expectSameData(
            of: document,
            as: "{ board { tasks { nextCursor items { id } } } }",
            under: "board"
        )
    }

    @Test("A root field of the query type stays at the root", arguments: ["Board", "getBoard", "showBoard"])
    func queryFieldStaysAtRoot(written: String) throws {
        let rewritten = try Self.rewritten(from: "{ \(written) { name } }")
        #expect(rewritten.text == "{ \(written): board { name } }")
        #expect(rewritten.rewrites == [NameRewrite(from: written, to: "board", path: [written])])
    }

    @Test(
        "A root query verb in an inline fragment or a fragment definition on the query type moves into board",
        arguments: [
            ("{ ... on Query { listColumns { items { name } } } }",
             "{ ... on Query { \(Self.firstMoveKey): board { listColumns: columns { items { name } } } } }",
             ["listColumns"]),
            ("{ ...Q } fragment Q on Query { listColumns { items { name } } }",
             "{ ...Q } fragment Q on Query { \(Self.firstMoveKey): board { listColumns: columns { items { name } } } }",
             ["Q", "listColumns"]),
        ]
    )
    func fragmentQueryVerbMovesIntoBoard(document: String, text: String, path: [String]) throws {
        let rewritten = try Self.rewritten(from: document)
        #expect(rewritten.text == text)
        #expect(rewritten.rewrites == [NameRewrite(from: "listColumns", to: "board.columns", path: path)])
    }

    @Test("{ getTask(id:) { title } } gives the title of the task under getTask")
    func getTaskGivesTask() async throws {
        let ref = QueryFixture.sigilRef(of: ReadinessFixture.first)
        let data = try await Self.expectSameData(
            of: #"{ getTask(id: "\#(ref)") { title } }"#,
            as: #"{ board { getTask: task(id: "\#(ref)") { title } } }"#,
            under: "board"
        )
        #expect(data as? [String: [String: String]] == ["getTask": ["title": QueryFixture.firstTitle]])
    }

    @Test("{ listTasks { … } } gives the result of board { tasks }, under data.listTasks")
    func listTasksGivesTasks() async throws {
        let data = try await Self.expectSameData(
            of: "{ listTasks\(Self.taskListSelection) }",
            as: "{ board { listTasks: tasks\(Self.taskListSelection) } }",
            under: "board"
        )
        #expect(data.keys.sorted() == ["listTasks"])
    }

    @Test("{ listTasks { items { id } } } gives the id of each task of board { tasks }, under data.listTasks.items")
    func listTasksItemsGivesEachTask() async throws {
        let data = try await Self.expectSameData(
            of: "{ listTasks { items { id } } }",
            as: "{ board { listTasks: tasks { items { id } } } }",
            under: "board"
        )
        let listTasks = try #require(data["listTasks"] as? [String: Any])
        let nodes = try #require(listTasks["items"] as? [[String: String]])
        #expect(nodes.count == QueryResolverTests.taskCount)
    }

    @Test("{ getBoard { name } } gives the name of the board under getBoard")
    func getBoardGivesBoard() async throws {
        let data = try await KanbanGraphTests.data(of: QueryFixture().respond(to: "{ getBoard { name } }"))
        #expect(data as? [String: [String: String]] == ["getBoard": ["name": QueryFixture.boardName]])
    }

    @Test("{ search(query:) { … } } gives the hits of board { searchTasks }, under data.search")
    func searchGivesSearchTasks() async throws {
        let arguments = #"(query: "\#(TaskSearchTests.titleWord)", first: 1) { items { task { title } } }"#
        let data = try await Self.expectSameData(
            of: "{ search\(arguments) }",
            as: "{ board { search: searchTasks\(arguments) } }",
            under: "board",
            searchingWith: QueryFixture().makeSearch()
        )
        let page = try #require(data["search"] as? [String: Any])
        #expect(try !#require(page["items"] as? [Any]).isEmpty)
    }

    @Test("{ next { id } } gives the result of board { nextTask }, under data.next")
    func nextGivesNextTask() async throws {
        let data = try await Self.expectSameData(
            of: "{ next { id } }",
            as: "{ board { next: nextTask { id } } }",
            under: "board"
        )
        #expect(data.keys.sorted() == ["next"])
    }

    @Test("{ tasks } gives the same result as { board { tasks } }, under data.tasks")
    func rootTasksGivesBoardTasksResult() async throws {
        try await Self.expectSameData(
            of: "{ tasks\(Self.taskListSelection) }",
            as: "{ board { tasks\(Self.taskListSelection) } }",
            under: "board"
        )
    }

    @Test("The response of a root move has the move in extensions.rewrites")
    func rootMoveIsInExtensions() async throws {
        let response = try await QueryFixture().respond(to: "{ summary { total } }")
        let rewrites = #""extensions":{"rewrites":[{"from":"summary","to":"board.summary","path":["summary"]}]}"#
        #expect(response.hasPrefix(#"{"data":{"summary":{"total":"#), "\(response)")
        #expect(response.hasSuffix(",\(rewrites)}"), "\(response)")
    }

    @Test("An error in a moved root field has the path that the caller wrote")
    func movedFieldErrorHasCallerPath() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ tasks(filter: "\#(Self.invalidFilter)") { nextCursor } }"#
        )
        #expect(try Self.errors(of: response).first?["path"] as? [String] == ["tasks"])
        // The root field `tasks` is not null (catalog contract: `TaskPage!`), so its error makes `data` null. The
        // response then has no `data` key, as each response with no data has.
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
    }

    // MARK: - Ties and no match

    @Test("A tie gives an error that lists the matches, and the document does not run")
    func tieGivesErrorWithMatches() async throws {
        let response = try await QueryFixture().respond(to: "{ board { taskz } }")
        let message = #"The name "taskz" matches more than one name: task, tasks. Use one of these names."#
        #expect(try Self.firstErrorMessage(of: response) == message)
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil)
    }

    @Test("A name with no match gives the did-you-mean error of validation")
    func noMatchGivesValidationError() async throws {
        let response = try await QueryFixture().respond(to: "{ board { nmae } }")
        let message = try Self.firstErrorMessage(of: response)
        #expect(message.hasPrefix(#"Cannot query field "nmae" on type "Board". Did you mean"#))
    }

    @Test("The removed Task field blocks gives the unknown-field error of validation, and the document does not run")
    func removedBlocksFieldGivesValidationError() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ board { task(id: "\#(ReadinessFixture.first)") { blocks { id } } } }"#
        )
        let message = try Self.firstErrorMessage(of: response)
        #expect(message.hasPrefix(#"Cannot query field "blocks" on type "Task"."#))
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil)
    }

    @Test("A validation error after a rewrite has the location in the text that the caller wrote")
    func validationErrorHasCallerLocation() async throws {
        let document = "{ board { Name nmae } }"
        let response = try await QueryFixture().respond(to: document)
        let location = try #require((Self.errors(of: response).first?["locations"] as? [[String: Int]])?.first)
        let column = try #require(document.range(of: "nmae")).lowerBound.utf16Offset(in: document) + 1
        #expect(location == ["line": 1, "column": column])
    }

    // MARK: - Through execute

    @Test("taskAdd, addTask, and createTask write the same patches, under the response key that the caller wrote")
    func mutationSpellingsWriteSamePatches() async throws {
        let taskAdd = try await Self.addedTask(byMutationNamed: "taskAdd")
        let addTask = try await Self.addedTask(byMutationNamed: "addTask")
        let createTask = try await Self.addedTask(byMutationNamed: "createTask")
        #expect([taskAdd.keys, addTask.keys, createTask.keys] == [["taskAdd"], ["addTask"], ["createTask"]])
        #expect(addTask.patch != nil)
        #expect(taskAdd.patch == addTask.patch)
        #expect(createTask.patch == addTask.patch)
    }

    @Test("The response of a rewritten mutation has the rewrite in extensions.rewrites")
    func mutationRewriteIsInExtensions() async throws {
        let response = try await ColumnActorTests.respond(
            to: AddUpdateTaskTests.mutation(of: Self.addTaskField(named: "taskAdd")),
            onFixtureIn: try TemporaryDirectory()
        )
        // The id of the added task is a new ULID on each run, so the test reads it from the response.
        let task = try AddUpdateTaskTests.firstTask(in: response)
        let added = #"{"data":{"taskAdd":{"id":"\#(ColumnActorTests.id(of: .task(task)))"}}"#
        let rewrite = #"{"from":"taskAdd","path":["taskAdd"],"to":"addTask"}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == added + Self.extensionsSuffix(rewrite: rewrite))
    }

    @Test("tagTask with the input field label tags the task, and the response has label to tags in extensions.rewrites")
    func labelInputFieldIsInExtensions() async throws {
        let label = "label: \(AddUpdateTaskTests.list(of: [TagMutationTests.bug]))"
        let field = TaskOperationTests.taskField(
            MutationName.tagTask,
            of: try AddUpdateTaskTests.fixtureTask(),
            with: label,
            selecting: Self.tagNamesSelection
        )
        let response = try await ColumnActorTests.respond(
            to: AddUpdateTaskTests.mutation(of: field),
            onFixtureIn: try TemporaryDirectory()
        )
        let tagged = #"{"data":{"tagTask":{"tags":[{"name":"\#(TagMutationTests.bug)"}]}}"#
        let rewrite = #"{"from":"label","path":["tagTask","input","label"],"to":"tags"}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == tagged + Self.extensionsSuffix(rewrite: rewrite))
    }

    @Test("createBoard and newBoard run initBoard through execute, under the response key that the caller wrote",
          arguments: ["createBoard", "newBoard"])
    func createAndNewBoardRunInitBoard(name: String) async throws {
        let directory = try TemporaryDirectory()
        let mutation = "mutation { \(name)(\(BoardMutationTests.boardInput)) { name body } }"
        let (root, response) = try await BoardMutationTests.execute(mutation, onEmptyRepoIn: directory)
        let rewrite = #"{"from":"\#(name)","path":["\#(name)"],"to":"initBoard"}"#
        let data = #"{"data":{"\#(name)":\#(BoardMutationTests.boardJSON)}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == data + Self.extensionsSuffix(rewrite: rewrite))
        #expect(try BoardMutationTests.storedRefs(inRepoAt: root) == BoardMutationTests.initializedRefs)
    }

    @Test("rmTask runs trashTask through execute")
    func rmTaskRunsTrashTask() async throws {
        #expect(try await Self.lastPatch(afterRunning: ["rmTask"], isDelete: true))
    }

    /// The GraphQL toolkit of FoundationModelsExtras takes out the definition of a variable that the operation never
    /// reads, with an `UNUSED_VARIABLE` warning (divergence.md §14). Thus validation does not fail the call.
    @Test("A variable that the operation does not read goes out with a warning")
    func unreadVariableGoesOutWithWarning() throws {
        let rewritten = try Self.rewritten(from: #"mutation ($u: String) { addTask(input: { title: "x" }) { title } }"#)
        #expect(rewritten.text == #"mutation  { addTask(input: { title: "x" }) { title } }"#)
        #expect(rewritten.warnings.map(\.code).contains(DocumentRewriter.unreadVariableWarningCode))
    }

    // MARK: - Warnings of a failed call

    /// The start of a mutation with a variable that the operation does not read: the rewrite gives its warning.
    private static let unreadVariableMutation = "mutation ($u: String) "

    /// Expects that the response of a failed call has one error with a code, and the one warning of the variable of
    /// ``unreadVariableMutation``.
    ///
    /// - Parameters:
    ///   - code: The code of the error.
    ///   - response: The response JSON text.
    /// - Throws: An error when the response has no `errors` list or no warnings.
    private static func expectFailure(coded code: String, withUnreadVariableWarningIn response: String) throws {
        let errors = try errors(of: response)
        #expect(errors.count == 1, "\(response)")
        #expect(errors.first.flatMap(ErrorCoverageTests.code(of:)) == code, "\(response)")
        let warnings = try ResponseWarningsTests.warnings(of: response)
        #expect(warnings.map(\.code) == [DocumentRewriter.unreadVariableWarningCode], "\(response)")
    }

    @Test("A warning of the rewrite in a call whose field fails stays in the response, and the next call gives none")
    func rewriteWarningInFailedFieldStays() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let update = #"updateTask(input: { id: "\#(AddUpdateTaskTests.unknownTask)" }) { id }"#
        let failed = try await KanbanGraphTests.execute(Self.unreadVariableMutation + "{ \(update) }", on: graph)
        try Self.expectFailure(coded: "NOT_FOUND", withUnreadVariableWarningIn: failed)
        let next = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        #expect(try UnreadableRelatedBoardTests.hasNoWarning(next), "\(next)")
    }

    @Test("A warning of the rewrite in a BOARD_BUSY call stays in the response, and the next call gives none")
    func rewriteWarningInBusyCallStays() async throws {
        let (harness, clock) = try AgentPlanPostTests.makeHarnessWithOtherProcess()
        try await harness.addTask(titled: AgentPlanPostTests.firstTitle)
        clock.arm(.writingAtEachRead)
        let add = #"addTask(input: { title: "\#(AgentPlanPostTests.secondTitle)" }) { id }"#
        let busy = try await harness.call(Self.unreadVariableMutation + "{ \(add) }")
        clock.arm(.idle)
        try Self.expectFailure(coded: "BOARD_BUSY", withUnreadVariableWarningIn: busy)
        let next = try await harness.call(AgentPlanPostTests.addTask(titled: AgentPlanPostTests.secondTitle))
        #expect(try UnreadableRelatedBoardTests.hasNoWarning(next), "\(next)")
    }
}
