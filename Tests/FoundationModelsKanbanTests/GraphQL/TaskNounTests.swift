import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the names of the noun `task` of the catalog contract in the endpoint (TestudoApp
/// `features/catalog-contract.md`): the root fields `tasks`, `task` and `searchTasks` with their `board` argument, the
/// mutation `trashTask`, and the aliases of the noun table (``KanbanNoun/task``).
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one column, and one task.
@Suite("Task noun: the root fields and the aliases of the catalog contract", .watcherBudget)
struct TaskNounTests {
    /// The selection of the id of each task of a page.
    static let pageSelection = "{ items { id } }"

    /// Runs one document on a new engine over the fixture repo.
    ///
    /// - Parameter document: The document. `TASK` in it becomes the ULID of the fixture task, and `BOARD` the path of
    ///   the repo directory.
    /// - Returns: The response JSON text.
    static func respond(to document: String) async throws -> String {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let text = document.replacing("TASK", with: task.ulidString).replacing("BOARD", with: directory.url.path)
        let response = try await KanbanGraphTests.execute(text, on: graph)
        await graph.close()
        return response
    }

    /// Gives the JSON text of one value of the `data` of a response, with sorted keys.
    ///
    /// - Parameters:
    ///   - key: The response key.
    ///   - response: The response JSON text.
    /// - Returns: The JSON text of the value.
    static func value(_ key: String, in response: String) throws -> String {
        let data = try KanbanGraphTests.data(of: response)
        let value = try #require(data[key], "\(response)")
        let json = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        return String(decoding: json, as: UTF8.self)
    }

    /// Gives the JSON text of one field of the `board` of a response, with sorted keys.
    ///
    /// - Parameters:
    ///   - key: The response key in `board`.
    ///   - response: The response JSON text.
    /// - Returns: The JSON text of the value.
    static func boardValue(_ key: String, in response: String) throws -> String {
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let value = try #require(board[key], "\(response)")
        let json = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        return String(decoding: json, as: UTF8.self)
    }

    // MARK: - Root fields

    @Test(
        "A root field gives the same data as the field of the board, with and with no board argument",
        arguments: [
            ("tasks", "tasks \(pageSelection)"),
            ("task", #"task(id: "TASK") { id title }"#),
            ("searchTasks", #"searchTasks(query: "parser", first: 5) { items { task { id } } }"#),
        ]
    )
    func rootFieldIsBoardField(name: String, field: String) async throws {
        let withBoard = field.contains("(")
            ? field.replacing("(", with: #"(board: "BOARD", "#)
            : field.replacing(name, with: #"\#(name)(board: "BOARD")"#)
        let response = try await Self.respond(to: "{ board { \(field) } \(field) other: \(withBoard) }")
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        let expected = try Self.boardValue(name, in: response)
        #expect(expected.contains(#""id":"#), "\(response)")
        #expect(try Self.value(name, in: response) == expected)
        #expect(try Self.value("other", in: response) == expected)
    }

    // MARK: - Aliases of the contract

    /// The selection of the board field that each alias of ``queryAliasReachesField(document:key:field:)`` names.
    static let taskSelection = #"task(id: "TASK") { id }"#

    @Test(
        "Each query alias of the contract reaches its field",
        arguments: [
            ("listTasks \(pageSelection)", "listTasks", "tasks"),
            ("allTasks \(pageSelection)", "allTasks", "tasks"),
            (#"getTask(id: "TASK") { id }"#, "getTask", "task"),
            (#"showTask(id: "TASK") { id }"#, "showTask", "task"),
            (#"task(taskId: "TASK") { id }"#, "task", "task"),
        ]
    )
    func queryAliasReachesField(document: String, key: String, field: String) async throws {
        let boardField = field == "task" ? Self.taskSelection : "tasks \(Self.pageSelection)"
        let response = try await Self.respond(to: "{ board { \(boardField) } \(document) }")
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        #expect(try Self.value(key, in: response) == Self.boardValue(field, in: response))
    }

    @Test("trashTask moves the task to the Trash, and removeTask and deleteTask are its aliases")
    func trashTaskAndItsAliases() async throws {
        for name in ["trashTask", "removeTask", "deleteTask"] {
            let response = try await Self.respond(to: #"mutation { \#(name)(input: { id: "TASK" }) { trashedAt } }"#)
            let payload = try KanbanGraphTests.object(named: name, in: response)
            #expect(payload["trashedAt"] is String, "\(response)")
        }
    }

    @Test("trashTasks moves each task of a list to the Trash, and removeTasks and deleteTasks are its aliases")
    func trashTasksAndItsAliases() async throws {
        for name in ["trashTasks", "removeTasks", "deleteTasks"] {
            let response = try await Self.respond(to: #"mutation { \#(name)(input: { ids: ["TASK"] }) { trashedAt } }"#)
            let payload = try #require(KanbanGraphTests.data(of: response)[name] as? [[String: Any]], "\(response)")
            #expect(payload.first?["trashedAt"] is String, "\(response)")
        }
    }

    @Test("createTask and editTask are aliases of addTask and updateTask")
    func addAndEditAliases() async throws {
        let response = try await Self.respond(to: #"""
            mutation {
              createTask(input: { title: "Made by alias" }) { title }
              editTask(input: { id: "TASK", name: "Edited by alias" }) { title }
            }
            """#)
        #expect(try KanbanGraphTests.object(named: "createTask", in: response)["title"] as? String == "Made by alias")
        #expect(try KanbanGraphTests.object(named: "editTask", in: response)["title"] as? String == "Edited by alias")
    }

    @Test("The removed aliases of first are not names of the endpoint", arguments: ["topK", "pageSize", "count", "size"])
    func removedPageSizeAlias(alias: String) async throws {
        let response = try await Self.respond(to: "{ board { tasks(\(alias): 1) \(Self.pageSelection) } }")
        #expect(try KanbanGraphTests.object(of: response)["errors"] != nil, "\(response)")
    }

    @Test("limit stays an alias of first")
    func limitIsAliasOfFirst() async throws {
        let response = try await Self.respond(to: "{ board { tasks(limit: 1) \(Self.pageSelection) } }")
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
    }

    @Test("The noun table has the contract names of the task")
    func nounTableHasContractNames() {
        let table = KanbanNoun.task
        #expect(table.singular == "task")
        #expect(table.plural == "tasks")
        #expect(table.parameters["title"] == KanbanFieldAliases.title)
        #expect(table.parameters["title"]?.first == "name")
        #expect(table.parameters["column"] == KanbanFieldAliases.column)
        #expect(!(table.parameters["id"] ?? []).contains("name"))
        #expect(table.rootFields["Query"]?["diagnostics"] == nil)
        #expect(table.rootFields["Mutation"]?["trashTask"] == ["removeTask", "deleteTask"])
        #expect(table.rootFields["Mutation"]?["removeTask"] == nil)
        #expect(table.verbs["trash"] == ["remove", "delete", "rm", "del"])
        #expect(table.verbs["remove"] == nil)
        #expect(table.verbs["show"] == ["get"])
    }

    @Test("A task keeps its id in the Trash, so restore takes the id of the task and no trashID")
    func taskKeepsItsIDInTrash() {
        #expect(KanbanNoun.task.trashIdentity == .itemID)
    }

    /// Each verb alias of the endpoint, and the verb that it gives.
    static let verbAliases = [
        ("done", "complete"), ("finish", "complete"), ("close", "complete"), ("label", "tag"), ("unlabel", "untag"),
        ("untrash", "restore"), ("undelete", "restore"), ("unarchive", "restore"), ("recover", "restore"),
    ]

    @Test("The noun table has each verb alias of the endpoint", arguments: verbAliases)
    func nounTableHasVerbAlias(alias: String, verb: String) {
        #expect(KanbanNoun.task.verbs[verb]?.contains(alias) == true)
    }

    @Test("The noun table gives the restore verb the aliases of the shared Trash, before the aliases of the board")
    func restoreAliasesStartWithSharedTrash() {
        #expect(KanbanNoun.task.verbs["restore"] == ["untrash", "putBack", "undelete", "unarchive", "recover"])
    }

    @Test("An alias of more than one word, putBack, is not a verb synonym, because the name matcher reads one word")
    func putBackIsNoVerbSynonym() {
        #expect(GraphQLNameRules.kanban.verbSynonyms["putBack"] == nil)
    }

    @Test("The name rules give the verb of each verb alias of the noun table", arguments: verbAliases)
    func nameRulesGiveVerbOfAlias(alias: String, verb: String) {
        #expect(GraphQLNameRules.kanban.verbSynonyms[alias] == verb)
    }
}
