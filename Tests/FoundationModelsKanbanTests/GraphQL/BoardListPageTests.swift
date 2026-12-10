import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the pages of the lists of a board and of the root lists of the boards: `Board.columns`, `Board.actors`,
/// `Board.tags`, `Board.virtualTags`, `Query.boards`, and `Query.checkLinks`. Each one gives a page of the toolkit
/// (``ListPaging``) with `first` and `after`, as each other list of the endpoint does.
@Suite("Pages: the lists of a board, the boards, and the links", .watcherBudget)
struct BoardListPageTests {
    /// The search arguments of the root list `searchTasks`, which the page check sends a cursor to.
    static let otherLists = ["searchTasks": #"query: "parser""#]

    /// Gives the names of the items that a test adds to one other item of each list: the column of the fixture, the
    /// session actor, and the tag `paged`. Each list then has ``GraphQLPageConformance/itemCount`` items.
    ///
    /// - Parameter prefix: The start of each name.
    /// - Returns: The names.
    static func addedNames(_ prefix: String) -> [String] {
        (1..<GraphQLPageConformance.itemCount).map { number in "\(prefix)\(number)" }
    }

    /// Makes an engine over the fixture repo with ``GraphQLPageConformance/itemCount`` columns, actors, and tags.
    ///
    /// - Parameter directory: The repo directory.
    /// - Returns: The engine.
    static func makeGraph(in directory: TemporaryDirectory) async throws -> KanbanGraph {
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let columns = addedNames("column").map { name in ColumnActorTests.addColumnField(named: name) }
        // The first mutation adds the session actor, so the board then has one actor more than these.
        let actors = addedNames("actor").map { name in
            #"\#(name): addActor(input: { id: "\#(name)", name: "\#(name)" }) { id }"#
        }
        let tags = (["paged"] + addedNames("tag")).map { name in
            #"\#(name): addTag(input: { name: "\#(name)" }) { id }"#
        }
        let response = try await KanbanGraphTests.execute(
            "mutation { \((columns + actors + tags).joined(separator: " ")) }", on: graph)
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
        return graph
    }

    /// Reads one page of a list of the board.
    ///
    /// - Parameters:
    ///   - field: The list field of the board, for example `columns`.
    ///   - arguments: The arguments of the field as GraphQL text, or the empty text.
    ///   - item: The selection of the id of an item.
    ///   - graph: The engine.
    /// - Returns: The ids of the items and the next cursor.
    static func page(
        of field: String,
        _ arguments: String = "",
        selecting item: String = "id",
        on graph: KanbanGraph
    ) async throws -> (ids: [String], nextCursor: String?) {
        let call = arguments.isEmpty ? field : "\(field)(\(arguments))"
        let response = try await KanbanGraphTests.execute(
            "{ board { \(call) { items { \(item) } nextCursor } } }", on: graph)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board[field] as? [String: Any], "\(response)")
        let items = try #require(page[GraphQLPage.itemsField] as? [[String: Any]], "\(response)")
        return (items.map { object in "\(object[item] ?? "")" }, page[GraphQLPage.nextCursorField] as? String)
    }

    /// Reads a whole list of the board with pages of one size: it follows `nextCursor` until it is null.
    ///
    /// - Parameters:
    ///   - field: The list field of the board.
    ///   - size: The page size.
    ///   - item: The selection of the id of an item.
    ///   - graph: The engine.
    /// - Returns: The ids of the items, in the order of the pages.
    static func walk(
        _ field: String,
        size: Int,
        selecting item: String,
        on graph: KanbanGraph
    ) async throws -> [String] {
        var ids: [String] = []
        var after = ""
        // Each page has one item or more, so the walk ends after one page for each item and the last page.
        for _ in 0...GraphQLPageConformance.itemCount {
            let page = try await Self.page(of: field, "first: \(size)\(after)", selecting: item, on: graph)
            ids += page.ids
            guard let cursor = page.nextCursor else {
                return ids
            }
            after = #", after: "\#(cursor)""#
        }
        Issue.record("The pages of \(field) did not end.")
        return ids
    }

    // MARK: - The check of the toolkit

    @Test("A list of the board passes the page check of the toolkit", arguments: ["columns", "actors", "tags"])
    func boardListConforms(field: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let problems = await GraphQLPageConformance.problems(
            ofList: field, on: BoardFieldEndpoint(graph: graph, field: field), otherLists: Self.otherLists)
        await graph.close()
        #expect(problems == [])
    }

    // MARK: - The virtual tags

    @Test("virtualTags passes the page check of the toolkit for a list shorter than a page")
    func virtualTagsConform() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let problems = await GraphQLPageConformance.problems(
            ofList: "virtualTags", on: BoardFieldEndpoint(graph: graph, field: "virtualTags"), id: "name",
            otherLists: Self.otherLists)
        await graph.close()
        #expect(problems == [])
    }

    @Test("virtualTags gives each virtual tag on the default page, in the order of the cases")
    func virtualTagsOrder() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let page = try await Self.page(of: "virtualTags", selecting: "name", on: graph)
        await graph.close()
        #expect(page.ids == VirtualTag.allCases.map(\.rawValue))
    }

    @Test("virtualTags gives in total the count of each virtual tag, on a page of fewer tags")
    func virtualTagsTotal() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let response = try await KanbanGraphTests.execute("{ board { virtualTags(first: 1) { total } } }", on: graph)
        await graph.close()
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["virtualTags"] as? [String: Any], "\(response)")
        #expect(page[GraphQLPage.totalField] as? Int == VirtualTag.allCases.count)
    }

    @Test("virtualTags gives INVALID_CURSOR for a text that is not a cursor")
    func virtualTagsTextThatIsNoCursor() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let codes = try await TaskPageTests.codes(
            of: #"{ board { virtualTags(after: "no cursor") { items { name } } } }"#, on: graph)
        await graph.close()
        #expect(codes == [PageError.invalidCursor.code])
    }

    // MARK: - The cursor of another list

    @Test(
        "A cursor of one list of the board gives INVALID_CURSOR in another list of the board",
        arguments: [
            ("columns", "id", "actors"),
            ("actors", "id", "tags"),
            ("tags", "id", "virtualTags"),
            ("virtualTags", "name", "columns"),
            ("tags", "id", "tasks"),
        ]
    )
    func cursorOfAnotherBoardList(source: String, item: String, target: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let cursor = try #require(try await Self.page(of: source, "first: 1", selecting: item, on: graph).nextCursor)
        let codes = try await TaskPageTests.codes(
            of: #"{ board { \#(target)(after: "\#(cursor)") { nextCursor } } }"#, on: graph)
        await graph.close()
        #expect(codes == [PageError.invalidCursor.code])
    }

    // MARK: - The order

    @Test("columns gives the columns in board order: by order, then by slug")
    func columnsInBoardOrder() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeGraph(in: directory)
        let added = try await KanbanGraphTests.execute(
            "mutation { \(ColumnActorTests.addColumnField(named: "early", order: -1)) }", on: graph)
        #expect(try KanbanGraphTests.object(of: added)["errors"] == nil, "\(added)")
        let walked = try await Self.walk("columns", size: 2, selecting: "name", on: graph)
        let all = try await Self.page(of: "columns", "first: 100", selecting: "name", on: graph)
        await graph.close()
        #expect(all.ids.first == "early")
        #expect(walked == all.ids)
    }
}

// MARK: - Boards and links

/// Tests the pages of the root lists `boards` and `checkLinks`, on a parent folder with
/// ``GraphQLPageConformance/itemCount`` boards side by side.
@Suite("Pages: the boards and the links", .watcherBudget)
struct BoardsPageTests {
    /// The parent folder and its boards. The parent folder holds only these boards, so the scan finds only them.
    struct Boards {
        /// The parent folder. It removes the boards when the test ends.
        let parent: TemporaryDirectory

        /// The folders of the boards, side by side in the parent folder.
        let folders: [TemporaryDirectory]

        /// The engine of the first board.
        let graph: KanbanGraph
    }

    /// Gives each board its own key, as two repos with different root commits have: the key keeps only the first
    /// digits of a root commit, so the key takes the end of the name of the folder, which holds a UUID.
    ///
    /// - Parameter root: The repo directory.
    /// - Returns: The key.
    @Sendable
    static func folderKey(ofRepoAt root: URL) -> BoardKey {
        BoardKey(rootCommit: String(root.lastPathComponent.suffix(BoardKey.rootCommitDigitCount)))
    }

    /// Makes ``GraphQLPageConformance/itemCount`` boards side by side, and an engine for the first one. Each board is
    /// the fixture board in a repo of its own.
    ///
    /// - Returns: The boards and the engine.
    static func makeBoards() throws -> Boards {
        let parent = try TemporaryDirectory()
        let folders = try (0..<GraphQLPageConformance.itemCount).map { _ in
            let folder = try TemporaryDirectory(in: parent.url)
            // An empty `.git` folder makes the folder the top folder of a repo for the scan. The fake readers of the
            // engine run no git.
            try FileManager.default.createDirectory(
                at: folder.url.appending(path: BoardKey.gitDirectoryName), withIntermediateDirectories: false)
            _ = try KanbanGraphTests.writeFixture(inRepoAt: folder.url)
            return folder
        }
        let graph = try KanbanGraphTests.makeGraph(at: try #require(folders.first).url, readingKeyWith: Self.folderKey)
        return Boards(parent: parent, folders: folders, graph: graph)
    }

    @Test("boards passes the page check of the toolkit")
    func boardsConform() async throws {
        let boards = try Self.makeBoards()
        let problems = await GraphQLPageConformance.problems(
            ofList: "boards", on: boards.graph, id: "path", otherValues: ["enabled": "false"],
            otherLists: BoardListPageTests.otherLists)
        await boards.graph.close()
        #expect(problems == [])
    }

    @Test("checkLinks passes the page check of the toolkit")
    func checkLinksConform() async throws {
        let boards = try Self.makeBoards()
        let task = try await CrossRepoFixture.addTask(with: "", on: boards.graph)
        for _ in 0..<GraphQLPageConformance.itemCount {
            _ = try await CrossRepoFixture.addTask(dependingOn: task, on: boards.graph)
        }
        let other = try #require(boards.folders.last).url.path
        let problems = await GraphQLPageConformance.problems(
            ofList: "checkLinks", on: boards.graph, id: "node", otherValues: ["boards": #"["\#(other)"]"#],
            otherLists: BoardListPageTests.otherLists)
        await boards.graph.close()
        #expect(problems == [])
    }

    /// The number of times that the body of the task of ``checkLinksWalkGivesEachSameLink()`` holds one task URL.
    /// Three same links give two cursors after a same link, so the check that each cursor is unique can fail.
    static let sameLinkCount = 3

    @Test("Pages of 1 over checkLinks give each of three same body links one time, each with its own cursor")
    func checkLinksWalkGivesEachSameLink() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let target = try await CrossRepoFixture.addTask(with: "", on: graph)
        let body = Array(repeating: target, count: Self.sameLinkCount).joined(separator: " and ")
        _ = try await CrossRepoFixture.addTask(with: CheckLinksTests.bodyInput(body), on: graph)
        var targets: [String] = []
        var cursors: [String] = []
        // Each page has one link, so the walk ends after one page for each link and the last page.
        for _ in 0...GraphQLPageConformance.itemCount {
            let after = cursors.last.map { cursor in #", after: "\#(cursor)""# } ?? ""
            let response = try await KanbanGraphTests.execute(
                "{ checkLinks(first: 1\(after)) { items { target } nextCursor } }", on: graph)
            let page = try #require(KanbanGraphTests.data(of: response)["checkLinks"] as? [String: Any], "\(response)")
            let items = try #require(page[GraphQLPage.itemsField] as? [[String: Any]], "\(response)")
            targets += items.compactMap { item in item["target"] as? String }
            let next = page[GraphQLPage.nextCursorField] as? String
            if next == nil {
                break
            }
            cursors += [next].compactMap(\.self)
        }
        await graph.close()
        #expect(targets == Array(repeating: target, count: Self.sameLinkCount))
        #expect(Set(cursors).count == cursors.count)
        #expect(cursors.count == Self.sameLinkCount - 1)
    }
}

// MARK: - The endpoint of a list of the board

/// An endpoint that runs the page check of the toolkit on a list field of `Board`: the check sends a root field, and
/// this endpoint sends that field inside `board { }` and gives the page back at the root of `data`. Each other root
/// field goes to the engine as it is, so the check sends the cursor of the list of the board to each root list too.
struct BoardFieldEndpoint: GraphQLEndpoint {
    /// The engine.
    let graph: KanbanGraph

    /// The list field of the board, for example `columns`.
    let field: String

    /// The name of the engine.
    var name: String { graph.name }

    /// The version of the engine.
    var version: String { graph.version }

    /// The scope of the engine.
    var scope: GraphQLEndpointScope { graph.scope }

    /// The schema of the engine. The list field of the board is not a root field in it, so the check sends no other
    /// value of an argument of the field.
    var schema: String { graph.schema }

    /// The name hints of the engine.
    var nameHints: [String: String] { graph.nameHints }

    /// Runs a query. A query of the list field runs inside `board { }`.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation, or `nil`.
    ///   - viewer: The caller, or `nil`.
    /// - Returns: The response, with the page of the list field at the root of `data`.
    /// - Throws: The error of the engine, or an error when the response is not a JSON object.
    func execute(
        query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?
    ) async throws -> String {
        let prefix = "{ \(field)"
        guard query.hasPrefix(prefix + "(") || query.hasPrefix(prefix + " ") else {
            return try await graph.execute(
                query: query, variables: variables, operationName: operationName, viewer: viewer)
        }
        let response = try await graph.execute(
            query: "{ board {\(query.dropFirst()) }",
            variables: variables,
            operationName: operationName,
            viewer: viewer
        )
        var object = try KanbanGraphTests.object(of: response)
        let data = object["data"] as? [String: Any]
        object["data"] = (data?["board"] as? [String: Any]).map { board in [field: board[field] ?? NSNull()] }
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    /// Starts a subscription on the engine.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation, or `nil`.
    ///   - viewer: The caller, or `nil`.
    /// - Returns: The stream of the engine.
    /// - Throws: The error of the engine.
    func subscribe(
        query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await graph.subscribe(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }
}
