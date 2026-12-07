import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the pages of the lists of the endpoint (catalog contract, the search section): each list and each search
/// gives a page of ``ListPaging/defaultSize`` items with `items` and `nextCursor`, `first` and `after` change the page,
/// and a wrong page size or cursor gives the code of the toolkit.
///
/// Each test uses the fixture repo of ``KanbanGraphTests`` with ``GraphQLPageConformance/itemCount`` tasks in the
/// column `todo`: the fixture task and the tasks that ``addedTitles`` names.
@Suite("Pages: the lists and the search give pages of 10 with a cursor", .watcherBudget)
struct TaskPageTests {
    /// The titles of the tasks that each test adds to the fixture task. Each title has the word of the title of the
    /// fixture task, so that a search for that word finds each task.
    static let addedTitles = (1..<GraphQLPageConformance.itemCount).map { number in "Parser \(number)" }

    /// The word that each task title has.
    static let titleWord = "parser"

    /// Makes an engine over the fixture repo with ``GraphQLPageConformance/itemCount`` tasks.
    ///
    /// - Parameter directory: The repo directory.
    /// - Returns: The engine.
    static func makeGraph(in directory: TemporaryDirectory) async throws -> KanbanGraph {
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let fields = addedTitles.enumerated().map { index, title in
            #"t\#(index): addTask(input: { title: "\#(title)" }) { id }"#
        }
        let response = try await KanbanGraphTests.execute("mutation { \(fields.joined(separator: " ")) }", on: graph)
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        return graph
    }

    /// Reads one page of a list of the board.
    ///
    /// - Parameters:
    ///   - path: The response keys from `board` to the page, for example `["tasks"]`.
    ///   - field: The field text in `board`, with its arguments and the selection `PAGE` in place of the page.
    ///   - graph: The engine.
    /// - Returns: The ids of the items and the next cursor.
    static func page(
        at path: [String],
        of field: String,
        selecting item: String = "id",
        on graph: KanbanGraph
    ) async throws -> (ids: [String], nextCursor: String?) {
        let document = "{ board { \(field.replacing("PAGE", with: "{ items { \(item) } nextCursor }")) } }"
        let response = try await KanbanGraphTests.execute(document, on: graph)
        var object = try KanbanGraphTests.object(named: "board", in: response)
        for key in path.dropLast() {
            object = try #require(object[key] as? [String: Any], "\(response)")
        }
        let key = try #require(path.last)
        let page = try #require(object[key] as? [String: Any], "\(response)")
        let items = try #require(page[GraphQLPage.itemsField] as? [[String: Any]], "\(response)")
        return (items.map { item in "\(item[item.keys.first ?? ""] ?? "")" }, page[GraphQLPage.nextCursorField] as? String)
    }

    /// Gives the codes of the errors of a document.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - graph: The engine.
    /// - Returns: The `extensions.code` of each error.
    static func codes(of document: String, on graph: KanbanGraph) async throws -> [String] {
        let response = try await KanbanGraphTests.execute(document, on: graph)
        let errors = try KanbanGraphTests.object(of: response)["errors"] as? [[String: Any]] ?? []
        return errors.compactMap { error in (error["extensions"] as? [String: Any])?["code"] as? String }
    }

    // MARK: - The check of the toolkit

    @Test("The root field tasks passes the page check of the toolkit")
    func rootTasksConform() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let problems = await GraphQLPageConformance.problems(ofList: "tasks", on: graph)
        await graph.close()
        #expect(problems == [])
    }

    @Test("searchTasks gives 10 tasks with no first, and after gives the rest with no task two times")
    func searchGivesPagesOfTen() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let query = #"query: "\#(Self.titleWord)""#
        let first = try await Self.page(
            at: ["searchTasks"], of: "searchTasks(\(query)) PAGE", selecting: "task { id }", on: graph)
        let cursor = try #require(first.nextCursor)
        let second = try await Self.page(
            at: ["searchTasks"], of: #"searchTasks(\#(query), after: "\#(cursor)") PAGE"#, selecting: "task { id }",
            on: graph)
        await graph.close()
        #expect(first.ids.count == ListPaging.defaultSize)
        #expect(second.ids.count == 1)
        #expect(second.nextCursor == nil)
        #expect(Set(first.ids + second.ids).count == GraphQLPageConformance.itemCount)
    }

    // MARK: - The lists of a node

    @Test(
        "Each list of tasks gives 10 tasks with a cursor, and after gives the rest",
        arguments: [
            (["tasks"], "tasks"),
            (["column", "tasks"], #"column(id: "todo") { tasks"#),
        ]
    )
    func listGivesPagesOfTen(path: [String], field: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let close = field.contains("{") ? " }" : ""
        let first = try await Self.page(at: path, of: "\(field) PAGE\(close)", on: graph)
        let cursor = try #require(first.nextCursor)
        let second = try await Self.page(at: path, of: #"\#(field)(after: "\#(cursor)") PAGE\#(close)"#, on: graph)
        let all = try await Self.page(at: path, of: "\(field)(first: 100) PAGE\(close)", on: graph)
        await graph.close()
        #expect(first.ids.count == ListPaging.defaultSize)
        #expect(second.nextCursor == nil)
        #expect(first.ids + second.ids == all.ids)
        #expect(all.ids.count == GraphQLPageConformance.itemCount)
        #expect(all.nextCursor == nil)
    }

    @Test("A column with 11 tasks gives 10 tasks and a nextCursor in the columns of the board read")
    func boardReadColumnIsPartPage() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            "{ board { columns { tasks { items { id } nextCursor } all: tasks(first: 100) { items { id } nextCursor } } } }",
            on: graph)
        await graph.close()
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let column = try #require((board["columns"] as? [[String: Any]])?.first, "\(response)")
        try Self.expectPartAndWhole(of: column, response: response)
    }

    @Test("A column with 11 tasks in a change of the feed gives 10 tasks and a nextCursor, not the whole list")
    func feedColumnIsPartPage() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let column = "... on Column { tasks { items { id } nextCursor } all: tasks(first: 100) { items { id } nextCursor } }"
        let stream = try await SubscriptionTests.subscribe(
            SubscriptionTests.subscription(#"(filter: "type:column")"#, selecting: "{ updates { node { \(column) } } }"),
            on: graph)
        let renamed = try await KanbanGraphTests.execute(
            #"mutation { updateColumn(input: { id: "todo", name: "Todo again" }) { name } }"#, on: graph)
        #expect(try KanbanGraphTests.object(of: renamed)["errors"] == nil, "\(renamed)")
        let events = try await SubscriptionTests.events(
            SubscriptionTests.oneEvent, of: stream, afterChangeAt: directory.url)
        await graph.close()
        let event = try #require(events.first)
        let change = try KanbanGraphTests.object(named: "changes", in: event)
        let update = try #require((change["updates"] as? [[String: Any]])?.first, "\(event)")
        let node = try #require(update["node"] as? [String: Any], "\(event)")
        try Self.expectPartAndWhole(of: node, response: event)
    }

    /// Checks a column object with the page `tasks` (no `first`) and the page `all` (`first: 100`) of 11 tasks: the
    /// first has 10 tasks and a `nextCursor`, so that a client cannot read it as the whole list, and the second has
    /// each task and no `nextCursor`.
    ///
    /// - Parameters:
    ///   - column: The column object.
    ///   - response: The response, for the failure message.
    static func expectPartAndWhole(of column: [String: Any], response: String) throws {
        let part = try #require(column["tasks"] as? [String: Any], "\(response)")
        let whole = try #require(column["all"] as? [String: Any], "\(response)")
        #expect((part[GraphQLPage.itemsField] as? [Any])?.count == ListPaging.defaultSize, "\(response)")
        #expect(part[GraphQLPage.nextCursorField] is String, "\(response)")
        #expect((whole[GraphQLPage.itemsField] as? [Any])?.count == GraphQLPageConformance.itemCount, "\(response)")
        #expect(whole[GraphQLPage.nextCursorField] is NSNull, "\(response)")
    }

    @Test("A cursor still works when its task is gone: the next page starts at the next task")
    func cursorOfRemovedTaskKeepsItsPlace() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let all = try await Self.page(at: ["tasks"], of: "tasks(first: 100) PAGE", on: graph)
        let first = try await Self.page(at: ["tasks"], of: "tasks(first: 2) PAGE", on: graph)
        let cursor = try #require(first.nextCursor)
        let removed = try await KanbanGraphTests.execute(
            #"mutation { removeTask(input: { id: "\#(try #require(first.ids.last))" }) { id } }"#, on: graph)
        #expect(try KanbanGraphTests.object(of: removed)["errors"] == nil, "\(removed)")
        let next = try await Self.page(at: ["tasks"], of: #"tasks(first: 2, after: "\#(cursor)") PAGE"#, on: graph)
        await graph.close()
        #expect(next.ids == Array(all.ids[2..<4]))
    }

    @Test("tasks with a filter gives the keys of the filter that no task has in unknownKeys")
    func unknownKeysOfFilter() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            #"{ board { tasks(filter: "nosuchkey:x") { items { id } unknownKeys } plain: tasks { unknownKeys } } }"#,
            on: graph)
        await graph.close()
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let tasks = try #require(board["tasks"] as? [String: Any], "\(response)")
        let plain = try #require(board["plain"] as? [String: Any], "\(response)")
        #expect(tasks["unknownKeys"] as? [String] == ["nosuchkey"])
        #expect((tasks[GraphQLPage.itemsField] as? [Any])?.isEmpty == true)
        #expect(plain["unknownKeys"] as? [String] == [])
    }

    // MARK: - History

    @Test("history gives the newest changes, and after gives the older changes with no change two times")
    func historyPages() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let all = try await Self.page(at: ["history"], of: "history(first: 100) PAGE", selecting: "txn", on: graph)
        let first = try await Self.page(at: ["history"], of: "history(first: 2) PAGE", selecting: "txn", on: graph)
        let cursor = try #require(first.nextCursor)
        let second = try await Self.page(
            at: ["history"], of: #"history(first: 2, after: "\#(cursor)") PAGE"#, selecting: "txn", on: graph)
        let defaultPage = try await Self.page(at: ["history"], of: "history PAGE", selecting: "txn", on: graph)
        await graph.close()
        #expect(all.ids.count >= 4)
        #expect(first.ids + second.ids == Array(all.ids.prefix(4)))
        #expect(defaultPage.ids == Array(all.ids.prefix(ListPaging.defaultSize)))
    }

    // MARK: - Errors

    @Test(
        "A page size below 1 gives INVALID_PAGE_SIZE, and a text that is not a cursor gives INVALID_CURSOR",
        arguments: [
            "tasks(ARGS) { items { id } }",
            #"searchTasks(query: "parser", ARGS) { items { task { id } } }"#,
            "history(ARGS) { items { txn } }",
            #"column(id: "todo") { tasks(ARGS) { items { id } } }"#,
            "tasks(first: 1) { items { timeline(ARGS) { items { kind } } } }",
        ]
    )
    func pageErrors(field: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let size = try await Self.codes(of: "{ board { \(field.replacing("ARGS", with: "first: 0")) } }", on: graph)
        let cursor = try await Self.codes(
            of: #"{ board { \#(field.replacing("ARGS", with: #"after: "no cursor""#)) } }"#, on: graph)
        await graph.close()
        #expect(size == [PageError.pageSizeBelowOne.code])
        #expect(cursor == [PageError.invalidCursor.code])
    }

    @Test("The page errors have the code and the text of the toolkit")
    func pageErrorText() {
        for error in [PageError.pageSizeBelowOne, .invalidCursor] {
            #expect(KanbanError.page(error).code == error.code)
            #expect(KanbanError.page(error).message == error.message)
        }
    }

    // MARK: - Order value

    @Test("The order value of a place sorts as the number")
    func sortableHexSortsAsNumber() {
        let numbers: [UInt64] = [0, 1, 9, 10, 15, 16, 255, 256, 4096, .max - 1, .max]
        let texts = numbers.map(KanbanPaging.sortableHex)
        #expect(texts == texts.sorted())
        #expect(Set(texts.map(\.count)).count == 1)
    }
}
