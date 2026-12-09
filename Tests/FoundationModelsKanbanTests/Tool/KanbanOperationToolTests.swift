import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL
import Operations
import Testing

@testable import FoundationModelsKanban

/// Tests the tool `kanban` in its operation form (catalog contract, the noun `task`). The tool has no model operation:
/// each operation is GraphQL only, and a model uses the `graphql` tool, group `kanban`. Each operation gives the
/// answer of its endpoint field, the tool and the endpoint conform to the catalog contract, each operation that
/// changes something says what it changes, and a page fits the room of one tool result.
///
/// Each test uses the fixture board of ``TaskPageTests``: 11 tasks in the column `todo`.
@Suite("The tool kanban: the GraphQL-only operations of the noun task", .watcherBudget)
struct KanbanOperationToolTests {
    /// A sink that drops each event.
    private struct NoSink: OperationEventSink {
        func post(event: OperationEvent) async {}
    }

    /// Makes the tool over the fixture board.
    ///
    /// - Parameter directory: The repo directory.
    /// - Returns: The tool.
    static func makeTool(in directory: TemporaryDirectory) async throws -> KanbanOperationTool {
        try KanbanOperationTool(graph: try await TaskPageTests.makeGraph(in: directory))
    }

    /// Gives the answer of the tool to a JSON payload, through ``KanbanOperationTool/perform(_:)``: each operation has
    /// the exposure `.graphQL`, so only the full list of operations runs it, as the resolver of a group field does.
    ///
    /// - Parameters:
    ///   - json: The payload, for example `{"op": "list tasks"}`.
    ///   - tool: The tool.
    ///   - room: The room of the result in characters, or `nil` for no budget.
    /// - Returns: The JSON text of the answer.
    static func answer(
        _ json: String,
        of tool: KanbanOperationTool,
        room: Int? = nil,
        counting count: @escaping @Sendable (String) -> Int = { text in text.count },
        sink: (any OperationEventSink)? = nil
    ) async throws -> String {
        guard room != nil || sink != nil else {
            return try await tool.perform(GeneratedContent(json: json))
        }
        let budget = room.map { room in ModelTextBudget(tokensLeft: { room }, countTokens: { text in count(text) }) }
        let context = ToolContext(
            sessionID: .init(), runPlane: RunPlane(), sink: sink ?? NoSink(), tool: "kanban", op: "kanban",
            completionToken: "token", isCancelled: { false }, modelTextBudget: budget)
        return try await ToolContext.$current.withValue(context) {
            try await tool.perform(GeneratedContent(json: json))
        }
    }

    /// Gives the value of one field of the `data` of an endpoint answer as JSON text, as the tool gives it.
    ///
    /// - Parameters:
    ///   - field: The field.
    ///   - document: The document.
    ///   - tool: The tool, for its endpoint.
    /// - Returns: The JSON text, with sorted keys.
    static func endpointAnswer(_ field: String, of document: String, on tool: KanbanOperationTool) async throws
        -> String
    {
        let response = try await KanbanGraphTests.execute(document, on: tool.graph)
        let value = try #require(KanbanGraphTests.data(of: response)[field], "\(response)")
        return try KanbanToolJSON.text(value)
    }

    /// Tells if two JSON texts hold the same value. The encoder of the tool writes `\/` where the endpoint writes `/`,
    /// so the test compares the values, not the texts.
    ///
    /// - Parameters:
    ///   - first: A JSON text.
    ///   - second: A JSON text.
    /// - Returns: `true` for the same value.
    static func sameJSON(_ first: String, _ second: String) throws -> Bool {
        let options: JSONSerialization.ReadingOptions = [.fragmentsAllowed]
        let one = try JSONSerialization.jsonObject(with: Data(first.utf8), options: options)
        let two = try JSONSerialization.jsonObject(with: Data(second.utf8), options: options)
        return (one as AnyObject).isEqual(two)
    }

    /// Gives one value of a JSON object text.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - json: The JSON text.
    /// - Returns: The value.
    static func value(_ key: String, in json: String) throws -> Any? {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])[key]
    }

    // MARK: - The contract

    /// The problems of the column `.trash` of the catalog contract that later steps of the Trash correct, each with
    /// its reason (card ^36r4bnk). The test fails when one of them goes away, so that the list then gets shorter.
    ///
    /// - `uncovered`: the board has no layers, so no lower copy of a task can show after a trash. The field waits for
    ///   a decision of the coordinator.
    /// - `empty trash`: the old check asks for a tool operation `empty trash`, but the board is GraphQL only. A model
    ///   empties the Trash with the field `emptyTrash` of the group `kanban`. The old check goes at step 4 of the move
    ///   to the unified namespace.
    static let pendingTrashProblems = [
        "The item type Task has no field uncovered.",
        "The tool has no operation empty trash.",
    ]

    /// The problems of the alias check of the catalog contract that the strict names of the endpoint give (the user's
    /// ruling of 2026-12-09, divergence.md §49). The contract asks the endpoint to read each alias of the noun table,
    /// and the endpoint reads none. The check is in FoundationModelsExtras, so only a change of Extras removes these
    /// problems. The test fails when one of them goes away, so that the list then gets shorter.
    static let strictNameProblems = toolParameterProblems + endpointAliasProblems

    /// The parameter aliases of the operations of the tool that the endpoint does not read.
    private static let toolParameterProblems = [
        ("limit", "limit", "list tasks", "argument first of Query.tasks"),
        ("cursor", "cursor", "list tasks", "argument after of Query.tasks"),
        ("tag", "tags", "add task", "input field tags of Mutation.addTask"),
        ("text", "query", "search tasks", "argument query of Query.searchTasks"),
        ("q", "query", "search tasks", "argument query of Query.searchTasks"),
        ("limit", "limit", "search tasks", "argument first of Query.searchTasks"),
        ("cursor", "cursor", "search tasks", "argument after of Query.searchTasks"),
    ].map { alias, parameter, operation, target in
        "The alias \(alias) of the parameter \(parameter) of \(operation) is not an alias of the \(target)."
    } + [
        ("show task", "argument id of Query.task"), ("edit task", "input field id of Mutation.updateTask"),
        ("trash task", "input field id of Mutation.trashTask"),
        ("restore task", "input field id of Mutation.restoreTask"),
    ].flatMap { operation, target in
        ["name", "taskName", "taskId", "taskID"].map { alias in
            "The alias \(alias) of the parameter id of \(operation) is not an alias of the \(target)."
        }
    }

    /// The aliases of the root fields and of their arguments that the endpoint does not read.
    private static let endpointAliasProblems = [
        ("Mutation.addTask", "createTask"), ("Mutation.restoreTask", "untrashTask"),
        ("Mutation.restoreTask", "putBackTask"), ("Mutation.trashTask", "removeTask"),
        ("Mutation.trashTask", "deleteTask"), ("Mutation.updateTask", "editTask"), ("Query.searchTasks", "findTasks"),
        ("Query.task", "getTask"), ("Query.task", "showTask"), ("Query.tasks", "listTasks"),
        ("Query.tasks", "allTasks"),
        ("Subscription.changes", "taskChanges"), ("Subscription.changes", "tasksChanges"),
    ].map { field, alias in
        "The field \(field) has no alias \(alias)."
    } + [
        ("ids", "Mutation.emptyTrash", "id"), ("after", "Query.searchTasks", "cursor"),
        ("first", "Query.searchTasks", "limit"), ("query", "Query.searchTasks", "text"),
        ("query", "Query.searchTasks", "q"), ("after", "Query.tasks", "cursor"), ("first", "Query.tasks", "limit"),
        ("after", "Subscription.changes", "since"),
    ].map { argument, field, alias in
        "The argument \(argument) of \(field) has no alias \(alias)."
    }

    @Test("The tool and the endpoint conform to the catalog contract of the noun task")
    func conforms() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let problems = await GraphQLCatalogConformance.problems(
            tool: tool.operationTool, endpoint: tool.graph, rules: tool.graph.nameRules, noun: KanbanNoun.task,
            columns: [.search, .trash], hostMakesKey: true)
        await tool.graph.close()
        #expect(problems.sorted() == (Self.pendingTrashProblems + Self.strictNameProblems).sorted())
    }

    @Test("The group kanban and the tool pass the group check of the noun task, whose task keeps its id in the Trash")
    func groupConforms() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let problems = await GraphQLCatalogGroupConformance.problems(
            group: tool.graph.catalogGroup, tool: tool, noun: KanbanNoun.task, columns: KanbanGraph.catalogColumns,
            hostMakesKey: true)
        await tool.graph.close()
        #expect(problems == [])
    }

    /// The op strings of the operations of the tool: the operations of the noun `task` of the catalog contract.
    static let taskOperations = [
        "list tasks", "show task", "search tasks", "add task", "edit task", "trash task", "restore task", "tag task",
        "untag task",
    ]

    @Test("The operations of the tool are the operations of the noun task, and no operation runs a GraphQL document")
    func operationsAreTaskOperations() throws {
        #expect(try KanbanOperationTool.descriptorsForCheck().map(\.opString) == Self.taskOperations)
    }

    @Test("Each operation of the tool states the exposure graphQL: the board is GraphQL only")
    func eachOperationIsGraphQLOnly() throws {
        let descriptors = try KanbanOperationTool.descriptorsForCheck()
        #expect(descriptors.allSatisfy { descriptor in descriptor.statesExposure && descriptor.exposure == .graphQL })
    }

    @Test("The tool has no model operation, so a host gives a model no kanban tool")
    func noModelOperation() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let hasModelOperations = tool.operationTool.hasModelOperations
        await tool.graph.close()
        #expect(!hasModelOperations)
    }

    @Test("The group check gives no diagnostic: each operation states its exposure")
    func groupDiagnostics() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let lines = GraphQLCatalogGroupConformance.diagnostics(
            group: tool.graph.catalogGroup, tool: tool, noun: KanbanNoun.task)
        await tool.graph.close()
        #expect(lines == [])
    }

    @Test("A model call of an operation gives the corrective that names the group kanban and the graphql tool")
    func modelCallGivesGraphQLCorrective() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let answer = try await tool.call(arguments: GeneratedContent(json: #"{"op": "list tasks"}"#))
        await tool.graph.close()
        #expect(answer.contains("group `kanban`") && answer.contains("`graphql` tool"), "\(answer)")
    }

    @Test("The input of emptyTrash is EmptyTrashTasksInput!, and the SDL has no type EmptyTrashInput")
    func emptyTrashInputName() throws {
        let definitions = try parse(source: KanbanGraph.schemaSDL).definitions
        let objects = definitions.compactMap { definition in definition as? ObjectTypeDefinition }
        let mutation = try #require(objects.first { object in object.name.value == "Mutation" })
        let emptyTrash = try #require(mutation.fields.first { field in field.name.value == "emptyTrash" })
        let input = try #require(emptyTrash.arguments.first { argument in argument.name.value == "input" })
        let names = definitions.compactMap { definition in (definition as? any TypeDefinition)?.name.value }
        // The GraphQL printer gives the text of an AST node; it writes nothing to standard out.
        // swiftlint:disable:next no_direct_standard_out_logs
        #expect(GraphQL.print(ast: input.type) == "EmptyTrashTasksInput!" && !names.contains("EmptyTrashInput"))
    }

    @Test("Each operation that changes something has a first sentence, and no read-only operation has a write verb")
    func marks() throws {
        let descriptors = try KanbanOperationTool.descriptorsForCheck()
        #expect(OperationMarkCheck.operationsWithNoFirstSentence(in: descriptors) == [])
        #expect(OperationMarkCheck.readOnlyOperationsWithWriteVerb(in: descriptors) == [])
    }

    @Test(
        "Each operation declares what it does",
        arguments: [
            ("list tasks", [OperationFact.read]), ("show task", [.read]), ("search tasks", [.read]),
            ("add task", [.change]), ("edit task", [.change]), ("trash task", [.change]), ("restore task", [.change]),
            ("tag task", [.change]), ("untag task", [.change]),
        ]
    )
    func facts(op: String, facts: [OperationFact]) throws {
        let descriptor = try #require(try KanbanOperationTool.descriptorsForCheck().first { $0.opString == op })
        #expect(descriptor.facts == facts)
        #expect(descriptor.isReadOnly == (facts == [.read]))
    }

    // MARK: - Reads

    @Test(
        "A read of the tool gives the answer of its endpoint field",
        arguments: [
            (#"{"op": "list tasks"}"#, "tasks", "{ tasks \(KanbanToolSelection.taskPage) }"),
            (#"{"op": "show tasks"}"#, "tasks", "{ tasks \(KanbanToolSelection.taskPage) }"),
            (
                ##"{"op": "list tasks", "limit": 3, "filter": "#paged"}"##, "tasks",
                ##"{ tasks(first: 3, filter: "#paged") \##(KanbanToolSelection.taskPage) }"##
            ),
            (
                #"{"op": "search tasks", "query": "parser", "limit": 2}"#, "searchTasks",
                #"{ searchTasks(query: "parser", first: 2) \#(KanbanToolSelection.searchPage) }"#
            ),
            (
                #"{"op": "find tasks", "query": "parser"}"#, "searchTasks",
                #"{ searchTasks(query: "parser") \#(KanbanToolSelection.searchPage) }"#
            ),
        ]
    )
    func readsMirrorEndpoint(call: String, field: String, document: String) async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let toolAnswer = try await Self.answer(call, of: tool)
        let endpointAnswer = try await Self.endpointAnswer(field, of: document, on: tool)
        await tool.graph.close()
        #expect(try Self.sameJSON(toolAnswer, endpointAnswer), "\(toolAnswer)")
    }

    @Test("show task gives the task with its body, and an id that no task has gives NOT_FOUND")
    func showTask() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let list = try await Self.answer(#"{"op": "list tasks", "limit": 1}"#, of: tool)
        let items = try #require(try Self.value("items", in: list) as? [[String: Any]])
        let id = try #require(items.first?["id"] as? String)
        let shown = try await Self.answer(#"{"op": "show task", "id": "\#(id)"}"#, of: tool)
        let expected = try await Self.endpointAnswer(
            "task", of: #"{ task(id: "\#(id)") { \#(KanbanToolSelection.task) } }"#, on: tool)
        await #expect(throws: KanbanToolError.self) {
            _ = try await Self.answer(#"{"op": "show task", "id": "no-such-task"}"#, of: tool)
        }
        do {
            _ = try await Self.answer(#"{"op": "show task", "id": "no-such-task"}"#, of: tool)
        } catch let error as KanbanToolError {
            #expect(error.code == "NOT_FOUND")
        }
        await tool.graph.close()
        #expect(try Self.sameJSON(shown, expected), "\(shown)")
    }

    @Test("A cursor that is not a cursor of the list gives INVALID_CURSOR, and a limit below 1 gives INVALID_PAGE_SIZE")
    func pageErrors() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        var codes: [String] = []
        for call in [#"{"op": "list tasks", "cursor": "no cursor"}"#, #"{"op": "list tasks", "limit": 0}"#] {
            do {
                _ = try await Self.answer(call, of: tool)
            } catch let error as KanbanToolError {
                codes.append(error.code)
            }
        }
        await tool.graph.close()
        #expect(codes == ["INVALID_CURSOR", "INVALID_PAGE_SIZE"])
    }

    // MARK: - The room of a result

    @Test("A page with no room gives fewer tasks, and its nextCursor gives the tasks that the cut left out")
    func pageFitsRoom() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let whole = try await Self.answer(#"{"op": "list tasks", "limit": 100}"#, of: tool)
        let all = try #require(try Self.value("items", in: whole) as? [[String: Any]]).compactMap { $0["id"] as? String }
        // Room for about 3 tasks: the size of the page of 3.
        let three = try await Self.answer(#"{"op": "list tasks", "limit": 3}"#, of: tool)
        var seen: [String] = []
        var cursor: String?
        for _ in 0...all.count {
            let after = cursor.map { #", "cursor": "\#($0)""# } ?? ""
            let page = try await Self.answer(#"{"op": "list tasks", "limit": 100\#(after)}"#, of: tool, room: three.count)
            #expect(page.count <= three.count)
            seen += try #require(try Self.value("items", in: page) as? [[String: Any]]).compactMap { $0["id"] as? String }
            cursor = try Self.value("nextCursor", in: page) as? String
            if cursor == nil {
                break
            }
        }
        await tool.graph.close()
        #expect(seen == all)
    }

    @Test("A page whose one task has no room gives the task cut, fits the room, and keeps the cursor of the next task")
    func oneTaskCut() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let all = try await Self.answer(#"{"op": "list tasks", "limit": 100}"#, of: tool)
        let ids = try #require(try Self.value("items", in: all) as? [[String: Any]]).compactMap { $0["id"] as? String }
        // One less than the page of the one task, so the task has no room, and the cut part of the task is all that
        // the room leaves for it.
        let room = try await Self.answer(#"{"op": "list tasks", "limit": 1}"#, of: tool).count - 1
        let page = try await Self.answer(#"{"op": "list tasks", "limit": 3}"#, of: tool, room: room)
        let cut = try #require(try Self.value(KanbanToolContext.cutKey, in: page) as? String, "\(page)")
        let cursor = try #require(try Self.value("nextCursor", in: page) as? String, "\(page)")
        let next = try await Self.answer(#"{"op": "list tasks", "limit": 1, "cursor": "\#(cursor)"}"#, of: tool)
        await tool.graph.close()
        #expect(page.count <= room, "\(page.count): \(page)")
        #expect(cut.contains("[cut:"), "\(cut)")
        #expect(cut.contains("Call show task with the id \(ids[0])"), "\(cut)")
        #expect((try Self.value("items", in: page) as? [Any])?.isEmpty == true)
        let nextIDs = try #require(try Self.value("items", in: next) as? [[String: Any]]).compactMap { $0["id"] as? String }
        #expect(nextIDs == [ids[1]])
    }

    @Test("A cut page fits the room also with a token counter whose counts do not add up")
    func cutFitsNonAdditiveCounter() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        // About 4 characters a token, as a model counts: the count of two texts is not the sum of their counts.
        let count: @Sendable (String) -> Int = { text in text.utf8.count / 4 }
        // One less than the count of the page of one task, so the one task has no room.
        let room = count(try await Self.answer(#"{"op": "list tasks", "limit": 1}"#, of: tool)) - 1
        let page = try await Self.answer(#"{"op": "list tasks", "limit": 3}"#, of: tool, room: room, counting: count)
        await tool.graph.close()
        #expect(try Self.value(KanbanToolContext.cutKey, in: page) is String, "\(page)")
        #expect(count(page) <= room, "\(count(page)): \(page)")
    }

    @Test("The warnings of a read reach the answer of the tool")
    func readWarningsReachAnswer() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        _ = try await Self.answer(#"{"op": "add task", "title": "Twin task"}"#, of: tool)
        _ = try await Self.answer(#"{"op": "add task", "title": "Twin task"}"#, of: tool)
        let shown = try await Self.answer(#"{"op": "show task", "id": "twin-task"}"#, of: tool)
        await tool.graph.close()
        let warnings = try #require(try Self.value(KanbanToolContext.warningsKey, in: shown) as? [[String: Any]], "\(shown)")
        #expect(warnings.compactMap { $0["code"] as? String }.contains(RefResolver.sharedTitleSlugWarningCode))
    }

    @Test("The text of an error of the tool is its tool answer, then the warnings of the same call")
    func errorNamesWarnings() {
        let error = KanbanToolError(
            code: "BOARD_UNREADABLE", message: "The board cannot be read now.",
            warnings: [["code": "BOARD_UNREADABLE", "message": "The log of the board is broken."]])
        #expect(
            error.description
                == #"{"code":"BOARD_UNREADABLE","message":"The board cannot be read now."}"#
                + "\nWarning BOARD_UNREADABLE: The log of the board is broken.")
    }

    @Test("The text of an error with a correction is the tool answer of the toolkit, with the correction")
    func errorTextIsToolAnswer() {
        let page = PageError.pageSizeBelowOne
        let error = KanbanToolError(code: page.code, message: page.message, correction: page.correction)
        #expect(error.description == page.toolAnswer)
    }

    @Test("A page error of an operation gives the correction of the endpoint, for the model")
    func pageErrorKeepsCorrection() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let error = await #expect(throws: KanbanToolError.self) {
            _ = try await Self.answer(#"{"op": "list tasks", "limit": 0}"#, of: tool)
        }
        await tool.graph.close()
        #expect(error?.correction == PageError.pageSizeBelowOne.correction)
    }

    @Test("The warnings of a call reach the answer of the tool")
    func warningsReachAnswer() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Hot fix", "priority": "urgent"}"#, of: tool)
        await tool.graph.close()
        let warnings = try #require(try Self.value(KanbanToolContext.warningsKey, in: added) as? [[String: Any]], "\(added)")
        #expect(warnings.compactMap { $0["code"] as? String } == ["PRIORITY_IS_POSITION"])
    }

    @Test("A write of a catalog operation posts the agent plan of the board")
    func writePostsPlan() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let sink = RecordingSink()
        _ = try await Self.answer(#"{"op": "add task", "title": "Plan me"}"#, of: tool, sink: sink)
        await tool.graph.close()
        #expect(await sink.events.compactMap(\.plan).count == 1)
    }

    // MARK: - Writes

    @Test("add task makes a task, and edit task changes only the given fields and tags")
    func addAndEdit() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(
            #"{"op": "add task", "title": "Write the tool", "tags": ["tool", "old"]}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        let edited = try await Self.answer(
            #"{"op": "edit task", "id": "\#(id)", "addTags": ["new"], "removeTags": ["old"]}"#, of: tool)
        await tool.graph.close()
        #expect(try Self.value("title", in: edited) as? String == "Write the tool")
        let tags = try #require(try Self.value("tags", in: edited) as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(tags.sorted() == ["new", "tool"])
    }

    @Test("edit task with a column moves the task to the end of that column")
    func editMovesToEnd() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let list = try await Self.answer(#"{"op": "list tasks", "limit": 100}"#, of: tool)
        let ids = try #require(try Self.value("items", in: list) as? [[String: Any]]).compactMap { $0["id"] as? String }
        _ = try await Self.answer(#"{"op": "edit task", "id": "\#(ids[0])", "column": "doing"}"#, of: tool)
        _ = try await Self.answer(#"{"op": "edit task", "id": "\#(ids[1])", "column": "doing"}"#, of: tool)
        let doing = try await Self.answer(#"{"op": "list tasks", "filter": "column:doing"}"#, of: tool)
        await tool.graph.close()
        let moved = try #require(try Self.value("items", in: doing) as? [[String: Any]]).compactMap { $0["id"] as? String }
        #expect(moved == [ids[0], ids[1]])
    }

    @Test("rm task moves the task to the Trash, and tag task and untag task change only the given tags")
    func trashAndTags() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Tag me"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        _ = try await Self.answer(#"{"op": "tag task", "id": "\#(id)", "tags": ["a", "b"]}"#, of: tool)
        let untagged = try await Self.answer(#"{"op": "untag task", "id": "\#(id)", "tags": ["a"]}"#, of: tool)
        let removed = try await Self.answer(#"{"op": "rm task", "id": "\#(id)"}"#, of: tool)
        await tool.graph.close()
        let tags = try #require(try Self.value("tags", in: untagged) as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(tags == ["b"])
        #expect(try Self.value("trashedAt", in: removed) is String)
    }

    @Test(
        "Each name of trash task moves the task to the Trash",
        arguments: ["trash task", "remove task", "delete task", "rm task", "del task"]
    )
    func trashTaskNames(op: String) async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Trash me"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        let trashed = try await Self.answer(#"{"op": "\#(op)", "id": "\#(id)"}"#, of: tool)
        await tool.graph.close()
        #expect(try Self.value("trashedAt", in: trashed) is String, "\(trashed)")
    }

    /// The shared Trash table of FoundationModelsExtras gives the verb `restore` the aliases `untrash` and `putBack`,
    /// so each one is a name of `restore task`. The board adds no alias (divergence.md §49).
    @Test(
        "Each name of restore task puts a task back from the Trash",
        arguments: ["restore task", "untrash task", "putBack task"]
    )
    func restoreTaskNames(op: String) async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Put me back"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        _ = try await Self.answer(#"{"op": "trash task", "id": "\#(id)"}"#, of: tool)
        let restored = try await Self.answer(#"{"op": "\#(op)", "id": "\#(id)"}"#, of: tool)
        await tool.graph.close()
        #expect(try Self.value("trashedAt", in: restored) is NSNull, "\(restored)")
    }

    @Test("label task is a name of tag task: it adds the tags to the task")
    func labelTaskTags() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Label me"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        let labeled = try await Self.answer(#"{"op": "label task", "id": "\#(id)", "tags": ["a"]}"#, of: tool)
        await tool.graph.close()
        let tags = try #require(try Self.value("tags", in: labeled) as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(tags == ["a"], "\(labeled)")
    }

    @Test("unlabel task is a name of untag task: it removes the tags from the task")
    func unlabelTaskUntags() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Unlabel me"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        _ = try await Self.answer(#"{"op": "tag task", "id": "\#(id)", "tags": ["a", "b"]}"#, of: tool)
        let unlabeled = try await Self.answer(#"{"op": "unlabel task", "id": "\#(id)", "tags": ["a"]}"#, of: tool)
        await tool.graph.close()
        let tags = try #require(try Self.value("tags", in: unlabeled) as? [[String: Any]]).compactMap { $0["name"] as? String }
        #expect(tags == ["b"], "\(unlabeled)")
    }
}

extension KanbanOperationTool {
    /// The descriptors of the operations of the tool, for the checks of the marks, over the fixture board of
    /// ``KanbanGraphTests``.
    ///
    /// - Returns: The descriptors.
    /// - Throws: The error of the schema of the operations.
    static func descriptorsForCheck() throws -> [OperationDescriptor] {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        return try KanbanOperationTool(graph: KanbanGraphTests.makeGraph(at: directory.url)).operationDescriptors
    }
}
