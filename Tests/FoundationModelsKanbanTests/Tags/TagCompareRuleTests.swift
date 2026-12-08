import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the one compare rule of tags: "letters stay, separators are equal" (a decision of the user, 2026-12-07).
///
/// The rule is `TagKey` of FoundationModelsExtras, and the `#tag` marker rule is `TagMarker` of FoundationModelsExtras.
/// Each test that names a behavior change says what the old slug rule gave.
@Suite("Tag compare rule")
struct TagCompareRuleTests {
    /// A tag name whose key `c#` has a character that the id encodes.
    static let cSharpName = "C#"

    /// The id of the tag ``cSharpName``: its key, encoded.
    static let cSharpID = "c%23"

    /// Gives a graph with tags.
    ///
    /// - Parameter tags: The id and the name of each tag.
    /// - Returns: The graph.
    static func graph(withTags tags: [(id: String, name: String)]) -> Graph {
        var graph = Graph()
        for tag in tags {
            graph.update(with: .tag(TagNode(slug: tag.id, fields: TagResolveTests.liveFields, name: tag.name)))
        }
        return graph
    }

    // MARK: - Keys

    @Test("Bug Fix, bug-fix and bug_fix give one tag key")
    func separatorsAreEqual() throws {
        let keys = try ["Bug Fix", "bug-fix", "bug_fix"].map(TagMarkersTests.key(of:))
        #expect(Set(keys) == ["bug-fix"])
    }

    @Test("c++, c# and c give three tag keys, and the old slug rule gave one")
    func otherCharactersStay() throws {
        let keys = try ["c++", "c#", "c"].map(TagMarkersTests.key(of:))
        #expect(keys == ["c++", "c#", "c"])
    }

    @Test("straße and STRASSE give one tag key, and the old slug rule gave two")
    func caseFoldingIsFull() throws {
        #expect(try TagMarkersTests.key(of: "straße") == TagMarkersTests.key(of: "STRASSE"))
    }

    @Test("A name with no ASCII letter is a tag, and the old slug rule refused it")
    func lettersThatAreNotASCIIStay() throws {
        #expect(try TagMarkersTests.key(of: "日本") == "日本")
    }

    // MARK: - Ids

    @Test("The id of a tag percent-encodes each character of its key other than a-z, 0-9 and -")
    func idIsPercentEncoded() {
        #expect(LocalRef.tag(forKey: "c++") == .tag(slug: "c%2B%2B"))
    }

    @Test("The tag of a key is the tag whose id is the encoded key")
    func keyFindsTheTagOfItsEncodedID() throws {
        let graph = Self.graph(withTags: [(Self.cSharpID, Self.cSharpName), ("c", "c")])
        let slot = try #require(graph.tagSlot(forKey: "c#"))
        #expect(graph.node(at: slot, as: TagNode.self)?.slug == Self.cSharpID)
    }

    // MARK: - Refs

    /// Each tag of the ref tests: the id of each one is its key, encoded.
    static let refTags: [(id: String, name: String)] = [
        (cSharpID, cSharpName),
        ("bug", "Bug"),
        ("area%2Fbackend", "area/backend"),
        ("c", "c"),
    ]

    /// Gives a resolver of a graph with the tags of ``refTags``.
    ///
    /// - Returns: The resolver.
    static func refResolver() -> RefResolver {
        RefResolver(graph: graph(withTags: refTags), boardKey: KanbanGraphTests.boardKey.description)
    }

    @Test("The stored form tag/<id> names the tag with that exact id", arguments: refTags.map(\.id))
    func storedFormNamesItsTag(id: String) throws {
        let resolver = Self.refResolver()
        #expect(try resolver.storedRef(for: "tag/\(id)", ofType: .tag) == .local(.tag(slug: id)))
    }

    @Test("A name that is no id names the tag of its key")
    func nameNamesTheTagOfItsKey() throws {
        let resolver = Self.refResolver()
        #expect(try resolver.storedRef(for: "BUG", ofType: .tag) == .local(.tag(slug: "bug")))
    }

    // MARK: - Markers

    /// Each body with the keys of its markers, in text order.
    static let markerCases: [(String, [String])] = [
        ("fix #c++ and #c# and #c", ["c++", "c#", "c"]),
        ("(#bug), then #Bug_Fix.", ["bug", "bug-fix"]),
        ("#emoji🎉", ["emoji🎉"]),
        ("#-x", ["x"]),
    ]

    @Test("A marker keeps each character but the punctuation at its end", arguments: markerCases)
    func markerKeepsCharacters(body: String, expected: [String]) {
        #expect(TagMarkers.keys(in: body) == expected)
    }

    // MARK: - Virtual tags

    @Test("A virtual tag name compares by the tag key")
    func virtualTagComparesByKey() {
        #expect(VirtualTag(named: "_Ready") == .ready)
    }
}

/// Tests the one compare rule of tags through the GraphQL endpoint, on the fixture board of ``KanbanGraphTests``.
@Suite("Tag compare rule in the endpoint", .watcherBudget)
struct TagCompareRuleEndpointTests {
    /// The query of the tag names of the board and of its tasks.
    static let tagNamesQuery = "{ board { tags { items { name } } tasks { items { tags { name } } } } }"

    @Test("#c finds the task with the tag c and not the task with the tag C#, and the old slug rule found both")
    func filterComparesByKey() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        for tag in [TagCompareRuleTests.cSharpName, "c"] {
            let field = AddUpdateTaskTests.addTask(with: #"tags: ["\#(tag)"]"#)
            _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field), on: graph)
        }
        let response = try await KanbanGraphTests.execute(TitleSlugRefTests.countQuery(filter: "#c"), on: graph)
        #expect(try SharedShortIDTests.taskCount(in: response) == 1)
    }

    @Test("addTag of C++ makes the tag with the id c%2B%2B, and the old slug rule gave the id c")
    func newTagGetsPercentEncodedID() async throws {
        let directory = try TemporaryDirectory()
        let response = try await ColumnActorTests.respond(
            to: AddUpdateTaskTests.mutation(of: #"addTag(input: { name: "C++" }) { id }"#),
            onFixtureIn: directory
        )
        let tag = AddUpdateTaskTests.idJSON(of: .tag(slug: "c%2B%2B"))
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTag":\#(tag)}}"#)
    }

    @Test("addTag with an id whose key is not the key of the name gives INVALID_SLUG and writes nothing")
    func idOfAnotherKeyIsRefused() async throws {
        let error = try await ColumnActorTests.failure(
            of: AddUpdateTaskTests.mutation(of: #"addTag(input: { id: "c", name: "C#" }) { id }"#),
            in: try TemporaryDirectory()
        )
        #expect(error == .tagIDNotNameKey(expectedID: "c%23"))
    }

    @Test("addTag with an id and the name of a virtual tag gives INVALID_TAG_NAME and writes nothing")
    func virtualNameWithIDIsRefused() async throws {
        let error = try await ColumnActorTests.failure(
            of: AddUpdateTaskTests.mutation(of: #"addTag(input: { id: "foo", name: "READY" }) { id }"#),
            in: try TemporaryDirectory()
        )
        #expect(error == .virtualTagName(tag: .ready))
    }

    @Test("tagTask with the stored form tag/c%23 adds the tag C# and makes no new tag")
    func tagTaskWithEncodedIDFindsTheTag() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = AddUpdateTaskTests.mutation(
            of: #"a: addTag(input: { name: "C#" }) { id }"#,
            #"b: addTag(input: { name: "c" }) { id }"#
        )
        _ = try await KanbanGraphTests.execute(setup, on: fixture.graph)
        let field = ReservedSlugTests.Refusal.tagTask.field(
            on: fixture.task, naming: "tag/\(TagCompareRuleTests.cSharpID)")
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(Self.tagNamesQuery, on: fixture.graph)
        let tasks = #"{"items":[{"tags":[{"name":"C#"}]}]}"#
        let tags = #"{"items":[{"name":"c"},{"name":"C#"}]}"#
        #expect(response == #"{"data":{"board":{"tags":\#(tags),"tasks":\#(tasks)}}}"#)
    }
}
