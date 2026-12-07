import FoundationModelsExtras

/// The names of the catalog nouns of the `kanban` endpoint (TestudoApp `features/catalog-contract.md`): one
/// `NounAliasTable` for each noun, which the name rewrite of the endpoint reads (``GraphQLNameRules/kanban``).
enum KanbanNoun {
    /// The noun `task`: the names and the aliases of the catalog contract.
    ///
    /// The table differs from the table of a catalog noun in two points, the same as the table of a session:
    ///
    /// - `name` is an alias of `title`, the display name of a task, and not of `id`.
    /// - The endpoint has no `diagnostics` query, because a task has no load finding of its own.
    static let task: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(singular: taskNoun, plural: "tasks")
        table.parameters[idParameter] = ["taskId", "taskID", taskNoun]
        table.parameters["title"] = ["name"]
        table.rootFields[queryRoot]?[diagnosticsField] = nil
        return table
    }()

    /// The noun of ``task`` in the singular.
    private static let taskNoun = "task"

    /// The canonical name of the key of an item.
    private static let idParameter = "id"

    /// The root type of the queries.
    private static let queryRoot = "Query"

    /// The root query field of the diagnostics of a catalog noun.
    private static let diagnosticsField = "diagnostics"
}
