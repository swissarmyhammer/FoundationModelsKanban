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
    /// - The table is the table of a noun with a Trash (`makeCatalog(…, trash: true)` of Extras): `trash` moves a task
    ///   to the Trash, in place of `remove` (decision of the user, 2026-12-07). The shared table gives `trash` the
    ///   aliases `remove`, `delete`, `rm` and `del`, `trashTask` the aliases `removeTask` and `deleteTask`, `restore` the
    ///   aliases `untrash` and `putBack`, and `tag` and `untag` the aliases `label` and `unlabel`.
    /// - A task keeps its id in the Trash (`trashIdentity: .itemID` of Extras): `restore` takes the id of the task and no
    ///   `trashID`, so the catalog contract asks for no `trashID` input.
    /// - The verbs of the board that the shared table does not give are here: `complete` has the aliases `done`,
    ///   `finish` and `close`, and `restore` also has `unarchive` and `recover`. `undelete` is no alias, because
    ///   `undelete<Noun>` was a former name of `restore<Noun>` (divergence.md §48).
    ///   ``GraphQLNameRules/kanban`` reads these verbs, so this table is the one place of each verb alias.
    static let task: NounAliasTable = {
        var table = NounAliasTable.makeCatalog(
            singular: taskNoun, plural: taskNouns, trash: true, trashIdentity: .itemID)
        table.verbs[completeVerb] = completeAliases
        table.verbs[restoreVerb, default: []] += restoreAliases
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

    /// The aliases of the page arguments of each list in pages: `limit` for `first` and `cursor` for `after`, the names
    /// of a page in the model tool. The shared table of ``task`` gives them to the query `tasks`.
    static let pageArguments = task.arguments["\(queryRoot).\(taskNouns)"] ?? [:]

    /// The aliases of the arguments of the search of tasks: `text` and `q` for `query`, and the aliases of
    /// ``pageArguments``. The shared table of ``task`` gives them to the query `searchTasks`.
    static let searchArguments = task.arguments["\(queryRoot).\(searchField)"] ?? [:]

    /// The aliases of the search of tasks, for example `findTasks`. The shared table of ``task`` gives them to the
    /// query `searchTasks`.
    static let searchFieldAliases = task.rootFields[queryRoot]?[searchField] ?? []

    /// The query that searches the tasks.
    static let searchField = "searchTasks"

    /// The noun of ``task`` in the singular: also the noun of each row of the unified search (`SearchRow.noun`).
    static let taskNoun = "task"

    /// The noun of ``task`` in the plural.
    static let taskNouns = "tasks"

    /// The verb that moves a task to the Trash.
    static let trashVerb = "trash"

    /// The verb that puts a task back from the Trash.
    static let restoreVerb = "restore"

    /// The aliases of ``restoreVerb`` that the board adds to the aliases of the shared Trash.
    private static let restoreAliases = ["unarchive", "recover"]

    /// The verb that moves a task to the last column.
    static let completeVerb = "complete"

    /// The aliases of ``completeVerb``.
    private static let completeAliases = ["done", "finish", "close"]

    /// The verb that adds tags to a task.
    static let tagVerb = "tag"

    /// The verb that removes tags from a task.
    static let untagVerb = "untag"

    /// The canonical name of the key of an item.
    private static let idParameter = "id"

    /// The root type of the queries.
    private static let queryRoot = "Query"

    /// The root query field of the diagnostics of a catalog noun.
    private static let diagnosticsField = "diagnostics"
}
