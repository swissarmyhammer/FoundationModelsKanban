import Foundation
import FoundationModelsExtras
import Logging
import OrderedCollections
import ULID

/// The log of one node, read and folded (plan.md §5.3 steps 1 to 3).
///
/// Each patch changes exactly one node, and each node has its own log file (plan.md §5.2). Thus, the state of a node
/// depends only on the lines of its own file. The fold sorts the events by event id, so the order of the lines in the
/// file is not important: a `union` merge can put the lines in any order, and the result is the same.
///
/// Replay never refuses a log (plan.md §3.3, rule 7). A value of a patch that does not decode is skipped alone, and
/// the other values of its line apply. A line whose envelope does not decode, a line whose patch changes a different
/// node, an `edit` whose diff does not parse, and a property value of the wrong kind are skipped. Each skip is
/// recorded with swift-log.
struct NodeLog: Hashable, Sendable {
    /// The events of the log, in the order of their event ids. The loader merges these lists into the global event
    /// list (plan.md §5.3, global order).
    let events: [Event]

    /// The state of the node, or `nil` when the log has no event of the node. A node exists after its first patch
    /// (plan.md §5.1).
    let node: Node?

    /// Folds the events that the lines of the log file of one node hold into the state of the node. The read of the
    /// file (``EventLog/readLog(of:)``) decodes the lines, and skips each line whose envelope does not decode.
    ///
    /// An event whose patch changes a different node is skipped. When two lines hold the same event, the fold applies
    /// it one time.
    ///
    /// - Parameters:
    ///   - lines: The events of the lines of the file, in any order.
    ///   - ref: The local ref of the node of the file.
    init(replaying lines: some Sequence<Event>, for ref: LocalRef) {
        let parsed = lines.compactMap { event in ParsedLine(holding: event, for: ref) }
        events = Self.uniqueEvents(of: parsed.sorted(by: ParsedLine.precedes))
        node = NodeFold(folding: events, for: ref)?.node
    }

    /// Folds the decoded events of one node into the state of the node. The working copy of a call uses it to fold a
    /// node again after a new patch (plan.md §5.4 step 4).
    ///
    /// - Parameters:
    ///   - events: The events of the node, in any order. Each event must change the node, and each event id must be
    ///     different.
    ///   - ref: The local ref of the node.
    init(folding events: [Event], for ref: LocalRef) {
        self.events = events.sorted { lhs, rhs in lhs.id < rhs.id }
        node = NodeFold(folding: self.events, for: ref)?.node
    }

    /// Gives the events of the sorted lines, with each repeated event removed.
    ///
    /// - Parameter lines: The parsed lines, in replay order.
    /// - Returns: The events, in replay order, each one time.
    private static func uniqueEvents(of lines: [ParsedLine]) -> [Event] {
        let events = OrderedSet(lines.map(\.event))
        if events.count < lines.count {
            Log.kanban.debug("A node log holds a repeated event; replay applies it one time")
        }
        return events.elements
    }
}

/// The stored state of one node after some of its events: the properties, the body, and the tombstone state. `undo`
/// compares the state just before a transaction with the state just after it to make the inverse patches (plan.md
/// §6.5).
struct NodeSnapshot: Sendable {
    /// The properties after the `set`, `unset`, `add`, and `remove` parts of the events.
    let properties: PropertyBag

    /// The body after the `edit` parts of the events.
    let body: String

    /// `true` when the node is a tombstone after the events.
    let isDeleted: Bool

    /// Folds some events of one node.
    ///
    /// - Parameters:
    ///   - events: The events of the node, in any order. Each event must change the node.
    ///   - ref: The local ref of the node.
    /// - Returns: The state, or `nil` when there is no event: the node does not exist yet.
    init?(folding events: [Event], for ref: LocalRef) {
        guard let fold = NodeFold(folding: events.sorted { lhs, rhs in lhs.id < rhs.id }, for: ref) else {
            return nil
        }
        properties = fold.properties
        body = fold.body
        isDeleted = fold.trashed != nil
    }
}

extension Graph {
    /// Folds the events of one node again, and puts the new state of the node in its slot. The working copy of a call
    /// (plan.md §5.4 step 4) and the replay of `history` (plan.md §6.5) use it.
    ///
    /// - Parameters:
    ///   - events: All events of the node, in any order. Each event must change the node, and each event id must be
    ///     different.
    ///   - ref: The local ref of the node.
    /// - Returns: The events of the node, in the order of their ids.
    mutating func update(folding events: [Event], for ref: LocalRef) -> [Event] {
        let log = NodeLog(folding: events, for: ref)
        if let node = log.node {
            update(with: node)
        }
        return log.events
    }
}

// MARK: - Transaction steps

/// The state of one node just before and just after one transaction that changed it (divergence.md §23).
/// `Task.timeline` compares the two states of each step of a task and of each of its comments.
struct TransactionStep: Sendable {
    /// The events of the transaction on the node, in the order of their ids. The first event gives the transaction,
    /// the time, and the actor of the step.
    let events: [Event]

    /// The node just before the transaction, or `nil` when the node did not exist yet.
    let before: Node?

    /// The node just after the transaction.
    let after: Node?

    /// Folds the events of one node one transaction at a time, in the order of the transaction ULIDs: the time order
    /// of the calls. The fold reads only these events, and it folds each event one time when the transactions come in
    /// the order of their event ids. A transaction whose events come before an event that the fold already applied,
    /// for example after a union merge of two branches, folds the events so far again in the order of their ids, the
    /// same as replay.
    ///
    /// - Parameters:
    ///   - events: The events of the node, in any order.
    ///   - ref: The local ref of the node.
    /// - Returns: One step for each transaction of the events, in the order of the transaction ULIDs.
    static func steps(folding events: [Event], for ref: LocalRef) -> [TransactionStep] {
        var fold = TransactionFold(ref: ref)
        return events.groupedByTransaction().map { _, transactionEvents in
            let before = fold.node
            let applied = fold.apply(transactionEvents)
            return TransactionStep(events: applied, before: before, after: fold.node)
        }
    }
}

/// The fold of one node while ``TransactionStep/steps(folding:for:)`` applies its transactions.
private struct TransactionFold {
    /// The local ref of the node.
    let ref: LocalRef

    /// The events that the fold applied, in the order of their ids.
    private var folded: [Event] = []

    /// The folded state, or `nil` before the first event.
    private var state: NodeFold?

    /// Makes the empty fold of a node.
    ///
    /// - Parameter ref: The local ref of the node.
    init(ref: LocalRef) {
        self.ref = ref
    }

    /// The node after the events so far, or `nil` before the first event.
    var node: Node? {
        state?.node
    }

    /// Applies the events of one transaction. When each new event comes after each applied event, the fold applies
    /// only the new events. Else it folds all events so far again in the order of their ids.
    ///
    /// - Parameter events: The events of the transaction, in any order.
    /// - Returns: The events of the transaction, in the order of their ids.
    mutating func apply(_ events: [Event]) -> [Event] {
        let added = events.sorted { lhs, rhs in lhs.id < rhs.id }
        guard state != nil, let last = folded.last, let first = added.first, last.id < first.id else {
            folded = (folded + added).sorted { lhs, rhs in lhs.id < rhs.id }
            state = NodeFold(folding: folded, for: ref)
            return added
        }
        for event in added {
            state?.update(with: event)
        }
        folded += added
        return added
    }
}

// MARK: - Parse

/// One line of a node log that holds an event of the node.
private struct ParsedLine {
    /// The event of the line.
    let event: Event

    /// The canonical text of the event (``Event/encodedLine()``). It breaks a tie between two different lines with the
    /// same event id, so that the replay order does not depend on the order of the lines in the file.
    let text: String

    /// Tells if one line comes before a different line in replay order: by event id, then by text.
    ///
    /// - Parameters:
    ///   - lhs: A line.
    ///   - rhs: A different line.
    /// - Returns: `true` when `lhs` comes first.
    static func precedes(_ lhs: Self, _ rhs: Self) -> Bool {
        (lhs.event.id, lhs.text) < (rhs.event.id, rhs.text)
    }

    /// Takes the event of one line of the log of a node.
    ///
    /// - Parameters:
    ///   - event: The event that the line holds.
    ///   - ref: The local ref of the node of the log.
    /// - Returns: The line, or `nil` when the event changes a different node, or has no canonical text. Each skip is
    ///   recorded with swift-log.
    init?(holding event: Event, for ref: LocalRef) {
        guard event.patch.node == ref else {
            Log.kanban.warning(
                "Replay skips a log line that changes a different node",
                metadata: ["node": "\(ref)", "lineNode": "\(event.patch.node)", "event": "\(event.id)"]
            )
            return nil
        }
        do {
            text = try event.encodedLine()
        } catch {
            Log.kanban.warning(
                "Replay skips a log line whose event has no canonical text",
                metadata: ["node": "\(ref)", "event": "\(event.id)", "error": "\(error)"]
            )
            return nil
        }
        self.event = event
    }
}

// MARK: - Fold

/// The state of one node while replay applies its patches in event order (plan.md §5.3 steps 2 and 3).
private struct NodeFold {
    /// The local ref of the node.
    let ref: LocalRef

    /// The time of the first patch.
    let created: DateTime

    /// The time of the last patch so far.
    var updated: DateTime

    /// The id of the last event so far: the version of the node (divergence.md §18).
    var version: ULID

    /// The time and the id of the event of the last `delete: true`, only while the node is a tombstone.
    var trashed: NodeTrash?

    /// The body after the `edit` patches so far.
    var body = ""

    /// `true` when the body has a full conflict block.
    var hasConflict = false

    /// The properties after the `set`, `unset`, `add`, and `remove` parts so far.
    var properties = PropertyBag()

    /// Each `set column` of a task so far, with its time.
    var columnMoves: [ColumnMove] = []

    /// The `purged` record of the board so far: the joined lists of each `emptyTrash` event (divergence.md §39). Each
    /// event sets its own list, so the fold joins the lists, and does not keep only the last one.
    var purged: [LocalRef: PurgedNode] = [:]

    /// Folds the events of one node.
    ///
    /// - Parameters:
    ///   - events: The events of the node, in replay order.
    ///   - ref: The local ref of the node.
    /// - Returns: The folded state, or `nil` when there is no event.
    init?(folding events: [Event], for ref: LocalRef) {
        guard let first = events.first else {
            return nil
        }
        self.ref = ref
        created = first.at
        updated = first.at
        version = first.id
        for event in events {
            update(with: event)
        }
    }

    /// Applies the patch of one event, and records its time values and its id.
    ///
    /// - Parameter event: The next event in replay order.
    mutating func update(with event: Event) {
        let patch = event.patch
        updated = event.at
        version = event.id
        properties.update(with: patch)
        recordColumnMove(of: patch, at: event.at)
        purged.merge(event.purgedNodes) { first, second in first.merging(second) }
        if let delete = patch.delete {
            trashed = delete ? NodeTrash(time: event.at, id: event.id) : nil
        }
        if let edit = patch.edit {
            applyEdit(edit, ofEvent: event.id)
        }
    }

    /// Records a move of a task to a column. Only a task records moves (plan.md §5.3 step 3).
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - time: The envelope time of the patch.
    private mutating func recordColumnMove(of patch: PatchInput, at time: DateTime) {
        guard case .task = ref, let column = patch.set[PropertyName.column]?.storedRef else {
            return
        }
        columnMoves.append(ColumnMove(at: time, column: .unresolved(column)))
    }

    /// Applies the diff of an `edit` to the body (plan.md §5.5). A diff that does not parse changes nothing.
    ///
    /// - Parameters:
    ///   - edit: The edit.
    ///   - id: The id of the event of the edit. A conflict block names it.
    private mutating func applyEdit(_ edit: PatchEdit, ofEvent id: ULID) {
        let diff: UnifiedDiff
        do {
            diff = try UnifiedDiff(parsing: edit.body)
        } catch {
            Log.kanban.warning(
                "Replay skips an edit whose diff does not parse",
                metadata: ["node": "\(ref)", "event": "\(id)", "error": "\(error)"]
            )
            return
        }
        let applied = diff.applied(to: body, withConflictLabel: id.ulidString)
        body = applied.text
        hasConflict = applied.hasConflict
    }
}

// MARK: - Node

extension NodeFold {
    /// The folded node. The properties that its node type does not read stay in
    /// ``NodeFields/unknownProperties``.
    var node: Node {
        var unread = properties
        var state = makeState(taking: &unread)
        state.fields.unknownProperties = unread
        return state.node
    }

    /// The body, the time values, and the version of the node.
    private var fields: NodeFields {
        NodeFields(
            body: body,
            created: created,
            updated: updated,
            trashed: trashed,
            hasConflict: hasConflict,
            version: version
        )
    }

    /// Makes the typed state of the node. Each property that the node type reads is removed from the bag.
    ///
    /// - Parameter properties: The folded properties. On return, it holds the properties that the type does not read.
    /// - Returns: The state of the node.
    private func makeState(taking properties: inout PropertyBag) -> any NodeState {
        switch ref {
        case .board:
            BoardNode(
                fields: fields,
                name: properties.removeName(),
                model: properties.removeText(forKey: PropertyName.model),
                ids: properties.removeBoardIDs(),
                gitKey: properties.removeText(forKey: PropertyName.gitKey),
                oldNames: properties.removeBoardNames(forKey: PropertyName.oldNames),
                purged: properties.removePurgeRecord(folded: purged)
            )
        case .column(let slug):
            ColumnNode(
                slug: slug,
                fields: fields,
                name: properties.removeName(),
                order: properties.removeInteger(forKey: PropertyName.order) ?? 0
            )
        case .actor(let slug):
            ActorNode(
                slug: slug,
                fields: fields,
                name: properties.removeName(),
                color: properties.removeText(forKey: PropertyName.color),
                avatar: properties.removeText(forKey: PropertyName.avatar),
                aliases: properties.removeTextList(forKey: PropertyName.aliases)
            )
        case .tag(let slug):
            TagNode(
                slug: slug,
                fields: fields,
                name: properties.removeName(),
                color: properties.removeText(forKey: PropertyName.color),
                renamedTo: properties.removeEdge(forKey: PropertyName.renamedTo)
            )
        case .task(let id):
            makeTask(withID: id, taking: &properties)
        case .comment(let id):
            CommentNode(
                id: id,
                fields: fields,
                task: properties.removeEdge(forKey: PropertyName.task),
                author: properties.removeEdge(forKey: PropertyName.author)
            )
        }
    }

    /// Makes the state of a task.
    ///
    /// - Parameters:
    ///   - id: The ULID of the task.
    ///   - properties: The folded properties. On return, it holds the properties that a task does not read.
    /// - Returns: The state of the task.
    private func makeTask(withID id: ULID, taking properties: inout PropertyBag) -> TaskNode {
        TaskNode(
            id: id,
            fields: fields,
            title: properties.removeText(forKey: PropertyName.title) ?? "",
            column: properties.removeEdge(forKey: PropertyName.column),
            ordinal: properties.removeOrdinal(forKey: PropertyName.ordinal) ?? .first,
            assignees: properties.removeEdges(forKey: PropertyName.assignees),
            tags: properties.removeEdges(forKey: PropertyName.tags),
            dependsOn: properties.removeEdges(forKey: PropertyName.dependsOn),
            columnMoves: columnMoves
        )
    }
}

// MARK: - Changes

extension PatchInput {
    /// Gives the part of this patch that changes the node after some events (plan.md §5.4 step 4.2).
    ///
    /// The fold applies the patch to the folded state of the node, and the result keeps only what the fold changed:
    ///
    /// - `set` and `unset`: each property whose value after the fold is not its value before.
    /// - `add` and `remove`: each member that the fold added or removed. When the patch adds and removes one member,
    ///   the result of the fold decides.
    /// - `delete`: only when it changes the tombstone state of the node.
    /// - `edit`: only when its diff has a hunk.
    ///
    /// - Parameter events: The events of the node so far, in replay order.
    /// - Returns: The patch with the parts that change the node, or `nil` when the patch changes nothing.
    /// - Throws: An ``EventError`` from ``init(node:set:unset:add:remove:delete:edit:)``. The parts are parts of this
    ///   patch, so a valid patch gives no error.
    func changes(afterFolding events: [Event]) throws(EventError) -> PatchInput? {
        let fold = NodeFold(folding: events, for: node)
        let before = fold?.properties ?? PropertyBag()
        var after = before
        after.update(with: self)
        let values = before.valueChanges(to: after, named: Set(set.keys).union(unset))
        let members = before.memberChanges(to: after, named: Set(add.keys).union(remove.keys))
        let isDeleted = fold?.trashed != nil
        let deleteChange = delete.flatMap { delete in delete == isDeleted ? nil : delete }
        let editChange = edit.flatMap { edit in edit.body.isEmpty ? nil : edit }
        let hasChange = !values.set.isEmpty || !values.unset.isEmpty || !members.add.isEmpty
            || !members.remove.isEmpty || deleteChange != nil || editChange != nil
        guard hasChange else {
            return nil
        }
        return try PatchInput(
            node: node,
            set: values.set,
            unset: values.unset,
            add: members.add,
            remove: members.remove,
            delete: deleteChange,
            edit: editChange
        )
    }
}

extension PropertyBag {
    /// Compares the single values of some properties with their values in a later bag.
    ///
    /// - Parameters:
    ///   - later: The bag after a patch.
    ///   - names: The names of the properties to compare.
    /// - Returns: The `set` part for each property with a new value, and the `unset` part, in name order, for each
    ///   property that lost its value.
    func valueChanges(
        to later: PropertyBag,
        named names: Set<String>
    ) -> (set: [String: PatchValue], unset: [String]) {
        let changed = names.sorted().filter { name in values[name] != later.values[name] }
        let set = changed.compactMap { name in later.values[name].map { value in (name, value) } }
        return (Dictionary(uniqueKeysWithValues: set), changed.filter { name in later.values[name] == nil })
    }

    /// Compares the members of some set-valued properties with their members in a later bag.
    ///
    /// - Parameters:
    ///   - later: The bag after a patch.
    ///   - names: The names of the properties to compare.
    /// - Returns: The `add` part with the new members, and the `remove` part with the members that are gone. A
    ///   property with no change has no entry.
    func memberChanges(
        to later: PropertyBag,
        named names: Set<String>
    ) -> (add: [String: [StoredRef]], remove: [String: [StoredRef]]) {
        var add: [String: [StoredRef]] = [:]
        var remove: [String: [StoredRef]] = [:]
        for name in names {
            let old = members[name] ?? []
            let new = later.members[name] ?? []
            let (oldMembers, newMembers) = (Set(old), Set(new))
            let added = new.filter { member in !oldMembers.contains(member) }
            let removed = old.filter { member in !newMembers.contains(member) }
            add[name] = added.isEmpty ? nil : added
            remove[name] = removed.isEmpty ? nil : removed
        }
        return (add, remove)
    }
}

// MARK: - Property names

/// The names of the properties that replay reads into the typed node state (plan.md §4.1).
enum PropertyName {
    /// The name of a board, a column, an actor, or a tag.
    static let name = "name"

    /// The title of a task.
    static let title = "title"

    /// The sort key of a column.
    static let order = "order"

    /// The color of an actor or a tag.
    static let color = "color"

    /// The avatar of an actor.
    static let avatar = "avatar"

    /// The ids of the person that an actor records (``ActorNode/aliases``).
    static let aliases = "aliases"

    /// The model of the board.
    static let model = "model"

    /// The rename target of a tag.
    static let renamedTo = "renamedTo"

    /// The column of a task.
    static let column = "column"

    /// The position of a task in its column.
    static let ordinal = "ordinal"

    /// The actors of a task.
    static let assignees = "assignees"

    /// The tags of a task.
    static let tags = "tags"

    /// The tasks that a task waits for.
    static let dependsOn = "dependsOn"

    /// The task of a comment.
    static let task = "task"

    /// The author of a comment.
    static let author = "author"

    /// The board IDs of the board: each member is the URI `kanban://<ULID>/board` (divergence.md M9).
    static let boardIDs = "boardIds"

    /// The git key of the board that the last write saw (divergence.md M9).
    static let gitKey = "gitKey"

    /// The old names of the board: each member is the URI of the board with an old git key (divergence.md M9).
    static let oldNames = "oldNames"

    /// The nodes that `emptyTrash` removed for good: a JSON list with the local ref and the transactions of each purged
    /// node (``PurgeRecord``, divergence.md §39).
    static let purged = "purged"
}

// MARK: - Property bag

extension PropertyBag {
    /// Applies the `set`, `unset`, `add`, and `remove` parts of a patch, in that order.
    ///
    /// - Parameter patch: The patch.
    mutating func update(with patch: PatchInput) {
        values.merge(patch.set) { _, new in new }
        for name in patch.unset {
            values[name] = nil
        }
        for (name, refs) in patch.add {
            replaceMembers(of: name, with: Array(OrderedSet((members[name] ?? []) + refs)))
        }
        for (name, refs) in patch.remove {
            let gone = Set(refs)
            replaceMembers(of: name, with: (members[name] ?? []).filter { !gone.contains($0) })
        }
    }

    /// Replaces the members of a set-valued property. A property with no members gets no entry.
    ///
    /// - Parameters:
    ///   - name: The name of the property.
    ///   - list: The new members.
    private mutating func replaceMembers(of name: String, with list: [StoredRef]) {
        members[name] = list.isEmpty ? nil : list
    }

    /// Removes the `name` property, and gives its text.
    ///
    /// - Returns: The name, or the empty text when no patch set a name.
    mutating func removeName() -> String {
        removeText(forKey: PropertyName.name) ?? ""
    }

    /// Removes a property, and gives its text.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The text, or `nil` when the property has no value or a value that is not text.
    mutating func removeText(forKey name: String) -> String? {
        removeValue(forKey: name, readingWith: \.text)
    }

    /// Removes a property, and gives its list of texts.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The texts, or the empty list when the property has no value or a value that is not a list of texts.
    mutating func removeTextList(forKey name: String) -> [String] {
        removeValue(forKey: name, readingWith: \.textList) ?? []
    }

    /// Removes a property, and gives its whole number.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The number, or `nil` when the property has no value or a value that is not a whole number.
    mutating func removeInteger(forKey name: String) -> Int? {
        removeValue(forKey: name, readingWith: \.integer)
    }

    /// Removes a property, and gives its ordinal.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The ordinal, or `nil` when the property has no value or a value that is not an ordinal.
    mutating func removeOrdinal(forKey name: String) -> Ordinal? {
        removeValue(forKey: name, readingWith: \.ordinal)
    }

    /// Removes a ref property, and gives its edge.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The unresolved edge to the target, or `nil` when the property has no value.
    mutating func removeEdge(forKey name: String) -> EdgeTarget? {
        removeValue(forKey: name, readingWith: \.storedRef).map(EdgeTarget.unresolved)
    }

    /// Removes a set-valued property, and gives its edges.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The unresolved edges to the members, in the order of their first `add`.
    mutating func removeEdges(forKey name: String) -> [EdgeTarget] {
        (members.removeValue(forKey: name) ?? []).map(EdgeTarget.unresolved)
    }

    /// Removes a set-valued property whose members are board URIs, and gives the board key of each member
    /// (divergence.md M9). A member that is not the URI of a board is recorded with swift-log and not read.
    ///
    /// - Parameter name: The name of the property.
    /// - Returns: The board key of each member, in the order of their first `add`.
    mutating func removeBoardNames(forKey name: String) -> [String] {
        ReplaySkip.compactMap(members.removeValue(forKey: name) ?? [], ofProperty: name) { member in member.boardName }
    }

    /// Removes the `purged` value of the board, which holds only the list of the last `emptyTrash` event, and gives
    /// the record that the fold joined from all events (divergence.md §39).
    ///
    /// - Parameter record: The record that the fold joined.
    /// - Returns: The record.
    mutating func removePurgeRecord(folded record: [LocalRef: PurgedNode]) -> [LocalRef: PurgedNode] {
        values[PropertyName.purged] = nil
        return record
    }

    /// Removes the board IDs of the board, and gives them in sort order (divergence.md M9). A member whose board key
    /// is not a ULID is recorded with swift-log and not read.
    ///
    /// - Returns: The board IDs, the lowest first.
    mutating func removeBoardIDs() -> [ULID] {
        removeBoardNames(forKey: PropertyName.boardIDs).compactMap { key in
            guard let id = ULID(boardKeyText: key) else {
                Log.kanban.warning("Replay skips a board ID that is not a ULID", metadata: ["value": "\(key)"])
                return nil
            }
            return id
        }
        .sorted()
    }

    /// Removes a property, and reads its value. A value of the wrong kind is recorded with swift-log and not read.
    ///
    /// - Parameters:
    ///   - name: The name of the property.
    ///   - read: Gives the typed value, or `nil` when the value is of the wrong kind.
    /// - Returns: The typed value, or `nil` when the property has no value or a value of the wrong kind.
    private mutating func removeValue<Value>(
        forKey name: String,
        readingWith read: (PatchValue) -> Value?
    ) -> Value? {
        guard let value = values.removeValue(forKey: name) else {
            return nil
        }
        guard let typed = read(value) else {
            Log.kanban.warning(
                "Replay skips a property value of the wrong kind",
                metadata: ["property": "\(name)", "value": "\(value.map)"]
            )
            return nil
        }
        return typed
    }
}

// MARK: - Skipped values

/// The one rule of replay for the items of a property that do not read: the item is recorded with swift-log and not
/// read, and the other items still apply (plan.md §3.3, rule 7).
enum ReplaySkip {
    /// Reads each item of a property, and skips each item that does not read.
    ///
    /// - Parameters:
    ///   - items: The items of the property, for example the members of a set-valued property.
    ///   - name: The name of the property, for the record.
    ///   - parse: Gives the value of one item, or `nil` for an item that does not read.
    /// - Returns: The value of each item that reads, in the order of the items.
    static func compactMap<Item, Value>(
        _ items: [Item],
        ofProperty name: String,
        parse: (Item) -> Value?
    ) -> [Value] {
        items.compactMap { item in
            guard let value = parse(item) else {
                Log.kanban.warning(
                    "Replay skips an item of a property that does not read",
                    metadata: ["property": "\(name)", "value": "\(item)"]
                )
                return nil
            }
            return value
        }
    }
}

// MARK: - Typed values

extension PatchValue {
    /// The text of a JSON string, or `nil` for a different value.
    var text: String? {
        guard case .json(.string(let text)) = self else {
            return nil
        }
        return text
    }

    /// The texts of a JSON array of strings, or `nil` for a different value or an array with an item that is not text.
    var textList: [String]? {
        guard case .json(.array(let items)) = self else {
            return nil
        }
        var texts: [String] = []
        for item in items {
            guard case .string(let text) = item else {
                return nil
            }
            texts.append(text)
        }
        return texts
    }

    /// The whole number of a JSON number, or `nil` for a different value or a number with a fraction.
    var integer: Int? {
        guard case .json(.number(let number)) = self else {
            return nil
        }
        return Int(exactly: number.doubleValue)
    }

    /// The ordinal of a JSON string, or `nil` for a different value or a text that is not an ordinal.
    var ordinal: Ordinal? {
        text.flatMap { text in try? Ordinal(parsing: text) }
    }

    /// The stored ref of a ref value, or `nil` for a JSON value.
    var storedRef: StoredRef? {
        guard case .ref(let ref) = self else {
            return nil
        }
        return ref
    }
}
