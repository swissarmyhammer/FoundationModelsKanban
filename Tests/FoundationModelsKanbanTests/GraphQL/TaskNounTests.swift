import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the names of the noun `task` of the catalog contract in the endpoint (TestudoApp
/// `features/catalog-contract.md`): the root fields `tasks`, `task` and `searchTasks` with their `board` argument, the
/// mutation `trashTask`, and the noun table (``KanbanNoun/task``). The endpoint is strict (divergence.md §49): an
/// alias of the noun table is not a name of the endpoint.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one column, and one task.
@Suite("Task noun: the root fields and the strict names of the catalog contract", .watcherBudget)
struct TaskNounTests {
    /// The selection of the id of each task of a page.
    static let pageSelection = "{ items { id } }"

    /// The code of the error of a document that does not obey the schema.
    private static let validationCode = "GRAPHQL_VALIDATION_FAILED"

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

    // MARK: - Strict names

    @Test(
        "Each query alias of the shared table of the noun fails the validation",
        arguments: [
            "listTasks \(pageSelection)", "allTasks \(pageSelection)", #"getTask(id: "TASK") { id }"#,
            #"showTask(id: "TASK") { id }"#, #"task(taskId: "TASK") { id }"#,
        ]
    )
    func queryAliasFailsValidation(document: String) async throws {
        let response = try await Self.respond(to: "{ \(document) }")
        let codes = try NameRewriteTests.errorCodes(of: response)
        #expect(!codes.isEmpty && codes.allSatisfy { code in code == Self.validationCode }, "\(response)")
    }

    @Test("trashTask moves the task to the Trash")
    func trashTaskMovesTaskToTrash() async throws {
        let response = try await Self.respond(to: #"mutation { trashTask(input: { id: "TASK" }) { trashedAt } }"#)
        let payload = try KanbanGraphTests.object(named: "trashTask", in: response)
        #expect(payload["trashedAt"] is String, "\(response)")
    }

    @Test("trashTasks moves each task of a list to the Trash")
    func trashTasksMovesTasksToTrash() async throws {
        let name = "trashTasks"
        let response = try await Self.respond(to: #"mutation { \#(name)(input: { ids: ["TASK"] }) { trashedAt } }"#)
        let payload = try #require(KanbanGraphTests.data(of: response)[name] as? [[String: Any]], "\(response)")
        #expect(payload.first?["trashedAt"] is String, "\(response)")
    }

    @Test("An alias of first is not a name of the endpoint", arguments: ["limit", "topK", "pageSize", "count", "size"])
    func removedPageSizeAlias(alias: String) async throws {
        let response = try await Self.respond(to: "{ board { tasks(\(alias): 1) \(Self.pageSelection) } }")
        #expect(try KanbanGraphTests.object(of: response)["errors"] != nil, "\(response)")
    }

    @Test("The noun table has the names of the task and no alias of the board")
    func nounTableHasNoAliasOfBoard() {
        let table = KanbanNoun.task
        #expect(table.singular == "task")
        #expect(table.plural == "tasks")
        #expect(table.rootFields["Query"]?["diagnostics"] == nil)
        #expect(table.verbs["complete"] == nil)
        #expect(table.parameters["title"] == nil)
    }

    @Test("A task keeps its id in the Trash, so restore takes the id of the task and no trashID")
    func taskKeepsItsIDInTrash() {
        #expect(KanbanNoun.task.trashIdentity == .itemID)
    }
}
