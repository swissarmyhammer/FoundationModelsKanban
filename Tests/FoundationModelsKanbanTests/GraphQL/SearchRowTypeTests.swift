import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests that the `SearchRow` type of the board is the shared type of the unified search of FoundationModelsExtras, so
/// that the composer of a host merges the two equal definitions.
@Suite("The SearchRow type of the board is the shared type")
struct SearchRowTypeTests {
    /// Gives the printed definition of the type `SearchRow` of an SDL, with its texts.
    ///
    /// - Parameter sdl: The SDL.
    /// - Returns: The definition, or `nil` when the SDL has no such type.
    /// - Throws: An error when the SDL does not parse.
    static func searchRow(in sdl: String) throws -> String? {
        try parse(source: sdl).definitions
            .compactMap { definition in definition as? ObjectTypeDefinition }
            .first { object in object.name.value == SearchRowType.name }
            // The GraphQL printer gives the text of an AST node; it writes nothing to standard out.
            // swiftlint:disable:next no_direct_standard_out_logs
            .map { object in GraphQL.print(ast: object) }
    }

    @Test("The SDL of the board has the SearchRow of GraphQLUnifiedSearch, with the same fields and texts")
    func sameDefinition() throws {
        let shared = try #require(try Self.searchRow(in: GraphQLUnifiedSearch.typeDefinitions()))
        #expect(try Self.searchRow(in: KanbanGraph.schemaSDL) == shared)
    }
}
