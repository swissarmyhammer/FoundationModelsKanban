import Foundation
import GraphQL
import OrderedCollections
import ULID

/// One node of the `purged` record of the board log (divergence.md §39): what `emptyTrash` knew of the node when it
/// removed the node for good.
///
/// A purged node is a task or a comment. Its ULID ref is made only one time, so each event of the ref is purged, at
/// any id: a late event from a second Mac, for example a restore or an edit, cannot bring the node back.
struct PurgedNode: Hashable, Sendable {
    /// The transaction of each event of the node at the time of the purge. The check of the transactions counts the
    /// removed file of the node as a file of each of these transactions (``IncompleteTransactions``).
    let transactions: Set<ULID>

    /// Makes the record of a node from its events at the time of the purge.
    ///
    /// - Parameter events: The events of the node. There is at least one.
    init?(purging events: [Event]) {
        guard !events.isEmpty else {
            return nil
        }
        self.init(transactions: Set(events.map(\.txn)))
    }

    /// Makes the record of a node.
    ///
    /// - Parameter transactions: The transaction of each event of the node.
    init(transactions: Set<ULID>) {
        self.transactions = transactions
    }

    /// Joins two records of one node, for example of two Macs that each purged the node.
    ///
    /// - Parameter other: The other record.
    /// - Returns: The record with each transaction of the two.
    func merging(_ other: PurgedNode) -> PurgedNode {
        PurgedNode(transactions: transactions.union(other.transactions))
    }
}

/// The `purged` record of the board log (divergence.md §39): the `set` value `purged` of a board event of `emptyTrash`.
///
/// The value is a JSON list with one object for each purged node: `{"ref": "<local ref>", "txns": ["<ULID>", …]}`. Each event of `emptyTrash` sets its own list, and the board folds the lists of all its events into
/// one record (``BoardNode/purged``).
enum PurgeRecord {
    /// The key of the local ref of a node in one object of the list.
    private static let refKey = "ref"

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

    /// Gives the log files that a purge removed but that are on the disk again, for example after a crash before the
    /// removal, or after a merge or a sync from a second Mac. The load reads each event of such a file as purged.
    ///
    /// - Parameters:
    ///   - files: The local refs of the log files on the disk.
    ///   - record: The `purged` record of the board.
    /// - Returns: The local refs of the files whose node is in the record, sorted by text.
    static func returnedFiles(among files: some Sequence<LocalRef>, of record: [LocalRef: PurgedNode]) -> [LocalRef] {
        files.filter { ref in record[ref] != nil }.sorted()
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
        return (ref, PurgedNode(transactions: Set(transactions)))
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

extension BoardLoader {
    /// Loads the board, and gives the log files that a purge removed but that are on the disk again
    /// (``PurgeRecord/returnedFiles(among:of:)``), for example after a late sync from a second Mac (divergence.md §39).
    ///
    /// - Returns: The URL of each such file, sorted by the local ref of its node. A board with no purge gives none.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a log file cannot be read.
    func returnedPurgedFiles() async throws(EventLogError) -> [URL] {
        let record = try await join().graph.boardNode?.purged ?? [:]
        var files: [LocalRef] = []
        for type in Set(record.keys.map(\.nodeType)) {
            files += try log.nodeRefs(ofType: type)
        }
        return PurgeRecord.returnedFiles(among: files, of: record).map(log.fileURL(for:))
    }
}
