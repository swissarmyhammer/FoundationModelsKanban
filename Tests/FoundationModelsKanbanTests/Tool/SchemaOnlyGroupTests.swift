import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the schema-only form of the group `kanban` (card ^wnn4v6n, divergence.md §54): ``KanbanGraph/schemaOnlyGroup()``
/// is the same group as the ``KanbanGraph/catalogGroup`` of a view, with an endpoint that needs no board.
@Suite("Schema-only group: the group kanban with no board", .teardown)
struct SchemaOnlyGroupTests {
    @Test("The schema-only group is the catalog group of a view, and its endpoint has the hints of the view's endpoint")
    func schemaOnlyGroupIsCatalogGroup() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let problems = await GraphQLSchemaOnlyGroupCheck.problems(
            schemaOnly: try KanbanGraph.schemaOnlyGroup(),
            live: graph.catalogGroup,
            liveEndpointNameHints: KanbanGraph.endpointNameHints
        )
        await graph.close()
        #expect(problems.isEmpty, "\(problems)")
    }
}
