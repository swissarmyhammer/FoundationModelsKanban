import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the tag lookup of the decisions of 2026-12-08 (cards ^cpb2gev and ^ae1t09c): a name compares by its key
/// only, an id is a ref only, and the id of a tag is the key of its name, encoded.
@Suite("Tag lookup")
struct TagLookupTests {
    /// Gives a resolver of a graph with the tag `C#` (id `c%23`) only.
    ///
    /// - Returns: The resolver.
    static func cSharpResolver() -> RefResolver {
        let graph = TagCompareRuleTests.graph(withTags: [
            (TagCompareRuleTests.cSharpID, TagCompareRuleTests.cSharpName)
        ])
        return RefResolver(graph: graph, boardKey: KanbanGraphTests.boardKey.description)
    }

    /// Gives a resolver of a graph with the tag `c++` (id `c%2B%2B`) only.
    ///
    /// - Returns: The resolver.
    static func cPlusPlusResolver() -> RefResolver {
        let graph = TagCompareRuleTests.graph(withTags: [("c%2B%2B", "c++")])
        return RefResolver(graph: graph, boardKey: KanbanGraphTests.boardKey.description)
    }

    // MARK: - Names

    @Test("A bare text c names the tag with the key c, not the tag C#")
    func bareTextNamesTheTagOfItsKey() throws {
        let resolver = TagCompareRuleTests.refResolver()
        #expect(try resolver.storedRef(for: "c", ofType: .tag) == .local(.tag(slug: "c")))
    }

    @Test("A bare text that is only the id of a tag names no tag")
    func bareIDNamesNoTag() {
        let resolver = Self.cSharpResolver()
        #expect(throws: KanbanError.notFound(type: .tag, reference: TagCompareRuleTests.cSharpID)) {
            try resolver.storedRef(for: TagCompareRuleTests.cSharpID, ofType: .tag)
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

    @Test("The stored form tag/c%23 names the tag C#")
    func storedFormNamesTheTagWithThatID() throws {
        let resolver = Self.cSharpResolver()
        let ref = "tag/\(TagCompareRuleTests.cSharpID)"
        #expect(try resolver.storedRef(for: ref, ofType: .tag) == .local(.tag(slug: TagCompareRuleTests.cSharpID)))
    }

    @Test("A stored form that is not the exact id is decoded, so it names the tag of the decoded key")
    func percentEncodedStoredFormIsDecoded() throws {
        let resolver = Self.cPlusPlusResolver()
        #expect(try resolver.storedRef(for: "tag/C%2b%2b", ofType: .tag) == .local(.tag(slug: "c%2B%2B")))
    }
}

/// Tests the tag lookup through the GraphQL endpoint, on the fixture board of ``KanbanGraphTests``.
@Suite("Tag lookup in the endpoint", .watcherBudget)
struct TagLookupEndpointTests {
    /// Makes the tag `C#` with the id `c%23` on the fixture board, and then runs one field on the task of the board.
    ///
    /// - Parameters:
    ///   - field: Gives the field from the ULID of the task of the fixture.
    ///   - directory: The directory of the fixture board.
    /// - Returns: The response of ``TagCompareRuleEndpointTests/tagNamesQuery`` after the field.
    static func tagNames(
        after field: (ULID) -> String,
        in directory: TemporaryDirectory
    ) async throws -> String {
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = AddUpdateTaskTests.mutation(of: #"addTag(input: { id: "tag/c%23", name: "C#" }) { id }"#)
        _ = try await KanbanGraphTests.execute(setup, on: fixture.graph)
        _ = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field(fixture.task)), on: fixture.graph)
        return try await KanbanGraphTests.execute(TagCompareRuleEndpointTests.tagNamesQuery, on: fixture.graph)
    }

    @Test("tagTask with the bare text c makes the tag c and does not add the tag C#")
    func tagTaskWithBareTextAddsTheTagOfItsKey() async throws {
        let response = try await Self.tagNames(
            after: { task in ReservedSlugTests.Refusal.tagTask.field(on: task, naming: "c") },
            in: try TemporaryDirectory()
        )
        let tasks = #"{"items":[{"tags":[{"name":"c"}]}]}"#
        let tags = #"{"items":[{"name":"c"},{"name":"C#"}]}"#
        #expect(response == #"{"data":{"board":{"tags":\#(tags),"tasks":\#(tasks)}}}"#)
    }

    @Test("tagTask with the stored form tag/c%23 adds the tag C#")
    func tagTaskWithStoredFormAddsTheTagOfTheID() async throws {
        let response = try await Self.tagNames(
            after: { task in ReservedSlugTests.Refusal.tagTask.field(on: task, naming: "tag/c%23") },
            in: try TemporaryDirectory()
        )
        let tasks = #"{"items":[{"tags":[{"name":"C#"}]}]}"#
        #expect(response == #"{"data":{"board":{"tags":{"items":[{"name":"C#"}]},"tasks":\#(tasks)}}}"#)
    }

    @Test("addTag with the bare id c makes the tag c with the id c, not the tag C#")
    func addTagWithBareIDMakesTheTagOfItsKey() async throws {
        let directory = try TemporaryDirectory()
        let response = try await ColumnActorTests.respond(
            to: AddUpdateTaskTests.mutation(
                of: #"a: addTag(input: { id: "tag/c%23", name: "C#" }) { id }"#,
                #"b: addTag(input: { id: "c" }) { id }"#
            ),
            onFixtureIn: directory
        )
        let cSharp = AddUpdateTaskTests.idJSON(of: .tag(slug: TagCompareRuleTests.cSharpID))
        let new = AddUpdateTaskTests.idJSON(of: .tag(slug: "c"))
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"a":\#(cSharp),"b":\#(new)}}"#)
    }
}
