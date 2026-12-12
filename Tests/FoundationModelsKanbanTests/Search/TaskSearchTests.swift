import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the ranked search over the tasks of a board: `Board.searchTasks` with `MetadataSearcher` (plan.md §6.4, §12
/// item 6).
///
/// Most tests search the board of ``QueryFixture``: "Port the parser" in `doing` with the tag `bug`, "Write the tests"
/// in `todo`, and "Ship it" in the terminal column `done`. The body of the first task holds the word "Write".
@Suite("Search: searchTasks with MetadataSearcher", .watcherBudget)
struct TaskSearchTests {
    /// A word of the title of the second task only.
    static let titleWord = "tests"

    /// A word of the title of the second task and of the body of the first task.
    static let sharedWord = "write"

    /// A word of the title of the done third task only.
    static let doneWord = "ship"

    /// A word of ``QueryFixture/commentBody``, the comment of the first task. No task has the word.
    static let commentWord = "looks"

    /// A word of ``AddUpdateTaskTests/title``, the title of the task that the `addTask` test adds. No task of the
    /// engine fixture has the word.
    static let addedWord = "guide"

    /// The ref of the column that the engine test adds after the `todo` column, so that `todo` is not the terminal
    /// column and its tasks are not done.
    static let doneColumn = LocalRef.column(slug: ReadinessFixture.done)

    /// The sort key of ``doneColumn``: after the `todo` column of the engine fixture, whose order is 0.
    static let doneColumnOrder = 1

    /// The `first` argument of the paging test: fewer than the hits of ``sharedWord``.
    static let limitedHitCount = 1

    /// The selection of each hit of a `searchTasks` query.
    static let hitSelection = "{ items { task { id } } nextCursor unknownKeys total }"

    /// The page size of a search that must give each hit: more than the tasks of each fixture.
    static let fullPageSize = 10

    // MARK: - Response

    /// The `data` part of a response to a `searchTasks` query: `{ board { searchTasks { … } } }`.
    struct SearchResponse: Decodable {
        /// The `data` object.
        struct DataObject: Decodable {
            /// The `board` object.
            let board: BoardObject
        }

        /// The `board` object.
        struct BoardObject: Decodable {
            /// The page, or `nil` when the field has an error.
            let searchTasks: Page?
        }

        /// The `data` object.
        let data: DataObject
    }

    /// One page of a response.
    struct Page: Decodable {
        /// The hits, in the order of the search.
        let items: [Hit]

        /// The cursor of the next page, or `nil` on the last page.
        let nextCursor: String?

        /// The metadata keys of the query and of the filter that no task has.
        let unknownKeys: [String]

        /// The count of the tasks that match, or `nil`.
        let total: Int?
    }

    /// One hit of a response.
    struct Hit: Decodable, Equatable {
        /// The task of the hit.
        let task: TaskID
    }

    /// A task in a response: its `id`.
    struct TaskID: Decodable, Equatable {
        /// The full URI of the task.
        let id: String
    }

    // MARK: - Fake embedders

    /// An embedder that gives the same vector length for each text: the length of the text and a constant.
    struct FakeEmbedder: PooledEmbedding {
        /// The second value of each vector.
        static let constant: Float = 1

        /// Embeds each text.
        ///
        /// - Parameter texts: The texts.
        /// - Returns: One vector for each text.
        func embed(texts: [String]) async throws -> [[Float]] {
            texts.map { text in [Float(text.count), Self.constant] }
        }
    }

    /// An embedder that always fails.
    struct FailingEmbedder: PooledEmbedding {
        /// The error of each embed.
        struct EmbedFailure: Error {}

        /// Throws the error of each embed.
        ///
        /// - Parameter texts: The texts.
        /// - Returns: No value.
        /// - Throws: ``EmbedFailure``.
        func embed(texts: [String]) async throws -> [[Float]] {
            throw EmbedFailure()
        }
    }

    // MARK: - Fixture

    /// Gives the `searchTasks` document with some arguments.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments, for example `query: "tests"`, with no `first`.
    ///   - first: The page size.
    /// - Returns: The document.
    static func document(searchingWith arguments: String, first: Int = fullPageSize) -> String {
        "{ board { name searchTasks(\(arguments), first: \(first)) \(hitSelection) } }"
    }

    /// Reads the page of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The page.
    /// - Throws: An error when the response is not the expected JSON, or when the field is `null`.
    static func page(of response: String) throws -> Page {
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: Data(response.utf8))
        return try #require(decoded.data.board.searchTasks, "\(response)")
    }

    /// Sends a `searchTasks` query to the board of a fixture.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments of `searchTasks`.
    ///   - first: The page size.
    ///   - fixture: The board that the call reads.
    ///   - search: The task search of the call.
    /// - Returns: The response JSON text.
    /// - Throws: An error when the fixture cannot run the query.
    static func response(
        searchingWith arguments: String,
        first: Int = fullPageSize,
        in fixture: QueryFixture,
        using search: TaskSearch
    ) async throws -> String {
        try await fixture.respond(to: document(searchingWith: arguments, first: first), searchingWith: search)
    }

    /// Reads one page of a search of the board of a fixture.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments of `searchTasks`.
    ///   - first: The page size.
    ///   - fixture: The board that the call reads.
    ///   - search: The task search of the call.
    /// - Returns: The page.
    /// - Throws: An error when the response is not the expected JSON, or when the field is `null`.
    static func page(
        searchingWith arguments: String,
        first: Int = fullPageSize,
        in fixture: QueryFixture,
        using search: TaskSearch
    ) async throws -> Page {
        try page(of: await response(searchingWith: arguments, first: first, in: fixture, using: search))
    }

    /// Searches the board of a fixture.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments of `searchTasks`.
    ///   - fixture: The board that the call reads.
    ///   - search: The task search of the call.
    /// - Returns: The hits.
    /// - Throws: An error when the response is not the expected JSON, or when the field is `null`.
    static func hits(
        searchingWith arguments: String,
        in fixture: QueryFixture,
        using search: TaskSearch
    ) async throws -> [Hit] {
        try await page(searchingWith: arguments, in: fixture, using: search).items
    }

    /// Searches the board of ``QueryFixture`` with a search that indexes the same board.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments of `searchTasks`.
    ///   - embedder: The embedder of the search, or `nil` for no embedder.
    /// - Returns: The hits.
    /// - Throws: An error when the response is not the expected JSON, or when the field is `null`.
    static func hits(
        searchingWith arguments: String,
        embeddingWith embedder: (any PooledEmbedding)? = nil
    ) async throws -> [Hit] {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch(embeddingWith: embedder)
        return try await hits(searchingWith: arguments, in: fixture, using: search)
    }

    /// Searches the board of an engine.
    ///
    /// - Parameters:
    ///   - arguments: The text of the arguments of `searchTasks`.
    ///   - graph: The engine.
    /// - Returns: The hits.
    /// - Throws: An error when the response is not the expected JSON, or when the field is `null`.
    static func hits(searchingWith arguments: String, on graph: KanbanGraph) async throws -> [Hit] {
        let response = try await KanbanGraphTests.execute(document(searchingWith: arguments), on: graph)
        return try page(of: response).items
    }

    /// Gives the URI of a task of ``QueryFixture``.
    ///
    /// - Parameter text: The ULID text of the task.
    /// - Returns: The URI text.
    static func id(ofTask text: String) -> String {
        QueryFixture.id(ofTask: text)
    }

    /// Gives the `query` argument of a word.
    ///
    /// - Parameter word: The word.
    /// - Returns: The argument text, for example `query: "tests"`.
    static func query(_ word: String) -> String {
        #"query: "\#(word)""#
    }

    /// Gives the arguments of the page after a page.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the search, with no `after`.
    ///   - page: The page before, which must have a `nextCursor`.
    /// - Returns: The arguments with `after`.
    /// - Throws: An error when the page is the last page.
    static func arguments(_ arguments: String, after page: Page) throws -> String {
        #"\#(arguments), after: "\#(try #require(page.nextCursor))""#
    }

    // MARK: - Ranking

    @Test("A search for a word in the title ranks that task first, with and with no embedder", arguments: [false, true])
    func titleWordRanksTaskFirst(hasEmbedder: Bool) async throws {
        let embedder = hasEmbedder ? FakeEmbedder() : nil
        let hits = try await Self.hits(searchingWith: Self.query(Self.titleWord), embeddingWith: embedder)
        #expect(hits.first?.task.id == Self.id(ofTask: ReadinessFixture.second))
    }

    @Test("With a failing embedder, the search still returns results and gives no error")
    func failingEmbedderStillReturnsResults() async throws {
        let hits = try await Self.hits(searchingWith: Self.query(Self.titleWord), embeddingWith: FailingEmbedder())
        #expect(hits.first?.task.id == Self.id(ofTask: ReadinessFixture.second))
    }

    @Test("A word of a comment finds the task of the comment")
    func commentWordFindsTask() async throws {
        let hits = try await Self.hits(searchingWith: Self.query(Self.commentWord))
        #expect(hits.map(\.task.id) == [Self.id(ofTask: ReadinessFixture.first)])
    }

    /// The `updated` time of each task of ``queryWithNoRankingWordGivesNewestFirst()``, in seconds: the second task is
    /// the newest, then the third task, then the first task.
    static let updateSeconds = [
        (task: ReadinessFixture.first, seconds: 1),
        (task: ReadinessFixture.second, seconds: 3),
        (task: ReadinessFixture.third, seconds: 2),
    ]

    /// Makes the board of ``QueryFixture`` with the `updated` times of ``updateSeconds``.
    ///
    /// - Returns: The fixture.
    /// - Throws: An error when the board has no task of the list.
    static func fixtureWithUpdateTimes() throws -> QueryFixture {
        var fixture = try QueryFixture()
        for update in updateSeconds {
            let ref = LocalRef.task(try DependencyMarkersTests.ulid(of: update.task))
            var task = try LiveGraphApplyTests.task(ref, in: fixture.graph)
            task.fields.updated = ReadinessFixture.time(atSecond: update.seconds)
            fixture.graph.update(with: .task(task))
        }
        return fixture
    }

    @Test("A query with no plain word and no phrase gives the newest updated task first")
    func queryWithNoRankingWordGivesNewestFirst() async throws {
        let fixture = try Self.fixtureWithUpdateTimes()
        let hits = try await Self.hits(
            searchingWith: Self.query("type:task"), in: fixture, using: await fixture.makeSearch())
        let expected = [ReadinessFixture.second, ReadinessFixture.third, ReadinessFixture.first]
        #expect(hits.map(\.task.id) == expected.map(Self.id(ofTask:)))
    }

    @Test("The task that a word finds comes first, and the other tasks follow, the newest updated first")
    func foundTaskComesBeforeNewerTasks() async throws {
        let fixture = try Self.fixtureWithUpdateTimes()
        let hits = try await Self.hits(
            searchingWith: Self.query("\(Self.doneWord) || type:task"), in: fixture, using: await fixture.makeSearch())
        let expected = [ReadinessFixture.third, ReadinessFixture.second, ReadinessFixture.first]
        #expect(hits.map(\.task.id) == expected.map(Self.id(ofTask:)))
    }

    // MARK: - Selection

    @Test("The filter removes the tasks that do not match it")
    func filterApplies() async throws {
        let arguments = ##"\##(Self.query(Self.sharedWord)), filter: "#\##(QueryFixture.tagSlug)""##
        let hits = try await Self.hits(searchingWith: arguments)
        #expect(hits.map(\.task.id) == [Self.id(ofTask: ReadinessFixture.first)])
    }

    @Test("A plain word, a phrase, or a group with a word in the filter removes each task that does not match", arguments: [
        titleWord,
        #"\"write the tests\""#,
        "\(titleWord) -#\(QueryFixture.tagSlug)",
        "(\(titleWord) || #no-such-tag)",
    ])
    func textOfFilterIsTest(filter: String) async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch(embeddingWith: FakeEmbedder())
        await search.waitForEmbeddings()
        // The embedder finds each task, so only a test can remove one.
        let all = try await Self.hits(searchingWith: Self.query(Self.sharedWord), in: fixture, using: search)
        #expect(all.count > 1)
        let arguments = #"\#(Self.query(Self.sharedWord)), filter: "\#(filter)""#
        let hits = try await Self.hits(searchingWith: arguments, in: fixture, using: search)
        #expect(hits.map(\.task.id) == [Self.id(ofTask: ReadinessFixture.second)])
    }

    @Test("A word in the filter does not rank: the order is the order of the query")
    func textOfFilterDoesNotRank() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        for word in [Self.titleWord, Self.sharedWord, Self.doneWord] {
            let query = Self.query("\(word) || type:task")
            let order = try await Self.hits(searchingWith: query, in: fixture, using: search)
            for other in [Self.titleWord, Self.sharedWord, Self.doneWord] {
                let arguments = #"\#(query), filter: "\#(other) || type:task""#
                let hits = try await Self.hits(searchingWith: arguments, in: fixture, using: search)
                #expect(hits == order, "\(word), \(other)")
            }
        }
    }

    @Test("With no filter, a done task is a hit, the same as Board.tasks")
    func doneTaskIsHitWithNoFilter() async throws {
        let hits = try await Self.hits(searchingWith: Self.query(Self.doneWord))
        #expect(hits.map(\.task.id).contains(Self.id(ofTask: ReadinessFixture.third)))
    }

    @Test("The filter !#DONE leaves out the done task")
    func notDoneFilterLeavesOutDoneTask() async throws {
        let hits = try await Self.hits(searchingWith: ##"\##(Self.query(Self.doneWord)), filter: "!#DONE""##)
        #expect(!hits.map(\.task.id).contains(Self.id(ofTask: ReadinessFixture.third)))
    }

    @Test("A filter that names the done column keeps the done task, the same as Board.tasks")
    func columnFilterKeepsDoneTask() async throws {
        let arguments = #"\#(Self.query(Self.doneWord)), filter: "column:\#(ReadinessFixture.done)""#
        let hits = try await Self.hits(searchingWith: arguments)
        #expect(hits.map(\.task.id) == [Self.id(ofTask: ReadinessFixture.third)])
    }

    @Test("A task that is deleted after the index update is not a hit")
    func deletedTaskIsExcluded() async throws {
        var fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let deleted = Self.id(ofTask: ReadinessFixture.second)
        let before = try await Self.hits(searchingWith: Self.query(Self.titleWord), in: fixture, using: search)
        #expect(before.map(\.task.id).contains(deleted))
        let ref = LocalRef.task(try DependencyMarkersTests.ulid(of: ReadinessFixture.second))
        var task = try LiveGraphApplyTests.task(ref, in: fixture.graph)
        task.fields.trashed = DependencyMarkersTests.trashed
        fixture.graph.update(with: .task(task))
        let after = try await Self.hits(searchingWith: Self.query(Self.titleWord), in: fixture, using: search)
        #expect(!after.map(\.task.id).contains(deleted))
    }

    @Test("A task in the Trash is not a hit, and after a restore it is a hit again")
    func restoredTaskIsHitAgain() async throws {
        var fixture = try QueryFixture()
        let ref = LocalRef.task(try DependencyMarkersTests.ulid(of: ReadinessFixture.second))
        try fixture.delete(nodeAt: ref)
        let search = await fixture.makeSearch()
        let task = Self.id(ofTask: ReadinessFixture.second)
        let plain = Self.query(Self.titleWord)
        let trashed = try await Self.hits(searchingWith: plain, in: fixture, using: search)
        #expect(!trashed.map(\.task.id).contains(task))
        try fixture.undelete(nodeAt: ref)
        let restored = try await Self.hits(searchingWith: plain, in: fixture, using: search)
        #expect(restored.first?.task.id == task)
    }

    /// The arguments of a search that asks for the Trash: the query or the filter names the key `trashed`.
    static let trashSearches = [
        #"query: "is:trashed""#,
        #"query: "tests", filter: "is:trashed""#,
        #"query: "tests", filter: "is:trashed || not:trashed""#,
    ]

    @Test("A search that asks for the Trash gives INVALID_QUERY with the corrective of the Trash in the group form", arguments: trashSearches)
    func trashSearchGivesInvalidQuery(arguments: String) async throws {
        let fixture = try QueryFixture()
        let response = try await Self.response(
            searchingWith: arguments, in: fixture, using: await fixture.makeSearch())
        #expect(response.contains(#""code":"INVALID_QUERY""#), "\(response)")
        // The response is JSON, so the quotes of `"is:trashed"` in the corrective are escaped.
        let corrective = Trash.searchCorrective(group: KanbanGraph.endpointName).replacingOccurrences(
            of: "\"", with: "\\\"")
        #expect(response.contains(corrective), "\(response)")
    }

    @Test("The pages of nextCursor give each hit one time, in the order of one full page")
    func cursorGivesNextPage() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let query = Self.query(Self.sharedWord)
        let all = try await Self.hits(searchingWith: query, in: fixture, using: search).map(\.task.id)
        var paged: [String] = []
        var arguments = query
        for _ in all {
            let page = try await Self.page(
                searchingWith: arguments, first: Self.limitedHitCount, in: fixture, using: search)
            paged += page.items.map(\.task.id)
            guard page.nextCursor != nil else {
                break
            }
            arguments = try Self.arguments(query, after: page)
        }
        #expect(all.count > Self.limitedHitCount)
        #expect(paged == all)
    }

    @Test("An after value that is not a cursor of the query gives INVALID_CURSOR")
    func wrongCursorGivesError() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let page = try await Self.page(
            searchingWith: Self.query(Self.sharedWord), first: Self.limitedHitCount, in: fixture, using: search)
        for cursor in ["nothing", try #require(page.nextCursor)] {
            let arguments = #"\#(Self.query(Self.titleWord)), after: "\#(cursor)""#
            let response = try await Self.response(searchingWith: arguments, in: fixture, using: search)
            #expect(response.contains(#""code":"INVALID_CURSOR""#), "\(response)")
        }
    }

    /// One query of the general syntax, and the tasks that it gives.
    struct SyntaxCase: Sendable, CustomTestStringConvertible {
        /// The query text, as a GraphQL string holds it.
        let query: String

        /// The ULID texts of the tasks that must be the result, in any order.
        let tasks: Set<String>

        /// The query, for the test output.
        var testDescription: String { query }
    }

    /// The start of ``titleWord``: the text of a filter that a person types into a box, one key at a time.
    static let titleWordStart = String(titleWord.prefix(3))

    @Test(
        "A filter matches as you type: only its last plain word also matches the start of a word",
        arguments: [
            (filter: titleWordStart, tasks: [ReadinessFixture.second]),
            (filter: "\(titleWordStart) -#\(QueryFixture.tagSlug)", tasks: []),
        ]
    )
    func filterMatchesAsYouType(filter: String, tasks: [String]) async throws {
        let fixture = try QueryFixture()
        let view = BoardView(of: fixture.graph, inBoard: DependencyMarkersTests.boardKey)
        let listed = try TaskSelection(filtering: filter).tasks(in: view)
        #expect(listed.map(\.id.text) == tasks.map(Self.id(ofTask:)))
    }

    /// The cases of ``searchAndListAgree(syntaxCase:)``. They have no plain word, which only ranks in a search.
    static let syntaxCases = [
        SyntaxCase(query: #"\"write the tests\""#, tasks: [ReadinessFixture.second]),
        SyntaxCase(query: "#\(QueryFixture.tagSlug)", tasks: [ReadinessFixture.first]),
        SyntaxCase(query: "-#\(QueryFixture.tagSlug)", tasks: [ReadinessFixture.second, ReadinessFixture.third]),
        SyntaxCase(query: "column:\(ReadinessFixture.done)", tasks: [ReadinessFixture.third]),
        SyntaxCase(query: "@\(ReadinessFixture.doing)", tasks: [ReadinessFixture.first]),
        SyntaxCase(query: "^\(ReadinessFixture.second)", tasks: [ReadinessFixture.second]),
        SyntaxCase(query: "created:1971-01-01..1972-01-01", tasks: []),
        SyntaxCase(
            query: "created:..1971-01-01",
            tasks: [ReadinessFixture.first, ReadinessFixture.second, ReadinessFixture.third]
        ),
    ]

    @Test("searchTasks and tasks(filter:) give the same tasks for a query with no plain word", arguments: syntaxCases)
    func searchAndListAgree(syntaxCase: SyntaxCase) async throws {
        let fixture = try QueryFixture()
        let expected = Set(syntaxCase.tasks.map(Self.id(ofTask:)))
        let hits = try await Self.hits(
            searchingWith: Self.query(syntaxCase.query),
            in: fixture,
            using: await fixture.makeSearch()
        )
        #expect(Set(hits.map(\.task.id)) == expected)
        let view = BoardView(of: fixture.graph, inBoard: DependencyMarkersTests.boardKey)
        let filter = syntaxCase.query.replacing(#"\""#, with: #"""#)
        let listed = try TaskSelection(filtering: filter).tasks(in: view)
        #expect(Set(listed.map(\.id.text)) == expected)
    }

    @Test("A key that no task has is in unknownKeys")
    func unknownKeyIsNamed() async throws {
        let fixture = try QueryFixture()
        let page = try await Self.page(
            searchingWith: Self.query("project:x"), in: fixture, using: await fixture.makeSearch())
        #expect(page.items.isEmpty)
        #expect(page.unknownKeys == ["project"])
    }

    @Test("A key that only the filter names is in unknownKeys")
    func unknownKeyOfFilterIsNamed() async throws {
        let fixture = try QueryFixture()
        let arguments = #"\#(Self.query(Self.sharedWord)), filter: "project:x""#
        let page = try await Self.page(searchingWith: arguments, in: fixture, using: await fixture.makeSearch())
        #expect(page.items.isEmpty)
        #expect(page.unknownKeys == ["project"])
    }

    @Test("unknownKeys of an empty first page has the keys of the query and of the filter, sorted")
    func unknownKeysAreSorted() async throws {
        let fixture = try QueryFixture()
        let page = try await Self.page(
            searchingWith: #"\#(Self.query("zeta:x omega:x")), filter: "alpha:x""#,
            in: fixture,
            using: await fixture.makeSearch()
        )
        #expect(page.items.isEmpty)
        #expect(page.unknownKeys == ["alpha", "omega", "zeta"])
    }

    /// A query that gives the tasks with ``sharedWord`` and names a key that no task has.
    static let sharedWordOrUnknownKey = query("\(sharedWord) || project:x")

    @Test("A first page with tasks has no unknownKeys, also when the query names an unknown key")
    func pageWithTasksHasNoUnknownKeys() async throws {
        let fixture = try QueryFixture()
        let page = try await Self.page(
            searchingWith: Self.sharedWordOrUnknownKey, in: fixture, using: await fixture.makeSearch())
        #expect(!page.items.isEmpty)
        #expect(page.unknownKeys == [])
    }

    @Test("An empty page after the first page has no unknownKeys")
    func emptyLaterPageHasNoUnknownKeys() async throws {
        var fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let first = try await Self.page(
            searchingWith: Self.sharedWordOrUnknownKey, first: Self.limitedHitCount, in: fixture, using: search)
        let given = first.items.map(\.task.id)
        // Each task that the first page did not give goes to the Trash, so the next page is empty.
        for task in [ReadinessFixture.first, ReadinessFixture.second] where !given.contains(Self.id(ofTask: task)) {
            try fixture.delete(nodeAt: .task(try DependencyMarkersTests.ulid(of: task)))
        }
        let next = try await Self.page(
            searchingWith: try Self.arguments(Self.sharedWordOrUnknownKey, after: first), in: fixture, using: search)
        #expect(next.items.isEmpty)
        #expect(next.unknownKeys == [])
    }

    @Test("total is the count of all matches on the first page, and null on a later page")
    func onlyFirstPageHasTotal() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let query = Self.query(Self.sharedWord)
        let all = try await Self.hits(searchingWith: query, in: fixture, using: search)
        let first = try await Self.page(searchingWith: query, first: Self.limitedHitCount, in: fixture, using: search)
        let next = try await Self.page(
            searchingWith: try Self.arguments(query, after: first),
            first: Self.limitedHitCount,
            in: fixture,
            using: search
        )
        #expect(all.count > Self.limitedHitCount)
        #expect(first.total == all.count)
        #expect(next.total == nil)
        #expect(!next.items.isEmpty)
    }

    @Test("The nextCursor of a page is not a cursor of the same query with another filter")
    func cursorOfOtherFilterGivesError() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let query = Self.query(Self.sharedWord)
        let page = try await Self.page(searchingWith: query, first: Self.limitedHitCount, in: fixture, using: search)
        let arguments = try Self.arguments(##"\##(query), filter: "!#DONE""##, after: page)
        let response = try await Self.response(
            searchingWith: arguments, first: Self.limitedHitCount, in: fixture, using: search)
        #expect(response.contains(#""code":"INVALID_CURSOR""#), "\(response)")
    }

    @Test("A filter that does not parse gives null for searchTasks, and the other fields keep their data")
    func invalidFilterGivesNullField() async throws {
        let fixture = try QueryFixture()
        let arguments = #"\#(Self.query(Self.titleWord)), filter: "&&""#
        let response = try await Self.response(
            searchingWith: arguments, in: fixture, using: await fixture.makeSearch())
        #expect(response.hasPrefix(#"{"data":{"board":{"name":"\#(QueryFixture.boardName)","searchTasks":null}},"#))
        #expect(response.contains(#""path":["board","searchTasks"]"#))
    }

    @Test("A wrong input of searchTasks gives the code of the search contract", arguments: [
        (#"query: "&&""#, fullPageSize, "INVALID_QUERY"),
        (#"query: """#, fullPageSize, "INVALID_QUERY"),
        (#"query: "x", filter: "&&""#, fullPageSize, "INVALID_QUERY"),
        (#"query: "x""#, 0, "INVALID_PAGE_SIZE"),
    ])
    func wrongInputGivesContractCode(arguments: String, first: Int, code: String) async throws {
        let fixture = try QueryFixture()
        let response = try await Self.response(
            searchingWith: arguments, first: first, in: fixture, using: await fixture.makeSearch())
        #expect(response.contains(#""code":"\#(code)""#), "\(response)")
    }

    // MARK: - Engine and commit

    @Test("After the addTask mutation commits a task, searchTasks on the same engine finds the new task")
    func addTaskUpdatesSearch() async throws {
        let directory = try TemporaryDirectory()
        _ = try Self.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let add = AddUpdateTaskTests.mutation(of: AddUpdateTaskTests.addTask(with: ""))
        let task = try AddUpdateTaskTests.firstTask(in: await KanbanGraphTests.execute(add, on: graph))
        let hits = try await Self.hits(searchingWith: Self.query(Self.addedWord), on: graph)
        #expect(hits.map(\.task.id) == [ColumnActorTests.id(of: .task(task))])
    }

    @Test("The engine indexes the board at the first load, and searchTasks finds a task of the logs")
    func engineSearchesLoadedBoard() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let word = try #require(KanbanGraphTests.taskTitle.split(separator: " ").last.map(String.init))
        let hits = try await Self.hits(searchingWith: Self.query(word), on: graph)
        #expect(hits.first?.task.id == ColumnActorTests.id(of: .task(task)))
    }

    /// Writes the fixture logs of the engine tests, plus a terminal column after the `todo` column, so that the task
    /// of the fixture is not done, and a body of the task, so that the search has a text to embed.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: The ULID of the task of the fixture.
    static func writeFixture(inRepoAt root: URL) throws -> ULID {
        var (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: root)
        let column = try PatchInput(
            node: doneColumn,
            set: ["name": .json(.string(ReadinessFixture.done)), "order": .json(.number(Number(doneColumnOrder)))]
        )
        let body = try PatchInput(
            node: .task(task),
            edit: PatchEdit(body: UnifiedDiff(from: "", to: QueryFixture.firstBody).text)
        )
        for patch in [column, body] {
            try KanbanGraphTests.append(patch, mintingFrom: &ids, to: EventLog(repositoryAt: root))
        }
        return task
    }
}
