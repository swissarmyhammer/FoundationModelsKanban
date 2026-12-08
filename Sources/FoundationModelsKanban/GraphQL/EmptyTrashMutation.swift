import FoundationModelsExtras
import Graphiti
import OrderedCollections

// MARK: - Names

extension MutationName {
    /// The mutation that removes the nodes in the Trash of one board for good (divergence.md §39). It is the one
    /// mutation that removes a node for good, and it cannot be undone.
    static let emptyTrash = "emptyTrash"
}

/// The GraphQL names of the types of `emptyTrash`: the shared names of `docs/SHARED-SURFACES.md` of
/// FoundationModelsExtras.
private enum EmptyTrashTypeName {
    /// The `input` type.
    static let input = "EmptyTrashInput"

    /// The type of the answer.
    static let payload = "EmptyTrashPayload"
}

// MARK: - Arguments

/// The arguments of `emptyTrash`: one `input` object that the call can leave out (`docs/SHARED-SURFACES.md` of
/// FoundationModelsExtras). With no `input`, the call empties the whole Trash of the current board.
private struct EmptyTrashArguments: Decodable, Sendable {
    /// The `input` object, or `nil` for each node in the Trash of the current board.
    let input: EmptyTrashInput?
}

/// The `input` object of `emptyTrash`: the shared field `ids`, and the field `board` of the kanban endpoint
/// (divergence.md §39). The shared table of Extras gives `id` as an alias of `ids`.
private struct EmptyTrashInput: TargetBoardInput {
    /// The tasks to remove for good: full URIs or short forms, in any order, or `nil` for each node in the Trash of the
    /// board. Each task must be in the Trash.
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
    /// Resolves `Mutation.emptyTrash`: removes the nodes in the Trash of one board for good, in one transaction
    /// (divergence.md §39). The call appends one `purged` record to the board log, and then removes the log file of
    /// each purged node. It cannot be undone.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The tasks and the board, or no `input` for each node in the Trash of the current board.
    /// - Returns: The count and the id of each removed node. A Trash with nothing to remove writes nothing and gives
    ///   the count 0.
    /// - Throws: ``KanbanError/notInTrash(references:)`` when `ids` names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)`` when `ids` names no task. Then the call writes nothing.
    ///   ``KanbanError/notFound(type:reference:)`` when the engine did not load the board of the field yet: the call
    ///   then runs again after the load, and the response of that run replaces this error.
    fileprivate func emptyTrash(
        context: KanbanContext,
        arguments: EmptyTrashArguments
    ) async throws -> EmptyTrashPayload {
        let input = arguments.input
        let changed = try await context.runMutation(named: MutationName.emptyTrash, on: .named(input?.board)) {
            work, resolver, time in
            try work.emptyTrash(naming: input?.ids, resolvingWith: resolver, at: time)
        }
        guard let changed else {
            throw KanbanError.notFound(type: .board, reference: input?.board ?? "")
        }
        return EmptyTrashPayload(count: changed.value.count, ids: changed.value.map(changed.view.id(of:)))
    }
}

// MARK: - Patches

extension WorkingCopy {
    /// Removes the nodes in the Trash of the board of this working copy for good (divergence.md §39).
    ///
    /// With no list, the call removes each task in the Trash and its comments, each comment in the Trash, and each
    /// column and tag in the Trash that no node that stays references (``Graph/purgeRefs(naming:)``). An actor is never
    /// removed. With a list, the call removes only the named tasks and their comments.
    ///
    /// - Parameters:
    ///   - ids: The tasks as the call wrote them, or `nil` for each node in the Trash.
    ///   - resolver: The resolver of the forgiving refs of the board.
    ///   - time: The time of the change.
    /// - Returns: The local refs of the removed nodes, sorted by text.
    /// - Throws: ``KanbanError/notInTrash(references:)`` when the list names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)``. An ``EventError`` when the patch breaks a rule of the log.
    fileprivate mutating func emptyTrash(
        naming ids: [NodeID]?,
        resolvingWith resolver: RefResolver,
        at time: DateTime
    ) throws -> [LocalRef] {
        let tasks = try ids.map { ids throws(KanbanError) in try trashedTaskRefs(for: ids, resolvingWith: resolver) }
        let refs = graph.purgeRefs(naming: tasks)
        try purge(refs, at: time)
        return refs
    }

    /// Changes the refs of the list of `emptyTrash` to the local refs of tasks in the Trash.
    ///
    /// - Parameters:
    ///   - ids: The tasks as the call wrote them.
    ///   - resolver: The resolver of the forgiving refs of the board.
    /// - Returns: The local ref of each task, each one time, in the order of the list.
    /// - Throws: ``KanbanError/notInTrash(references:)`` with each ref that names a live task. The errors of
    ///   ``RefResolver/taskRefs(for:includingTombstones:)`` when a ref names no task.
    private func trashedTaskRefs(
        for ids: [NodeID],
        resolvingWith resolver: RefResolver
    ) throws(KanbanError) -> [LocalRef] {
        let refs = try resolver.taskRefs(for: ids, includingTombstones: true)
        let live = try ids.filter { id throws(KanbanError) in
            graph.isLive(TaskNode.self, for: try resolver.nodeRef(for: id, ofType: .task, includingTombstones: true))
        }
        guard live.isEmpty else {
            throw .notInTrash(references: OrderedSet(live.map(\.text)).elements)
        }
        return refs
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Adds `emptyTrash`, its `input` type, and the type of its answer (divergence.md §39). The shape is the shared
    /// shape of `docs/SHARED-SURFACES.md` of FoundationModelsExtras: the `input` can be left out, and the answer is
    /// not null.
    ///
    /// - Returns: This builder, for method chaining.
    func addEmptyTrashMutation() -> Self {
        add {
            Input(EmptyTrashInput.self, as: EmptyTrashTypeName.input) {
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
            Field(MutationName.emptyTrash, at: KanbanResolver.emptyTrash) {
                Argument("input", at: \.input).description(SchemaDescription.emptyTrashArgument)
            }
            .description(SchemaDescription.emptyTrash)
        }
    }
}
