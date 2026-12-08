import GraphQL
import OrderedCollections
import ULID

/// One node of the `purged` record of the board log (divergence.md §39): what `emptyTrash` knew of the node when it
/// removed the node for good.
struct PurgedNode: Hashable, Sendable {
    /// The id of the last event of the node at the time of the purge. The purge wins only over the events of the node
    /// with an id up to this one, so a later event, for example of a new tag with the same slug, makes a live node.
    let last: ULID

    /// The transaction of each event of the node at the time of the purge. The check of the transactions counts the
    /// removed file of the node as a file of each of these transactions (``IncompleteTransactions``).
    let transactions: Set<ULID>

    /// Makes the record of a node from its events at the time of the purge.
    ///
    /// - Parameter events: The events of the node, in the order of their ids. There is at least one.
    init?(purging events: [Event]) {
        guard let last = events.map(\.id).max() else {
            return nil
        }
        self.init(last: last, transactions: Set(events.map(\.txn)))
    }

    /// Makes the record of a node.
    ///
    /// - Parameters:
    ///   - last: The id of the last event of the node.
    ///   - transactions: The transaction of each event of the node.
    init(last: ULID, transactions: Set<ULID>) {
        self.last = last
        self.transactions = transactions
    }

    /// The node types whose ref nothing makes again: a task and a comment have a ULID ref. Each event of such a purged
    /// node is purged, at any id, so a late event from a second Mac, for example a restore or an edit, cannot bring the
    /// node back (decision of the coordinator, 2026-12-08).
    private static let refsMadeOnce: Set<PatchNodeType> = [.task, .comment]

    /// Tells if the purge removed an event. For a task and a comment, each event of the node. For a column and a tag,
    /// whose slug a new node can take again, each event of the node with an id up to ``last``.
    ///
    /// - Parameter event: An event of the node.
    /// - Returns: `true` when the load reads the event as purged.
    func removes(_ event: Event) -> Bool {
        Self.refsMadeOnce.contains(event.patch.node.nodeType) || event.id <= last
    }

    /// Joins two records of one node, for example of a node that was purged, made again, and purged again.
    ///
    /// - Parameter other: The other record.
    /// - Returns: The record with the larger last event and each transaction of the two.
    func merging(_ other: PurgedNode) -> PurgedNode {
        PurgedNode(last: max(last, other.last), transactions: transactions.union(other.transactions))
    }
}

/// The `purged` record of the board log (divergence.md §39): the `set` value `purged` of a board event of `emptyTrash`.
///
/// The value is a JSON list with one object for each purged node: `{"ref": "<local ref>", "last": "<ULID>", "txns":
/// ["<ULID>", …]}`. Each event of `emptyTrash` sets its own list, and the board folds the lists of all its events into
/// one record (``BoardNode/purged``).
enum PurgeRecord {
    /// The key of the local ref of a node in one object of the list.
    private static let refKey = "ref"

    /// The key of the id of the last event of a node in one object of the list.
    private static let lastKey = "last"

    /// The key of the transactions of the events of a node in one object of the list.
    private static let transactionsKey = "txns"

    /// Gives the `set` value of a record.
    ///
    /// - Parameter nodes: The purged nodes, by their local refs.
    /// - Returns: The JSON list, sorted by ref, with the transactions of each node sorted.
    static func value(of nodes: [LocalRef: PurgedNode]) -> PatchValue {
        .json(
            .array(
                nodes.sorted { lhs, rhs in lhs.key < rhs.key }.map { ref, node in
                    // The keys are in sort order, the order of a line that a read gives back.
                    [
                        lastKey: .string(node.last.ulidString),
                        refKey: .string(ref.description),
                        transactionsKey: .array(node.transactions.sorted().map { txn in .string(txn.ulidString) }),
                    ]
                }
            )
        )
    }

    /// Reads the `set` value of a record. An object that does not read is recorded with swift-log and not read.
    ///
    /// - Parameter value: The JSON value.
    /// - Returns: The purged nodes, by their local refs.
    static func nodes(in value: Map) -> [LocalRef: PurgedNode] {
        guard case .array(let items) = value else {
            return [:]
        }
        let entries = ReplaySkip.compactMap(items, ofProperty: PropertyName.purged, parse: entry(in:))
        return Dictionary(entries) { first, second in first.merging(second) }
    }

    /// Gives the record of the purges of some events: the joined records of their `purged` values.
    ///
    /// - Parameter events: Events of the board, in any order.
    /// - Returns: The purged nodes, by their local refs.
    static func nodes(in events: some Sequence<Event>) -> [LocalRef: PurgedNode] {
        events.reduce(into: [:]) { nodes, event in
            nodes.merge(event.purgedNodes) { first, second in first.merging(second) }
        }
    }

    /// Reads one object of the list.
    ///
    /// - Parameter item: The object.
    /// - Returns: The local ref and the record of the node, or `nil` when the object does not read.
    private static func entry(in item: Map) -> (LocalRef, PurgedNode)? {
        guard
            case .dictionary(let object) = item,
            case .string(let refText)? = object[refKey],
            let ref = try? LocalRef(parsing: refText),
            case .string(let lastText)? = object[lastKey],
            let last = ULID(ulidString: lastText),
            case .array(let txnItems)? = object[transactionsKey]
        else {
            return nil
        }
        let transactions = txnItems.compactMap { item -> ULID? in
            guard case .string(let text) = item else {
                return nil
            }
            return ULID(ulidString: text)
        }
        guard transactions.count == txnItems.count else {
            return nil
        }
        return (ref, PurgedNode(last: last, transactions: Set(transactions)))
    }
}

extension Event {
    /// The nodes that the `purged` record of this event names (divergence.md §39): the `set` value of a board event of
    /// `emptyTrash`. Each other event names none.
    var purgedNodes: [LocalRef: PurgedNode] {
        guard patch.node == .board, let value = patch.set[PropertyName.purged] else {
            return [:]
        }
        return PurgeRecord.nodes(in: value.map)
    }
}
