import FoundationModelsExtras

/// The names of the catalog nouns of the `kanban` endpoint (TestudoApp `features/catalog-contract.md`): one
/// `NounAliasTable` for each noun, which the name rewrite of the endpoint reads (``GraphQLNameRules/kanban``).
enum KanbanNoun {
    /// The noun `task`: the names and the aliases of the catalog contract.
    ///
    /// The table differs from the table of a catalog noun in two points, the same as the table of a session:
    ///
    /// - `name` is an alias of `title`, the display name of a task, and not of `id`.
    /// - The fields of a task have the aliases of the endpoint, for example `subject` for `title`.
    /// - The endpoint has no `diagnostics` query, because a task has no load finding of its own.
    static let task: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(singular: taskNoun, plural: "tasks")
        // The aliases of the fields of a task come from the one table of the endpoint (``KanbanFieldAliases``), so
        // that the tool and the endpoint accept the same names (catalog contract, rule 2).
        typealias Fields = KanbanFieldAliases
        table.parameters[idParameter] = ["taskId", "taskID"] + Fields.taskID
        table.parameters["title"] = Fields.title
        table.parameters["body"] = (Fields.everywhere["body"] ?? []) + (Fields.inEachInput["body"] ?? [])
        table.parameters["tags"] = Fields.everywhere["tags"] ?? []
        table.parameters["column"] = Fields.column
        table.parameters["assignees"] = Fields.assignees
        table.parameters["dependsOn"] = Fields.dependsOn
        table.parameters["priority"] = Fields.priority
        table.parameters["ifVersion"] = Fields.ifVersion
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
