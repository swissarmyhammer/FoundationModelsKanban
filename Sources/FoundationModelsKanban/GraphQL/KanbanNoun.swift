import FoundationModelsExtras

/// The names of the catalog noun `task` of the `kanban` endpoint (TestudoApp `features/catalog-contract.md`).
///
/// The endpoint does not read this table: GraphQL is strict, and a name that the schema does not have fails the
/// validation (divergence.md §49). The group `kanban`, the resolver of ``KanbanOperationTool``, and the conformance
/// checks of FoundationModelsExtras read it.
enum KanbanNoun {
    /// The noun `task`: the shared table of a catalog noun with a Trash (`makeCatalog(…, trash: true)` of Extras),
    /// with no alias of the board. A task keeps its id in the Trash (`trashIdentity: .itemID` of Extras): `restore`
    /// takes the id of the task and no `trashID`, so the catalog contract asks for no `trashID` input.
    static let task = NounAliasTable.makeCatalog(
        singular: taskNoun, plural: taskNouns, trash: true, trashIdentity: .itemID)

    /// The query that searches the tasks.
    static let searchField = "searchTasks"

    /// The noun of ``task`` in the singular: also the noun of each row of the unified search (`SearchRow.noun`).
    static let taskNoun = "task"

    /// The noun of ``task`` in the plural.
    static let taskNouns = "tasks"
}
