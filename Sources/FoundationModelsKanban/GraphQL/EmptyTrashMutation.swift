import FoundationModelsExtras
import Graphiti
import OrderedCollections

// MARK: - Names

extension MutationName {
    /// The mutation that removes the tasks and the comments in the Trash of one board for good (divergence.md §39). It
    /// is the one mutation that removes a node for good, and it cannot be undone.
    static let emptyTrash = "emptyTrash"
}

/// The GraphQL names of the types of `emptyTrash`: the shared names of `docs/SHARED-SURFACES.md` of
/// FoundationModelsExtras.
private enum EmptyTrashTypeName {
    /// The `input` type: `EmptyTrash<Nouns>Input` of the unified namespace, with the plural of the noun `task`, so
    /// that it does not clash with the input of `emptyTrash` of another group in the one schema of a host.
    static let input = "EmptyTrashTasksInput"

    /// The type of the answer.
    static let payload = "EmptyTrashPayload"
}

// MARK: - Arguments

/// The `input` object of `emptyTrash`: the shared field `ids`, and the field `board` of the kanban endpoint
/// (divergence.md §39). The `input` is required, as rule 7 asks of each mutation, and each field is optional, so
/// `input: {}` removes each task and comment in the Trash of the current board. The board has no layers, so the input
/// has no `layer`. The shared table of Extras gives `id` as an alias of `ids`.
private struct EmptyTrashTasksInput: TargetBoardInput {
    /// The tasks to remove for good: full URIs or short forms, in any order, or `nil` for each task and comment in the
    /// Trash of the board. Each task must be in the Trash.
    let ids: [NodeID]?

    /// The board whose Trash the call empties: a board key, a repo directory name, or a path, or `nil` for the current
    /// board (plan.md §6.6).
    let board: String?
}

/// The answer of `emptyTrash`: the GraphQL `EmptyTrashPayload` type (`docs/SHARED-SURFACES.md` of
/// FoundationModelsExtras).
struct EmptyTrashPayload: Sendable {
    /// The number of nodes that the call removed for good.
    let count: Int

    /// The full URI of each node that the call removed for good, sorted by text.
    let ids: [NodeID]
}

// MARK: - Resolver

extension KanbanResolver {
    /// Resolves `Mutation.emptyTrash`: removes the tasks and the comments in the Trash of one board for good, in one
    /// transaction (divergence.md §39). The call appends one `purged` record to the board log, and then removes the log
    /// file of each purged node. It cannot be undone.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The tasks and the board. No `ids` gives each task and comment in the Trash of the board.
    /// - Returns: The count and the id of each removed node. A Trash with nothing to remove writes nothing and gives
    ///   the count 0. The GraphQL field is nullable (Extras fcc36a2), so that an error gives `null` for this field
    ///   only, and the other fields of the document keep their answers.
    /// - Throws: ``KanbanError/notPurgeable(references:)`` when `ids` names a column, a tag, or an actor.
    ///   ``KanbanError/notInTrash(references:)`` when `ids` names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)`` when `ids` names no task. Then the call writes nothing.
    ///   ``KanbanError/notFound(type:reference:)`` when the engine did not load the board of the field yet: the call
    ///   then runs again after the load, and the response of that run replaces this error.
    fileprivate func emptyTrash(
        context: KanbanContext,
        arguments: InputArguments<EmptyTrashTasksInput>
    ) async throws -> EmptyTrashPayload? {
        let input = arguments.input
        let changed = try await context.runMutation(named: MutationName.emptyTrash, on: .named(input.board)) {
            work, resolver, time in
            try work.emptyTrash(naming: input.ids, resolvingWith: resolver, at: time)
        }
        guard let changed else {
            throw KanbanError.notFound(type: .board, reference: input.board ?? "")
        }
        return EmptyTrashPayload(count: changed.value.count, ids: changed.value.map(changed.view.id(of:)))
    }
}

// MARK: - Patches

extension WorkingCopy {
    /// Removes the tasks and the comments in the Trash of the board of this working copy for good (divergence.md §39).
    ///
    /// The call removes only tasks and comments (``Graph/purgeRefs(naming:)``). With no list, it removes each task in
    /// the Trash and its comments, and each comment in the Trash. With a list, it removes only the named tasks and their
    /// comments. A column, a tag, and an actor are never removed: they stay in the Trash.
    ///
    /// - Parameters:
    ///   - ids: The tasks as the call wrote them, or `nil` for each task and comment in the Trash.
    ///   - resolver: The resolver of the forgiving refs of the board.
    ///   - time: The time of the change.
    /// - Returns: The local refs of the removed nodes, sorted by text.
    /// - Throws: ``KanbanError/notPurgeable(references:)`` when the list names a column, a tag, or an actor.
    ///   ``KanbanError/notInTrash(references:)`` when the list names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)``. An ``EventError`` when the patch breaks a rule of the log.
    fileprivate mutating func emptyTrash(
        naming ids: [NodeID]?,
        resolvingWith resolver: RefResolver,
        at time: DateTime
    ) throws -> [LocalRef] {
        let tasks = try ids.map { ids throws(KanbanError) in try trashedTaskRefs(for: ids, resolvingWith: resolver) }
        let refs = try graph.purgeRefs(naming: tasks)
        try purge(refs, at: time)
        return refs
    }

    /// Changes the refs of the list of `emptyTrash` to the local refs of tasks in the Trash.
    ///
    /// - Parameters:
    ///   - ids: The tasks as the call wrote them.
    ///   - resolver: The resolver of the forgiving refs of the board.
    /// - Returns: The local ref of each task, each one time, in the order of the list.
    /// - Throws: ``KanbanError/notPurgeable(references:)`` with each ref that names no task but a column, a tag, or an
    ///   actor. ``KanbanError/notInTrash(references:)`` with each ref that names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)`` when a ref names no node.
    private func trashedTaskRefs(
        for ids: [NodeID],
        resolvingWith resolver: RefResolver
    ) throws(KanbanError) -> [LocalRef] {
        let unpurgeable = try ids.filter { id throws(KanbanError) in
            try CallCancellation.checkPoint()
            return resolver.namesUnpurgeableNode(id)
        }
        guard unpurgeable.isEmpty else {
            throw .notPurgeable(references: OrderedSet(unpurgeable.map(\.text)).elements)
        }
        let refs = try resolver.taskRefs(for: ids, includingTombstones: true)
        let live = try ids.filter { id throws(KanbanError) in
            try CallCancellation.checkPoint()
            return graph.isLive(TaskNode.self, for: try resolver.nodeRef(for: id, ofType: .task, includingTombstones: true))
        }
        guard live.isEmpty else {
            throw .notInTrash(references: OrderedSet(live.map(\.text)).elements)
        }
        return refs
    }
}

extension RefResolver {
    /// Tells if a ref of the list of `emptyTrash` names no task, but a node of a type that `emptyTrash` never removes
    /// (``Graph/unpurgeableTypes``), live or in the Trash.
    ///
    /// - Parameter id: The ref as the call wrote it.
    /// - Returns: `true` when the ref names such a node and no task.
    fileprivate func namesUnpurgeableNode(_ id: NodeID) -> Bool {
        guard (try? nodeRef(for: id, ofType: .task, includingTombstones: true)) == nil else {
            return false
        }
        return Graph.unpurgeableTypes.contains { type in
            (try? nodeRef(for: id, ofType: type, includingTombstones: true)) != nil
        }
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Adds `emptyTrash`, its `input` type, and the type of its answer (divergence.md §39). The shape is the shared
    /// shape of `docs/SHARED-SURFACES.md` of FoundationModelsExtras: the `input` is required with each field optional,
    /// and the answer is nullable, so that an error gives `null` for this field only.
    ///
    /// - Returns: This builder, for method chaining.
    func addEmptyTrashMutation() -> Self {
        add {
            Input(EmptyTrashTasksInput.self, as: EmptyTrashTypeName.input) {
                InputField("ids", at: \.ids).description(SchemaDescription.emptyTrashIDs)
                Self.makeTargetBoardField()
            }
            .description(SchemaDescription.emptyTrashInput)
            Type(EmptyTrashPayload.self, as: EmptyTrashTypeName.payload) {
                Field("count", at: \.count).description(SchemaDescription.emptyTrashCount)
                Field("ids", at: \.ids).description(SchemaDescription.emptyTrashPayloadIDs)
            }
            .description(SchemaDescription.emptyTrashPayload)
        }
        .addMutation {
            Self.mutationField(
                MutationName.emptyTrash,
                at: KanbanResolver.emptyTrash,
                description: SchemaDescription.emptyTrash
            )
        }
    }
}
