import Foundation
import FoundationModelsExtras
import Graphiti
import ULID

/// One read view of the graph of the current board: the data that each resolver of one query reads (plan.md §4.1).
///
/// The view calculates the readiness and the board order of the tasks one time, so that one query can ask about many
/// tasks. Each `id` that the view gives is the full URI of a node, with the current key of the board (plan.md §3.2).
struct BoardView: Sendable {
    /// The readiness of the tasks. It holds the graph and the column order.
    let readiness: Readiness

    /// The current key of the board.
    let boardKey: String

    /// The directory, the search, and the events of the board, or `nil` for a view that only a graph rule, the
    /// history replay, or a test fixture reads.
    let source: BoardSource?

    /// Makes the read view of a graph.
    ///
    /// - Parameters:
    ///   - graph: The graph of the board.
    ///   - boardKey: The current key of the board.
    ///   - source: The directory, the search, and the events of the board. The default is `nil`.
    ///   - related: The related boards that the cross-board dependencies read (plan.md §6.6). The default reads no
    ///     related board.
    init(
        of graph: Graph,
        inBoard boardKey: String,
        from source: BoardSource? = nil,
        reading related: RelatedBoards = .unavailable
    ) {
        readiness = Readiness(of: graph, inBoard: boardKey, reading: related, cachedIn: source?.readiness)
        self.boardKey = boardKey
        self.source = source
    }

    /// The graph of the board.
    var graph: Graph {
        readiness.graph
    }

    /// The related boards that the cross-board dependencies read.
    var related: RelatedBoards {
        readiness.related
    }

    /// The resolver of the forgiving refs of the board.
    var resolver: RefResolver {
        RefResolver(graph: graph, boardKey: boardKey)
    }

    /// Gives the GraphQL `ID` of a node of the board.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The full URI of the node.
    func id(of ref: LocalRef) -> NodeID {
        NodeID(text: NodeURI(boardKey: boardKey, ref: ref).description)
    }
}

// MARK: - Objects

/// A GraphQL object that shows the state of one node of a ``BoardView``. It gives the fields of the `Node`
/// interface.
protocol GraphNodeObject: NodeObject {
    /// The state type of the node.
    associatedtype State: NodeState

    /// The read view of the graph.
    var view: BoardView { get }

    /// The state of the node.
    var state: State { get }
}

extension GraphNodeObject {
    /// The full URI of the node.
    var id: NodeID {
        view.id(of: state.ref)
    }

    /// The Markdown body of the node.
    var body: String {
        state.fields.body
    }

    /// The time of the first patch of the node.
    var created: DateTime {
        state.fields.created
    }

    /// The time of the last patch of the node.
    var updated: DateTime {
        state.fields.updated
    }

    /// The time when the node went to the Trash, only on a tombstone.
    var trashedAt: DateTime? {
        state.fields.trashed?.time
    }

    /// The trash id of the node: the ULID of the event that moved it to the Trash, only on a tombstone.
    var trashID: NodeID? {
        state.fields.trashed.map { trashed in NodeID(text: trashed.id.ulidString) }
    }

    /// The version of the node: the ULID of its last event, or `nil` for a node that no event wrote.
    var version: NodeID? {
        state.fields.version.map { version in NodeID(text: version.ulidString) }
    }
}

/// A GraphQL object of a node that has a slot in the graph: each node type other than the board.
protocol SlotNodeObject: GraphNodeObject {
    /// Makes the object of a node.
    ///
    /// - Parameters:
    ///   - view: The read view of the graph.
    ///   - slot: The slot of the node.
    ///   - state: The state of the node.
    init(view: BoardView, slot: Int, state: State)
}

/// The state of a node whose local id is a ULID: a task or a comment.
protocol ULIDNodeState: NodeState {
    /// The ULID of the node: its local id.
    var id: ULID { get }
}

extension TaskNode: ULIDNodeState {}

extension CommentNode: ULIDNodeState {}

extension GraphNodeObject where State: ULIDNodeState {
    /// The short id of the node: the last characters of its ULID, in lowercase (plan.md §3.2).
    var shortID: String {
        ShortID(of: state.id).value
    }
}

extension BoardView {
    /// Gives the object of the node in a slot, live or tombstoned.
    ///
    /// - Parameter slot: A slot of the graph.
    /// - Returns: The object, or `nil` when the slot holds no node of the type of the object.
    func object<Object: SlotNodeObject>(at slot: Int) -> Object? {
        graph.node(at: slot, as: Object.State.self).map { state in
            Object(view: self, slot: slot, state: state)
        }
    }

    /// Gives the objects of the live nodes in some slots. A list does not show a tombstone (plan.md §3.3, rule 3).
    ///
    /// - Parameter slots: Slots of the graph.
    /// - Returns: The objects, in the order of the slots. A slot that holds a tombstone, or no node of the type of the
    ///   objects, gives no object.
    func liveObjects<Object: SlotNodeObject>(at slots: some Sequence<Int>) -> [Object] {
        slots.compactMap { slot in object(at: slot) }.filter { (object: Object) in !object.state.fields.isDeleted }
    }

    /// Gives the object of a non-null edge field, live or tombstoned.
    ///
    /// - Parameters:
    ///   - slot: The slot of the target, or `nil` when the edge has no target in the graph.
    ///   - edge: The stored edge, for the error.
    ///   - type: The node type of the target, for the error.
    /// - Returns: The object of the target.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the graph has no node of the type for the edge.
    func requiredObject<Object: SlotNodeObject>(
        at slot: Int?,
        forEdge edge: EdgeTarget?,
        ofType type: PatchNodeType
    ) throws(KanbanError) -> Object {
        guard let slot, let object: Object = object(at: slot) else {
            throw .notFound(type: type, reference: referenceText(of: edge))
        }
        return object
    }

    /// The tasks of the board, live and tombstoned, in board order. A task list selects from them with a
    /// ``TaskSelection``, which leaves out the tombstones unless the filter names `trashed` (plan.md §3.3, rule 3).
    var allTasks: [TaskObject] {
        readiness.taskOrder.compactMap { slot in object(at: slot) }
    }

    /// The live tasks of the board in board order: each task that is not in the Trash. The search index has only
    /// these tasks, because the Trash is a list and not a search (`QUERY.md` of the registry).
    var liveTasks: [TaskObject] {
        allTasks.filter { task in !task.state.fields.isDeleted }
    }

    /// Finds the task that a forgiving ref names.
    ///
    /// - Parameters:
    ///   - reference: The ref as the caller wrote it: a full URI or a short form.
    ///   - includesTombstones: `true` when the ref can name a tombstoned task.
    /// - Returns: The task.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no task that the call accepts has the ref.
    ///   ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID.
    func task(
        for reference: String,
        includingTombstones includesTombstones: Bool = false
    ) throws(KanbanError) -> TaskObject {
        try object(for: reference, ofType: .task, includingTombstones: includesTombstones)
    }

    /// Finds the node of one type that a forgiving ref names, and gives an error when no node matches: the lookup of
    /// a mutation. A single-item query field uses ``matchingObject(for:ofType:)``, which gives `nil` in place of the
    /// error.
    ///
    /// - Parameters:
    ///   - reference: The ref as the caller wrote it: a full URI, the stored local form, or a short form, for example
    ///     the slug or the name of a column.
    ///   - type: The node type of the object.
    ///   - includesTombstones: `true` when the ref can name a tombstone.
    /// - Returns: The object of the node.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no node of the type that the call accepts has the ref.
    ///   ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID.
    func object<Object: SlotNodeObject>(
        for reference: String,
        ofType type: PatchNodeType,
        includingTombstones includesTombstones: Bool = false
    ) throws(KanbanError) -> Object {
        let storedRef = try resolver.storedRef(for: reference, ofType: type, includingTombstones: includesTombstones)
        guard
            case .local(let ref) = storedRef,
            let slot = graph.slot(for: ref),
            let object: Object = object(at: slot)
        else {
            throw .notFound(type: type, reference: reference)
        }
        return object
    }

    /// Finds the live node of one type that a forgiving ref names, for a single-item query field of the board. One
    /// item that does not exist is `null`, not an error (EXTRAS-9 rule 5). A mutation uses
    /// ``object(for:ofType:includingTombstones:)``, which gives the error.
    ///
    /// - Parameters:
    ///   - reference: The ref as the caller wrote it: a full URI, the stored local form, or a short form.
    ///   - type: The node type of the object.
    /// - Returns: The object of the node, or `nil` when no live node of the type has the ref.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID: the
    ///   ref names more than one item, so it is an error, not a missing item.
    func matchingObject<Object: SlotNodeObject>(
        for reference: String,
        ofType type: PatchNodeType
    ) throws(KanbanError) -> Object? {
        do {
            return try object(for: reference, ofType: type)
        } catch .notFound {
            return nil
        }
    }

    /// Finds the node of any type that a forgiving ref names, live or tombstoned: `node(id:)` (plan.md §3.3, rule 3).
    ///
    /// - Parameter reference: The ref as the caller wrote it: a full URI or a short form.
    /// - Returns: The object of the node, or `nil` when no node of this board has the ref.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID.
    func node(for reference: String) throws(KanbanError) -> (any NodeObject)? {
        try resolver.anyLocalRef(for: reference)
            .flatMap { ref in graph.slot(for: ref) }
            .flatMap { slot in nodeObject(at: slot) }
    }

    /// Gives the object of the node in a slot as a value of the `Node` interface, live or tombstoned.
    ///
    /// - Parameter slot: A slot of the graph.
    /// - Returns: The object of the type of the node, or `nil` when the slot holds no node.
    func nodeObject(at slot: Int) -> (any NodeObject)? {
        switch graph.node(at: slot) {
        case .board(let board)?: BoardObject(view: self, state: board)
        case .column(let column)?: ColumnObject(view: self, slot: slot, state: column)
        case .actor(let actor)?: ActorObject(view: self, slot: slot, state: actor)
        case .tag(let tag)?: TagObject(view: self, slot: slot, state: tag)
        case .task(let task)?: TaskObject(view: self, slot: slot, state: task)
        case .comment(let comment)?: CommentObject(view: self, slot: slot, state: comment)
        case nil: nil
        }
    }

    /// Gives the text of a stored edge for an error message: the full URI of its target.
    ///
    /// - Parameter edge: The stored edge, or `nil` when no patch set the edge.
    /// - Returns: The full URI of the target, or the empty text when there is no edge.
    func referenceText(of edge: EdgeTarget?) -> String {
        switch edge {
        case .slot(let slot)?:
            graph.node(at: slot).map { node in id(of: node.ref).text } ?? ""
        case .unresolved(let ref)?:
            ref.uri(inBoard: boardKey).description
        case nil:
            ""
        }
    }
}

extension BoardView {
    /// Gives the actor of the envelope of an event: the actor of a `Change` or of a timeline entry. A tombstoned actor
    /// resolves to the tombstone, with `trashedAt` set (plan.md §5.3, step 5).
    ///
    /// - Parameter ref: The local ref of the actor, local to this board.
    /// - Returns: The actor, live or tombstoned.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` for the actor when the board does not have the actor.
    func envelopeActor(for ref: LocalRef) throws(KanbanError) -> ActorObject {
        guard let state = graph.actor(for: ref), let slot = graph.slot(for: ref) else {
            throw .notFound(type: .actor, reference: id(of: ref).text)
        }
        return ActorObject(view: self, slot: slot, state: state)
    }
}

extension Graph {
    /// The state of the board node, or `nil` when the graph has no board node.
    var boardNode: BoardNode? {
        slot(for: .board).flatMap { slot in node(at: slot, as: BoardNode.self) }
    }
}

// MARK: - Board

extension BoardObject {
    /// Makes the object of the board of a read view.
    ///
    /// - Parameter view: The read view of the graph.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the graph has no board node.
    init(in view: BoardView) throws(KanbanError) {
        guard let state = view.graph.boardNode else {
            throw .notFound(type: .board, reference: view.boardKey)
        }
        self.init(view: view, state: state)
    }

    /// The current key of the board.
    var key: String {
        view.boardKey
    }

    /// The name of the board.
    var name: String {
        state.name
    }

    /// The model of the board, or `nil` when no patch set it (divergence.md Q19).
    var model: String? {
        state.model
    }

    /// The counts of the live tasks.
    var summary: BoardSummary {
        view.readiness.summary
    }

    /// The root directory of the repo of the board (plan.md §6.6), or `nil` for a board in memory only.
    var path: String? {
        view.source?.directory.path
    }

    /// Resolves `Board.task`: one live task by a full URI or a short form (EXTRAS-9 rule 5).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The ref of the task.
    /// - Returns: The task, or `nil` with no error when no live task has the ref.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID. The
    ///   field is then `null`, with one item in `errors`, and the other fields of the board keep their data.
    func task(context _: KanbanContext, arguments: NodeArguments) throws(KanbanError) -> TaskObject? {
        try view.matchingObject(for: arguments.id.text, ofType: .task)
    }

    /// Resolves `Board.column`: one live column by its slug, its name, the stored local form, or its full URI
    /// (EXTRAS-9 rule 5).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The ref of the column.
    /// - Returns: The column, or `nil` with no error when no live column has the ref.
    /// - Throws: An error of the resolve that is not a missing column. The field is then `null`, with one item in
    ///   `errors`, and the other fields of the board keep their data.
    func column(context _: KanbanContext, arguments: NodeArguments) throws(KanbanError) -> ColumnObject? {
        try view.matchingObject(for: arguments.id.text, ofType: .column)
    }

    /// Resolves `Board.actor`: one live actor by its slug, its name, the stored local form, or its full URI
    /// (EXTRAS-9 rule 5).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The ref of the actor.
    /// - Returns: The actor, or `nil` with no error when no live actor has the ref.
    /// - Throws: An error of the resolve that is not a missing actor. The field is then `null`, with one item in
    ///   `errors`, and the other fields of the board keep their data.
    func actor(context _: KanbanContext, arguments: NodeArguments) throws(KanbanError) -> ActorObject? {
        try view.matchingObject(for: arguments.id.text, ofType: .actor)
    }

    /// Resolves `Board.tag`: one live tag by its slug, its name, the stored local form, or its full URI (EXTRAS-9
    /// rule 5).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The ref of the tag.
    /// - Returns: The tag, or `nil` with no error when no live tag has the ref.
    /// - Throws: An error of the resolve that is not a missing tag. The field is then `null`, with one item in
    ///   `errors`, and the other fields of the board keep their data.
    func tag(context _: KanbanContext, arguments: NodeArguments) throws(KanbanError) -> TagObject? {
        try view.matchingObject(for: arguments.id.text, ofType: .tag)
    }

    /// Resolves `Board.nextTask` (plan.md §6): the first task in board order that has the virtual tag `READY` and
    /// matches the filter. `READY` is live, not done, and ready, so a filter with `is:trashed` or `#DONE` gives
    /// no task in the Trash and no done task.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The filter.
    /// - Returns: The next task, or `nil` when no task is next.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a filter that is not blank does not parse. A blank
    ///   filter is no filter.
    func nextTask(context _: KanbanContext, arguments: FilterArguments) throws(KanbanError) -> TaskObject? {
        let isReady: (TaskObject) -> Bool = { task in view.readiness.hasVirtualTag(.ready, taskAt: task.slot) }
        return try TaskSelection(filtering: arguments.filter).tasks(in: view, where: isReady).first
    }

    /// Resolves `Board.searchTasks` (plan.md §6.4): one page of the tasks that the query selects and ranks. The filter
    /// only tests each task, also with its plain words, and it does not rank (``TaskSearch/page(for:filteredBy:in:first:after:)``).
    ///
    /// The GraphQL field is nullable: an error gives `null` for the field and one item in `errors`, and the other
    /// fields of the board keep their data.
    ///
    /// - Parameters:
    ///   - context: The context of the call. It holds the search of the current board, for a view with no source.
    ///   - arguments: The query, the filter, the page size, and the cursor.
    /// - Returns: The page. The value is never `nil`. The optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when the query is empty, when the query or a filter that
    ///   is not blank does not parse, or when one of them asks for the Trash. A blank filter is no filter.
    ///   ``KanbanError/page(_:)`` when `first` is less than 1, or when the cursor is not of this query and this board.
    func searchTasks(context: KanbanContext, arguments: SearchTasksArguments) async throws -> SearchRowPage<TaskHit>? {
        let text = try BoardQuery(parsing: arguments.query)
        let filter = try BoardQuery.filter(arguments.filter)
        // The cursor of a search is the cursor of the registry, so the request reads only the size.
        let first: Int
        do {
            first = try PageRequest(size: arguments.first, cursor: nil).size
        } catch {
            throw KanbanError.page(error)
        }
        return try await (view.source?.search ?? context.search).page(
            for: text,
            filteredBy: filter,
            in: view,
            first: first,
            after: arguments.after
        )
    }

    /// Resolves `Board.tasks`: one page of the tasks that the filter selects, in board order (plan.md §3.3 rule 3,
    /// §6.3). With no filter, the list has each live task, done or not. The list has a tombstone only when the filter
    /// names `trashed`.
    ///
    /// The GraphQL field is nullable: an error gives `null` for the field and one item in `errors`, and the other
    /// fields of the board keep their data.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The filter, the page size, and the cursor before the page.
    /// - Returns: The page (``Page/init(of:within:heldBy:filter:first:after:)``). The value is never `nil`. The
    ///   optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a filter that is not blank does not parse. A blank
    ///   filter is no filter.
    ///   ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func tasks(context _: KanbanContext, arguments: TasksArguments) throws -> Page<TaskObject>? {
        try Page(of: view, filter: arguments.filter, first: arguments.first, after: arguments.after)
    }
}

// MARK: - Column, actor, and tag

/// A GraphQL object of a node that lists the tasks that it holds in a `tasks(filter:)` field: a column, an actor, or
/// a tag.
protocol TaskHolderObject: GraphNodeObject {}

extension TaskHolderObject {
    /// The query of the tasks that refer to the node, for example `column:kanban://<board-key>/column/doing`.
    private var scope: BoardQuery {
        BoardQuery(referringTo: NodeURI(boardKey: view.boardKey, ref: state.ref))
    }

    /// Resolves the `tasks` field: one page of the tasks that the node holds and that match the filter, in board order.
    ///
    /// The list is the same as `Board.tasks` with the filter `<scope> && (<filter>)`, where the scope is the cross
    /// reference to the node. Thus the defaults are the same: with no filter, the node lists each live task that it
    /// holds, done or not, and a task in the Trash only when the filter names `trashed`.
    ///
    /// The GraphQL field is nullable: an error gives `null` for the field and one item in `errors`, and the other
    /// fields keep their data.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The filter, the page size, and the cursor before the page.
    /// - Returns: One page of the tasks. The value is never `nil`. The optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a filter that is not blank does not parse. A blank
    ///   filter is no filter.
    ///   ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func tasks(context _: KanbanContext, arguments: TasksArguments) throws -> Page<TaskObject>? {
        try Page(
            of: view,
            within: scope,
            heldBy: id.text,
            filter: arguments.filter,
            first: arguments.first,
            after: arguments.after
        )
    }

    /// Gives the tasks that the node holds and that match a filter, in board order: the list of the `tasks` field.
    ///
    /// - Parameter text: The filter, or `nil` for no filter.
    /// - Returns: The tasks.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a filter that is not blank does not parse. A blank
    ///   filter is no filter.
    func tasks(filteredBy text: String?) throws(KanbanError) -> [TaskObject] {
        try TaskSelection(filtering: text, within: scope).tasks(in: view)
    }
}

extension ColumnObject: TaskHolderObject {
    /// The name of the column.
    var name: String {
        state.name
    }

    /// The sort key of the column on the board.
    var order: Int {
        state.order
    }

    /// The trigger of the column, from the frontmatter of its body (divergence.md §22).
    var columnTrigger: ColumnTrigger {
        ColumnTrigger(body: body)
    }

    /// The skill that runs when a task enters the column, or `nil` for no trigger (divergence.md §22).
    var trigger: String? {
        columnTrigger.skill
    }

    /// `true` when a task moves to the next column when the skill of the trigger ends (divergence.md §22).
    var next: Bool {
        columnTrigger.movesToNext
    }

    /// Resolves `Column.taskCount`: the number of live tasks that show in the column (divergence.md Q19). Rust calls
    /// it `task_count`. The count reads each task of the board, and a board with many columns reads them for each
    /// column, so the start of the field is a cancellation point (``Schema/cancellableField(_:)``).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no argument.
    /// - Returns: The number of tasks.
    func taskCount(context _: KanbanContext, arguments _: NoArguments) -> Int {
        view.readiness.taskCount(inColumnAt: slot)
    }

    /// Resolves `Column.readyCount`: the number of live tasks in the column that no dependency blocks (divergence.md
    /// Q19). Rust calls it `ready_count`. A done task with no blocking dependency counts. The start of the field is a
    /// cancellation point, as for ``taskCount(context:arguments:)``.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no argument.
    /// - Returns: The number of tasks.
    func readyCount(context _: KanbanContext, arguments _: NoArguments) -> Int {
        view.readiness.readyCount(inColumnAt: slot)
    }
}

extension ActorObject {
    /// The name of the actor.
    var name: String {
        state.name
    }

    /// The color of the actor, or `nil` when the actor has no color.
    var color: String? {
        state.color
    }

    /// The avatar of the actor, for example a URL or an emoji, or `nil` when the actor has no avatar (divergence.md
    /// Q19).
    var avatar: String? {
        state.avatar
    }

    /// The ids of the person that the actor records, in sort order (``ActorNode/aliases``).
    var aliases: [String] {
        state.aliases
    }
}

extension TagObject {
    /// The name of the tag.
    var name: String {
        state.name
    }

    /// The color of the tag: the color that a patch set, else the auto color of the slug.
    var color: String {
        state.resolvedColor
    }
}

// MARK: - Task

extension TaskObject {
    /// The title of the task.
    var title: String {
        state.title
    }

    /// The position of the task in its column, as text.
    var ordinal: String {
        state.ordinal.description
    }

    /// The live actors of the task. An assignee that is the full URI of an actor of a different board, as a move or a
    /// copy to a different board stores it (divergence.md Q21), is in the list when a loaded board has the actor. An
    /// actor that no loaded board has, for example of a related board that cannot be read, is not in the list.
    var assignees: [ActorObject] {
        state.assignees.compactMap { target in liveObject(at: target) }
    }

    /// The live tags of the task: the edges and the markers (plan.md §6.1), sorted by slug.
    var tags: [TagObject] {
        view.liveObjects(at: view.graph.tagSlots(of: state))
    }

    /// The tasks that the task depends on: the edges and the markers (plan.md §6.1), also a task in the Trash, with
    /// `trashedAt` set (design E of the Trash, divergence.md §39). A task of a related board is in the list when a
    /// loaded board has it (plan.md §6.6). A target that no loaded board has, for example a purged task, is not in the
    /// list.
    var dependsOn: [TaskObject] {
        view.readiness.listedDependencies(ofTaskAt: slot).compactMap { target in object(at: target) }
    }

    /// The live tasks that block the task, also the tasks of related boards.
    var blockedBy: [TaskObject] {
        view.readiness.blockers(ofTaskAt: slot).compactMap { target in liveObject(at: target) }
    }

    /// The full URI of each dependency that no loaded board has as a task (divergence.md Q2): for example a URI with
    /// a typo, a task of a repo that the scan cannot find, or a task of a related board that cannot be read. Each one
    /// blocks the task, and ``blockedBy`` does not list it. A task that `emptyTrash` removed for good is in the list,
    /// and it does not block the task (divergence.md §39). A dependency on a task in the Trash is not in the list.
    var unresolvedDependsOn: [NodeID] {
        view.readiness.unresolvedDependencies(ofTaskAt: slot).map { ref in
            NodeID(text: ref.uri(inBoard: view.boardKey).description)
        }
    }

    /// Gives the live node at the target of an edge: a task of a dependency, or an actor of an assignee.
    ///
    /// - Parameter target: The target: a slot of this board, or a ref to a node of a related board.
    /// - Returns: The node, with the read view of its own board, or `nil` when the target is a tombstone or no loaded
    ///   board has it.
    private func liveObject<Object: SlotNodeObject>(at target: EdgeTarget) -> Object? {
        object(at: target).flatMap { (object: Object) in object.state.fields.isDeleted ? nil : object }
    }

    /// Gives the node at the target of an edge, live or in the Trash.
    ///
    /// - Parameter target: The target: a slot of this board, or a ref to a node of a related board.
    /// - Returns: The node, with the read view of its own board, or `nil` when no loaded board has it.
    private func object<Object: SlotNodeObject>(at target: EdgeTarget) -> Object? {
        switch target {
        case .slot(let targetSlot):
            return view.object(at: targetSlot)
        case .unresolved(let ref):
            return view.related.node(for: ref, as: Object.State.self).map { found in
                Object(view: found.board.view(reading: view.related), slot: found.slot, state: found.state)
            }
        }
    }

    /// `true` when no dependency blocks the task.
    var ready: Bool {
        view.readiness.isReady(taskAt: slot)
    }

    /// The virtual tags of the task, for example `READY`.
    var virtualTags: [String] {
        view.readiness.virtualTags(ofTaskAt: slot).map(\.rawValue)
    }

    /// The counts of the checklist of the body.
    var progress: TaskProgress {
        TaskProgress(of: state.fields.body)
    }

    /// The live comments of the task, in the order of their ULIDs.
    var comments: [CommentObject] {
        view.liveObjects(at: view.graph.comments(ofTaskAt: slot))
    }

    /// Resolves `Task.comments` (``comments``). The search for the comments reads each node of the board, so the start
    /// of the field is a cancellation point (``Schema/cancellableField(_:)``): a page of many tasks reads the board
    /// for each task.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no argument.
    /// - Returns: The comments.
    func listedComments(context _: KanbanContext, arguments _: NoArguments) -> [CommentObject] {
        comments
    }

    /// The time when the task left the first column.
    var started: DateTime? {
        view.readiness.started(ofTaskAt: slot)
    }

    /// The time when the task became done.
    var completed: DateTime? {
        view.readiness.completed(ofTaskAt: slot)
    }

    /// Resolves `Task.column`: the column where the task shows.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no arguments.
    /// - Returns: The column.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the board has no live column.
    func column(context _: KanbanContext, arguments _: NoArguments) throws(KanbanError) -> ColumnObject {
        try view.requiredObject(at: view.readiness.column(ofTaskAt: slot), forEdge: state.column, ofType: .column)
    }
}

// MARK: - Comment

extension CommentObject {
    /// Resolves `Comment.task`: the task of the comment, live or tombstoned.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no arguments.
    /// - Returns: The task.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the graph does not have the task.
    func task(context _: KanbanContext, arguments _: NoArguments) throws(KanbanError) -> TaskObject {
        try view.requiredObject(at: state.task?.resolvedSlot, forEdge: state.task, ofType: .task)
    }

    /// Resolves `Comment.author`: the actor that wrote the comment. A tombstoned actor is the author too
    /// (``Graph/author(ofCommentAt:)``).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The field has no arguments.
    /// - Returns: The actor.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the graph does not have the actor.
    func author(context _: KanbanContext, arguments _: NoArguments) throws(KanbanError) -> ActorObject {
        try view.requiredObject(at: authorSlot, forEdge: state.author, ofType: .actor)
    }

    /// The slot of the author of the comment, live or tombstoned (``Graph/author(ofCommentAt:)``), or `nil` when the
    /// graph does not have the actor.
    var authorSlot: Int? {
        view.graph.author(ofCommentAt: slot).flatMap { actor in view.graph.slot(for: actor.ref) }
    }
}
