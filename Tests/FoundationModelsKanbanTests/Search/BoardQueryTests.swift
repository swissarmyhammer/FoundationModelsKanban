import Foundation
import FoundationModelsMetadataRegistry
import Testing

@testable import FoundationModelsKanban

/// Tests the metadata and the cross references that a node gives to the general search (``NodeSearchItem``), with the
/// queries that name them (``BoardQuery``).
///
/// The parser and the test of a query are in FoundationModelsMetadataRegistry, with their tests. These tests prove that
/// the facts of a board are in the items.
@Suite("Board query: the metadata and the cross references of a node")
struct BoardQueryTests {
    /// The ULID text of the first task of the sample board.
    static let first = ReadinessFixture.first

    /// The ULID text of the second task of the sample board.
    static let second = ReadinessFixture.second

    /// The ULID text of the third task of the sample board.
    static let third = ReadinessFixture.third

    /// The ULID text of the fourth task of the sample board.
    static let fourth = ReadinessFixture.fourth

    /// The ULID text of a task that no board of the tests has.
    static let ghost = ReadinessFixture.ghost

    /// The current key of the sample board.
    static let boardKey = DependencyMarkersTests.boardKey

    /// The key of a different board.
    static let otherBoardKey = DependencyMarkersTests.otherBoardKey

    /// The slug of the actor that has a name of two words.
    static let alice = "alice"

    /// The name of the actor `alice`.
    static let aliceName = "Alice Smith"

    /// The slug of the actor that has a name of one word.
    static let will = "will"

    /// The name that the sample board gives to the column `doing`.
    static let doingName = "In Progress"

    /// The slug of the tag that a rename redirects to the tag `defect`.
    static let oldTag = "old"

    /// The slug of the target of the rename of the tag `old`.
    static let defectTag = "defect"

    /// The slug of a real tag with the name of the Rust virtual tag `BLOCKING`, which is not a virtual tag here.
    static let blockingTag = "blocking"

    /// The real tags of the sample board, other than the renamed tag.
    static let sampleTags = ["bug", "feature", "docs", "done", defectTag]

    /// Gives a URL of a node of a board.
    ///
    /// - Parameters:
    ///   - type: The node type of the node.
    ///   - localID: The local id of the node: a slug or a ULID text.
    ///   - key: The key of the board of the node.
    /// - Returns: The URL, for example `kanban://<board-key>/tag/bug`.
    static func url(ofType type: PatchNodeType, withID localID: String, inBoard key: String = boardKey) -> String {
        "\(NodeURI.scheme)\(key)/\(type.pathSegment)/\(localID)"
    }

    /// Makes the sample board.
    ///
    /// - The first task is in `todo`, has the tag edge `bug`, and is assigned to `alice`.
    /// - The second task is in `doing`, has the marker `#feature`, is assigned to `will`, and depends on the first
    ///   task with an edge.
    /// - The third task is in `done`, has the tag edges `docs` and `done`, and depends on the second task with a
    ///   marker URL in its body.
    /// - The fourth task is in `todo`, has the tag edge `old` (renamed to `defect`), and depends on a task of a
    ///   different board.
    ///
    /// - Returns: The board.
    /// - Throws: An error when a test ULID is not valid.
    static func sampleBoard() throws -> ReadinessFixture {
        var board = ReadinessFixture()
        board.addColumn(withSlug: ReadinessFixture.doing, named: doingName, order: 1)
        board.addActor(withSlug: alice, named: aliceName)
        board.addActor(withSlug: will, named: "Will")
        for slug in sampleTags {
            board.addTag(withSlug: slug)
        }
        board.addTag(withSlug: oldTag, renamedTo: defectTag)
        try board.addTask(withULID: first, taggedWith: ["bug"], assignedTo: [alice])
        try board.addTask(
            withULID: second,
            inColumn: ReadinessFixture.doing,
            assignedTo: [will],
            dependingOn: [first],
            fields: ReadinessFixture.fields(body: "#feature request")
        )
        try board.addTask(
            withULID: third,
            inColumn: ReadinessFixture.done,
            taggedWith: ["docs", "done"],
            fields: ReadinessFixture.fields(body: "after \(DependencyMarkersTests.url(ofTask: second))")
        )
        try board.addTask(
            withULID: fourth,
            taggedWith: [oldTag],
            dependingOnRemote: [try DependencyMarkersTests.uri(ofTask: ghost, inBoard: otherBoardKey)]
        )
        return board
    }

    /// Evaluates a parsed filter against each node of a board, of each node type.
    ///
    /// - Parameters:
    ///   - filter: The parsed filter.
    ///   - board: The board.
    /// - Returns: The local refs of the nodes that match, in slot order.
    static func matchingRefs(of filter: BoardQuery, in board: ReadinessFixture) -> [LocalRef] {
        let view = BoardView(of: board.graph, inBoard: boardKey)
        return board.graph.allSlots.compactMap { slot in
            guard let node = board.graph.node(at: slot) else {
                return nil
            }
            let item = NodeSearchItem(of: node, at: slot, in: view)
            return BoardQuery?.some(filter).matches(item, showingTrash: true) ? node.ref : nil
        }
    }

    /// Parses a filter and evaluates it against each node of a board, of each node type.
    ///
    /// This is the one place that parses the text of a filter. Each helper that takes the text calls it.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - board: The board.
    /// - Returns: The local refs of the nodes that match, in slot order.
    /// - Throws: An error when the filter does not parse.
    static func matchingRefs(of filter: String, in board: ReadinessFixture) throws -> [LocalRef] {
        matchingRefs(of: try BoardQuery(parsing: filter), in: board)
    }

    /// Parses a filter and evaluates it against each node of a board, of each node type.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - board: The board.
    /// - Returns: The text of the local ref of each node that matches, in slot order, for example `column/todo`.
    /// - Throws: An error when the filter does not parse.
    static func nodeMatches(of filter: String, in board: ReadinessFixture) throws -> [String] {
        try matchingRefs(of: filter, in: board).map(\.description)
    }

    /// Gives the ULID text of each task ref in a list of local refs.
    ///
    /// - Parameter refs: The local refs, of each node type.
    /// - Returns: The ULID texts of the task refs, in the order of `refs`.
    static func taskULIDs(in refs: [LocalRef]) -> [String] {
        refs.compactMap { ref in
            guard case .task(let ulid) = ref else {
                return nil
            }
            return ulid.ulidString
        }
    }

    /// Evaluates a parsed filter against each task of a board.
    ///
    /// - Parameters:
    ///   - filter: The parsed filter.
    ///   - board: The board.
    /// - Returns: The ULID texts of the tasks that match, in slot order.
    static func matches(of filter: BoardQuery, in board: ReadinessFixture) -> [String] {
        taskULIDs(in: matchingRefs(of: filter, in: board))
    }

    /// Parses a filter and evaluates it against each task of a board.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - board: The board.
    /// - Returns: The ULID texts of the tasks that match, in slot order.
    /// - Throws: An error when the filter does not parse.
    static func matches(of filter: String, in board: ReadinessFixture) throws -> [String] {
        taskULIDs(in: try matchingRefs(of: filter, in: board))
    }

    /// Parses a filter and evaluates it against each task of the sample board.
    ///
    /// - Parameter filter: The text of the filter.
    /// - Returns: The ULID texts of the tasks that match, in slot order.
    /// - Throws: An error when the filter does not parse or a test ULID is not valid.
    static func sampleMatches(of filter: String) throws -> [String] {
        try matches(of: filter, in: try sampleBoard())
    }

    // MARK: - Rust evaluator tests

    @Test("A tag atom matches a task with the tag")
    func tagMatch() throws {
        #expect(try Self.sampleMatches(of: "#bug") == [Self.first])
    }

    @Test("A tag atom does not match a task without the tag")
    func tagNoMatch() throws {
        #expect(try !Self.sampleMatches(of: "#feature").contains(Self.first))
    }

    @Test("A tag atom ignores the case of a real tag")
    func tagCaseInsensitive() throws {
        var board = ReadinessFixture()
        board.addTag(withSlug: "bug")
        try board.addTask(withULID: Self.first, taggedWith: ["bug"])
        try board.addTask(withULID: Self.second)
        #expect(try Self.matches(of: "#BUG", in: board) == [Self.first])
    }

    @Test("An assignee atom matches a task assigned to the actor")
    func assigneeMatch() throws {
        #expect(try Self.sampleMatches(of: "@will") == [Self.second])
    }

    @Test("^ gives the task itself, and @ gives the tasks that depend on it")
    func refMatch() throws {
        #expect(try Self.sampleMatches(of: "^\(Self.first)") == [Self.first])
        #expect(try Self.sampleMatches(of: "@\(Self.first)") == [Self.second])
        #expect(try Self.sampleMatches(of: "dependsOn:\(Self.first)") == [Self.second])
    }

    @Test("AND needs the two sides")
    func and() throws {
        #expect(try Self.sampleMatches(of: "#bug && @alice") == [Self.first])
        #expect(try Self.sampleMatches(of: "#bug && @will").isEmpty)
        #expect(try Self.sampleMatches(of: "#feature && @alice").isEmpty)
    }

    @Test("OR needs one side")
    func or() throws {
        #expect(try Self.sampleMatches(of: "#bug || #feature") == [Self.first, Self.second])
        #expect(try Self.sampleMatches(of: "#nothing-here || #absent").isEmpty)
    }

    @Test("NOT inverts the match")
    func not() throws {
        #expect(try Self.sampleMatches(of: "!#done") == [Self.first, Self.second, Self.fourth])
    }

    @Test("A combined filter with groups, AND, and NOT")
    func complexExpression() throws {
        #expect(try Self.sampleMatches(of: "(#bug || #feature) && @will && !#done") == [Self.second])
        #expect(try Self.sampleMatches(of: "(#bug || #feature) && @alice && !#done") == [Self.first])
    }

    // MARK: - Rust kanban tests

    @Test("A body marker gives a tag that a tag atom matches")
    func markerTag() throws {
        #expect(try Self.sampleMatches(of: "#feature") == [Self.second])
    }

    @Test("Two atoms next to each other are an AND")
    func implicitAnd() throws {
        #expect(try Self.sampleMatches(of: "#bug @alice") == [Self.first])
        #expect(try Self.sampleMatches(of: "#bug @will").isEmpty)
    }

    @Test("The virtual tags READY and BLOCKED")
    func virtualTags() throws {
        #expect(try Self.sampleMatches(of: "#READY") == [Self.first])
        #expect(try Self.sampleMatches(of: "#BLOCKED") == [Self.second, Self.third, Self.fourth])
    }

    @Test("#BLOCKING on a board with no tag blocking matches no task and gives no error, also for a depended-on task")
    func blockingWithoutRealTagMatchesNothing() throws {
        #expect(try Self.sampleMatches(of: "#BLOCKING").isEmpty)
    }

    @Test("#BLOCKING is an ordinary tag atom: it matches the tasks with the real tag blocking, in any case")
    func blockingMatchesRealTag() throws {
        var board = ReadinessFixture()
        board.addTag(withSlug: Self.blockingTag)
        try board.addTask(withULID: Self.first, taggedWith: [Self.blockingTag])
        try board.addTask(withULID: Self.second)
        try board.addTask(withULID: Self.third, dependingOn: [Self.second])
        #expect(try Self.matches(of: "#BLOCKING", in: board) == [Self.first])
        #expect(try Self.matches(of: "#blocking", in: board) == [Self.first])
    }

    @Test("The priority tags HIGH, MEDIUM, and LOW select the open tasks by their third of the board order")
    func priorityTags() throws {
        // Board order of the open tasks: the first and the fourth task in `todo`, then the second task in `doing`.
        #expect(try Self.sampleMatches(of: "#HIGH") == [Self.first])
        #expect(try Self.sampleMatches(of: "#MEDIUM") == [Self.fourth])
        #expect(try Self.sampleMatches(of: "#low") == [Self.second])
    }

    @Test("A virtual tag ignores case")
    func virtualTagCaseInsensitive() throws {
        #expect(try Self.sampleMatches(of: "#ready") == [Self.first])
        #expect(try Self.sampleMatches(of: "#Blocked") == [Self.second, Self.third, Self.fourth])
    }

    @Test("A virtual tag together with a real tag")
    func virtualTagWithRealTag() throws {
        #expect(try Self.sampleMatches(of: "#READY && #bug") == [Self.first])
        #expect(try Self.sampleMatches(of: "#READY && #feature").isEmpty)
    }

    @Test("The virtual tag CONFLICT")
    func conflictTag() throws {
        var board = ReadinessFixture()
        try board.addTask(withULID: Self.first, fields: ReadinessFixture.fields(hasConflict: true))
        try board.addTask(withULID: Self.second)
        #expect(try Self.matches(of: "#CONFLICT", in: board) == [Self.first])
    }

    @Test("The virtual tag DONE matches a live task in the terminal column, and NOT DONE matches the others")
    func doneTag() throws {
        var board = ReadinessFixture()
        try board.addTask(withULID: Self.first, inColumn: ReadinessFixture.done)
        try board.addTask(withULID: Self.second)
        let tombstone = ReadinessFixture.fields(isDeleted: true)
        try board.addTask(withULID: Self.third, inColumn: ReadinessFixture.done, fields: tombstone)
        #expect(try Self.matches(of: "#DONE", in: board) == [Self.first])
        #expect(try Self.matches(of: "!#DONE", in: board) == [Self.second, Self.third])
    }

    @Test("The keyword operators in lowercase")
    func lowercaseKeywords() throws {
        #expect(try Self.sampleMatches(of: "not #done and @alice or #docs") == [Self.first, Self.third])
    }

    @Test("The keyword operators in uppercase")
    func uppercaseKeywords() throws {
        #expect(try Self.sampleMatches(of: "NOT #done AND @will") == [Self.second])
    }

    @Test("A tag that names nothing matches nothing")
    func unknownTag() throws {
        #expect(try Self.sampleMatches(of: "#nonexistent-tag").isEmpty)
    }

    @Test("A tag marker keeps a dot in the tag and loses the dot at its end, and the old parse stopped at each dot")
    func markerWithDot() throws {
        var board = ReadinessFixture()
        board.addTag(withSlug: "v2")
        board.addTag(withSlug: TagID.id(forKey: "v2.0"), named: "v2.0")
        try board.addTask(withULID: Self.first, fields: ReadinessFixture.fields(body: "#v2.0 release"))
        try board.addTask(withULID: Self.second, fields: ReadinessFixture.fields(body: "ship #v2."))
        try board.addTask(withULID: Self.third)
        #expect(try Self.matches(of: "#v2.0", in: board) == [Self.first])
        #expect(try Self.matches(of: "#v2", in: board) == [Self.second])
    }

    @Test("The key of a marker with _ matches the marker, and the text before the _ does not")
    func markerWithUnderscore() throws {
        var board = ReadinessFixture()
        board.addTag(withSlug: TagMarkersTests.underscoreMarkerKey)
        board.addTag(withSlug: TagMarkersTests.underscoreMarkerHead)
        let body = ReadinessFixture.fields(body: "#\(TagMarkersTests.underscoreMarker) found")
        try board.addTask(withULID: Self.first, fields: body)
        try board.addTask(withULID: Self.second)
        #expect(try Self.matches(of: "#\(TagMarkersTests.underscoreMarkerKey)", in: board) == [Self.first])
        #expect(try Self.matches(of: "#\(TagMarkersTests.underscoreMarkerHead)", in: board) == [])
    }

    @Test("An assignee atom matches the slug of the actor name")
    func assigneeSlugOfName() throws {
        #expect(try Self.sampleMatches(of: "@alice-smith") == [Self.first])
        #expect(try Self.sampleMatches(of: #"assignee:"alice smith""#) == [Self.first])
    }

    @Test("An assignee atom ignores case")
    func assigneeCaseInsensitive() throws {
        #expect(try Self.sampleMatches(of: "@ALICE") == [Self.first])
    }

    @Test("An assignee atom that names nothing matches nothing")
    func unknownAssignee() throws {
        #expect(try Self.sampleMatches(of: "@nobody").isEmpty)
    }

    @Test("An assignee atom does not match a tombstoned actor")
    func tombstonedAssignee() throws {
        var board = ReadinessFixture()
        board.addActor(withSlug: Self.will, isDeleted: true)
        try board.addTask(withULID: Self.first, assignedTo: [Self.will])
        #expect(try Self.matches(of: "@will", in: board).isEmpty)
    }

    // MARK: - Tags

    @Test("A task with an edge to a renamed tag has the new name and the old name")
    func renamedTagEdge() throws {
        #expect(try Self.sampleMatches(of: "#defect") == [Self.fourth])
        #expect(try Self.sampleMatches(of: "#old") == [Self.fourth])
    }

    @Test("A tag atom matches a marker of a renamed tag")
    func renamedTagMarker() throws {
        var board = ReadinessFixture()
        board.addTag(withSlug: Self.defectTag)
        board.addTag(withSlug: Self.oldTag, renamedTo: Self.defectTag)
        try board.addTask(withULID: Self.first, fields: ReadinessFixture.fields(body: "#old"))
        #expect(try Self.matches(of: "#defect", in: board) == [Self.first])
    }

    // MARK: - Columns

    @Test("A column atom matches the tasks in the column")
    func columnMatch() throws {
        #expect(try Self.sampleMatches(of: "column:todo") == [Self.first, Self.fourth])
        #expect(try Self.sampleMatches(of: "column:done") == [Self.third])
    }

    @Test("A column atom matches the slug of the column name")
    func columnSlugOfName() throws {
        #expect(try Self.sampleMatches(of: "column:in-progress") == [Self.second])
        #expect(try Self.sampleMatches(of: #"@"In Progress""#) == [Self.second])
    }

    @Test("A column atom ignores case")
    func columnCaseInsensitive() throws {
        #expect(try Self.sampleMatches(of: "column:DOING") == [Self.second])
    }

    @Test("A task with no column shows in the first column")
    func taskWithNoColumn() throws {
        var board = ReadinessFixture()
        try board.addTask(withULID: Self.first, inColumn: nil)
        #expect(try Self.matches(of: "column:todo", in: board) == [Self.first])
    }

    @Test("A column atom that names nothing matches nothing")
    func unknownColumn() throws {
        #expect(try Self.sampleMatches(of: "column:nowhere").isEmpty)
    }

    @Test("A column atom with a column and a tag")
    func columnWithReady() throws {
        #expect(try Self.sampleMatches(of: "column:doing || (column:todo && #READY)") == [Self.first, Self.second])
    }

    // MARK: - The keys of a reference to another noun

    /// The filters of the keys `<noun>.id` and `<noun>.name` of the column, the actors, and the tags of a task, with
    /// the tasks that each one matches (`SearchMetadata.noun(_:id:name:)` of the registry).
    static let nounKeyFilters: [(filter: String, tasks: [String])] = [
        (#"column.name:"\#(doingName)""#, [second]),
        (#"column.id:"\#(url(ofType: .column, withID: ReadinessFixture.doing))""#, [second]),
        ("column.name:doing", []),
        (#"actor.name:"\#(aliceName)""#, [first]),
        (#"actor.id:"\#(url(ofType: .actor, withID: alice))""#, [first]),
        ("actor.name:alice", []),
        ("tag.name:bug", [first]),
        (#"tag.id:"\#(url(ofType: .tag, withID: "docs"))""#, [third]),
    ]

    @Test("A task gives <noun>.id and <noun>.name for its column, actors, and tags", arguments: nounKeyFilters)
    func nounKeysMatch(filter: String, tasks: [String]) throws {
        #expect(try Self.sampleMatches(of: filter) == tasks)
    }

    // MARK: - Refs

    @Test("A ref atom matches a dependency from a body marker")
    func refMarker() throws {
        #expect(try Self.sampleMatches(of: "@\(Self.second)") == [Self.third])
    }

    @Test("A ref atom accepts the short id in each case")
    func refShortID() throws {
        let shortID = ShortID(ofULIDString: Self.first).value
        #expect(try Self.sampleMatches(of: "^\(shortID)") == [Self.first])
        #expect(try Self.sampleMatches(of: "@\(shortID.uppercased())") == [Self.second])
    }

    @Test("A ref atom accepts the full ULID in lowercase")
    func refLowercaseULID() throws {
        #expect(try Self.sampleMatches(of: "^\(Self.first.lowercased())") == [Self.first])
    }

    @Test("A ref atom that names nothing matches nothing")
    func unknownRef() throws {
        #expect(try Self.sampleMatches(of: "^\(Self.ghost)").isEmpty)
    }

    // MARK: - URLs

    /// Each query with a short name, and the same query with the URL of the node.
    static let urlForms: [(String, String)] = [
        ("tag:bug", "tag:\(url(ofType: .tag, withID: "bug"))"),
        ("@alice", "@\(url(ofType: .actor, withID: alice))"),
        ("column:doing", "column:\(url(ofType: .column, withID: ReadinessFixture.doing))"),
        ("^\(first)", "^\(url(ofType: .task, withID: first))"),
        ("@\(first)", "@\(url(ofType: .task, withID: first))"),
    ]

    @Test("The URL of a node gives the same tasks as its short name", arguments: urlForms)
    func urlForm(shortForm: String, urlForm: String) throws {
        let expected = try Self.sampleMatches(of: shortForm)
        #expect(!expected.isEmpty)
        #expect(try Self.sampleMatches(of: urlForm) == expected)
    }

    @Test("@ and the URL of a task of a different board give the tasks that depend on that task")
    func otherBoardTaskURL() throws {
        let url = Self.url(ofType: .task, withID: Self.ghost, inBoard: Self.otherBoardKey)
        #expect(try Self.sampleMatches(of: "@\(url)") == [Self.fourth])
        #expect(try Self.sampleMatches(of: "^\(url)").isEmpty)
    }

    // MARK: - Errors

    @Test("A query that does not parse gives the error of the registry with the place of the problem", arguments: [
        ("", 0..<0),
        // In the middle of a query: an operator with no term after it, an empty group, a key with no value.
        ("(#bug &&)", 6..<8), ("(#bug ||)", 6..<8), ("(#bug !)", 6..<7), ("() #bug", 0..<1), ("after: #bug", 0..<6),
        // At the end of a query: a `)` with no `(`, a wrong date, and a range that ends before it starts.
        ("#bug )", 5..<6), ("#bug after:soon", 5..<15), ("#bug updated:2026-12-02..2026-12-01", 5..<35),
        // At the end of a query: nothing is left.
        ("||", 0..<0), ("(", 0..<0), ("after:", 0..<0),
    ])
    func invalidQuery(text: String, position: Range<Int>) throws {
        let error = try #require(throws: KanbanError.self) { try BoardQuery(parsing: text) }
        guard case .query(let found) = error else {
            Issue.record("\(error)")
            return
        }
        #expect(found.position == position)
    }

    /// Each end of a query that a person still types, with the complete query that it is.
    static let unfinishedEnds: [(String, String)] = [
        // An operator with no term after it.
        ("#bug &&", "#bug"), ("#bug ||", "#bug"), ("#bug !", "#bug"),
        // A word operator after a term with a sigil or a key, or after a group.
        ("#bug and", "#bug"), ("#bug or", "#bug"), ("#bug not", "#bug"), ("tag:bug or", "#bug"), ("(#bug) or", "#bug"),
        // A key of the syntax with no value.
        ("#bug after:", "#bug"), ("#bug before:", "#bug"), ("#bug created:", "#bug"), ("#bug updated:", "#bug"),
        ("#bug is:", "#bug"), ("#bug not:", "#bug"),
        // A `(` with nothing after it, and a group that is still open.
        ("#bug (", "#bug"), ("(#bug", "(#bug)"), ("(#bug (", "(#bug)"),
    ]

    @Test(
        "The end of a query that a person still types is no error: the query selects as the complete query does",
        arguments: unfinishedEnds
    )
    func unfinishedEndIsNoError(typed: String, complete: String) throws {
        let expected = try Self.sampleMatches(of: complete)
        #expect(!expected.isEmpty)
        #expect(try Self.sampleMatches(of: typed) == expected)
    }

    @Test("A word operator after a plain word at the end of a query is a plain word")
    func wordOperatorAfterPlainWordIsAWord() throws {
        let terms = try BoardQuery(parsing: "login or").query.expression.terms
        #expect(terms.map(\.text) == ["login", "or"])
    }

    // MARK: - Tasks in the Trash

    @Test("A task in the Trash is hidden, and a query that names the key trashed shows it", arguments: [
        (nil, [second]), ("is:trashed", [first]), ("is:trashed || not:trashed", [first, second]), ("#TRASHED", []),
        ("^\(first)", []), ("^\(first) is:trashed", [first]),
    ] as [(String?, [String])])
    func deletedTasks(filter: String?, expected: [String]) throws {
        var board = ReadinessFixture()
        try board.addTask(withULID: Self.first, fields: ReadinessFixture.fields(isDeleted: true))
        try board.addTask(withULID: Self.second)
        let view = BoardView(of: board.graph, inBoard: Self.boardKey)
        let tasks = try TaskSelection(filtering: filter).tasks(in: view)
        #expect(Set(tasks.map(\.state.id.ulidString)) == Set(expected))
    }

    // MARK: - Nodes of each type

    /// Gives the text of the local ref of a node that a slug finds.
    ///
    /// - Parameters:
    ///   - slug: The slug of the node.
    ///   - makeRef: The constructor of the local ref, for example `LocalRef.column(slug:)`.
    /// - Returns: The text, for example `column/todo`.
    static func refText(ofSlug slug: String, as makeRef: (String) -> LocalRef) -> String {
        makeRef(slug).description
    }

    /// Gives the text of the local ref of each node in a list of slugs.
    ///
    /// - Parameters:
    ///   - slugs: The slugs of the nodes.
    ///   - makeRef: The constructor of the local ref, for example `LocalRef.actor(slug:)`.
    /// - Returns: The texts, in the order of `slugs`.
    static func refTexts(ofSlugs slugs: [String], as makeRef: (String) -> LocalRef) -> [String] {
        slugs.map { slug in refText(ofSlug: slug, as: makeRef) }
    }

    /// The text of the local ref of each column of the sample board, in slot order.
    static let sampleColumns = refTexts(ofSlugs: ReadinessFixture.defaultColumns, as: LocalRef.column(slug:))

    /// Gives the text of the local ref of a task.
    ///
    /// - Parameter text: The ULID text of the task.
    /// - Returns: The text, for example `task/01KT6R…`.
    /// - Throws: An error when the text is not a ULID.
    static func taskRef(_ text: String) throws -> String {
        LocalRef.task(try DependencyMarkersTests.ulid(of: text)).description
    }

    /// Makes a board with one task and one comment on the task.
    ///
    /// - Returns: The board.
    /// - Throws: An error when a test ULID is not valid.
    static func commentBoard() throws -> ReadinessFixture {
        var board = ReadinessFixture()
        board.addActor(withSlug: ReadinessFixture.author)
        try board.addTask(withULID: first)
        try board.addComment(withULID: ReadinessFixture.firstComment, onTask: first)
        return board
    }

    @Test("A node type atom matches each node of the type, in any case", arguments: ["type:column", "TYPE:COLUMN", "type:Column"])
    func nodeTypeAtomMatchesNodesOfType(filter: String) throws {
        #expect(try Self.nodeMatches(of: filter, in: try Self.sampleBoard()) == Self.sampleColumns)
    }

    @Test("type:task matches the tasks and no other node, and type:actor the actors")
    func nodeTypeAtomOfTasksAndActors() throws {
        let board = try Self.sampleBoard()
        let tasks = try [Self.first, Self.second, Self.third, Self.fourth].map(Self.taskRef)
        #expect(try Self.nodeMatches(of: "type:task", in: board) == tasks)
        let actors = Self.refTexts(ofSlugs: [Self.alice, Self.will], as: LocalRef.actor(slug:))
        #expect(try Self.nodeMatches(of: "type:actor", in: board) == actors)
    }

    @Test("A node type atom that names no node type matches nothing")
    func unknownNodeTypeMatchesNothing() throws {
        #expect(try Self.nodeMatches(of: "type:project", in: try Self.sampleBoard()).isEmpty)
    }

    @Test("A task atom does not match a node of a different type, so its NOT matches each such node")
    func taskAtomOnOtherNode() throws {
        let board = try Self.sampleBoard()
        #expect(try Self.nodeMatches(of: "#bug", in: board) == [try Self.taskRef(Self.first)])
        #expect(try Self.nodeMatches(of: "column:todo || @alice || #READY", in: board) == [
            try Self.taskRef(Self.first), try Self.taskRef(Self.fourth),
        ])
        #expect(try Self.nodeMatches(of: "!#bug && type:column", in: board) == Self.sampleColumns)
    }

    @Test("A ref atom matches a node of a different type by its slug or its URL, and only that node", arguments: [
        "^doing", "^\(url(ofType: .column, withID: ReadinessFixture.doing))",
    ])
    func refAtomMatchesColumn(filter: String) throws {
        let doing = Self.refText(ofSlug: ReadinessFixture.doing, as: LocalRef.column(slug:))
        #expect(try Self.nodeMatches(of: filter, in: try Self.sampleBoard()) == [doing])
    }

    @Test("A ref atom of a comment matches the comment, and a ref atom of the task does not match its comment")
    func refAtomOfComment() throws {
        let board = try Self.commentBoard()
        let comment = LocalRef.comment(try DependencyMarkersTests.ulid(of: ReadinessFixture.firstComment))
        let commentShortID = ShortID(ofULIDString: ReadinessFixture.firstComment).value
        #expect(try Self.nodeMatches(of: "^\(commentShortID)", in: board) == [comment.description])
        #expect(try Self.nodeMatches(of: "^\(Self.first)", in: board) == [try Self.taskRef(Self.first)])
    }
}
