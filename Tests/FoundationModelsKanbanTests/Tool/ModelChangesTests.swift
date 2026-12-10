import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests what a model may change in the group `kanban` (card ^13wswar, /tmp/sah-shared/model-change-rule.md): each
/// mutation of the group is open to a model and to a child run, as on the `main` of Kanban before 2026-12-09, where
/// the board refused no mutation to a model or to a child run (``KanbanGraph/derivedFieldMarks()`` states
/// `personOnly: []` and `parentOnly: []`).
@Suite("Model changes: what a model may change in the group kanban")
struct ModelChangesTests {
    /// The end of a line of `GraphQLCatalogGroupConformance.modelChanges(of:)` for a mutation that a child run can
    /// also change.
    static let childRunCanToo = "a child run can too."

    @Test("A model and a child run may change each mutation of the group kanban, as before 2026-12-09")
    func modelAndChildRunMayChangeEachMutation() throws {
        let group = try KanbanGraph.schemaOnlyGroup()
        let lines = GraphQLCatalogGroupConformance.modelChanges(of: group)
        let mutations = group.fieldMarks.coordinates.filter { coordinate in coordinate.hasPrefix("Mutation.") }
        #expect(lines.count == mutations.count, "\(lines)")
        #expect(lines.allSatisfy { line in line.hasSuffix(Self.childRunCanToo) }, "\(lines)")
    }
}
