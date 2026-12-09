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

    /// The tag of each added task.
    static let tag = "paged"

    /// The assignee of each added task.
    static let actor = "alice"

    /// Makes an engine over the fixture repo with ``GraphQLPageConformance/itemCount`` tasks.
    ///
    /// - Parameters:
    ///   - directory: The repo directory.
    ///   - keyReader: Gives the key of a board. The default is ``KanbanGraphTests/fakeKey(ofRepoAt:)``.
    /// - Returns: The engine.
    static func makeGraph(
        in directory: TemporaryDirectory,
        readingKeyWith keyReader: @escaping BoardKeyReader = KanbanGraphTests.fakeKey
    ) async throws -> KanbanGraph {
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url, readingKeyWith: keyReader)
        // One document for each task, so that the history has one transaction for each task: more than one page.
        let documents = [#"mutation { addActor(input: { id: "\#(actor)", name: "\#(actor)" }) { id } }"#]
            + addedTitles.map { title in
                #"mutation { addTask(input: { title: "\#(title)", tags: ["\#(tag)"], assignees: ["\#(actor)"] }) { id } }"#
            }
        for document in documents {
            let response = try await KanbanGraphTests.execute(document, on: graph)
            #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        }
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

    /// The arguments of the search of the fixture: the word of each title.
    static let searchArguments = #"query: "\#(titleWord)""#

    /// The key of the other board of ``otherValues(otherBoard:)``.
    static let otherBoardKey = BoardKey(rootCommit: "other")

    /// Gives a key reader that gives ``otherBoardKey`` for the other board and the fake key for each other repo, so
    /// that the two boards have different keys, as two repos with different root commits have.
    ///
    /// - Parameter otherBoard: The repo directory of the other board.
    /// - Returns: The key reader.
    static func keyReader(otherBoard: TemporaryDirectory) -> BoardKeyReader {
        let otherName = otherBoard.url.lastPathComponent
        return { root in
            root.lastPathComponent == otherName ? otherBoardKey : KanbanGraphTests.fakeKey(ofRepoAt: root)
        }
    }

    /// Writes the fixture board in another repo, and gives another value of each argument of the root lists, for the
    /// check of the list of a cursor: the other board, another query, and another filter.
    ///
    /// - Parameter otherBoard: The repo directory of the other board. Its key must come from
    ///   ``keyReader(otherBoard:)``.
    /// - Returns: The GraphQL text of each value, by the argument.
    static func otherValues(otherBoard: TemporaryDirectory) throws -> [String: String] {
        _ = try KanbanGraphTests.writeFixture(inRepoAt: otherBoard.url)
        return ["board": #""\#(otherBoard.url.path)""#, "query": #""other""#, "filter": ##""#\##(tag)""##]
    }

    @Test("The root field tasks passes the page check of the toolkit")
    func rootTasksConform() async throws {
        let directory = try TemporaryDirectory()
        let otherBoard = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory, readingKeyWith: Self.keyReader(otherBoard: otherBoard))
        let problems = await GraphQLPageConformance.problems(
            ofList: "tasks", on: graph, otherValues: try Self.otherValues(otherBoard: otherBoard),
            otherLists: ["searchTasks": Self.searchArguments])
        await graph.close()
        #expect(problems == [])
    }

    @Test("The root field searchTasks passes the page check of the toolkit, with the id of the task of each hit")
    func rootSearchConforms() async throws {
        let directory = try TemporaryDirectory()
        let otherBoard = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory, readingKeyWith: Self.keyReader(otherBoard: otherBoard))
        let problems = await GraphQLPageConformance.problems(
            ofList: "searchTasks", on: graph, id: "task.id", arguments: Self.searchArguments,
            otherValues: try Self.otherValues(otherBoard: otherBoard))
        await graph.close()
        #expect(problems == [])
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
            "{ board { columns { items { tasks { items { id } nextCursor } "
                + "all: tasks(first: 100) { items { id } nextCursor } } } } }",
            on: graph)
        await graph.close()
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let columns = (board["columns"] as? [String: Any])?[GraphQLPage.itemsField] as? [[String: Any]]
        let column = try #require(columns?.first, "\(response)")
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
            #"mutation { trashTask(input: { id: "\#(try #require(first.ids.last))" }) { id } }"#, on: graph)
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

    @Test("tasks gives in total the count of the whole list that the filter keeps, on a page of fewer tasks")
    func totalOfList() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            ##"{ board { tasks(filter: "#\##(Self.tag)", first: 3) { total } } }"##, on: graph)
        await graph.close()
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let tasks = try #require(board["tasks"] as? [String: Any], "\(response)")
        #expect(tasks[GraphQLPage.totalField] as? Int == Self.addedTitles.count)
    }

    @Test("searchTasks gives one row of the unified search for each item, in the same order, with the noun task")
    func searchRows() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            "{ searchTasks(\(Self.searchArguments), first: 3) { items { task { id } } rows { id noun } } }", on: graph)
        await graph.close()
        let page = try #require(try KanbanGraphTests.data(of: response)["searchTasks"] as? [String: Any], "\(response)")
        let items = try #require(page[GraphQLPage.itemsField] as? [[String: Any]], "\(response)")
        let rows = try #require(page["rows"] as? [[String: Any]], "\(response)")
        let itemIDs = items.compactMap { item in (item["task"] as? [String: Any])?["id"] as? String }
        try #require(!itemIDs.isEmpty, "\(response)")
        #expect(rows.map { row in [row["id"] as? String, row["noun"] as? String] } == itemIDs.map { id in [id, "task"] })
    }

    @Test("searchTasks gives in total the count of the tasks that match, on a page of fewer tasks")
    func searchTotal() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            "{ page: searchTasks(\(Self.searchArguments), first: 3) { total } "
                + "all: searchTasks(\(Self.searchArguments), first: 100) { items { task { id } } } }",
            on: graph)
        await graph.close()
        let data = try KanbanGraphTests.data(of: response)
        let page = try #require(data["page"] as? [String: Any], "\(response)")
        let all = try #require((data["all"] as? [String: Any])?[GraphQLPage.itemsField] as? [Any], "\(response)")
        #expect(page[GraphQLPage.totalField] as? Int == all.count)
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
            #"actor(id: "alice") { tasks(ARGS) { items { id } } }"#,
            #"tag(id: "paged") { tasks(ARGS) { items { id } } }"#,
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

    @Test(
        "A page error gives the correction of the toolkit, for the model",
        arguments: [PageError.pageSizeBelowOne, .invalidCursor]
    )
    func pageErrorCorrection(error: PageError) {
        #expect(KanbanError.page(error).correction == error.correction)
    }

    // MARK: - Small pages

    /// Reads a whole list of the board with pages of one size: it follows `nextCursor` until it is null.
    ///
    /// - Parameters:
    ///   - path: The response keys from `board` to the page.
    ///   - field: The field text in `board` with `ARGS` in place of the arguments and `PAGE` in place of the page.
    ///   - size: The page size.
    ///   - item: The selection of the id of an item.
    ///   - graph: The engine.
    /// - Returns: The ids of the items, in the order of the pages.
    static func walk(
        _ path: [String],
        _ field: String,
        size: Int,
        selecting item: String = "id",
        on graph: KanbanGraph
    ) async throws -> [String] {
        var ids: [String] = []
        var cursor: String?
        // Each page has one item or more, so the walk ends after one page for each item and the last page.
        for _ in 0...GraphQLPageConformance.itemCount {
            let after = cursor.map { cursor in #", after: "\#(cursor)""# } ?? ""
            let page = try await Self.page(
                at: path, of: field.replacing("ARGS", with: "first: \(size)\(after)"), selecting: item, on: graph)
            ids += page.ids
            cursor = page.nextCursor
            if cursor == nil {
                return ids
            }
        }
        Issue.record("The pages of \(field) did not end.")
        return ids
    }

    @Test(
        "Pages of 3 give the whole list, in its order, with no item two times",
        arguments: [
            (["tasks"], "tasks(ARGS) PAGE", "id"),
            (["column", "tasks"], #"column(id: "todo") { tasks(ARGS) PAGE }"#, "id"),
            (["actor", "tasks"], #"actor(id: "alice") { tasks(ARGS) PAGE }"#, "id"),
            (["tag", "tasks"], #"tag(id: "paged") { tasks(ARGS) PAGE }"#, "id"),
            (["history"], "history(ARGS) PAGE", "txn"),
        ]
    )
    func smallPagesGiveWholeList(path: [String], field: String, item: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let all = try await Self.page(
            at: path, of: field.replacing("ARGS", with: "first: 100"), selecting: item, on: graph)
        let walked = try await Self.walk(path, field, size: 3, selecting: item, on: graph)
        await graph.close()
        #expect(all.nextCursor == nil)
        #expect(all.ids.count >= ListPaging.defaultSize)
        #expect(walked == all.ids)
    }

    @Test("Pages of 1 follow the board order over columns whose order is not the order of their slots, also for equal ordinals")
    func pagesFollowBoardOrderOverColumns() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let added = try await KanbanGraphTests.execute(
            "mutation { \(ColumnActorTests.addColumnField(named: "early", order: -1)) "
                + "\(ColumnActorTests.addColumnField(named: "late", order: 5)) }",
            on: graph)
        #expect(try KanbanGraphTests.object(of: added)["errors"] == nil, "\(added)")
        let ids = try await Self.page(at: ["tasks"], of: "tasks(first: 100) PAGE", on: graph).ids
        let columns = ["early", "late", "todo"]
        let moves = ids.enumerated().map { index, id in
            let column = columns[index % columns.count]
            return #"m\#(index): moveTask(input: { id: "\#(id)", column: "\#(column)", ordinal: "\#(Ordinal.defaultText)" }) { id }"#
        }
        let moved = try await KanbanGraphTests.execute("mutation { \(moves.joined(separator: " ")) }", on: graph)
        #expect(try KanbanGraphTests.object(of: moved)["errors"] == nil, "\(moved)")
        let all = try await Self.page(
            at: ["tasks"], of: "tasks(first: 100) PAGE", selecting: "column { name }", on: graph)
        let order = try await Self.page(at: ["tasks"], of: "tasks(first: 100) PAGE", on: graph).ids
        let walked = try await Self.walk(["tasks"], "tasks(ARGS) PAGE", size: 1, on: graph)
        await graph.close()
        #expect(walked == order)
        #expect(Set(walked).count == GraphQLPageConformance.itemCount)
        #expect(all.ids.first?.contains("early") == true, "\(all.ids)")
        #expect(all.ids.last?.contains("late") == true, "\(all.ids)")
    }

    // MARK: - The cursor of another list

    @Test(
        "A cursor of another list, or of the same list with another filter, gives INVALID_CURSOR",
        arguments: [
            (["history"], "history(first: 1) PAGE", "txn", "tasks(after: CURSOR) { items { id } }"),
            (["tasks"], "tasks(first: 1) PAGE", "id", "history(after: CURSOR) { items { txn } }"),
            (["column", "tasks"], #"column(id: "todo") { tasks(first: 1) PAGE }"#, "id",
             #"actor(id: "alice") { tasks(after: CURSOR) { items { id } } }"#),
            (["tasks"], "tasks(first: 1) PAGE", "id", ##"tasks(filter: "#paged", after: CURSOR) { items { id } }"##),
            (["tasks"], "tasks(first: 1) PAGE", "id", "tasks(first: 1) { items { timeline(after: CURSOR) { items { kind } } } }"),
        ]
    )
    func cursorOfAnotherList(path: [String], source: String, item: String, target: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let cursor = try #require(try await Self.page(at: path, of: source, selecting: item, on: graph).nextCursor)
        let codes = try await Self.codes(
            of: "{ board { \(target.replacing("CURSOR", with: #""\#(cursor)""#)) } }", on: graph)
        await graph.close()
        #expect(codes == [PageError.invalidCursor.code])
    }

    @Test("A cursor of history with one since gives INVALID_CURSOR on history with another since")
    func historyCursorOfAnotherSince() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let all = try await Self.page(at: ["history"], of: "history(first: 100) PAGE", selecting: "txn", on: graph)
        let since = try #require(all.ids.last)
        let cursor = try #require(try await Self.page(
            at: ["history"], of: #"history(first: 1, since: "\#(since)") PAGE"#, selecting: "txn", on: graph
        ).nextCursor)
        let other = try await Self.codes(
            of: #"{ board { history(after: "\#(cursor)") { items { txn } } } }"#, on: graph)
        let same = try await Self.codes(
            of: #"{ board { history(since: "\#(since)", after: "\#(cursor)") { items { txn } } } }"#, on: graph)
        await graph.close()
        #expect(other == [PageError.invalidCursor.code])
        #expect(same == [])
    }

    @Test("The root field tasks and board { tasks } are one list: the cursor of one works on the other")
    func rootAndBoardTasksAreOneList() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let all = try await Self.page(at: ["tasks"], of: "tasks(first: 100) PAGE", on: graph)
        let rootResponse = try await KanbanGraphTests.execute("{ tasks(first: 3) { nextCursor } }", on: graph)
        let rootCursor = try #require(
            (KanbanGraphTests.data(of: rootResponse)["tasks"] as? [String: Any])?["nextCursor"] as? String,
            "\(rootResponse)")
        let fromRoot = try await Self.page(at: ["tasks"], of: #"tasks(first: 3, after: "\#(rootCursor)") PAGE"#, on: graph)
        let boardCursor = try #require(try await Self.page(at: ["tasks"], of: "tasks(first: 3) PAGE", on: graph).nextCursor)
        let rootNext = try await KanbanGraphTests.execute(
            #"{ tasks(first: 3, after: "\#(boardCursor)") { items { id } } }"#, on: graph)
        await graph.close()
        #expect(fromRoot.ids == Array(all.ids[3..<6]))
        let rootItems = (try KanbanGraphTests.data(of: rootNext)["tasks"] as? [String: Any])?["items"] as? [[String: Any]]
        #expect(rootItems?.compactMap { item in item["id"] as? String } == Array(all.ids[3..<6]), "\(rootNext)")
    }

    @Test("The cursor of the timeline of one task gives INVALID_CURSOR on the timeline of another task")
    func timelineCursorOfAnotherTask() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(
            "{ board { tasks(first: 2) { items { id timeline(first: 1) { nextCursor items { cursor } } } } } }", on: graph)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let tasks = try #require((board["tasks"] as? [String: Any])?["items"] as? [[String: Any]], "\(response)")
        let entries = try #require((tasks.first?["timeline"] as? [String: Any])?["items"] as? [[String: Any]])
        let cursor = try #require(entries.first?["cursor"] as? String, "\(response)")
        let other = try #require(tasks.last?["id"] as? String)
        let own = try #require(tasks.first?["id"] as? String)
        let codes = try await Self.codes(
            of: #"{ board { task(id: "\#(other)") { timeline(after: "\#(cursor)") { items { kind } } } } }"#, on: graph)
        let ownCodes = try await Self.codes(
            of: #"{ board { task(id: "\#(own)") { timeline(after: "\#(cursor)") { items { kind } } } } }"#, on: graph)
        await graph.close()
        #expect(codes == [PageError.invalidCursor.code])
        #expect(ownCodes == [])
    }

    // MARK: - Search

    @Test("searchTasks reads the query before the page size, and tasks reads the page size first (SearchQuery.listPage)")
    func searchReadsQueryFirst() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let search = try await Self.codes(
            of: #"{ board { searchTasks(query: "&&", first: 0) { items { task { id } } } } }"#, on: graph)
        let list = try await Self.codes(of: #"{ board { tasks(filter: "&&", first: 0) { items { id } } } }"#, on: graph)
        await graph.close()
        #expect(search == ["INVALID_QUERY"])
        #expect(list == ["INVALID_PAGE_SIZE"])
    }

    @Test("findTasks is an alias of searchTasks, on the board and at the root", arguments: [
        #"{ board { findTasks(query: "parser") { items { task { id } } nextCursor } } }"#,
        #"{ findTasks(query: "parser") { items { task { id } } nextCursor } }"#,
    ])
    func findTasksIsSearch(document: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        #expect(response.contains(#""nextCursor":""#), "\(response)")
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
