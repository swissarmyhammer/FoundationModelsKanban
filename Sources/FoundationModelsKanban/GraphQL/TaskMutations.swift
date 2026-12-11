import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL
import ULID

// MARK: - Names

extension MutationName {
    /// The mutation that makes a task.
    static let addTask = "addTask"

    /// The mutation that changes the title, the body, the assignees, the tags, or the dependencies of a task, and can
    /// move the task to a column, or to the top or the end of its column for a priority value.
    static let updateTask = "updateTask"
}

// MARK: - Arguments

/// The `input` object of `addTask` (plan.md §4.2). The input has no time value: a `created` field is not in the
/// schema, so the schema validation refuses it (plan.md §12, item 20). The parameters `due` and `scheduled` of the
/// Rust kanban are not in the schema either, so the schema validation refuses them too (divergence.md §48).
private struct AddTaskInput: TaskPriorityInput, TargetBoardInput, NewNodeBodyInput {
    /// The title of the task.
    let title: String

    /// The Markdown body of the task: the full text, or `nil` for no body.
    let body: String?

    /// The column of the task, or `nil` for the column with the minimum order.
    let column: NodeID?

    /// The ordinal of the task in its column, or `nil` for the end of the column. A ``priority`` that moves the task
    /// wins over the ordinal.
    let ordinal: String?

    /// The actors of the task, or `nil` for the session actor when the board knew it before the call.
    let assignees: [NodeID]?

    /// The tag names, slugs, stored local forms `tag/<slug>`, or tag URIs of the task. An unknown tag is made.
    let tags: [String]?

    /// The tasks that the task waits for, in this board or in a different board.
    let dependsOn: [NodeID]?

    /// The board of the task: a board key, a repo directory name, or a path, or `nil` for the current board (plan.md
    /// §6.6). The short refs of the input resolve in this board.
    let board: String?

    /// The priority value, or `nil` for none (divergence.md P2 and K15). It is not stored: it puts the new task at
    /// the top or at the end of its column, and gives a warning. A value that moves the task wins over ``ordinal``,
    /// and a second warning tells that the call ignored the ordinal.
    let priority: PriorityValue?
}

/// An `input` object that names one task in its `id` field: the input of `updateTask`, `moveTask`, `copyTask`,
/// `assignTask`, `unassignTask`, `tagTask`, and `untagTask`. ``SchemaBuilder/makeTaskReferenceField()`` gives the
/// schema of the field.
protocol TaskReferenceInput: Decodable, Sendable {
    /// The task: a full URI or a short form (plan.md §3.2).
    var id: NodeID { get }
}

/// An `input` object with a `priority` field: the input of `addTask` and `updateTask` (divergence.md P2 and K15).
/// ``SchemaBuilder/makeTaskPriorityField()`` gives the schema of the field.
protocol TaskPriorityInput: Decodable, Sendable {
    /// The priority value, or `nil` for none. It is not stored: it can move the task to the top or to the end of its
    /// column.
    var priority: PriorityValue? { get }
}

/// The `input` object of `updateTask` (plan.md §4.2). A field that is not set does not change. `null` clears the body
/// and the lists. The `title` is required, so `null` does not change it (``IgnoredNull``). `null` for the column or
/// the priority is the same as no value. A list replaces the list.
private struct UpdateTaskInput: TaskReferenceInput, TaskPriorityInput, ChangedBodyInput {
    /// The task: a full URI or a short form (plan.md §3.2).
    let id: NodeID

    /// The new title of the task. `null` gives no change and a warning (``IgnoredNull``).
    let title: FieldUpdate<String>

    /// The new Markdown body of the task: the full text. The mutation writes the diff from the current body.
    let body: FieldUpdate<String>

    /// The new actors of the task.
    let assignees: FieldUpdate<[NodeID]>

    /// The tags to add to the task, the same as `tagTask`: tag names, slugs, stored local forms `tag/<slug>`, or tag
    /// URIs. The edit changes only the tags that it names, so two callers do not lose a change (decision of the
    /// coordinator, 2026-12-07: no `tags` that replaces the set).
    let addTags: [String]?

    /// The tags to remove from the task, the same as `untagTask`: also their `#markers` in the body.
    let removeTags: [String]?

    /// The new dependencies of the task.
    let dependsOn: FieldUpdate<[NodeID]>

    /// The column to move the task to, or `nil` for no move (divergence.md E5): a full URI, the slug, or a name. The
    /// task goes to the end of the column, or to the top when the ``priority`` moves it there. A slug that no column
    /// has makes a new column, the same as `moveTask`.
    let column: NodeID?

    /// The priority value, or `nil` for none (divergence.md P2 and K15). It is not stored: it moves the task to the
    /// top or to the end of its column, in the same change, and gives a warning.
    let priority: PriorityValue?

    /// The version of the task that the caller read, or `nil` to write with no check (divergence.md §18). A version
    /// that is not the current version of the task gives ``KanbanError/staleWrite(task:givenVersion:currentVersion:)``.
    let ifVersion: NodeID?
}

// MARK: - Change

/// The rule of the tags of one `updateTask` field: a tag can be in `addTags` or in `removeTags`, not in the two.
enum TagChange {
    /// Checks that no tag is in the two lists. Each name is read as the write reads it
    /// (``RefResolver/tag(named:includingTombstones:)``): a name, the stored form `tag/<id>`, or a tag URI, after the
    /// rename redirect. Two names are one tag when they have the same key (``TagName/key``). A tag URI of `addTags`
    /// names no tombstone, as for `tagTask`; one of `removeTags` can, as for `untagTask`. Thus `Bug Fix`, `bug_fix`,
    /// `tag/bug-fix`, and the URI of the tag are one tag, `c++` and `c#` are two tags, and the name `area/backend`
    /// stays a name.
    ///
    /// - Parameters:
    ///   - added: The `addTags` of the input, or `nil`.
    ///   - removed: The `removeTags` of the input, or `nil`.
    ///   - resolver: The resolver of the forgiving refs of the board.
    /// - Throws: ``KanbanError/conflictingTagChange(tags:)`` with each name of `addTags` that is also in
    ///   `removeTags`. An error of a name that is not valid, from the resolver.
    static func check(
        adding added: [String]?,
        removing removed: [String]?,
        resolvingWith resolver: RefResolver
    ) throws(KanbanError) {
        guard let added, let removed, !added.isEmpty, !removed.isEmpty else {
            return
        }
        var removedTags: Set<LocalRef> = []
        for name in removed {
            try CallCancellation.checkPoint()
            // As `untagTask` reads the tags that it removes: a tombstone too.
            removedTags.insert(try tag(named: name, includingTombstones: true, resolvingWith: resolver))
        }
        var both: [String] = []
        for name in added {
            try CallCancellation.checkPoint()
            // As `tagRefs` reads the tags that it adds: no tombstone.
            if removedTags.contains(try tag(named: name, includingTombstones: false, resolvingWith: resolver)) {
                both.append(name)
            }
        }
        guard both.isEmpty else {
            throw .conflictingTagChange(tags: both)
        }
    }

    /// Gives the tag that a name names, with no write, after the rename redirect: the read of `untagTask`
    /// (``TagReference/ref(in:)``, ``Graph/tagRef(redirectedFrom:)``).
    ///
    /// - Parameters:
    ///   - name: The name.
    ///   - includesTombstones: `true` when a tag URI can name a tombstone.
    ///   - resolver: The resolver of the forgiving refs of the board.
    /// - Returns: The local ref of the tag.
    /// - Throws: An error of a name that is not valid, from the resolver.
    private static func tag(
        named name: String,
        includingTombstones includesTombstones: Bool,
        resolvingWith resolver: RefResolver
    ) throws(KanbanError) -> LocalRef {
        let reference = try resolver.tag(named: name, includingTombstones: includesTombstones)
        return resolver.graph.tagRef(redirectedFrom: reference.ref(in: resolver.graph))
    }
}

/// The changes of one `addTask`, `updateTask`, `moveTask`, or `copyTask` field to one task, with each ref in the stored
/// form (plan.md §4.3).
struct TaskChange {
    /// The update of each single-value property: `title`, `column`, and `ordinal`.
    let values: [String: FieldUpdate<PatchValue>]

    /// The update of the body.
    let body: FieldUpdate<String>

    /// The new list of each edge property that the field changes: `assignees`, `tags`, or `dependsOn`.
    let edges: [String: [StoredRef]]
}

/// The result of the body of one `addTask` field, one `updateTask` field, or one checklist field: the task, and the
/// warnings of the field.
struct TaskWrite: Sendable {
    /// The local ref of the task.
    let ref: LocalRef

    /// The warnings of the cross-board dependencies that the field wrote (``DependencyWarnings``), then the warnings of
    /// the priority value of the input (``PriorityMove``).
    let warnings: [ResponseWarning]
}

// MARK: - Resolvers

extension KanbanResolver {
    /// Resolves `Mutation.addTask`: mints the task ULID, and writes one task patch with the scalars, the edges, and
    /// the body diff, plus a tag patch for each unknown or tombstoned tag (plan.md §4.2, §6, §6.1).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The new task.
    /// - Returns: The task. The GraphQL field is nullable, so that an error gives `null` for this field only.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when a column or a dependency names no node.
    ///   ``KanbanError/actorNotFound(reference:)`` when an assignee is not an actor.
    ///   ``KanbanError/invalidOrdinal(ordinal:)``, ``KanbanError/invalidTagName(name:)``,
    ///   ``KanbanError/reservedTagName``, ``KanbanError/virtualTagName(tag:)``, and
    ///   ``KanbanError/dependencyCycle(path:)``.
    fileprivate func addTask(
        context: KanbanContext,
        arguments: InputArguments<AddTaskInput>
    ) async throws -> TaskObject? {
        let input = arguments.input
        let board = MutationBoard.named(input.board)
        return try await context.changeTask(named: MutationName.addTask, on: board) { work, resolver, time in
            let knownActor = work.knownSessionActor.map { actor in [StoredRef.local(actor)] }
            let ref = LocalRef.task(work.mintULID())
            let column = try work.graph.columnRef(for: input.column, resolvingWith: resolver)
            let moved = input.priority.flatMap { value in
                work.graph.ordinal(for: value.move, inColumn: column, excluding: nil)
            }
            let ordinal = try moved ?? input.ordinal.map(Ordinal.init(parsing:))
                ?? work.graph.nextOrdinal(inColumn: column)
            var edges = try work.edges(
                assignees: input.assignees,
                tags: input.tags,
                dependsOn: input.dependsOn,
                resolvingWith: resolver,
                at: time
            )
            edges[PropertyName.assignees] = edges[PropertyName.assignees] ?? knownActor
            let values: [String: FieldUpdate<PatchValue>] = [
                PropertyName.title: .changed(.string(input.title)),
                PropertyName.column: .changed(.ref(.local(column))),
                PropertyName.ordinal: .changed(.string(ordinal.value)),
            ]
            let body = input.body.map(FieldUpdate.changed) ?? .unchanged
            let change = TaskChange(values: values, body: body, edges: edges)
            let warnings = try work.write(change, toTask: ref, inBoard: resolver.boardKey, at: time)
            let priorityWarnings = PriorityValue.warnings(of: input.priority, overriding: input.ordinal)
            return TaskWrite(ref: ref, warnings: warnings + priorityWarnings)
        }
    }

    /// Resolves `Mutation.updateTask`: writes one task patch with the given changes. A list writes the `add` and
    /// `remove` difference to the current list, and a removed dependency loses its URL in the body (plan.md §6.1).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The task and the changes.
    /// - Returns: The task after the change.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no live task has the id, or a dependency names no
    ///   task. ``KanbanError/actorNotFound(reference:)``, ``KanbanError/invalidTagName(name:)``,
    ///   ``KanbanError/reservedTagName``, ``KanbanError/virtualTagName(tag:)``,
    ///   ``KanbanError/dependencyCycle(path:)``, and ``KanbanError/staleWrite(task:givenVersion:currentVersion:)``
    ///   when the `ifVersion` is not the current version of the task.
    fileprivate func updateTask(
        context: KanbanContext,
        arguments: InputArguments<UpdateTaskInput>
    ) async throws -> TaskObject? {
        let input = arguments.input
        let board = MutationBoard.holding(input.id)
        let task = try await context.changeTask(named: MutationName.updateTask, on: board) { work, resolver, time in
            let ref = try resolver.nodeRef(for: input.id, ofType: .task)
            try work.graph.checkVersion(of: ref, against: input.ifVersion, namedBy: input.id)
            try TagChange.check(adding: input.addTags, removing: input.removeTags, resolvingWith: resolver)
            let edges = try work.edges(
                assignees: input.assignees.value(clearingTo: []),
                tags: nil,
                dependsOn: input.dependsOn.value(clearingTo: []),
                resolvingWith: resolver,
                at: time
            )
            let place = try work.place(
                of: ref,
                movingTo: input.column,
                by: input.priority?.move,
                resolvingWith: resolver,
                at: time
            )
            let title = input.title.ignoringNull.map(PatchValue.string)
            let values = place.merging([PropertyName.title: title]) { _, title in title }
            let change = TaskChange(values: values, body: input.body, edges: edges)
            let warnings = try work.write(change, toTask: ref, inBoard: resolver.boardKey, at: time)
            if let addTags = input.addTags, !addTags.isEmpty {
                let tags = try work.tagRefs(named: addTags, resolvingWith: resolver, at: time)
                try work.apply(PatchInput(node: ref, add: [PropertyName.tags: tags]), at: time)
            }
            if let removeTags = input.removeTags, !removeTags.isEmpty {
                try work.untag(ref, removing: removeTags, resolvingWith: resolver, at: time)
            }
            return TaskWrite(ref: ref, warnings: warnings + PriorityValue.warnings(of: input.priority))
        }
        await context.warnIfNull(input.title, forField: PropertyName.title, of: MutationName.updateTask)
        return task
    }
}

extension KanbanContext {
    /// Runs one `addTask` field, one `updateTask` field, or one checklist field with ``runMutation(named:on:_:)``, and
    /// adds the warnings of the field to the warnings of the run.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field.
    ///   - board: The board of the field.
    ///   - body: Makes and applies the patches of the field, and gives the task and the warnings. It gets the working
    ///     copy, a resolver of the forgiving refs of the working graph, and the time.
    /// - Returns: The task, live or tombstoned, or `nil` when the engine did not load the board yet.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref. The
    ///   error of the body, or an ``EventError`` when a patch breaks a rule of the log.
    func changeTask(
        named operation: String,
        on board: MutationBoard,
        _ body: sending (inout WorkingCopy, RefResolver, DateTime) throws -> TaskWrite
    ) async throws -> TaskObject? {
        guard let changed = try await runMutation(named: operation, on: board, body) else {
            return nil
        }
        await warnings.add(contentsOf: changed.value.warnings)
        return changed.view.object(of: changed.value.ref)
    }

    /// Runs one checklist field (`updateChecklistItem`, `addChecklistItem`, or `removeChecklistItem`) with
    /// ``changeTask(named:on:_:)``: finds the live task, gives its body to the edit, and writes the new body as the
    /// body diff of `updateTask` (divergence.md §30, §31, §32). Thus undo, the change stream, the tag markers, the
    /// dependency markers, and the timeline work with the field.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field.
    ///   - id: The task ref as the call wrote it.
    ///   - board: The board of a short task ref, or `nil` for the current board
    ///     (``MutationBoard/holding(_:orNamed:)``).
    ///   - edit: Gives the new body and the warnings of the field from the current body.
    /// - Returns: The task after the change, or `nil` when the engine did not load the board yet.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no live task has the id. The error of the edit. The
    ///   errors of ``changeTask(named:on:_:)``.
    func changeTaskBody(
        named operation: String,
        of id: NodeID,
        inBoard board: String?,
        _ edit: sending (String) throws -> (body: String, warnings: [ResponseWarning])
    ) async throws -> TaskObject? {
        try await changeTask(named: operation, on: .holding(id, orNamed: board)) { work, resolver, time in
            let ref = try resolver.nodeRef(for: id, ofType: .task)
            let edited = try edit(work.graph.body(of: ref))
            let change = TaskChange(values: [:], body: .changed(edited.body), edges: [:])
            let warnings = try work.write(change, toTask: ref, inBoard: resolver.boardKey, at: time)
            return TaskWrite(ref: ref, warnings: warnings + edited.warnings)
        }
    }
}

// MARK: - Refs

extension RefResolver {
    /// Changes the forgiving refs of the assignees to the local refs of live actors (plan.md §6, "Assignees").
    ///
    /// - Parameter ids: The refs as the caller wrote them, each in a form that
    ///   ``actorRef(for:includingTombstones:)`` accepts.
    /// - Returns: The stored refs.
    /// - Throws: ``KanbanError/actorNotFound(reference:)`` when a ref names no live actor.
    fileprivate func actorRefs(for ids: [NodeID]) throws -> [StoredRef] {
        try ids.map { id in
            try CallCancellation.checkPoint()
            return .local(try actorRef(for: id))
        }
    }

    /// Changes the forgiving ref of one actor to the local ref of the actor.
    ///
    /// - Parameters:
    ///   - id: The ref as the caller wrote it: a full URI, the stored form `actor/<slug>`, the slug, or a name that
    ///     gives the slug.
    ///   - includesTombstones: `true` when the ref can name a tombstoned actor.
    /// - Returns: The local ref of the actor.
    /// - Throws: ``KanbanError/actorNotFound(reference:)`` when the ref names no actor that the lookup accepts.
    func actorRef(
        for id: NodeID,
        includingTombstones includesTombstones: Bool = false
    ) throws(KanbanError) -> LocalRef {
        do {
            return try nodeRef(for: id, ofType: .actor, includingTombstones: includesTombstones)
        } catch {
            throw .actorNotFound(reference: id.text)
        }
    }

    /// Changes the forgiving refs of the dependencies to stored refs: a local ref for a live task of this board, and
    /// the full URI for a task of a different board (plan.md §3.2, §6.1). A URI to a different board is always
    /// accepted, also when that board has no such task or the scan cannot find the board (divergence.md Q3 as P3
    /// changed it). The write gives a warning for such a target (``DependencyWarnings``).
    ///
    /// - Parameter ids: The refs as the caller wrote them.
    /// - Returns: The stored refs.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when a ref names no live task of this board.
    ///   ``KanbanError/ambiguousID(reference:matches:)`` when a ref is a prefix of more than one ULID.
    fileprivate func dependencyRefs(for ids: [NodeID]) throws -> [StoredRef] {
        try ids.map { id in
            try CallCancellation.checkPoint()
            return try storedRef(for: id.text, ofType: .task, acceptingRemote: true)
        }
    }

    /// Changes the forgiving ref of one tag to the tag that it names (plan.md §6.1). A URI must name a tag of the
    /// graph. The stored local form `tag/<id>`, as the log stores a tag ref, names the tag with that exact id when the
    /// graph has it (divergence.md R18a). The type segment ignores case. Each other text is a tag name, also when it
    /// holds a `/`, for example `area/backend`, and names the tag of its key (``LocalRef/tag(forKey:)``): a name is
    /// not an id, so `c%23` names the tag of the key `c%23`, not the tag `C#`. The tag name of a stored local form
    /// with no tag is the decoded text of its id (``TagID/name(ofID:)``).
    ///
    /// - Parameters:
    ///   - name: The tag name, the stored local form `tag/<id>`, or the tag URI.
    ///   - includesTombstones: `true` when a URI can name a tombstoned tag.
    /// - Returns: The tag node that a URI or a stored local form names, or the tag name of each other text.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when a URI names no tag that the lookup accepts.
    ///   ``KanbanError/invalidTagName(name:)`` with the text as the caller wrote it, when the name has no key.
    func tag(named name: String, includingTombstones includesTombstones: Bool) throws(KanbanError) -> TagReference {
        if NodeURI.hasScheme(atStartOf: name) {
            return .node(try nodeRef(for: NodeID(text: name), ofType: .tag, includingTombstones: includesTombstones))
        }
        let storedID = Self.localID(inStoredLocalForm: name, ofType: .tag)
        if let ref = storedID.map(LocalRef.tag(slug:)), graph.hasNode(ref) {
            return .stored(ref)
        }
        do {
            return .name(try TagName(normalizing: storedID.map(TagID.name(ofID:)) ?? name))
        } catch {
            throw .invalidTagName(name: name)
        }
    }
}

/// The tag that one forgiving tag ref names: a tag name, the stored local form `tag/<id>`, or a tag URI
/// (plan.md §6.1, divergence.md R18a).
enum TagReference {
    /// A tag node of the graph, that a URI names.
    case node(LocalRef)

    /// A tag node of the graph, that the stored local form `tag/<id>` names, live or tombstoned.
    case stored(LocalRef)

    /// A tag name. The board can have no tag with its key.
    case name(TagName)

    /// Gives the local ref of the tag in a graph: the node, or the tag with the key of the name
    /// (``LocalRef/tag(forKey:)``), which is a new tag when the graph has no tag with the key.
    ///
    /// - Parameter graph: The graph of the board.
    /// - Returns: The local ref. It does not follow the rename redirect.
    func ref(in graph: Graph) -> LocalRef {
        switch self {
        case .node(let ref), .stored(let ref): ref
        case .name(let name): LocalRef.tag(forKey: name.key)
        }
    }
}

// MARK: - Patches

extension WorkingCopy {
    /// Resolves the edge lists of a task field. A list that the field does not give is not in the result.
    ///
    /// - Parameters:
    ///   - assignees: The actor refs, or `nil` for no change.
    ///   - tags: The tag names, slugs, stored local forms `tag/<slug>`, or tag URIs, or `nil` for no change. An
    ///     unknown or tombstoned tag gets a tag patch first.
    ///   - dependsOn: The task refs, or `nil` for no change.
    ///   - resolver: The resolver of the forgiving refs of the board.
    ///   - time: The time of the change.
    /// - Returns: The new list of each edge property that the field gives.
    /// - Throws: A ``KanbanError`` when a ref does not resolve, or a tag name gives an empty slug.
    fileprivate mutating func edges(
        assignees: [NodeID]?,
        tags: [String]?,
        dependsOn: [NodeID]?,
        resolvingWith resolver: RefResolver,
        at time: DateTime
    ) throws -> [String: [StoredRef]] {
        let lists: [String: [StoredRef]?] = [
            PropertyName.assignees: try assignees.map(resolver.actorRefs(for:)),
            PropertyName.tags: try tags.map { names in try tagRefs(named: names, resolvingWith: resolver, at: time) },
            PropertyName.dependsOn: try dependsOn.map(resolver.dependencyRefs(for:)),
        ]
        return lists.compactMapValues { list in list }
    }

    /// Gives the `column` and the `ordinal` updates of an `updateTask` field that moves the task (divergence.md E5,
    /// P2, and K15), in the patch of the field. A column goes to the end of that column, and the column follows the
    /// rule of `moveTask`. A priority move puts the task at the top or at the end of its column: the new column, or
    /// the column where the task shows now.
    ///
    /// - Parameters:
    ///   - task: The local ref of the task.
    ///   - column: The column that the input names, or `nil` for no column move.
    ///   - move: The move of the priority value of the input, or `nil` when the input has no priority value.
    ///   - resolver: The resolver of the forgiving refs of the board.
    ///   - time: The time of the change.
    /// - Returns: The updates of the column and the ordinal, only the ordinal update for a priority move in the
    ///   current column, or no update when nothing moves the task.
    /// - Throws: The errors of ``columnRef(forMoveTo:resolvingWith:at:)``, and
    ///   ``KanbanError/notFound(type:reference:)`` when the board has no live column.
    fileprivate mutating func place(
        of task: LocalRef,
        movingTo column: NodeID?,
        by move: PriorityMove?,
        resolvingWith resolver: RefResolver,
        at time: DateTime
    ) throws -> [String: FieldUpdate<PatchValue>] {
        guard let column else {
            return try place(of: task, by: move)
        }
        let ref = try columnRef(forMoveTo: column, resolvingWith: resolver, at: time)
        let ordinal = move.flatMap { move in graph.ordinal(for: move, inColumn: ref, excluding: task) }
            ?? graph.nextOrdinal(inColumn: ref, excluding: task)
        return [
            PropertyName.column: .changed(.ref(.local(ref))),
            PropertyName.ordinal: .changed(.string(ordinal.value)),
        ]
    }

    /// Gives the `ordinal` update of a priority move in the column where the task shows now (divergence.md K15).
    ///
    /// - Parameters:
    ///   - task: The local ref of the task.
    ///   - move: The move of the priority value of the input, or `nil` when the input has no priority value.
    /// - Returns: The update of the ordinal, or no update when the move keeps the place of the task.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the board has no live column.
    private func place(
        of task: LocalRef,
        by move: PriorityMove?
    ) throws(KanbanError) -> [String: FieldUpdate<PatchValue>] {
        guard let move, let node = graph.node(for: task)?.state as? TaskNode else {
            return [:]
        }
        let column = try graph.displayColumn(of: node)
        guard let ordinal = graph.ordinal(for: move, inColumn: column, excluding: task) else {
            return [:]
        }
        return [PropertyName.ordinal: .changed(.string(ordinal.value))]
    }

    /// Writes the task patch of a field, and checks the dependency rule (plan.md §3.3, rule 6).
    ///
    /// The patch writes the given scalars, the `add` of each new list, and the `remove` of each current edge that the
    /// new list does not have. When the field replaces `dependsOn`, the body loses the URL of each removed dependency.
    /// A new `#marker` in the body gets a tag patch first (plan.md §6.1).
    ///
    /// A cross-board target of the new `dependsOn` list or of the new body is always stored. When it cannot resolve,
    /// the field gives a warning for it (``DependencyWarnings``).
    ///
    /// - Parameters:
    ///   - change: The changes of the field.
    ///   - ref: The local ref of the task. A task that the graph does not have is a new task.
    ///   - key: The current key of the board. A dependency marker with this key names a task of the board.
    ///   - time: The time of the change.
    /// - Returns: The warnings of the cross-board targets that the field writes.
    /// - Throws: ``KanbanError/dependencyCycle(path:)`` when an edge or a marker makes a cycle.
    ///   ``KanbanError/invalidTagName(name:)``, ``KanbanError/reservedTagName``, ``KanbanError/virtualTagName(tag:)``,
    ///   or an ``EventError`` when a patch breaks a rule of the log.
    mutating func write(
        _ change: TaskChange,
        toTask ref: LocalRef,
        inBoard key: String,
        at time: DateTime
    ) throws -> [ResponseWarning] {
        let task = graph.node(for: ref)?.state as? TaskNode
        let oldBody = task?.fields.body ?? ""
        let edges = otherBoards.storedEdges(change.edges, inBoard: key)
        let removedTargets = try task.map { task in
            try removedDependencies(of: task, keeping: edges, inBoard: key)
        } ?? []
        let newBody = try removedTargets.reduce(change.body.newBody ?? oldBody) { body, target in
            try CallCancellation.checkPoint()
            return DependencyMarkers.removing(markersOf: target, from: body)
        }
        try addMarkerTags(in: newBody, after: oldBody, at: time)
        let patch = try PatchInput(
            changing: ref,
            updating: change.values,
            adding: edges,
            removing: try task.map { task in try removedEdges(of: task, keeping: edges) } ?? [:],
            body: newBody == oldBody ? .unchanged : .changed(newBody),
            from: oldBody
        )
        try apply(patch, at: time)
        if edges[PropertyName.dependsOn] != nil || newBody != oldBody {
            try checkNoCycle(throughTask: ref, inBoard: key)
        }
        return try DependencyWarnings.warnings(
            forDependsOn: edges[PropertyName.dependsOn],
            body: change.body.newBody,
            inBoard: key,
            reading: otherBoards
        )
    }

    /// Gives the current edges of a task that a new list does not have.
    ///
    /// - Parameters:
    ///   - task: The current task.
    ///   - edges: The new list of each edge property that the field changes.
    /// - Returns: The refs to remove, for each property of `edges`.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    private func removedEdges(
        of task: TaskNode,
        keeping edges: [String: [StoredRef]]
    ) throws(KanbanError) -> [String: [StoredRef]] {
        let current = [
            PropertyName.assignees: task.assignees,
            PropertyName.tags: task.tags,
            PropertyName.dependsOn: task.dependsOn,
        ]
        let removed = try edges.map { name, list throws(KanbanError) in
            let stored = current[name, default: []].compactMap(graph.storedRef(of:))
            let listed = Set(list)
            let gone = try stored.filter { ref throws(KanbanError) in
                try CallCancellation.checkPoint()
                return !listed.contains(ref)
            }
            return (name, gone)
        }
        return Dictionary(uniqueKeysWithValues: removed)
    }

    /// Gives the URIs of the current dependencies of a task, edges and markers, that a new `dependsOn` list does not
    /// have (plan.md §6.1, "Remove a dependency").
    ///
    /// - Parameters:
    ///   - task: The current task.
    ///   - edges: The new list of each edge property that the field changes.
    ///   - key: The current key of the board.
    /// - Returns: The URIs, or no URI when the field does not change `dependsOn`.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    private func removedDependencies(
        of task: TaskNode,
        keeping edges: [String: [StoredRef]],
        inBoard key: String
    ) throws(KanbanError) -> [NodeURI] {
        guard let kept = edges[PropertyName.dependsOn] else {
            return []
        }
        let keptTargets = Set(kept)
        return try graph.dependencies(of: task, inBoard: key)
            .compactMap(graph.storedRef(of:))
            .filter { target throws(KanbanError) in
                try CallCancellation.checkPoint()
                return !keptTargets.contains(target)
            }
            .map { target in target.uri(inBoard: key) }
    }

    /// Checks that no `dependsOn` cycle goes through a task (plan.md §3.3, rule 6). The check reads each board on the
    /// path of the walk: this board from the working graph, and each other board from ``otherBoards``. It records
    /// each other board that it read in ``readBoards``, so that the commit locks and checks it (plan.md §5.4).
    ///
    /// - Parameters:
    ///   - ref: The local ref of the task.
    ///   - key: The current key of the board.
    /// - Throws: ``KanbanError/dependencyCycle(path:)`` with each task on the cycle: the short id of a task of this
    ///   board, and the full URI of a task of a different board.
    mutating func checkNoCycle(throughTask ref: LocalRef, inBoard key: String) throws(KanbanError) {
        var walk = DependencyWalk(of: graph, inBoard: key, reading: otherBoards)
        let cycle = walk.cycle(throughTask: ref)
        record(readBoards: walk.readBoards)
        guard let cycle else {
            return
        }
        throw .dependencyCycle(path: walk.path(of: cycle))
    }
}

// MARK: - Tags

extension WorkingCopy {
    /// Gives the tags that a list of tag names names. An unknown tag gets a `set` patch, and a tombstoned tag gets a
    /// `delete: false` patch, so that each tag is live (plan.md §6.1).
    ///
    /// - Parameters:
    ///   - names: The tag names, stored local forms `tag/<id>`, or tag URIs.
    ///   - resolver: The resolver of the forgiving refs of the board, for a tag URI.
    ///   - time: The time of the change.
    /// - Returns: The stored refs of the tags. A name and a stored local form follow the rename redirect.
    /// - Throws: ``KanbanError/invalidTagName(name:)`` when a name has no key.
    ///   ``KanbanError/reservedTagName`` when an unknown tag would get the id ``Slug/reservedForBoard``.
    ///   ``KanbanError/virtualTagName(tag:)`` when an unknown tag would get the name of a virtual tag.
    ///   ``KanbanError/notFound(type:reference:)`` when a tag URI names no live tag.
    mutating func tagRefs(
        named names: [String],
        resolvingWith resolver: RefResolver,
        at time: DateTime
    ) throws -> [StoredRef] {
        try names.map { name in
            try CallCancellation.checkPoint()
            switch try resolver.tag(named: name, includingTombstones: false) {
            case .node(let ref):
                return .local(ref)
            case .stored(let ref):
                return .local(try ensureLiveTag(ref, setting: [:], at: time))
            case .name(let tagName):
                return .local(try addTag(tagName, at: time))
            }
        }
    }

    /// Makes sure that each new `#marker` of a body names a live tag (plan.md §6.1). A marker that the old body
    /// already had does not change. A marker that names a virtual tag by the tag rule makes no tag: it stays a filter
    /// word only (plan.md §6). A new tag of a marker gets the key of the marker as its name (``TagName/init(key:)``).
    ///
    /// - Parameters:
    ///   - newBody: The body after the change.
    ///   - oldBody: The body before the change.
    ///   - time: The time of the change.
    /// - Throws: ``KanbanError/reservedTagName`` when a new marker gives the id ``Slug/reservedForBoard`` and the
    ///   graph has no tag with its key. An ``EventError`` when a patch breaks a rule of the log.
    private mutating func addMarkerTags(in newBody: String, after oldBody: String, at time: DateTime) throws {
        let oldKeys = Set(TagMarkers.keys(in: oldBody))
        let newKeys = TagMarkers.keys(in: newBody).filter { key in !oldKeys.contains(key) }
        for key in newKeys where VirtualTag(named: key) == nil {
            try CallCancellation.checkPoint()
            _ = try addTag(TagName(key: key), at: time)
        }
    }

    /// Makes the tag of a name live with ``ensureLiveTag(_:setting:body:at:)``: the tag with the key of the name
    /// (``LocalRef/tag(forKey:)``). An unknown tag gets a `set` patch with the name.
    ///
    /// - Parameters:
    ///   - name: The tag name.
    ///   - time: The time of the change.
    /// - Returns: The local ref of the tag at the end of the rename chain.
    /// - Throws: ``KanbanError/reservedTagName`` when an unknown tag would get the id ``Slug/reservedForBoard``.
    ///   ``KanbanError/virtualTagName(tag:)`` when an unknown tag would get the name of a virtual tag. An
    ///   ``EventError`` when a patch breaks a rule of the log.
    private mutating func addTag(_ name: TagName, at time: DateTime) throws -> LocalRef {
        try ensureLiveTag(LocalRef.tag(forKey: name.key), setting: [PropertyName.name: .string(name.name)], at: time)
    }
}

// MARK: - Graph

extension Graph {
    /// Finds the column of a new task: the column that the input names, else the column with the minimum order
    /// (plan.md §6, "Default column on add").
    ///
    /// - Parameters:
    ///   - id: The column that the input names, or `nil` for the default column.
    ///   - resolver: The resolver of the forgiving refs of the board.
    /// - Returns: The local ref of the column.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the input names no live column, or when the board has
    ///   no live column.
    fileprivate func columnRef(for id: NodeID?, resolvingWith resolver: RefResolver) throws(KanbanError) -> LocalRef {
        if let id {
            return try resolver.nodeRef(for: id, ofType: .column)
        }
        return try columnRef(atSlot: ColumnOrder(of: self).first)
    }

    /// Checks the `ifVersion` of an `updateTask` field against the current version of the task (divergence.md §18).
    /// The check ignores the case and the spaces at the two ends of the given version. A text that is not a ULID is
    /// never the current version.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the task.
    ///   - expected: The version that the caller read, or `nil` for no check.
    ///   - id: The task ref as the caller wrote it, for the error.
    /// - Throws: ``KanbanError/staleWrite(task:givenVersion:currentVersion:)`` when the given version is not the
    ///   current version of the task.
    fileprivate func checkVersion(of ref: LocalRef, against expected: NodeID?, namedBy id: NodeID) throws(KanbanError) {
        guard let expected, let current = node(for: ref)?.state.fields.version else {
            return
        }
        let given = ULID(ulidString: expected.text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
        guard given != current else {
            return
        }
        throw .staleWrite(task: id.text, givenVersion: expected.text, currentVersion: current.ulidString)
    }

    /// Gives the local ref of the column in a slot of ``ColumnOrder``, for example its first or its terminal column.
    ///
    /// - Parameter slot: The slot of the column, or `nil` when the board has no live column.
    /// - Returns: The local ref of the column.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the slot is `nil` or holds no node.
    func columnRef(atSlot slot: Int?) throws(KanbanError) -> LocalRef {
        guard let slot, let column = node(at: slot) else {
            throw .notFound(type: .column, reference: "")
        }
        return column.ref
    }

    /// Gives the live tasks that show in a column, in the order of the column: ordinal, then ULID.
    ///
    /// - Parameters:
    ///   - column: The local ref of the column.
    ///   - task: The local ref of a task to leave out, for example the task that a move puts in the column, or `nil`
    ///     to keep each task.
    /// - Returns: The tasks.
    func tasks(inColumn column: LocalRef, excluding task: LocalRef? = nil) -> [TaskNode] {
        let order = ColumnOrder(of: self)
        let columnSlot = slot(for: column)
        return allSlots.filter(isLiveTask(at:))
            .compactMap { slot in node(at: slot, as: TaskNode.self) }
            .filter { shown in shown.ref != task && order.displaySlot(of: shown.column) == columnSlot }
            .sorted { lhs, rhs in (lhs.ordinal, lhs.id) < (rhs.ordinal, rhs.id) }
    }

    /// Gives the ordinal of a task that the call puts at the end of a column: after the last ordinal of the live tasks
    /// that show in the column, or the first ordinal for an empty column (plan.md §6, "Ordinals").
    ///
    /// - Parameters:
    ///   - column: The local ref of the column.
    ///   - task: The local ref of the task that the call moves, or `nil` for a new task. The column order does not
    ///     count this task.
    /// - Returns: The ordinal.
    func nextOrdinal(inColumn column: LocalRef, excluding task: LocalRef? = nil) -> Ordinal {
        tasks(inColumn: column, excluding: task).last.map { last in Ordinal(after: last.ordinal) } ?? .first
    }

    /// Gives the stored ref of an edge.
    ///
    /// - Parameter edge: The edge.
    /// - Returns: The local ref of the target in a slot, the ref of an unresolved edge, or `nil` when the slot holds
    ///   no node.
    func storedRef(of edge: EdgeTarget) -> StoredRef? {
        switch edge {
        case .slot(let slot): node(at: slot).map { node in .local(node.ref) }
        case .unresolved(let ref): ref
        }
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Gives the `id` input field of an `input` type that names one task. Each such `input` type gets the field
    /// from here, so that the field has one definition.
    ///
    /// - Returns: The field `id`, with the description of a task ref.
    static func makeTaskReferenceField<Named: TaskReferenceInput>() -> InputFieldComponent<Named, KanbanContext> {
        InputField("id", at: \Named.id).description(SchemaDescription.taskReference)
    }

    /// Gives the `priority` input field of `AddTaskInput` and `UpdateTaskInput`, so that the field has one definition.
    ///
    /// - Returns: The field `priority`, with the description of a priority value.
    static func makeTaskPriorityField<Holder: TaskPriorityInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("priority", at: \Holder.priority).description(SchemaDescription.taskPriority)
    }

    /// Adds the task mutations, `addTask` and `updateTask`, and their `input` types (plan.md §4.2).
    ///
    /// - Returns: This builder, for method chaining.
    func addTaskMutations() -> Self {
        add {
            Input(AddTaskInput.self) {
                InputField("title", at: \.title).description(SchemaDescription.taskTitle)
                Self.makeNewBodyField()
                InputField("column", at: \.column).description(SchemaDescription.newTaskColumn)
                InputField("ordinal", at: \.ordinal).description(SchemaDescription.newTaskOrdinal)
                InputField("assignees", at: \.assignees).description(SchemaDescription.newTaskAssignees)
                InputField("tags", at: \.tags).description(SchemaDescription.newTaskTags)
                InputField("dependsOn", at: \.dependsOn).description(SchemaDescription.addTaskDependsOn)
                Self.makeTargetBoardField()
                Self.makeTaskPriorityField()
            }
            .description(SchemaDescription.addTaskInput)
            Input(UpdateTaskInput.self) {
                Self.makeTaskReferenceField()
                InputField("title", at: \.title.value).description(SchemaDescription.changedTaskTitle)
                Self.makeChangedBodyField()
                InputField("assignees", at: \.assignees.value).description(SchemaDescription.changedTaskAssignees)
                InputField("addTags", at: \.addTags).description(SchemaDescription.updateTaskAddTags)
                InputField("removeTags", at: \.removeTags).description(SchemaDescription.updateTaskRemoveTags)
                InputField("dependsOn", at: \.dependsOn.value).description(SchemaDescription.updateTaskDependsOn)
                InputField("column", at: \.column).description(SchemaDescription.updateTaskColumn)
                Self.makeTaskPriorityField()
                InputField("ifVersion", at: \.ifVersion).description(SchemaDescription.updateTaskIfVersion)
            }
            .description(SchemaDescription.updateTaskInput)
        }
        .addMutation {
            Self.mutationField(MutationName.addTask, at: KanbanResolver.addTask, description: SchemaDescription.addTask)
            Self.mutationField(
                MutationName.updateTask,
                at: KanbanResolver.updateTask,
                description: SchemaDescription.updateTask
            )
        }
    }
}
