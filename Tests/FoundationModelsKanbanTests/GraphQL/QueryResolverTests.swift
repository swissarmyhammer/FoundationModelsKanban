import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the read side of the public schema: the node types and the board queries (plan.md §4.1). Each test runs a
/// GraphQL document against the board of ``QueryFixture``, and compares the response JSON.
@Suite("Query resolvers")
struct QueryResolverTests {
    /// The number of tasks of the fixture board.
    static let taskCount = 3

    /// The page size of the paging test: smaller than ``taskCount``, so that the tasks need two pages.
    static let pageSize = 2

    /// The number of ready tasks of the fixture board: the first task, and the done third task.
    static let readyCount = 2

    /// The percent of done tasks of the fixture board: one task of three, rounded.
    static let donePercent = 33

    /// The `data` part of a response to a `tasks` query: `{ board { tasks { … } } }`.
    struct TasksResponse: Decodable {
        /// The `data` object.
        struct DataObject: Decodable {
            /// The `board` object.
            let board: BoardObject
        }

        /// The `board` object.
        struct BoardObject: Decodable {
            /// The `tasks` page.
            let tasks: Page
        }

        /// The `tasks` page.
        struct Page: Decodable {
            /// The tasks of the page.
            let items: [TaskObject]

            /// The cursor of the next page, or `nil` on the last page.
            let nextCursor: String?
        }

        /// The fields of a task that the query selects.
        struct TaskObject: Decodable {
            /// The URI of the task.
            let id: String
        }

        /// The `data` object.
        let data: DataObject
    }

    /// Reads one page of tasks. The query gives no filter, so the pages hold each live task, the done task too.
    ///
    /// - Parameters:
    ///   - fixture: The board.
    ///   - cursor: The cursor after which the page starts, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: An error when the response is not the expected JSON.
    static func page(of fixture: QueryFixture, after cursor: String?) async throws -> TasksResponse.Page {
        let afterArgument = cursor.map { #", after: "\#($0)""# } ?? ""
        let response = try await fixture.respond(
            to: "{ board { tasks(first: \(pageSize)\(afterArgument)) { items { id } nextCursor } } }"
        )
        return try JSONDecoder().decode(TasksResponse.self, from: Data(response.utf8)).data.board.tasks
    }

    @Test("A deep query from a task through dependsOn, comments, and author returns the nested graph")
    func deepQueryReturnsTheNestedGraph() async throws {
        let response = try await QueryFixture().respond(
            to: """
                { board { task(id: "\(QueryFixture.sigilRef(of: ReadinessFixture.second))") { title
                    dependsOn { title comments { body author { name } } } } } }
                """
        )
        let expected = #"{"data":{"board":{"task":{"title":"\#(QueryFixture.secondTitle)","#
            + #""dependsOn":[{"title":"\#(QueryFixture.firstTitle)","#
            + #""comments":[{"body":"\#(QueryFixture.commentBody)","#
            + #""author":{"name":"\#(QueryFixture.actorName)"}}]}]}}}}"#
        #expect(response == expected)
    }

    @Test("Each id in the output is a full kanban:// URI with the current board key")
    func eachIDIsAFullURI() async throws {
        let response = try await QueryFixture().respond(
            to: """
                { board { id columns { items { id } } actors { items { id } } tags { items { id } }
                    task(id: "\(ReadinessFixture.first)") { id column { id } comments { id task { id } } } } }
                """
        )
        let columns = ReadinessFixture.defaultColumns.map { slug in
            #"{"id":"\#(QueryFixture.id(of: "column/\(slug)"))"}"#
        }
        let firstID = QueryFixture.id(ofTask: ReadinessFixture.first)
        let commentID = QueryFixture.id(of: "comment/\(ReadinessFixture.firstComment)")
        let expected = #"{"data":{"board":{"id":"\#(QueryFixture.id(of: "board"))","#
            + #""columns":{"items":[\#(columns.joined(separator: ","))]},"#
            + #""actors":{"items":[{"id":"\#(QueryFixture.id(of: "actor/\(ReadinessFixture.author)"))"}]},"#
            + #""tags":{"items":[{"id":"\#(QueryFixture.id(of: "tag/\(QueryFixture.tagSlug)"))"}]},"#
            + #""task":{"id":"\#(firstID)","column":{"id":"\#(QueryFixture.id(of: "column/doing"))"},"#
            + #""comments":[{"id":"\#(commentID)","task":{"id":"\#(firstID)"}}]}}}}"#
        #expect(response == expected)
    }

    @Test("Paging with first and after returns each task one time, and only the last page has no nextCursor")
    func pagingReturnsEachTaskOneTime() async throws {
        let fixture = try QueryFixture()
        let firstPage = try await Self.page(of: fixture, after: nil)
        let cursor: String = try #require(firstPage.nextCursor)
        let secondPage = try await Self.page(of: fixture, after: cursor)
        let ids = (firstPage.items + secondPage.items).map(\.id)
        let expected = [ReadinessFixture.second, ReadinessFixture.first, ReadinessFixture.third].map { text in
            QueryFixture.id(ofTask: text)
        }
        #expect(ids == expected)
        #expect(firstPage.items.count == Self.pageSize)
        #expect(secondPage.nextCursor == nil)
    }

    @Test("A task page has no nodes and no edges field, so a selection of one of them gives an error")
    func taskPageHasNoNodesOrEdges() async throws {
        for field in ["nodes", "edges"] {
            let response = try await QueryFixture().respond(to: "{ board { tasks { \(field) { id } } } }")
            #expect(try !NameRewriteTests.errors(of: response).isEmpty, "\(response)")
        }
    }

    @Test("The tasks of the board are in column order, and then in ordinal order in a column")
    func tasksAreInColumnOrderThenOrdinalOrder() async throws {
        var fixture = try QueryFixture()
        let fourth = TaskNode(
            id: try DependencyMarkersTests.ulid(of: ReadinessFixture.fourth),
            fields: ReadinessFixture.fields(),
            title: ReadinessFixture.fourth,
            column: QueryFixture.edge(to: .column(slug: ReadinessFixture.doing)),
            ordinal: Ordinal(before: .first)
        )
        fixture.graph.update(with: .task(fourth))
        let response = try await fixture.respond(
            to: "{ board { tasks { items { title } } } }"
        )
        let titles = [
            QueryFixture.secondTitle, ReadinessFixture.fourth, QueryFixture.firstTitle, QueryFixture.thirdTitle,
        ]
        let items = titles.map { title in #"{"title":"\#(title)"}"# }
        #expect(response == #"{"data":{"board":{"tasks":{"items":[\#(items.joined(separator: ","))]}}}}"#)
    }

    @Test("The derived fields of a task come from the readiness, the checklist, and the tags")
    func taskHasItsDerivedFields() async throws {
        let response = try await QueryFixture().respond(
            to: """
                { board { task(id: "\(ReadinessFixture.first)") { shortId ready virtualTags
                    blockedBy { title } progress { total completed } assignees { name } tags { name color } } } }
                """
        )
        let shortID = ShortID(ofULIDString: ReadinessFixture.first).value
        let color = AutoColor.color(forText: QueryFixture.tagSlug)
        let expected = #"{"data":{"board":{"task":{"shortId":"\#(shortID)","ready":true,"#
            + #""virtualTags":["READY","MEDIUM"],"#
            + #""blockedBy":[],"progress":{"total":2,"completed":1},"#
            + #""assignees":[{"name":"\#(QueryFixture.actorName)"}],"#
            + #""tags":[{"name":"\#(QueryFixture.tagSlug)","color":"\#(color)"}]}}}}"#
        #expect(response == expected)
    }

    @Test("A task that waits for a task that is not done is blocked by it")
    func blockedTaskNamesItsBlocker() async throws {
        let response = try await QueryFixture().respond(
            to: """
                { board { task(id: "\(ReadinessFixture.second)") { ready virtualTags blockedBy { title } } } }
                """
        )
        let expected = #"{"data":{"board":{"task":{"ready":false,"virtualTags":["BLOCKED","HIGH"],"#
            + #""blockedBy":[{"title":"\#(QueryFixture.firstTitle)"}]}}}}"#
        #expect(response == expected)
    }

    @Test("A column, an actor, and a tag list their tasks")
    func columnActorAndTagListTheirTasks() async throws {
        let response = try await QueryFixture().respond(
            to: "{ board { columns { items { name order tasks { items { title } } } } "
                + "actors { items { tasks { items { title } } } } tags { items { tasks { items { title } } } } } }"
        )
        let columnTitles = [
            ReadinessFixture.todo: [QueryFixture.secondTitle], ReadinessFixture.doing: [QueryFixture.firstTitle],
            ReadinessFixture.done: [QueryFixture.thirdTitle],
        ]
        let columns = ReadinessFixture.defaultColumns.enumerated().map { order, slug in
            let tasks = columnTitles[slug, default: []].map { title in #"{"title":"\#(title)"}"# }
            return #"{"name":"","order":\#(order),"tasks":{"items":[\#(tasks.joined(separator: ","))]}}"#
        }
        let firstTask = #"{"items":[{"tasks":{"items":[{"title":"\#(QueryFixture.firstTitle)"}]}}]}"#
        let expected = #"{"data":{"board":{"columns":{"items":[\#(columns.joined(separator: ","))]},"#
            + #""actors":\#(firstTask),"tags":\#(firstTask)}}}"#
        #expect(response == expected)
    }

    @Test("The summary of the board counts its live tasks")
    func boardHasItsSummary() async throws {
        let response = try await QueryFixture().respond(
            to: "{ board { name summary { total ready blocked done percent } } }"
        )
        let expected = #"{"data":{"board":{"name":"\#(QueryFixture.boardName)","#
            + #""summary":{"total":\#(Self.taskCount),"ready":\#(Self.readyCount),"blocked":1,"done":1,"#
            + #""percent":\#(Self.donePercent)}}}}"#
        #expect(response == expected)
    }

    @Test("Query.board with the key of the current board returns the board")
    func boardByKeyReturnsTheBoard() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ board(id: "\#(DependencyMarkersTests.boardKey)") { name } }"#
        )
        #expect(response == #"{"data":{"board":{"name":"\#(QueryFixture.boardName)"}}}"#)
    }

    @Test("Query.board with the key of a different board returns null and an error")
    func boardByOtherKeyReturnsNull() async throws {
        let response = try await QueryFixture().respond(to: #"{ board(id: "local/other") { name } }"#)
        #expect(response.hasPrefix(#"{"data":{"board":null},"errors":["#))
        #expect(response.contains(#""path":["board"]"#))
    }

    @Test("Board.task with an unknown id returns null and no error")
    func unknownTaskReturnsNull() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ board { task(id: "\#(ReadinessFixture.ghost)") { title } } }"#
        )
        #expect(response == #"{"data":{"board":{"task":null}}}"#)
    }

    @Test("Board.tasks with an after text that is not a cursor returns null and INVALID_CURSOR")
    func unknownCursorGivesAnError() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ board { tasks(after: "\#(ReadinessFixture.ghost)") { items { id } } } }"#
        )
        #expect(response.hasPrefix(#"{"data":{"board":{"tasks":null}},"errors":["#))
        #expect(response.contains(#""path":["board","tasks"]"#))
        #expect(try NameRewriteTests.errorCodes(of: response) == ["INVALID_CURSOR"])
    }
}
