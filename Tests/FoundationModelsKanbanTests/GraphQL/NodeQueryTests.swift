import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the direct access to a node by its id, and the read rules for tombstones (plan.md §3.3 rule 3, §4.1). Each
/// test runs a GraphQL document against the board of ``QueryFixture``, and compares the response JSON.
@Suite("Node queries")
struct NodeQueryTests {
    /// One node of the fixture board, and the forms of its id.
    struct NodeCase: Sendable, CustomTestStringConvertible {
        /// The GraphQL type name of the node.
        let typeName: String

        /// The text of the local ref of the node, for example `column/doing`.
        let ref: String

        /// A short form of the id of the node.
        let shortForm: String

        /// The full URI of the node, as the GraphQL `ID` shows it.
        var id: String {
            QueryFixture.id(of: ref)
        }

        /// The name of the case in the test output.
        var testDescription: String {
            typeName
        }
    }

    /// One filter that names `is:trashed`, the task that the test deletes first, and the titles that the list gives.
    struct DeletedFilterCase: Sendable, CustomTestStringConvertible {
        /// The filter.
        let filter: String

        /// The ULID text of the task that the test deletes.
        let deletedTask: String

        /// The titles of the listed tasks, in board order.
        let titles: [String]

        /// Makes a case.
        ///
        /// - Parameters:
        ///   - filter: The filter.
        ///   - deletedTask: The ULID text of the task that the test deletes.
        ///   - titles: The titles of the listed tasks, in board order.
        init(filter: String, deleting deletedTask: String, titles: [String]) {
            self.filter = filter
            self.deletedTask = deletedTask
            self.titles = titles
        }

        /// The name of the case in the test output.
        var testDescription: String {
            filter
        }
    }

    /// One node of each of the six node types of the fixture board.
    static let nodeCases = [
        NodeCase(typeName: GraphQLTypeName.board, ref: "board", shortForm: DependencyMarkersTests.boardKey),
        NodeCase(
            typeName: GraphQLTypeName.column,
            ref: "column/\(ReadinessFixture.doing)",
            shortForm: ReadinessFixture.doing
        ),
        NodeCase(
            typeName: GraphQLTypeName.actor,
            ref: "actor/\(ReadinessFixture.author)",
            shortForm: QueryFixture.actorName
        ),
        NodeCase(typeName: GraphQLTypeName.tag, ref: "tag/\(QueryFixture.tagSlug)", shortForm: QueryFixture.tagSlug),
        NodeCase(
            typeName: GraphQLTypeName.task,
            ref: "task/\(ReadinessFixture.first)",
            shortForm: QueryFixture.sigilRef(of: ReadinessFixture.first)
        ),
        NodeCase(
            typeName: GraphQLTypeName.comment,
            ref: "comment/\(ReadinessFixture.firstComment)",
            shortForm: ShortID(ofULIDString: ReadinessFixture.firstComment).value
        ),
    ]

    /// A ULID prefix of the third task only.
    static let thirdTaskPrefix = "01KT6S"

    /// A ULID prefix of each task and of the comment of the fixture board.
    static let sharedPrefix = "01KT6"

    /// A slug that no node of the fixture board has.
    static let unknownSlug = "no-such-node"

    /// The time of a delete, as the `deleted` field shows it.
    static let deletedTime = DependencyMarkersTests.time.rfc3339

    /// Gives the response of `node(id:)` that selects the type name and the id of the node.
    ///
    /// - Parameters:
    ///   - reference: The id to send.
    ///   - fixture: The board.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error.
    static func typeAndID(of reference: String, in fixture: QueryFixture) async throws -> String {
        try await fixture.respond(to: #"{ node(id: "\#(reference)") { __typename id } }"#)
    }

    /// Gives the expected response of `node(id:)` for a node of the board.
    ///
    /// - Parameter node: The node.
    /// - Returns: The response as JSON text.
    static func expectedTypeAndID(of node: NodeCase) -> String {
        #"{"data":{"node":{"__typename":"\#(node.typeName)","id":"\#(node.id)"}}}"#
    }

    /// Gives the ids as the items of a GraphQL list value.
    ///
    /// - Parameter references: The ids.
    /// - Returns: The quoted ids, for example `"a","b"`.
    static func quotedList(of references: [String]) -> String {
        references.map { reference in #""\#(reference)""# }.joined(separator: ",")
    }

    /// Gives the response of `nodes(ids:)` that selects the id of each node.
    ///
    /// - Parameters:
    ///   - references: The ids to send, in order.
    ///   - fixture: The board.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error.
    static func ids(ofNodes references: [String], in fixture: QueryFixture) async throws -> String {
        try await fixture.respond(to: "{ nodes(ids: [\(quotedList(of: references))]) { id } }")
    }

    /// Gives the expected response of `nodes(ids:)` that selects the id of each node.
    ///
    /// - Parameter ids: The full URIs of the nodes, in the order of the list.
    /// - Returns: The response as JSON text.
    static func expectedIDs(_ ids: [String]) -> String {
        let items = ids.map { id in #"{"id":"\#(id)"}"# }.joined(separator: ",")
        return #"{"data":{"nodes":[\#(items)]}}"#
    }

    /// Gives the response of `node(id:)` that selects the virtual tags of a task.
    ///
    /// - Parameters:
    ///   - task: The ULID text of the task.
    ///   - fixture: The board.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error.
    static func virtualTags(of task: String, in fixture: QueryFixture) async throws -> String {
        try await fixture.respond(
            to: #"{ node(id: "\#(QueryFixture.sigilRef(of: task))") { ... on Task { virtualTags } } }"#
        )
    }

    /// Gives the expected response of ``virtualTags(of:in:)``.
    ///
    /// - Parameter tags: The JSON list of the virtual tags, for example `["TRASHED"]`.
    /// - Returns: The response as JSON text.
    static func virtualTagsResponse(_ tags: String) -> String {
        #"{"data":{"node":{"virtualTags":\#(tags)}}}"#
    }

    /// Gives the expected response of a `tasks` query that selects the title of each task.
    ///
    /// - Parameter titles: The titles of the listed tasks, in board order.
    /// - Returns: The response as JSON text.
    static func titlesResponse(_ titles: [String]) -> String {
        #"{"data":{"board":{"tasks":{"items":\#(titleItems(titles))}}}}"#
    }

    /// Gives the JSON list of the items of a page with the selection `{ title }`.
    ///
    /// - Parameter titles: The titles of the tasks, in board order.
    /// - Returns: The JSON list text.
    static func titleItems(_ titles: [String]) -> String {
        "[" + titles.map { title in #"{"title":"\#(title)"}"# }.joined(separator: ",") + "]"
    }

    @Test("node(id:) returns each of the six node types by its full URI", arguments: nodeCases)
    func nodeByFullURI(node: NodeCase) async throws {
        let response = try await Self.typeAndID(of: node.id, in: QueryFixture())
        #expect(response == Self.expectedTypeAndID(of: node))
    }

    @Test("node(id:) returns each of the six node types by a short form", arguments: nodeCases)
    func nodeByShortForm(node: NodeCase) async throws {
        let response = try await Self.typeAndID(of: node.shortForm, in: QueryFixture())
        #expect(response == Self.expectedTypeAndID(of: node))
    }

    @Test(
        "node(id:) returns each node type that has a local id by its stored local ref type/id (divergence.md R18)",
        arguments: nodeCases.filter { node in node.ref.contains(LocalRef.separator) }
    )
    func nodeByStoredLocalRef(node: NodeCase) async throws {
        let response = try await Self.typeAndID(of: node.ref, in: QueryFixture())
        #expect(response == Self.expectedTypeAndID(of: node))
    }

    @Test("node(id:) gives the fields of the node type through an inline fragment")
    func nodeGivesTheFieldsOfItsType() async throws {
        let response = try await QueryFixture().respond(
            to: #"{ node(id: "\#(ReadinessFixture.first)") { id ... on Task { title trashedAt } } }"#
        )
        let expected = #"{"data":{"node":{"id":"\#(QueryFixture.id(ofTask: ReadinessFixture.first))","#
            + #""title":"\#(QueryFixture.firstTitle)","trashedAt":null}}}"#
        #expect(response == expected)
    }

    @Test("A ULID prefix of one node gives that node")
    func uniquePrefixGivesTheNode() async throws {
        let response = try await Self.typeAndID(of: Self.thirdTaskPrefix, in: QueryFixture())
        let third = NodeCase(typeName: GraphQLTypeName.task, ref: "task/\(ReadinessFixture.third)", shortForm: "")
        #expect(response == Self.expectedTypeAndID(of: third))
    }

    @Test("A ULID prefix of a task and a comment gives null and an AMBIGUOUS_ID error")
    func prefixOfTaskAndCommentIsAmbiguous() async throws {
        let response = try await Self.typeAndID(of: Self.sharedPrefix, in: QueryFixture())
        #expect(response.hasPrefix(#"{"data":{"node":null},"errors":["#))
        #expect(response.contains(#""path":["node"]"#))
        #expect(response.contains(ShortID(ofULIDString: ReadinessFixture.firstComment).value))
    }

    @Test("node(id:) with an id that names no node returns null")
    func unknownNodeIsNull() async throws {
        let response = try await Self.typeAndID(of: ReadinessFixture.ghost, in: QueryFixture())
        #expect(response == #"{"data":{"node":null}}"#)
    }

    @Test("node(id:) with the URI of a node of a different board returns null")
    func nodeOfDifferentBoardIsNull() async throws {
        let uri = DependencyMarkersTests.url(ofTask: ReadinessFixture.first, inBoard: "local/other")
        let response = try await Self.typeAndID(of: uri, in: QueryFixture())
        #expect(response == #"{"data":{"node":null}}"#)
    }

    @Test("node(id:) with a kanban:// URI that does not parse returns null and no error")
    func unparsableURIIsNull() async throws {
        let response = try await Self.typeAndID(of: NodeURI.scheme, in: QueryFixture())
        #expect(response == #"{"data":{"node":null}}"#)
    }

    @Test("The schema gives nodes(ids:) a nullable list with no null item")
    func nodesFieldType() throws {
        #expect(try SDLSignatures.ofPublicSchema().contains("nodes(ids: [ID!]!): [Node!]"))
    }

    @Test("nodes(ids:) drops an unknown id from the list")
    func nodesDropsUnknownID() async throws {
        let ids = [ReadinessFixture.first, ReadinessFixture.ghost]
        let response = try await Self.ids(ofNodes: ids, in: QueryFixture())
        #expect(response == Self.expectedIDs([QueryFixture.id(ofTask: ReadinessFixture.first)]))
    }

    @Test("nodes(ids:) with no id that names a node returns an empty list")
    func nodesWithOnlyUnknownIDsIsEmpty() async throws {
        let ids = [ReadinessFixture.ghost, Self.unknownSlug]
        let response = try await Self.ids(ofNodes: ids, in: QueryFixture())
        #expect(response == Self.expectedIDs([]))
    }

    @Test("nodes(ids:) keeps the order of the ids for the known ids")
    func nodesKeepTheOrderOfTheIDs() async throws {
        let ids = [QueryFixture.tagSlug, ReadinessFixture.ghost, ReadinessFixture.third, ReadinessFixture.first]
        let response = try await Self.ids(ofNodes: ids, in: QueryFixture())
        let expected = [
            QueryFixture.id(of: "tag/\(QueryFixture.tagSlug)"),
            QueryFixture.id(ofTask: ReadinessFixture.third),
            QueryFixture.id(ofTask: ReadinessFixture.first),
        ]
        #expect(response == Self.expectedIDs(expected))
    }

    @Test("nodes(ids:) with an ambiguous id is null with AMBIGUOUS_ID, and the other fields keep their data")
    func nodesWithAmbiguousIDIsNull() async throws {
        let fixture = try QueryFixture()
        let list = Self.quotedList(of: [ReadinessFixture.first, Self.sharedPrefix])
        let document = "{ board { name } nodes(ids: [\(list)]) { id } }"
        let response = try await fixture.respond(to: document)
        let data = #"{"data":{"board":{"name":"\#(QueryFixture.boardName)"},"nodes":null},"#
        #expect(response.hasPrefix(data + #""errors":["#))
        #expect(response.contains(#""path":["nodes"]"#))
        let context = QueryFixture.context(reading: fixture.graph)
        let result = try await PublicSchema().execute(request: document, context: context)
        let titledMatches: [(text: String, title: String?)] = [
            (ReadinessFixture.first, QueryFixture.firstTitle),
            (ReadinessFixture.second, QueryFixture.secondTitle),
            (ReadinessFixture.third, QueryFixture.thirdTitle),
            (ReadinessFixture.firstComment, nil),
        ]
        let matches = titledMatches.map { text, title in
            KanbanError.AmbiguousMatch(id: QueryFixture.sigilRef(of: text), title: title)
        }
        let expected = KanbanError.ambiguousID(reference: Self.sharedPrefix, matches: matches)
        #expect(result.errors.first?.originalError as? KanbanError == expected)
    }

    @Test("A deleted task is not in tasks, and node(id:) returns it with deleted set")
    func deletedTaskIsATombstone() async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: ReadinessFixture.third)))
        let response = try await fixture.respond(
            to: """
                { board { tasks { items { title } } }
                    node(id: "\(QueryFixture.sigilRef(of: ReadinessFixture.third))") { trashedAt ... on Task { title } } }
                """
        )
        let items = Self.titleItems([QueryFixture.secondTitle, QueryFixture.firstTitle])
        let expected = #"{"data":{"board":{"tasks":{"items":\#(items)}},"#
            + #""node":{"trashedAt":"\#(Self.deletedTime)","title":"\#(QueryFixture.thirdTitle)"}}}"#
        #expect(response == expected)
    }

    @Test("tasks with no filter lists each live task, also the done task, and no deleted task")
    func noFilterListsDoneTaskAndNoTombstone() async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: ReadinessFixture.first)))
        let response = try await fixture.respond(to: "{ board { tasks { items { title } } } }")
        #expect(response == Self.titlesResponse([QueryFixture.secondTitle, QueryFixture.thirdTitle]))
    }

    @Test("tasks(filter: \"is:trashed\") lists only the deleted tasks, also a deleted task in the done column")
    func deletedFilterListsOnlyTombstones() async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: ReadinessFixture.third)))
        let response = try await fixture.respond(
            to: ##"{ board { tasks(filter: "is:trashed") { items { title trashedAt } } } }"##
        )
        let expected = #"{"data":{"board":{"tasks":{"items":["#
            + #"{"title":"\#(QueryFixture.thirdTitle)","trashedAt":"\#(Self.deletedTime)"}]}}}}"#
        #expect(response == expected)
    }

    @Test(
        "A filter that names is:trashed selects from the live and the deleted tasks, and the filter decides",
        arguments: [
            DeletedFilterCase(
                filter: "is:trashed || #\(QueryFixture.tagSlug)",
                deleting: ReadinessFixture.third,
                // The one order of each list: the tasks in the Trash that the filter keeps first, the newest first,
                // then the live tasks in board order.
                titles: [QueryFixture.thirdTitle, QueryFixture.firstTitle]
            ),
            DeletedFilterCase(
                filter: "!is:trashed",
                deleting: ReadinessFixture.first,
                titles: [QueryFixture.secondTitle, QueryFixture.thirdTitle]
            ),
        ]
    )
    func deletedFilterCombines(filterCase: DeletedFilterCase) async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: filterCase.deletedTask)))
        let response = try await fixture.respond(
            to: #"{ board { tasks(filter: "\#(filterCase.filter)") { items { title } } } }"#
        )
        #expect(response == Self.titlesResponse(filterCase.titles))
    }

    @Test(
        "A deleted task shows TRASHED in virtualTags, and none of READY and BLOCKED",
        arguments: [ReadinessFixture.first, ReadinessFixture.second]
    )
    func deletedTaskHasOnlyDeletedVirtualTag(task: String) async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: task)))
        #expect(try await Self.virtualTags(of: task, in: fixture) == Self.virtualTagsResponse(#"["TRASHED"]"#))
    }

    @Test(
        "An undeleted task loses TRASHED in virtualTags, and shows its live virtual tags again",
        arguments: [
            (ReadinessFixture.first, #"["READY","MEDIUM"]"#),
            (ReadinessFixture.second, #"["BLOCKED","HIGH"]"#),
        ]
    )
    func undeletedTaskLosesDeletedVirtualTag(task: String, liveTags: String) async throws {
        var fixture = try QueryFixture()
        let ref = LocalRef.task(try DependencyMarkersTests.ulid(of: task))
        try fixture.delete(nodeAt: ref)
        try fixture.undelete(nodeAt: ref)
        #expect(try await Self.virtualTags(of: task, in: fixture) == Self.virtualTagsResponse(liveTags))
    }

    @Test("A live task in the done column shows DONE in virtualTags, and a deleted one shows only TRASHED")
    func doneTaskHasDoneVirtualTag() async throws {
        var fixture = try QueryFixture()
        let third = ReadinessFixture.third
        #expect(try await Self.virtualTags(of: third, in: fixture) == Self.virtualTagsResponse(#"["DONE"]"#))
        try fixture.delete(nodeAt: .task(DependencyMarkersTests.ulid(of: third)))
        #expect(try await Self.virtualTags(of: third, in: fixture) == Self.virtualTagsResponse(#"["TRASHED"]"#))
    }

    @Test("Each task list of the schema takes only the filter and the paging arguments, and Query.tasks also the board")
    func taskListsTakeOnlyTheFilter() throws {
        let lines = try PublicSchema().sdl.split(separator: "\n").map { line in
            line.trimmingCharacters(in: .whitespaces)
        }
        let taskLists = Set(try SDLSignatures.ofPublicSchema().filter { field in field.hasPrefix("tasks(") })
        let expected: Set = [
            "tasks(filter: String, first: Int = \(ListPaging.defaultSize), after: String): TaskPage",
            "tasks(board: String, filter: String, first: Int = \(ListPaging.defaultSize), after: String): TaskPage!",
        ]
        #expect(taskLists == expected)
        #expect(!lines.contains { line in line.contains("trashed: Boolean") })
    }

    @Test("Comment.author returns a deleted author as the tombstone, with deleted set")
    func deletedAuthorIsTheTombstone() async throws {
        var fixture = try QueryFixture()
        try fixture.delete(nodeAt: .actor(slug: ReadinessFixture.author))
        let commentID = QueryFixture.id(of: "comment/\(ReadinessFixture.firstComment)")
        let response = try await fixture.respond(
            to: #"{ board { actors { items { name } } } "#
                + #"node(id: "\#(commentID)") { ... on Comment { author { name trashedAt } } } }"#
        )
        let expected = #"{"data":{"board":{"actors":{"items":[]}},"node":{"author":"#
            + #"{"name":"\#(QueryFixture.actorName)","trashedAt":"\#(Self.deletedTime)"}}}}"#
        #expect(response == expected)
    }
}

extension QueryFixture {
    /// Makes a node of the board a tombstone: it moves to the Trash at the fixed time of the tests.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Throws: An error when the board has no node with the ref.
    mutating func delete(nodeAt ref: LocalRef) throws {
        try setDeleted(DependencyMarkersTests.trashed, ofNodeAt: ref)
    }

    /// Makes a tombstone of the board a live node again: it has no move to the Trash.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Throws: An error when the board has no node with the ref.
    mutating func undelete(nodeAt ref: LocalRef) throws {
        try setDeleted(nil, ofNodeAt: ref)
    }

    /// Sets the move to the Trash of a node of the board.
    ///
    /// - Parameters:
    ///   - trashed: The move to the Trash, or `nil` for a live node.
    ///   - ref: The local ref of the node.
    /// - Throws: An error when the board has no node with the ref.
    private mutating func setDeleted(_ trashed: NodeTrash?, ofNodeAt ref: LocalRef) throws {
        var state = try #require(graph.slot(for: ref).flatMap(graph.node(at:))?.state)
        state.fields.trashed = trashed
        graph.update(with: state.node)
    }
}
