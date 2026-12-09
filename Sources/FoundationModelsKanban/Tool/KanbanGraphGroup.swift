import FoundationModelsExtras

/// The group `kanban` of the unified GraphQL namespace of a host (Extras `docs/SHARED-SURFACES.md`, "The unified
/// namespace", parts 3 to 5).
///
/// Each field of the group delegates to a root field of this endpoint, so the endpoint, its resolvers, and its golden
/// SDL do not change for the group.
extension KanbanGraph {
    /// The columns of the catalog noun `task`: the board has a search and a Trash, and no layers, no diagnostics, and
    /// no `enabled`.
    static let catalogColumns: Set<GraphQLCatalogColumn> = [.search, .trash]

    /// The Swift package that gives the group (`GraphQLCatalogGroup.owner`), which the host and the doctor show.
    static let owner = "FoundationModelsKanban"

    /// The root queries of the endpoint that are not standard fields. None is a verb and a noun of the board, so each
    /// one keeps its name in the group.
    private static let extraQueries: [GraphQLCatalogGroup.ExtraField] = [
        .init(root: .query, packageField: "board"),
        .init(root: .query, packageField: "node"),
        .init(root: .query, packageField: "nodes"),
        .init(root: .query, packageField: "boards"),
        .init(root: .query, packageField: "checkLinks", verb: "check", noun: "links"),
        .init(root: .query, packageField: "viewer"),
    ]

    /// The root mutations of the endpoint that are not standard fields, each with its verb and its noun.
    ///
    /// A field of the noun `task` gets its verb as its name in the group (`ModelOperationName` of Extras), for example
    /// `move` for `moveTask`. A field of another noun keeps its name, for example `addColumn`. `trashTasks` and
    /// `restoreTasks` take a list, so they are not the standard `trash` and `restore`, and `moveTasks` is not `move`:
    /// these three state no verb, so they keep their names.
    private static let extraMutations: [GraphQLCatalogGroup.ExtraField] = [
        .init(root: .mutation, packageField: "initBoard", verb: "init", noun: "board"),
        .init(root: .mutation, packageField: "updateBoard", verb: "update", noun: "board"),
        .init(root: .mutation, packageField: "addColumn", verb: "add", noun: "column"),
        .init(root: .mutation, packageField: "updateColumn", verb: "update", noun: "column"),
        .init(root: .mutation, packageField: "trashColumn", verb: "trash", noun: "column"),
        .init(root: .mutation, packageField: "restoreColumn", verb: "restore", noun: "column"),
        .init(root: .mutation, packageField: "moveColumn", verb: "move", noun: "column"),
        .init(root: .mutation, packageField: "addActor", verb: "add", noun: "actor"),
        .init(root: .mutation, packageField: "updateActor", verb: "update", noun: "actor"),
        .init(root: .mutation, packageField: "trashActor", verb: "trash", noun: "actor"),
        .init(root: .mutation, packageField: "restoreActor", verb: "restore", noun: "actor"),
        .init(root: .mutation, packageField: "moveTask", verb: "move", noun: "task"),
        .init(root: .mutation, packageField: "completeTask", verb: "complete", noun: "task"),
        .init(root: .mutation, packageField: "assignTask", verb: "assign", noun: "task"),
        .init(root: .mutation, packageField: "unassignTask", verb: "unassign", noun: "task"),
        .init(root: .mutation, packageField: "tagTask", verb: "tag", noun: "task"),
        .init(root: .mutation, packageField: "untagTask", verb: "untag", noun: "task"),
        .init(root: .mutation, packageField: "copyTask", verb: "copy", noun: "task"),
        .init(root: .mutation, packageField: "rejectTask", verb: "reject", noun: "task"),
        .init(root: .mutation, packageField: "moveTasks"),
        .init(root: .mutation, packageField: "trashTasks"),
        .init(root: .mutation, packageField: "restoreTasks"),
        .init(root: .mutation, packageField: "updateChecklistItem", verb: "update", noun: "checklist item"),
        .init(root: .mutation, packageField: "addChecklistItem", verb: "add", noun: "checklist item"),
        .init(root: .mutation, packageField: "removeChecklistItem", verb: "remove", noun: "checklist item"),
        .init(root: .mutation, packageField: "addComment", verb: "add", noun: "comment"),
        .init(root: .mutation, packageField: "updateComment", verb: "update", noun: "comment"),
        .init(root: .mutation, packageField: "trashComment", verb: "trash", noun: "comment"),
        .init(root: .mutation, packageField: "restoreComment", verb: "restore", noun: "comment"),
        .init(root: .mutation, packageField: "addTag", verb: "add", noun: "tag"),
        .init(root: .mutation, packageField: "updateTag", verb: "update", noun: "tag"),
        .init(root: .mutation, packageField: "trashTag", verb: "trash", noun: "tag"),
        .init(root: .mutation, packageField: "restoreTag", verb: "restore", noun: "tag"),
        .init(root: .mutation, packageField: "undoChange", verb: "undo", noun: "change"),
        .init(root: .mutation, packageField: "redoChange", verb: "redo", noun: "change"),
        .init(root: .mutation, packageField: "repairLinks", verb: "repair", noun: "links"),
        .init(root: .mutation, packageField: "collectBoards", verb: "collect", noun: "boards"),
    ]

    /// The operation marks of the root fields of the endpoint (divergence.md §45): the marks that the group derives
    /// from the operations of the tool `kanban` (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:)`).
    ///
    /// Each root field, the feed included, has a mark with its declared operations and their facts
    /// (``KanbanFieldOperations``). The gate gives each field to the rule checks with those facts.
    public nonisolated var fieldMarks: GraphQLFieldMarks {
        let tool: KanbanOperationTool
        do {
            tool = try KanbanOperationTool(graph: self)
        } catch {
            // The operations of the tool are a static list, and the tests of the tool build it: a schema that does
            // not fuse is an error of the code.
            preconditionFailure("The operations of the kanban tool do not fuse into one schema: \(error)")
        }
        let group = group(marks: .none)
        return GraphQLFieldMarks(
            group.derivedFieldMarks(
                tool: KanbanFieldOperations(tool: tool),
                operations: KanbanFieldOperations.operations(feeds: group.feeds.keys)))
    }

    /// The group of this endpoint, with the marks of the endpoint (``fieldMarks``).
    public nonisolated var catalogGroup: GraphQLCatalogGroup {
        group(marks: fieldMarks)
    }

    /// The group of this endpoint, with some marks.
    ///
    /// The standard fields come from the noun table of the task and the columns: `list`, `show`, `search`, `cursor`,
    /// `add`, `update`, `trash`, `restore`, and `emptyTrash`. The other root fields of the endpoint are the declared
    /// extra fields of the group: a field of the noun `task` has its verb as its name, for example `move`, and each
    /// other field keeps the name of its root field. Each field keeps the optional `board` argument of its root field,
    /// which chooses the board. The feed is `kanbanChanged`.
    ///
    /// The group gives this endpoint for each session. The endpoint has the scope `sessionFolder`, so the host makes
    /// the group of the composed schema with its own map from a session to the endpoint of its folder
    /// (`GraphQLCatalogGroup.with(endpoint:)`).
    ///
    /// - Parameter marks: The marks of the group.
    /// - Returns: The group.
    nonisolated func group(marks: GraphQLFieldMarks) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: name,
            owner: Self.owner,
            noun: KanbanNoun.task,
            scope: scope,
            form: .catalog,
            sdl: schema,
            standardFields: GraphQLCatalogGroup.standardFields(of: KanbanNoun.task, columns: Self.catalogColumns),
            declaredExtraFields: Self.extraQueries + Self.extraMutations,
            feeds: GraphQLCatalogGroup.feeds(ofGroup: name),
            fieldMarks: marks,
            endpoint: { [self] _ in self })
    }
}

extension KanbanOperationTool: GraphQLCatalogGroupProviding {
    /// The group of the endpoint of the tool.
    public var graphQLGroups: [GraphQLCatalogGroup] { [graph.catalogGroup] }
}
