import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the tag lookup of the decision of 2026-12-08 (card ^cpb2gev): a name compares by its key only, an id is a
/// ref only, and two tags with one key have a fixed order.
@Suite("Tag lookup")
struct TagLookupTests {
    /// The key that the tags of the order tests share.
    static let sharedKey = "x"

    /// Gives a graph with tags, in the order of the list.
    ///
    /// - Parameter tags: The id, the name, and the liveness of each tag.
    /// - Returns: The graph.
    static func graph(withTags tags: [(id: String, name: String, isLive: Bool)]) -> Graph {
        var graph = Graph()
        for tag in tags {
            let fields = tag.isLive ? TagResolveTests.liveFields : TagResolveTests.deletedFields
            graph.update(with: .tag(TagNode(slug: tag.id, fields: fields, name: tag.name)))
        }
        return graph
    }

    /// Gives the id of the tag that the lookup of ``sharedKey`` finds.
    ///
    /// - Parameter graph: The graph.
    /// - Returns: The id, or `nil` when no tag has the key.
    static func idOfSharedKey(in graph: Graph) -> String? {
        graph.tagSlot(forKey: sharedKey).flatMap { slot in graph.node(at: slot, as: TagNode.self)?.slug }
    }

    /// Gives a resolver of a graph with the tag `C#` (id `c`) only.
    ///
    /// - Returns: The resolver.
    static func cSharpResolver() -> RefResolver {
        let graph = TagCompareRuleTests.graph(withTags: [
            (TagCompareRuleTests.oldCSharpID, TagCompareRuleTests.cSharpName)
        ])
        return RefResolver(graph: graph, boardKey: KanbanGraphTests.boardKey.description)
    }

    /// Gives a resolver of a graph with the tag `c++` with the id `cpp`, which is not its encoded key.
    ///
    /// - Returns: The resolver.
    static func cPlusPlusResolver() -> RefResolver {
        let graph = TagCompareRuleTests.graph(withTags: [("cpp", "c++")])
        return RefResolver(graph: graph, boardKey: KanbanGraphTests.boardKey.description)
    }

    // MARK: - Names

    @Test("A bare text c names the tag with the key c, not the tag C# with the id c")
    func bareTextNamesTheTagOfItsKey() throws {
        let resolver = TagCompareRuleTests.refResolver()
        #expect(try resolver.storedRef(for: "c", ofType: .tag) == .local(.tag(slug: "c~2")))
    }

    @Test("A bare text that is only the id of a tag names no tag")
    func bareIDOfAnotherKeyNamesNoTag() {
        let resolver = Self.cSharpResolver()
        #expect(throws: KanbanError.notFound(type: .tag, reference: "c")) {
            try resolver.storedRef(for: "c", ofType: .tag)
        }
    }

    @Test("A bare percent-encoded text is a name, so it names no tag of the decoded key")
    func barePercentEncodedTextIsAName() {
        let resolver = Self.cPlusPlusResolver()
        #expect(throws: KanbanError.notFound(type: .tag, reference: "c%2B%2B")) {
            try resolver.storedRef(for: "c%2B%2B", ofType: .tag)
        }
    }

    // MARK: - Ids

    @Test("The stored form tag/c names the tag C#")
    func storedFormNamesTheTagWithThatID() throws {
        let resolver = Self.cSharpResolver()
        #expect(try resolver.storedRef(for: "tag/c", ofType: .tag) == .local(.tag(slug: "c")))
    }

    @Test("A percent-encoded stored form is decoded, so it names the tag of the decoded key")
    func percentEncodedStoredFormIsDecoded() throws {
        let resolver = Self.cPlusPlusResolver()
        #expect(try resolver.storedRef(for: "tag/c%2B%2B", ofType: .tag) == .local(.tag(slug: "cpp")))
    }

    // MARK: - Order of one key

    @Test("A live tag comes before a tag in the Trash that is first in load order")
    func liveTagComesFirst() {
        let graph = Self.graph(withTags: [("a", "X", false), ("b", "x", true)])
        #expect(Self.idOfSharedKey(in: graph) == "b")
    }

    @Test("The tag whose id is the encoded key comes before a tag with a lower id")
    func encodedKeyIDComesNext() {
        let graph = Self.graph(withTags: [("a", "X", true), ("x", "x", true)])
        #expect(Self.idOfSharedKey(in: graph) == "x")
    }

    @Test("Else the lowest id in byte order comes first")
    func lowestIDComesLast() {
        let graph = Self.graph(withTags: [("b", "X", true), ("a", "x", true)])
        #expect(Self.idOfSharedKey(in: graph) == "a")
    }
}

/// Tests the tag lookup through the GraphQL endpoint, on the fixture board of ``KanbanGraphTests``.
@Suite("Tag lookup in the endpoint", .watcherBudget)
struct TagLookupEndpointTests {
    /// The query of the tag names of the board and of its tasks.
    static let tagNamesQuery = "{ board { tags { name } tasks { items { tags { name } } } } }"

    /// Makes the tag `C#` with the id `c` on the fixture board, and then runs one field on the task of the board.
    ///
    /// - Parameters:
    ///   - field: Gives the field from the ULID of the task of the fixture.
    ///   - directory: The directory of the fixture board.
    /// - Returns: The response of ``tagNamesQuery`` after the field.
    static func tagNames(
        after field: (ULID) -> String,
        in directory: TemporaryDirectory
    ) async throws -> String {
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = AddUpdateTaskTests.mutation(of: #"addTag(input: { id: "tag/c", name: "C#" }) { id }"#)
        _ = try await KanbanGraphTests.execute(setup, on: fixture.graph)
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field(fixture.task)), on: fixture.graph)
        return try await KanbanGraphTests.execute(tagNamesQuery, on: fixture.graph)
    }

    @Test("tagTask with the bare text c makes the tag c and does not add the tag C#")
    func tagTaskWithBareTextAddsTheTagOfItsKey() async throws {
        let response = try await Self.tagNames(
            after: { task in ReservedSlugTests.Refusal.tagTask.field(on: task, naming: "c") },
            in: try TemporaryDirectory()
        )
        let tasks = #"{"items":[{"tags":[{"name":"c"}]}]}"#
        #expect(response == #"{"data":{"board":{"tags":[{"name":"C#"},{"name":"c"}],"tasks":\#(tasks)}}}"#)
    }

    @Test("tagTask with the stored form tag/c adds the tag C#")
    func tagTaskWithStoredFormAddsTheOldTag() async throws {
        let response = try await Self.tagNames(
            after: { task in ReservedSlugTests.Refusal.tagTask.field(on: task, naming: "tag/c") },
            in: try TemporaryDirectory()
        )
        let tasks = #"{"items":[{"tags":[{"name":"C#"}]}]}"#
        #expect(response == #"{"data":{"board":{"tags":[{"name":"C#"}],"tasks":\#(tasks)}}}"#)
    }

    @Test("addTag with the bare id c makes the tag c with the id c~2, not the tag C#")
    func addTagWithBareIDMakesTheTagOfItsKey() async throws {
        let directory = try TemporaryDirectory()
        let response = try await ColumnActorTests.respond(
            to: AddUpdateTaskTests.mutation(
                of: #"a: addTag(input: { id: "tag/c", name: "C#" }) { id }"#,
                #"b: addTag(input: { id: "c" }) { id }"#
            ),
            onFixtureIn: directory
        )
        let cSharp = AddUpdateTaskTests.idJSON(of: .tag(slug: "c"))
        let new = AddUpdateTaskTests.idJSON(of: .tag(slug: "c~2"))
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"a":\#(cSharp),"b":\#(new)}}"#)
    }

    @Test("The DUPLICATE_ID message of a tag names the id of the tag that has the key")
    func duplicateIDMessageNamesTheOwner() {
        let message = KanbanError.duplicateID(type: .tag, id: "bug").message
        #expect(message.contains(#""bug""#))
    }
}
