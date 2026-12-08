import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the one compare rule of tags: "letters stay, separators are equal" (a decision of the user, 2026-12-07).
///
/// The rule is `TagKey` of FoundationModelsExtras, and the `#tag` marker rule is `TagMarker` of FoundationModelsExtras.
/// Each test that names a behavior change says what the old slug rule gave.
@Suite("Tag compare rule")
struct TagCompareRuleTests {
    /// The name of the old tag in the collision tests: its key is `c#`.
    static let cSharpName = "C#"

    /// The id that the old slug rule gave to ``cSharpName``.
    static let oldCSharpID = "c"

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

    @Test("The id of a new tag percent-encodes each character other than a-z, 0-9 and -")
    func newIDIsPercentEncoded() {
        #expect(Graph().tagRef(forKey: "c++") == .tag(slug: "c%2B%2B"))
    }

    @Test("A new tag whose id an old tag of another key has gets the first free suffix")
    func collisionGetsSuffix() {
        let graph = Self.graph(withTags: [(Self.oldCSharpID, Self.cSharpName)])
        #expect(graph.tagRef(forKey: "c") == .tag(slug: "c~2"))
    }

    @Test("A suffix that a tag has already is not free")
    func takenSuffixIsSkipped() {
        let graph = Self.graph(withTags: [(Self.oldCSharpID, Self.cSharpName), ("c~2", "c!")])
        #expect(graph.tagRef(forKey: "c") == .tag(slug: "c~3"))
    }

    @Test("An old tag keeps its id, and the key of its stored name finds it")
    func oldTagIsFoundByTheKeyOfItsName() {
        let graph = Self.graph(withTags: [(Self.oldCSharpID, Self.cSharpName)])
        #expect(graph.tagRef(forKey: "c#") == .tag(slug: Self.oldCSharpID))
    }

    // MARK: - Refs

    /// Each tag of the ref tests: old ids whose names have other keys, and a suffix id.
    static let refTags: [(id: String, name: String)] = [
        (oldCSharpID, cSharpName),
        ("bug", "Defect"),
        ("area-backend", "area/backend"),
        ("c~2", "c"),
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
        #expect(try resolver.storedRef(for: "DEFECT", ofType: .tag) == .local(.tag(slug: "bug")))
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
        for tag in [TagCompareRuleTests.cSharpName, TagCompareRuleTests.oldCSharpID] {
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

    @Test("addTag with an id that no tag has and a name whose key a tag has gives DUPLICATE_ID and writes nothing")
    func idWithNameOfAnotherTagIsRefused() async throws {
        let error = try await ColumnActorTests.failure(
            of: AddUpdateTaskTests.mutation(of: #"addTag(input: { id: "defect", name: "BUG" }) { id }"#),
            after: AddUpdateTaskTests.mutation(of: #"addTag(input: { name: "Bug" }) { id }"#),
            in: try TemporaryDirectory()
        )
        #expect(error == .duplicateID(type: .tag, id: "bug"))
    }

    @Test("tagTask with the stored form tag/c~2 adds that tag and makes no new tag")
    func tagTaskWithSuffixIDFindsTheTag() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = AddUpdateTaskTests.mutation(
            of: #"a: addTag(input: { id: "c", name: "C#" }) { id }"#,
            #"b: addTag(input: { name: "c" }) { id }"#
        )
        _ = try await KanbanGraphTests.execute(setup, on: fixture.graph)
        let field = ReservedSlugTests.Refusal.tagTask.field(on: fixture.task, naming: "tag/c~2")
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(Self.tagNamesQuery, on: fixture.graph)
        let tasks = #"{"items":[{"tags":[{"name":"c"}]}]}"#
        let tags = #"{"items":[{"name":"C#"},{"name":"c"}]}"#
        #expect(response == #"{"data":{"board":{"tags":\#(tags),"tasks":\#(tasks)}}}"#)
    }
}
