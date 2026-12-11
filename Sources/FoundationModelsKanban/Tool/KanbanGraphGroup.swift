import FoundationModelsExtras
import GraphQL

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

    /// The name hints of the group (card ^syjgmhy, divergence.md §49): each wrong name for which the near search of
    /// Extras does not give the real name first, by the key `<Type>.<wrong name>`, with the real name. Some of these
    /// names share a word with the real name (`createBoard` and `initBoard`), but the near search gives a different
    /// name first. A wrong name for which the near search gives the real name first (`newBoard`) has no hint. A key on `Mutation` names a root field of the
    /// group, so its value is the name of the group, for example `complete`, not `completeTask`. A hint only adds the
    /// real name to the correction of the error of the wrong name: the wrong name still fails.
    static let groupNameHints: [String: String] = [
        "Task.description": "body",
        "Task.labels": "tags",
        "Task.label": "tags",
        "Task.status": "column",
        "Task.state": "column",
        "AssignTaskInput.assignee": "actor",
        "Mutation.done": "complete",
        "Mutation.createBoard": "initBoard",
        "Mutation.removeTask": "trash",
        "Mutation.deleteTask": "trash",
    ]

    /// Builds the table of the operation marks of the root fields of an endpoint `kanban` (divergence.md §45).
    ///
    /// The init of the graph calls it one time and keeps the table in ``fieldMarks``. The marks are the marks that
    /// the group derives (`GraphQLCatalogGroup.derivedFieldMarks(toolName:descriptors:operations:)`) from the
    /// descriptors of the declared operations (``KanbanFieldOperations/descriptors``), which need no graph and no
    /// tool. Each root field, the feed included, has a mark with its declared operations and their facts. The gate
    /// gives each field to the rule checks with those facts.
    ///
    /// - Returns: The table of marks.
    public static func derivedFieldMarks() -> GraphQLFieldMarks {
        // The derivation reads only the fields, the feeds, and the noun of the group: never its SDL and never its
        // endpoint. The init of the graph calls this function before the graph exists, so this group has no endpoint
        // to give and no SDL (the SDL of the graph is a print of its schema, which the derivation does not need).
        let group = group(marks: .none, sdl: "") { _ in
            preconditionFailure("The group of the derivation of the field marks gives no endpoint.")
        }
        return GraphQLFieldMarks(
            group.derivedFieldMarks(
                toolName: KanbanOperationTool.toolName,
                descriptors: KanbanFieldOperations.descriptors,
                operations: KanbanFieldOperations.operations(feeds: group.feeds.keys),
                // As on main before 2026-12-09 (/tmp/sah-shared/model-change-rule.md): the board refused no mutation
                // to a model or to a child run, so no field is person only or parent only (D83 (a), D100 (a)).
                personOnly: [],
                parentOnly: []))
    }

    /// The group of this endpoint, with the marks of the endpoint (``fieldMarks``).
    public nonisolated var catalogGroup: GraphQLCatalogGroup {
        Self.group(marks: fieldMarks, sdl: schema) { [self] _ in self }
    }

    /// The group of an endpoint `kanban` with no board: the schema-only form of ``catalogGroup``
    /// (`/tmp/sah-shared/schema-only-group.md`, step 5; card ^wnn4v6n, divergence.md §54).
    ///
    /// The group has the same schema text (``schemaSDL``), field marks (``derivedFieldMarks()``), fields, feeds, and
    /// name hints (``groupNameHints``) as ``catalogGroup``. Its endpoint gives the schema, the schema that runs the
    /// documents (the same as ``executableSchema`` of a view), the version (``schemaVersion``), the marks, and the
    /// hints of the endpoint of a view (``endpointNameHints``, none) with no session, and refuses each call with
    /// `STORE_NOT_BOUND`, as the `SchemaOnlyGraphQLEndpoint` of Extras does. The host binds the endpoint of a session
    /// at the call
    /// (`GraphQLCatalogGroup.with(endpoint:)`). The call loads no board, starts no watch and no task, and reads no
    /// file.
    ///
    /// - Returns: The group.
    /// - Throws: An error from Graphiti when a type of the public schema is not valid.
    public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
        let publicSchema = try PublicSchema()
        let sdl = publicSchema.sdl
        let marks = derivedFieldMarks()
        let endpoint = SchemaOnlyKanbanEndpoint(
            refusingWith: SchemaOnlyGraphQLEndpoint(
                name: endpointName,
                version: schemaVersion,
                scope: endpointScope,
                schema: sdl,
                fieldMarks: marks,
                nameHints: endpointNameHints
            ),
            running: publicSchema.schema.schema
        )
        return group(marks: marks, sdl: sdl) { _ in endpoint }
    }

    /// Makes the group of an endpoint `kanban`.
    ///
    /// The standard fields come from the noun table of the task and the columns: `list`, `show`, `search`, `cursor`,
    /// `add`, `update`, `trash`, `restore`, and `emptyTrash`. The other root fields of the endpoint are the declared
    /// extra fields of the group: a field of the noun `task` has its verb as its name, for example `move`, and each
    /// other field keeps the name of its root field. Each field keeps the optional `board` argument of its root field,
    /// which chooses the board. The feed is `kanbanChanged`.
    ///
    /// The group gives one endpoint for each session. The endpoint has the scope `sessionFolder`, so the host makes
    /// the group of the composed schema with its own map from a session to the endpoint of its folder
    /// (`GraphQLCatalogGroup.with(endpoint:)`).
    ///
    /// - Parameters:
    ///   - marks: The marks of the group.
    ///   - sdl: The SDL of the endpoint.
    ///   - endpoint: Gives the endpoint of the group.
    /// - Returns: The group.
    public static func group(
        marks: GraphQLFieldMarks,
        sdl: String,
        endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint
    ) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpointName,
            owner: owner,
            noun: KanbanNoun.task,
            scope: endpointScope,
            form: .catalog,
            sdl: sdl,
            standardFields: GraphQLCatalogGroup.standardFields(of: KanbanNoun.task, columns: catalogColumns),
            declaredExtraFields: extraQueries + extraMutations,
            nameHints: groupNameHints,
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            fieldMarks: marks,
            endpoint: endpoint)
    }
}

/// The endpoint of the schema-only group (``KanbanGraph/schemaOnlyGroup()``): the `SchemaOnlyGraphQLEndpoint` of
/// Extras, which has no `executableSchema`, with the schema that runs the documents of an endpoint `kanban`. A host
/// can thus make the gate of the group before it has a session.
private struct SchemaOnlyKanbanEndpoint: GraphQLEndpoint {
    /// Gives each value of the endpoint, and refuses each call and each subscription.
    private let refusal: SchemaOnlyGraphQLEndpoint

    /// The schema that runs the documents of an endpoint `kanban`.
    let executableSchema: GraphQLSchema?

    /// Makes the endpoint.
    ///
    /// - Parameters:
    ///   - refusal: Gives each value of the endpoint, and refuses each call.
    ///   - schema: The schema that runs the documents.
    init(refusingWith refusal: SchemaOnlyGraphQLEndpoint, running schema: GraphQLSchema) {
        self.refusal = refusal
        executableSchema = schema
    }

    var name: String {
        refusal.name
    }

    var version: String {
        refusal.version
    }

    var scope: GraphQLEndpointScope {
        refusal.scope
    }

    var schema: String {
        refusal.schema
    }

    var fieldMarks: GraphQLFieldMarks {
        refusal.fieldMarks
    }

    var nameHints: [String: String] {
        refusal.nameHints
    }

    func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await refusal.execute(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }

    func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await refusal.subscribe(query: query, variables: variables, operationName: operationName, viewer: viewer)
    }

    func storedResponseCount(
        ofSubscription query: String, variables: [String: Map], operationName: String?
    ) async -> Int? {
        await refusal.storedResponseCount(ofSubscription: query, variables: variables, operationName: operationName)
    }
}

extension KanbanOperationTool: GraphQLCatalogGroupProviding {
    /// The group of the endpoint of the tool.
    public var graphQLGroups: [GraphQLCatalogGroup] { [graph.catalogGroup] }
}
