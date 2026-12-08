import FoundationModelsExtras

/// The names of the catalog nouns of the `kanban` endpoint (TestudoApp `features/catalog-contract.md`): one
/// `NounAliasTable` for each noun, which the name rewrite of the endpoint reads (``GraphQLNameRules/kanban``).
enum KanbanNoun {
    /// The noun `task`: the names and the aliases of the catalog contract.
    ///
    /// The table differs from the table of a catalog noun in these points:
    ///
    /// - `name` is an alias of `title`, the display name of a task, and not of `id`.
    /// - The fields of a task have the aliases of the endpoint, for example `subject` for `title`.
    /// - The endpoint has no `diagnostics` query, because a task has no load finding of its own.
    /// - `trash` is the verb that moves a task to the Trash, in place of `remove` (decision of the user, 2026-12-07).
    ///   `remove`, `delete`, `rm` and `del` are its aliases, and `trashTask` has the aliases `removeTask` and
    ///   `deleteTask`.
    static let task: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(singular: taskNoun, plural: "tasks")
        // The catalog table has `remove` with its aliases. `trash` takes its place, and `remove` and its aliases
        // become the aliases of `trash`. The other verbs of the table stay.
        let removeAliases = table.verbs.removeValue(forKey: removeVerb) ?? []
        table.verbs[trashVerb] = [removeVerb] + removeAliases
        let removeFieldAliases = table.rootFields[mutationRoot]?.removeValue(forKey: removeField) ?? []
        table.rootFields[mutationRoot]?[MutationName.trashTask] = [removeField] + removeFieldAliases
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

    /// The verb of the catalog contract that removes an item. For a task, it is an alias of ``trashVerb``.
    private static let removeVerb = "remove"

    /// The verb that moves a task to the Trash.
    static let trashVerb = "trash"

    /// The root type of the mutations.
    private static let mutationRoot = "Mutation"

    /// The mutation of the catalog contract that removes a task. It is an alias of `trashTask`.
    private static let removeField = "removeTask"

    /// The canonical name of the key of an item.
    private static let idParameter = "id"

    /// The root type of the queries.
    private static let queryRoot = "Query"

    /// The root query field of the diagnostics of a catalog noun.
    private static let diagnosticsField = "diagnostics"
}
