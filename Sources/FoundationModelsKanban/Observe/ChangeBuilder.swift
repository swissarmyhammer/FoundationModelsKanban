import Foundation
import GraphQL
import OrderedCollections
import ULID

// MARK: - Builder

/// Makes the ``Change`` of each transaction of a batch from the projection before and after the batch (plan.md §5.3
/// step 5, §6.7). A batch is the transactions of one ``LiveGraphChange`` of this board, for example one batch of a
/// file watcher after a git pull, or, for ``changesOfOtherBoards(ofBatch:)``, the transactions of all the boards that
/// changed in one ``ChangeRound``. ``change(of:markingUndone:)`` makes one transaction a batch of its own: each
/// transaction of `Board.history` is such a batch.
///
/// Each node has at most one update in the changes of a batch. A node that a transaction patched has its update in the
/// change of the last transaction of the batch that patched it, also when none of its field values changed, and those
/// updates come in the order of the first patch of each node in that transaction. For
/// ``changesOfOtherBoards(ofBatch:)`` the nodes that a transaction patched are instead the tasks of this board that
/// ``BoardView/tasks(assignedToActorsPatchedBy:)`` gives, in slot order. A patched node that the graph after the batch
/// does not have gets no update. Each other live node whose field values changed has its update in the change of the
/// last transaction of the batch, after the updates of the patched nodes, in slot order: for example a task that
/// becomes ready when the task that it depends on is done, a task whose tags change with a tag rename, and the board,
/// whose summary changes. The values are the values that a query shows before and after the batch
/// (``NodeObject/trackedFields``), not the raw patches, so each update of a batch compares the values before the first
/// transaction of the batch with the values after the last one.
struct ChangeBuilder: Sendable {
    /// The read view of the graph before the batch.
    private let before: BoardView

    /// The read view of the graph after the batch.
    private let after: BoardView

    /// Makes a builder for one batch.
    ///
    /// - Parameters:
    ///   - before: The read view of the graph just before the batch.
    ///   - after: The read view of the graph just after the batch.
    init(from before: BoardView, to after: BoardView) {
        self.before = before
        self.after = after
    }

    /// Makes the change of the events of one transaction, when the transaction is the whole batch.
    ///
    /// - Parameters:
    ///   - events: The events of the transaction, in the order of their ids. All of them have the same `txn`.
    ///   - isUndone: `true` when a later transaction that is not undone reverses this transaction (plan.md §6.5).
    /// - Returns: The change, or `nil` when there are no events.
    func change(of events: [Event], markingUndone isUndone: Bool) -> Change? {
        guard let first = events.first else {
            return nil
        }
        let transaction = BatchTransaction(
            txn: first.txn,
            events: events,
            boardKey: after.boardKey,
            isUndone: isUndone
        )
        return changes(ofBatch: [transaction]).first
    }

    /// Makes the changes of the transactions of a batch of this board.
    ///
    /// - Parameter batch: The transactions of the batch, in `txn` order.
    /// - Returns: One change for each transaction that has events, in the order of `batch`.
    func changes(ofBatch batch: [BatchTransaction]) -> [Change] {
        changes(ofBatch: batch) { transaction in OrderedSet(transaction.events.map(\.patch.node)) }
    }

    /// Makes the changes that the transactions of a batch of different boards make in this board (plan.md §6.7, updates
    /// across boards). None of the nodes that the transactions wrote is in a change, because they are not nodes of this
    /// board.
    ///
    /// A live task of this board with an assignee that is an actor of a different board (divergence.md Q21), which a
    /// transaction of the batch of that board patched, has its update in the change of the last transaction of the
    /// batch that patched one of its assignee actors, also when no field value of the task changed: for example a
    /// rename of the actor, which `NodeUpdate.node` then shows. Each other live node of this board whose field values
    /// changed has its update in the change of the last transaction of the batch: for example a task of a related
    /// board becomes done, and a task of this board that depends on it becomes ready.
    ///
    /// - Parameter batch: The transactions of the batch in the other boards, in `txn` order.
    /// - Returns: One change for each transaction that has events, in the order of `batch`.
    func changesOfOtherBoards(ofBatch batch: [BatchTransaction]) -> [Change] {
        changes(ofBatch: batch) { transaction in after.tasks(assignedToActorsPatchedBy: transaction) }
    }

    /// Makes the changes of the transactions of a batch.
    ///
    /// - Parameters:
    ///   - batch: The transactions of the batch, in `txn` order.
    ///   - patchedNodes: Gives the local refs of the nodes of this board that the patches of a transaction changed.
    /// - Returns: One change for each transaction that has events, in the order of `batch`.
    private func changes(
        ofBatch batch: [BatchTransaction],
        patching patchedNodes: (BatchTransaction) -> OrderedSet<LocalRef>
    ) -> [Change] {
        let patched = batch.map(patchedNodes)
        let lastPatchers = Self.lastPatchers(of: patched)
        let derived = derivedUpdates(besides: Set(lastPatchers.keys))
        return zip(batch.indices, batch).compactMap { index, transaction in
            change(
                of: transaction,
                patching: patched[index].filter { ref in lastPatchers[ref] == index },
                adding: index == batch.indices.last ? derived : []
            )
        }
    }

    /// Gives the last transaction that patched each node.
    ///
    /// - Parameter patched: The local refs of the nodes that the patches of each transaction changed, in the order
    ///   of the transactions.
    /// - Returns: The index of the last transaction that patched each node, by the local ref of the node.
    private static func lastPatchers(of patched: [OrderedSet<LocalRef>]) -> [LocalRef: Int] {
        let pairs = patched.enumerated().flatMap { index, refs in refs.map { ref in (ref, index) } }
        return Dictionary(pairs) { _, later in later }
    }

    /// Makes the update of each node whose field values changed and that no patch of the batch changed.
    ///
    /// - Parameter patched: The local refs of the nodes that a patch of the batch changed.
    /// - Returns: The updates, in slot order.
    private func derivedUpdates(besides patched: Set<LocalRef>) -> [NodeUpdate] {
        after.graph.allSlots.compactMap { slot in update(ofNodeAt: slot, besides: patched) }
    }

    /// Makes the change of one transaction.
    ///
    /// - Parameters:
    ///   - transaction: The transaction.
    ///   - patched: The local refs of the nodes of this board whose update goes to this change.
    ///   - derived: The updates of the nodes that no patch of the batch changed, or none.
    /// - Returns: The change, or `nil` when the transaction has no events.
    private func change(
        of transaction: BatchTransaction,
        patching patched: OrderedSet<LocalRef>,
        adding derived: [NodeUpdate]
    ) -> Change? {
        guard let first = transaction.events.first else {
            return nil
        }
        let patchedUpdates = patched.compactMap { ref in update(of: ref, keepingNoFieldChange: true) }
        return Change(
            txn: NodeID(text: first.txn.ulidString),
            at: first.at,
            actorRef: first.actor,
            ops: first.ops,
            boards: [transaction.boardKey] + (first.boards ?? []),
            undone: transaction.isUndone,
            undoes: first.undoes.map { txn in NodeID(text: txn.ulidString) },
            nodeUpdates: patchedUpdates + derived,
            logCursor: nil,
            purged: transaction.purged(inBoard: after.boardKey).map(after.id(of:))
        )
    }

    /// Makes the update of the node in a slot that no patch of the batch changed.
    ///
    /// - Parameters:
    ///   - slot: A slot of the graph after the batch.
    ///   - patched: The local refs of the nodes that a patch of the batch changed. Each one already has its update,
    ///     so one node never gets two updates.
    /// - Returns: The update, or `nil` when a patch changed the node, the node is a tombstone, the slot holds no
    ///   node, or no field value of the node changed.
    private func update(ofNodeAt slot: Int, besides patched: Set<LocalRef>) -> NodeUpdate? {
        guard let node = after.graph.node(at: slot), !patched.contains(node.ref), !node.state.fields.isDeleted else {
            return nil
        }
        return update(of: node.ref, keepingNoFieldChange: false)
    }

    /// Makes the update of one node: the change of each field value from before to after the batch.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the node.
    ///   - keepsEmpty: `true` to give an update also when no field value changed: a patch of the batch changed the
    ///     node.
    /// - Returns: The update, or `nil` when the graph after the batch does not have the node, or when no field value
    ///   changed and `keepsEmpty` is `false`.
    private func update(of ref: LocalRef, keepingNoFieldChange keepsEmpty: Bool) -> NodeUpdate? {
        guard let newFields = after.trackedFields(of: ref) else {
            return nil
        }
        let oldFields = before.trackedFields(of: ref)
        let fields = newFields.compactMap { name, value in FieldChange(named: name, from: oldFields?[name], to: value) }
        guard keepsEmpty || !fields.isEmpty else {
            return nil
        }
        return NodeUpdate(
            ref: ref,
            id: after.id(of: ref),
            type: NodeType(ref.nodeType),
            kind: kind(of: ref),
            fields: fields,
            boardKey: after.boardKey
        )
    }

    /// Tells how the batch changed a node (plan.md §6.7, Kind).
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: `CREATED` when the graph before the batch does not have the node, `TRASHED` when the node went to
    ///   the Trash, `RESTORED` when it came back from the Trash, else `UPDATED`.
    private func kind(of ref: LocalRef) -> UpdateKind {
        UpdateKind(from: before.graph.node(for: ref), to: after.graph.node(for: ref))
    }
}

/// One transaction of a batch: its events, the board of the events, and its undone state.
struct BatchTransaction: Sendable {
    /// The transaction ULID.
    let txn: ULID

    /// The events of the transaction, in the order of their ids. All of them have the same `txn`.
    let events: [Event]

    /// The current key of the board of the events. It is the first key of `Change.boards`.
    let boardKey: String

    /// `true` when a later transaction that is not undone reverses this transaction (plan.md §6.5).
    let isUndone: Bool

    /// Gives the nodes of one board that the transaction removed for good with `emptyTrash` (divergence.md §39).
    ///
    /// - Parameter key: The current key of the board of the change.
    /// - Returns: The local refs of the purged nodes, in the order of the `purged` record. A transaction of a different
    ///   board gives none: its nodes are not nodes of this board.
    func purged(inBoard key: String) -> [LocalRef] {
        key == boardKey ? events.flatMap(\.purgedRefs) : []
    }

    /// Groups the events of one board by transaction.
    ///
    /// - Parameters:
    ///   - events: The events, in the order of their ids.
    ///   - key: The current key of the board of the events.
    ///   - undone: The undone state of the transactions of the board.
    /// - Returns: One transaction for each `txn`, in `txn` order.
    static func grouping(
        _ events: [Event],
        inBoard key: String,
        markingUndoneBy undone: UndoneState
    ) -> [BatchTransaction] {
        events.groupedByTransaction().map { txn, events in
            BatchTransaction(txn: txn, events: events, boardKey: key, isUndone: undone.isUndone(txn: txn))
        }
    }
}

extension BoardView {
    /// Gives the values of the public fields of the node of a ref, live or tombstoned.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The values, or `nil` when the graph does not have the node.
    fileprivate func trackedFields(of ref: LocalRef) -> TrackedFields? {
        graph.slot(for: ref).flatMap(nodeObject(at:))?.trackedFields
    }

    /// Gives the full URI of the node in a slot as a JSON value.
    ///
    /// - Parameter slot: A slot of the graph, or `nil` for no node.
    /// - Returns: The URI text, or `null` when there is no slot or the slot holds no node.
    fileprivate func idValue(ofNodeAt slot: Int?) -> Map {
        Map(slot.flatMap(graph.node(at:)).map { node in id(of: node.ref).text })
    }

    /// Gives the live tasks of this board with an assignee that is an actor that a transaction of a different board
    /// patched (divergence.md Q21).
    ///
    /// - Parameter transaction: A transaction of a different board.
    /// - Returns: The local refs of the tasks, in slot order. No task when the transaction patched no actor.
    fileprivate func tasks(assignedToActorsPatchedBy transaction: BatchTransaction) -> OrderedSet<LocalRef> {
        let actors = Set(transaction.events.map(\.patch.node).filter { ref in ref.nodeType == .actor })
        guard !actors.isEmpty else {
            return []
        }
        let tasks = graph.allSlots.compactMap { slot in graph.node(at: slot, as: TaskNode.self) }
        let assigned = tasks.filter { task in
            !task.fields.isDeleted
                && task.assignees.contains { target in isActor(target, among: actors, ofBoard: transaction.boardKey) }
        }
        return OrderedSet(assigned.map(\.ref))
    }

    /// Tells if an assignee is one of some actors of a different board. The URI of the assignee holds the board key
    /// that the move stored, so the related boards resolve it to its board, as `Task.assignees` reads it.
    ///
    /// - Parameters:
    ///   - target: The target of an assignee edge.
    ///   - actors: The local refs of the actors in their own board.
    ///   - key: The current key of the board of the actors.
    /// - Returns: `true` when the target is a ref to a different board, and a loaded board with the key has the actor,
    ///   live or tombstoned.
    private func isActor(_ target: EdgeTarget, among actors: Set<LocalRef>, ofBoard key: String) -> Bool {
        guard case .unresolved(let ref) = target, let found = related.node(for: ref, as: ActorNode.self) else {
            return false
        }
        return found.board.key == key && actors.contains(found.state.ref)
    }
}

// MARK: - Field values

/// The value of one public field of a node, in the form that a field change compares (plan.md §6.7, Fields).
enum TrackedValue: Equatable, Sendable {
    /// A single value, for example a name, the id of a column, or `ready`. A field with no value has `null`.
    case single(Map)

    /// A list value, for example the ids of the tags or the virtual tags.
    case list([Map])

    /// The Markdown body. A field change gives only a diff for it.
    case body(String)

    /// The value of the field of a node that does not exist: `null`, an empty list, or an empty body.
    fileprivate var emptyValue: TrackedValue {
        switch self {
        case .single: .single(.null)
        case .list: .list([])
        case .body: .body("")
        }
    }

    /// Gives the list value of the ids of some nodes.
    ///
    /// - Parameter objects: The nodes, in the order of the field.
    /// - Returns: The full URI of each node.
    fileprivate static func ids(of objects: [some NodeObject]) -> TrackedValue {
        .list(objects.map { object in Map(object.id.text) })
    }
}

/// The values of the public fields of a node, by field name, in the order of the fields of the node type.
///
/// The fields `id` and `shortId` never change. `created` and `updated` are not in the values, because each patch
/// changes `updated`, and `Change.at` gives the time. A field with arguments and a list of child nodes (for example
/// `Board.columns` and `Task.comments`) are not in the values either: the child node has its own update.
typealias TrackedFields = OrderedDictionary<String, TrackedValue>

extension FieldChange {
    /// Makes the change of one field from its value before and after a transaction.
    ///
    /// - Parameters:
    ///   - name: The public field name.
    ///   - before: The value before the transaction, or `nil` when the node did not exist.
    ///   - after: The value after the transaction.
    /// - Returns: The change, or `nil` when the value did not change. A list with the same members in a different
    ///   order did not change.
    init?(named name: String, from before: TrackedValue?, to after: TrackedValue) {
        switch (before ?? after.emptyValue, after) {
        case (.single(let old), .single(let new)) where old != new:
            let (oldValue, newValue) = (old.nonNullValue, new.nonNullValue)
            self.init(name: name, before: oldValue, after: newValue, added: nil, removed: nil, diff: nil)
        case (.list(let old), .list(let new)):
            let added = new.filter { item in !old.contains(item) }
            let removed = old.filter { item in !new.contains(item) }
            guard !added.isEmpty || !removed.isEmpty else {
                return nil
            }
            self.init(name: name, before: nil, after: nil, added: added, removed: removed, diff: nil)
        case (.body(let old), .body(let new)) where old != new:
            let diff = UnifiedDiff(from: old, to: new).text
            self.init(name: name, before: nil, after: nil, added: nil, removed: nil, diff: diff)
        default:
            return nil
        }
    }
}

extension Map {
    /// The value, or `nil` for the JSON `null`.
    fileprivate var nonNullValue: Map? {
        isNull ? nil : self
    }
}

extension BoardSummary {
    /// The summary as the JSON object that `Board.summary` shows, with its keys in sorted order.
    fileprivate var jsonValue: Map {
        [
            "blocked": Map(blocked), "done": Map(done), "percent": Map(percent), "ready": Map(ready),
            "total": Map(total), "totalActors": Map(totalActors),
        ]
    }
}

extension TaskProgress {
    /// The progress as the JSON object that `Task.progress` shows, with its keys in sorted order.
    fileprivate var jsonValue: Map {
        ["completed": Map(completed), "fraction": Map(fraction), "percent": Map(percent), "total": Map(total)]
    }
}

// MARK: - Node objects

extension GraphNodeObject {
    /// Gives the values of the fields of the `Node` interface that a change compares, `body` and `trashedAt`, then the
    /// values of the fields of the node type.
    ///
    /// - Parameter fields: The values of the fields of the node type, in the order of the fields.
    /// - Returns: The values.
    fileprivate func nodeFields(adding fields: [(String, TrackedValue)]) -> TrackedFields {
        let interfaceFields: [(String, TrackedValue)] = [
            ("body", .body(body)),
            ("trashedAt", .single(Map(trashedAt?.rfc3339))),
        ]
        return TrackedFields(uniqueKeysWithValues: interfaceFields + fields)
    }

    /// Gives the values of the fields of the `Node` interface, then the value of `name`, then the values of the other
    /// fields of the node type.
    ///
    /// - Parameters:
    ///   - name: The name of the node.
    ///   - fields: The values of the other fields of the node type, in the order of the fields.
    /// - Returns: The values.
    fileprivate func nodeFields(named name: String, adding fields: [(String, TrackedValue)]) -> TrackedFields {
        nodeFields(adding: [("name", .single(Map(name)))] + fields)
    }
}

extension LabelObject {
    /// Gives the values of the public fields of an actor or a tag: the fields of the `Node` interface, `name`, and
    /// `color`.
    ///
    /// - Parameter colorValue: The value of the `color` field. The color type of an actor and of a tag is not the
    ///   same, so each type gives its color as a JSON value.
    /// - Returns: The values.
    fileprivate func labelFields(withColor colorValue: Map) -> TrackedFields {
        nodeFields(named: name, adding: [("color", .single(colorValue))])
    }
}

extension BoardObject {
    /// The values of the public fields of the board: `name`, `model`, and the derived `summary`.
    var trackedFields: TrackedFields {
        nodeFields(named: name, adding: [("model", .single(Map(model))), ("summary", .single(summary.jsonValue))])
    }
}

extension ColumnObject {
    /// The values of the public fields of the column: `name`, `order`, and the `trigger` and `next` of the
    /// frontmatter of the body (divergence.md §22). The derived counts `taskCount` and `readyCount` are not in the
    /// values: a change of a task gives the update of the task and of the board summary, and no update of each column
    /// that the task leaves or enters.
    var trackedFields: TrackedFields {
        let trigger = columnTrigger
        return nodeFields(named: name, adding: [
            ("order", .single(Map(order))),
            ("trigger", .single(Map(trigger.skill))),
            ("next", .single(Map(trigger.movesToNext))),
        ])
    }
}

extension ActorObject {
    /// The values of the public fields of the actor: `name`, `color`, and `avatar`.
    var trackedFields: TrackedFields {
        var fields = labelFields(withColor: Map(color))
        fields["avatar"] = .single(Map(avatar))
        return fields
    }
}

extension TagObject {
    /// The values of the public fields of the tag: `name` and `color`.
    var trackedFields: TrackedFields {
        labelFields(withColor: Map(color))
    }
}

extension TaskObject {
    /// The values of the public fields of the task: the stored fields, the read-time `tags` and `dependsOn`
    /// (plan.md §6.1), the URIs of the dependencies that cannot resolve (divergence.md Q2), and the derived fields
    /// (plan.md §5.3 step 4).
    var trackedFields: TrackedFields {
        nodeFields(adding: [
            ("title", .single(Map(title))),
            ("column", .single(view.idValue(ofNodeAt: view.readiness.column(ofTaskAt: slot)))),
            ("ordinal", .single(Map(ordinal))),
            ("assignees", .ids(of: assignees)),
            ("tags", .ids(of: tags)),
            ("dependsOn", .ids(of: dependsOn)),
            ("blockedBy", .ids(of: blockedBy)),
            ("unresolvedDependsOn", .list(unresolvedDependsOn.map { id in Map(id.text) })),
            ("ready", .single(Map(ready))),
            ("virtualTags", .list(virtualTags.map { tag in Map(tag) })),
            ("progress", .single(progress.jsonValue)),
            ("started", .single(Map(started?.rfc3339))),
            ("completed", .single(Map(completed?.rfc3339))),
        ])
    }

    /// The values of the stored fields of the task, as the log of the task sets them (divergence.md §23): `body`,
    /// `trashedAt`, `title`, and the full URI of each `assignees`, `tags`, and `dependsOn` edge. `Task.timeline`
    /// compares them for the states of a fold of the log, so no value reads a node that is not the task. The column is
    /// not in the values: a timeline entry of its own gives each column move.
    var storedFields: TrackedFields {
        nodeFields(adding: [
            ("title", .single(Map(title))),
            ("assignees", view.edgeIDs(of: state.assignees)),
            ("tags", view.edgeIDs(of: state.tags)),
            ("dependsOn", view.edgeIDs(of: state.dependsOn)),
        ])
    }
}

extension BoardView {
    /// Gives the list value of the full URI of the target of each of some stored edges.
    ///
    /// - Parameter edges: The edges, in the order of the field.
    /// - Returns: The URI text of each target, in the order of the edges.
    fileprivate func edgeIDs(of edges: [EdgeTarget]) -> TrackedValue {
        .list(edges.map { edge in Map(referenceText(of: edge)) })
    }
}

extension CommentObject {
    /// The values of the public fields of the comment: the `task` and the `author`.
    var trackedFields: TrackedFields {
        nodeFields(adding: [
            ("task", .single(view.idValue(ofNodeAt: state.task?.resolvedSlot))),
            ("author", .single(view.idValue(ofNodeAt: authorSlot))),
        ])
    }
}

extension Event {
    /// The local refs of the nodes that the `purged` record of this event names (divergence.md §39): the members that
    /// a board patch of `emptyTrash` adds. Each other event names none.
    var purgedRefs: [LocalRef] {
        (patch.add[PropertyName.purged] ?? []).compactMap { member in
            guard case .local(let ref) = member else {
                return nil
            }
            return ref
        }
    }
}
