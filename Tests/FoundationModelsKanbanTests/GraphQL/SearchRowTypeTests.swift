import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests that the types of the unified search in the schema of the board are the shared types of FoundationModelsExtras
/// (`GraphQLUnifiedSearch`), so that the composer of a host merges the equal definitions. The board adds them with
/// `addUnifiedSearchTypes(rowID:)`, with the `id` of a row as its own `ID` scalar.
@Suite("The unified search types of the board are the shared types")
struct SearchRowTypeTests {
    /// Gives the printed definition of each object type of an SDL, with its texts, by the name of the type.
    ///
    /// - Parameter sdl: The SDL.
    /// - Returns: The definitions.
    /// - Throws: An error when the SDL does not parse.
    static func objectTypes(in sdl: String) throws -> [String: String] {
        let objects = try parse(source: sdl).definitions.compactMap { definition in
            definition as? ObjectTypeDefinition
        }
        // The GraphQL printer gives the text of an AST node; it writes nothing to standard out.
        // swiftlint:disable:next no_direct_standard_out_logs
        return Dictionary(uniqueKeysWithValues: objects.map { object in (object.name.value, GraphQL.print(ast: object)) })
    }

    @Test("Each shared type of the unified search is in the SDL of the board, with the same fields and texts")
    func sameDefinitions() throws {
        let shared = try Self.objectTypes(in: GraphQLUnifiedSearch.typeDefinitions())
        let board = try Self.objectTypes(in: KanbanGraph.schemaSDL)
        try #require(shared["SearchRow"] != nil)
        #expect(shared.allSatisfy { name, definition in board[name] == definition })
    }
}
