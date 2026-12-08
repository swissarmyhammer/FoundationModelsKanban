import Foundation
import FoundationModels
import FoundationModelsExtras
import Operations
import Testing

@testable import FoundationModelsKanban

/// Tests the model tool `kanban` in its operation form (catalog contract, the noun `task`): each operation gives the
/// answer of its endpoint field, the tool and the endpoint conform to the catalog contract, each operation that
/// changes something says what it changes, and a page fits the room of one tool result.
///
/// Each test uses the fixture board of ``TaskPageTests``: 11 tasks in the column `todo`.
@Suite("The tool kanban: the operations of the noun task, and run kanban", .watcherBudget)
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

    /// Gives the answer of the tool to a JSON payload.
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
            return try await tool.call(arguments: GeneratedContent(json: json))
        }
        let budget = room.map { room in ModelTextBudget(tokensLeft: { room }, countTokens: { text in count(text) }) }
        let context = ToolContext(
            sessionID: .init(), runPlane: RunPlane(), sink: sink ?? NoSink(), tool: "kanban", op: "kanban",
            completionToken: "token", isCancelled: { false }, modelTextBudget: budget)
        return try await ToolContext.$current.withValue(context) {
            try await tool.call(arguments: GeneratedContent(json: json))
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

    /// The reason of the own access rule of each mutation of the `kanban` endpoint.
    static let ownAccessReason = """
        The kanban endpoint keeps its own access rules; an external client writes only to its own board (decision of \
        the user, 2026-12-07).
        """

    /// The problems of the column `.trash` of the catalog contract that later steps of the Trash correct, each with
    /// its reason (card ^36r4bnk). The test fails when one of them goes away, so that the list then gets shorter.
    ///
    /// - `trashID`: the trash id of a task, its parameter of `restore task`, and its input field of `restoreTask` come
    ///   with the newest-first order of the Trash, in the registry step.
    /// - `uncovered`: the board has no layers, so no lower copy of a task can show after a trash. The field waits for
    ///   a decision of the coordinator.
    /// - The non-null `Task` of `trashTask` and `restoreTask`: each mutation of the endpoint gives a nullable node, so
    ///   that an error gives `null` for one field only. The change waits for a decision of the coordinator.
    /// - The alias `id` of the parameter `ids` of `empty trash`: the table of the noun `task` gives it to the verb
    ///   `empty`, but the resolver of Extras 97e4e5f finds a table by the noun of the operation, `trash`, and no table
    ///   names that noun. The tool keeps no copy of the alias; the gap is reported to Extras.
    static let pendingTrashProblems = [
        "The field Mutation.restoreTask has no input field trashID.",
        "The item type Task has no field trashID.",
        "The item type Task has no field uncovered.",
        "The field Mutation.trashTask does not give a non-null Task.",
        "The field Mutation.restoreTask does not give a non-null Task.",
        "The operation restore task has no parameter trashID.",
        "The alias id of the input field ids of Mutation.emptyTrash is not an alias of the parameter ids of empty trash.",
    ]

    @Test("The tool and the endpoint conform to the catalog contract of the noun task")
    func conforms() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        // The kanban endpoint keeps its own access rules (decision of the user, 2026-12-07: "Keep it as today"): each
        // mutation accepts an external viewer, which writes only to its own board. `ViewerReachTests` holds the limit:
        // a mutation of an external viewer on another board gives UNREACHABLE_BOARD and writes nothing.
        let response = try await KanbanGraphTests.execute("{ __schema { mutationType { fields { name } } } }", on: tool.graph)
        let schema = try #require(KanbanGraphTests.data(of: response)["__schema"] as? [String: Any])
        let fields = try #require((schema["mutationType"] as? [String: Any])?["fields"] as? [[String: Any]])
        let ownAccess = Set(fields.compactMap { field in field["name"] as? String }.map { name in
            GraphQLCatalogOwnAccess(name, reason: Self.ownAccessReason)
        })
        let problems = await GraphQLCatalogConformance.problems(
            tool: tool.operationTool, endpoint: tool.graph, rules: .kanban, noun: KanbanNoun.task,
            columns: [.search, .trash], hostMakesKey: true, ownAccess: ownAccess)
        await tool.graph.close()
        #expect(problems == Self.pendingTrashProblems)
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
            ("tag task", [.change]), ("untag task", [.change]), ("empty trash", [.delete]),
            ("run kanban", [.read, .change, .delete]),
        ]
    )
    func facts(op: String, facts: [OperationFact]) throws {
        let descriptor = try #require(try KanbanOperationTool.descriptorsForCheck().first { $0.opString == op })
        #expect(descriptor.facts == facts)
        #expect(descriptor.isReadOnly == (facts == [.read]))
    }

    @Test("The function runKanban takes the shared GraphQL arguments, so its variables can be an object")
    func runKanbanTakesSharedArguments() throws {
        let descriptor = try #require(try KanbanOperationTool.descriptorsForCheck().first { $0.opString == "run kanban" })
        #expect(descriptor.parameters == GraphQLArguments.parameterDescriptors)
        #expect(descriptor.parameters.first { $0.name == "variables" }?.type == .object)
        #expect(descriptor.facts == [.read, .change, .delete])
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

    @Test("The text of an error of the tool names the warnings of the same call")
    func errorNamesWarnings() {
        let error = KanbanToolError(
            code: "BOARD_UNREADABLE", message: "The board cannot be read now.",
            warnings: [["code": "BOARD_UNREADABLE", "message": "The log of the board is broken."]])
        #expect(error.description == "BOARD_UNREADABLE: The board cannot be read now.\nWarning BOARD_UNREADABLE: The log of the board is broken.")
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

    @Test("A write of a catalog operation posts the agent plan of the board, as run kanban does")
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

    /// The noun table gives the verb `restore` the aliases `untrash` and `putBack` of the shared Trash, and `undelete`,
    /// `unarchive` and `recover` of the board, so each one is a name of `restore task`. The aliases of the restore mutations are in the tests of ``NameMatcherTests`` for each noun,
    /// and in ``TrashTests/restoreTaskNames`` for a task.
    @Test(
        "Each name of restore task puts a task back from the Trash",
        arguments: [
            "restore task", "untrash task", "putBack task", "undelete task", "unarchive task", "recover task",
        ]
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

    @Test("empty trash removes each task in the Trash for good, and gives the count and the ids")
    func emptyTrashRemovesTrashedTasks() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let added = try await Self.answer(#"{"op": "add task", "title": "Remove me"}"#, of: tool)
        let id = try #require(try Self.value("id", in: added) as? String)
        _ = try await Self.answer(#"{"op": "trash task", "id": "\#(id)"}"#, of: tool)
        let emptied = try await Self.answer(#"{"op": "empty trash"}"#, of: tool)
        await tool.graph.close()
        #expect(try Self.value("ids", in: emptied) as? [String] == [id], "\(emptied)")
    }

    @Test("empty trash with ids removes only those tasks")
    func emptyTrashWithIDs() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let first = try await Self.answer(#"{"op": "add task", "title": "Remove me"}"#, of: tool)
        let second = try await Self.answer(#"{"op": "add task", "title": "Keep me in the Trash"}"#, of: tool)
        let ids = try [first, second].map { answer in try #require(try Self.value("id", in: answer) as? String) }
        for id in ids {
            _ = try await Self.answer(#"{"op": "trash task", "id": "\#(id)"}"#, of: tool)
        }
        let emptied = try await Self.answer(#"{"op": "empty trash", "ids": ["\#(ids[0])"]}"#, of: tool)
        await tool.graph.close()
        #expect(try Self.value("ids", in: emptied) as? [String] == [ids[0]], "\(emptied)")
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

    // MARK: - run kanban

    @Test("run kanban gives the answer of KanbanTool, with the variables as an object or a text, in each form of the key")
    func runKanban() async throws {
        let directory = try TemporaryDirectory()
        let tool = try await Self.makeTool(in: directory)
        let document = #"query($filter: String) { board { tasks(filter: $filter, first: 2) { items { title } } } }"#
        let object = try await Self.answer(
            ##"{"op": "run kanban", "query": "\##(document)", "variables": {"filter": "#paged"}}"##, of: tool)
        let text = try await Self.answer(
            ##"{"op": "run kanban", "query": "\##(document)", "variables": "{\"filter\": \"#paged\"}"}"##, of: tool)
        let plain = try await KanbanTool(graph: tool.graph).call(
            arguments: KanbanArguments(
                GeneratedContent(json: ##"{"query": "\##(document)", "variables": {"filter": "#paged"}}"##)))
        let wrapped = try await Self.answer(
            ##"{"arguments": {"op": "run kanban", "query": "\##(document)", "variables": {"filter": "#paged"}}}"##, of: tool)
        let otherCase = try await Self.answer(
            ##"{"op": "run kanban", "query": "\##(document)", "Variables": {"filter": "#paged"}}"##, of: tool)
        await tool.graph.close()
        #expect(try Self.sameJSON(object, plain), "\(object)")
        #expect(try Self.sameJSON(text, plain), "\(text)")
        #expect(try Self.sameJSON(wrapped, plain), "\(wrapped)")
        #expect(try Self.sameJSON(otherCase, plain), "\(otherCase)")
        #expect(plain.contains("Parser"), "\(plain)")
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
