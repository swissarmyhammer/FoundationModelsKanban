import Foundation
import OrderedCollections
import ULID

// MARK: - Direction

/// The direction of a reverse call (plan.md §6.5).
enum ReverseDirection: Sendable {
    /// `undo`: with no `txn`, it takes the newest original transaction of the session actor that is not undone.
    case undo

    /// `redo`: with no `txn`, it takes the newest `undo` transaction of the session actor that is not reversed.
    case redo
}

// MARK: - Transactions

extension Sequence<Event> {
    /// Groups the events by transaction.
    ///
    /// - Returns: The events of each transaction, in the order of the transaction ULIDs: the time order of the calls.
    ///   The events of one transaction keep their order.
    func groupedByTransaction() -> [(txn: ULID, events: [Event])] {
        OrderedDictionary(grouping: self, by: \.txn)
            .map { txn, events in (txn: txn, events: events) }
            .sorted { lhs, rhs in lhs.txn < rhs.txn }
    }
}

// MARK: - Undo log

/// The transactions of the log of a board, for `undo` and `redo` (plan.md §6.5, §12 item 12): the target of a call,
/// the inverse of a transaction, and the later transactions that conflict with it.
///
/// The log is the global event list of the board: the committed log. Only the loaded board is searched (plan.md §12,
/// item 27).
struct UndoLog: Sendable {
    /// One transaction of the log.
    private struct Transaction: Sendable {
        /// The transaction ULID.
        let txn: ULID

        /// The events of the transaction, in the order of their ids.
        let events: [Event]

        /// The transaction that this transaction reverses, or `nil` for an original transaction.
        var undoes: ULID? {
            events.lazy.compactMap(\.undoes).first
        }

        /// The actor of the transaction.
        var actor: LocalRef? {
            events.first?.actor
        }

        /// `true` for a transaction that `undo` and `redo` never reverse: a transaction of `collectBoards`, which
        /// removed the `.kanban/` folders of its sources (divergence.md M9), and a transaction of `emptyTrash`, which
        /// removed the log files of the purged nodes (divergence.md §39).
        var isFinal: Bool {
            events.contains { event in !Self.finalOperations.isDisjoint(with: event.ops) }
        }

        /// The public mutations whose transactions are final: each one removes files for good.
        private static let finalOperations: Set<String> = [MutationName.collectBoards, MutationName.emptyTrash]
    }

    /// The transactions, in the order of their ULIDs.
    private let transactions: [Transaction]

    /// The place of each transaction in ``transactions``, by the transaction ULID. A search by ULID reads one entry, so
    /// the search for the target of a call with no `txn` (one search for each transaction) is linear.
    private let positions: [ULID: Int]

    /// The undone state of the transactions.
    private let undoneState: UndoneState

    /// Reads the transactions of a board.
    ///
    /// - Parameter events: The global event list of the board.
    init(of events: [Event]) {
        let transactions = events.groupedByTransaction().map { txn, events in Transaction(txn: txn, events: events) }
        self.transactions = transactions
        positions = Dictionary(uniqueKeysWithValues: transactions.enumerated().map { place, transaction in
            (transaction.txn, place)
        })
        undoneState = UndoneState(of: events)
    }

    // MARK: Target

    /// Finds the transaction that a reverse call reverses.
    ///
    /// `undoChange(input: { txn: T })` reverses T. `redoChange(input: { txn: T })` takes the original transaction T,
    /// and reverses the undo of T (plan.md §6.5).
    ///
    /// - Parameters:
    ///   - direction: `undo` or `redo`.
    ///   - text: The `txn` of the call, in any case, or `nil` for the newest target of the write actor.
    ///   - actors: The refs of the write actor of the call in the board (``SessionActor/ownRefs(in:)``): a call with
    ///     no `txn` takes only a transaction of one of these actors.
    /// - Returns: The transaction ULID.
    /// - Throws: ``KanbanError/nothingToUndo`` when the log has no such transaction, when the call names a transaction
    ///   of `collectBoards` (divergence.md M9: collect is final) or of `emptyTrash` (divergence.md §39: a purge is
    ///   final), when `undo` names a transaction that is already undone, and when `redo` names a transaction that is
    ///   not undone. `force` does not change this. A call with no `txn` takes only a transaction after the newest final
    ///   transaction, so that it never reverses a transaction that the collect brought from a source board, or a
    ///   transaction before a purge.
    func target(
        of direction: ReverseDirection,
        named text: String?,
        by actors: Set<LocalRef>
    ) throws(KanbanError) -> ULID {
        guard let text else {
            let barrier = transactions.last(where: \.isFinal)?.txn
            let candidate = transactions.last { transaction in
                transaction.actor.map(actors.contains) == true && !undoneState.isUndone(txn: transaction.txn)
                    && barrier.map { final in transaction.txn > final } ?? true
                    && isCandidate(transaction, of: direction)
            }
            guard let candidate else {
                throw .nothingToUndo
            }
            return candidate.txn
        }
        // Each ULID text of the log is Crockford base 32 in uppercase, so a txn in lowercase compares in uppercase.
        guard let txn = ULID(ulidString: text.uppercased()), let index = index(of: txn), !transactions[index].isFinal
        else {
            throw .nothingToUndo
        }
        return try target(of: direction, naming: txn)
    }

    /// Finds the transaction that a reverse call with a `txn` reverses.
    ///
    /// - Parameters:
    ///   - direction: `undo` or `redo`.
    ///   - txn: The transaction that the call names. The log has it.
    /// - Returns: `txn` for `undo`, and the undo of `txn` that is not undone for `redo`.
    /// - Throws: ``KanbanError/nothingToUndo`` when `undo` names a transaction that is already undone, or when `redo`
    ///   names a transaction that is not undone.
    private func target(of direction: ReverseDirection, naming txn: ULID) throws(KanbanError) -> ULID {
        switch direction {
        case .undo:
            guard !undoneState.isUndone(txn: txn) else {
                throw .nothingToUndo
            }
            return txn
        case .redo:
            guard let undo = currentUndo(of: txn) else {
                throw .nothingToUndo
            }
            return undo
        }
    }

    /// Gives the undo of a transaction that makes the transaction undone (``UndoneState``).
    ///
    /// - Parameter txn: The transaction.
    /// - Returns: The newest later transaction that has `undoes` = `txn` and that is not undone, or `nil` when the
    ///   transaction is not undone.
    private func currentUndo(of txn: ULID) -> ULID? {
        transactions.last { transaction in
            transaction.txn > txn && transaction.undoes == txn && !undoneState.isUndone(txn: transaction.txn)
        }?.txn
    }

    /// Tells if a transaction is a target of a call with no `txn`: an original transaction for `undo`, and an undo of
    /// an original transaction for `redo`.
    ///
    /// - Parameters:
    ///   - transaction: The transaction.
    ///   - direction: `undo` or `redo`.
    /// - Returns: `true` when the call can take the transaction.
    private func isCandidate(_ transaction: Transaction, of direction: ReverseDirection) -> Bool {
        switch direction {
        case .undo:
            return transaction.undoes == nil
        case .redo:
            guard let target = transaction.undoes else {
                return false
            }
            return index(of: target).map { index in transactions[index].undoes == nil } ?? true
        }
    }

    /// Gives the index of a transaction.
    ///
    /// - Parameter txn: The transaction ULID.
    /// - Returns: The index in ``transactions``, or `nil` when the log has no such transaction.
    private func index(of txn: ULID) -> Int? {
        positions[txn]
    }

    // MARK: Inverse

    /// Makes the inverse of a transaction (plan.md §6.5, inverse patches), from the state of each changed node just
    /// before and just after the transaction.
    ///
    /// - Parameter txn: A transaction of the log.
    /// - Returns: The inverse of each node that the transaction changed and that has an inverse, in the order of the
    ///   first patch of each node.
    /// - Throws: An ``EventError`` from ``NodeInverse``. A valid log gives no error.
    ///   Also ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func inverses(of txn: ULID) throws -> [NodeInverse] {
        guard let index = index(of: txn) else {
            return []
        }
        let target = transactions[index]
        let earlier = transactions[..<index].flatMap(\.events)
        let nodes = OrderedSet(target.events.map(\.patch.node))
        let makesBoard = nodes.contains(.board) && events(of: .board, in: earlier).isEmpty
        let rule = InverseRule(actor: target.actor, makesBoard: makesBoard)
        let inverses = try nodes.map { node -> NodeInverse? in
            try CallCancellation.checkPoint()
            let earlierEvents = events(of: node, in: earlier)
            let laterEvents = earlierEvents + events(of: node, in: target.events)
            guard let after = NodeSnapshot(folding: laterEvents, for: node) else {
                return nil
            }
            let snapshot = NodeSnapshot(folding: earlierEvents, for: node)
            return try NodeInverse(of: node, from: snapshot, to: after, following: rule)
        }
        return inverses.compactMap(\.self)
    }

    /// Gives the events of one node.
    ///
    /// - Parameters:
    ///   - node: The local ref of the node.
    ///   - events: Some events.
    /// - Returns: The events that change the node.
    private func events(of node: LocalRef, in events: [Event]) -> [Event] {
        events.filter { event in event.patch.node == node }
    }

    // MARK: Conflict

    /// Lists the later transactions that conflict with the inverse of a transaction (plan.md §6.5, conflict).
    ///
    /// A later transaction counts when it is not undone, and when it is not an undo or a redo of a transaction after
    /// the target: such a pair cancels a later change. It conflicts when one of its patches conflicts with an inverse
    /// (``NodeInverse/conflicts(with:)``), or when it edited a body whose reversed diff does not apply to the body
    /// now.
    ///
    /// - Parameters:
    ///   - inverses: The inverse of the transaction.
    ///   - txn: The transaction.
    ///   - currentBody: Gives the body of a node now.
    /// - Returns: The later transactions that conflict, in the order of their ULIDs.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func conflicts(
        with inverses: [NodeInverse],
        of txn: ULID,
        readingBodiesWith currentBody: (LocalRef) -> String
    ) throws(KanbanError) -> [ULID] {
        var blockedBodies: Set<LocalRef> = []
        for inverse in inverses {
            try CallCancellation.checkPoint()
            if let change = inverse.bodyChange, !change.applies(to: currentBody(inverse.node)) {
                blockedBodies.insert(inverse.node)
            }
        }
        return try transactions.filter { transaction throws(KanbanError) in
            try CallCancellation.checkPoint()
            return isLaterChange(transaction, than: txn)
                && transaction.events.contains { event in
                    blockedBodies.contains(event.patch.node) && event.patch.edit != nil
                        || inverses.contains { inverse in inverse.conflicts(with: event.patch) }
                }
        }
        .map(\.txn)
    }

    /// Lists the later transactions of this log that refer to a node of a different board that an undo makes a
    /// tombstone (plan.md §6.5, conflict; divergence.md X6). A transaction refers to the node when a patch makes an
    /// edge to the full URI of the node (``PatchInput/makesEdge(to:)``), or when it edits the body of a task so that
    /// the body gets a dependency marker of the URI (``DependencyMarkers``).
    ///
    /// A later transaction counts by the same rule as in ``conflicts(with:of:readingBodiesWith:)``.
    ///
    /// - Parameters:
    ///   - uris: The full URIs of the nodes that the undo makes a tombstone. Each URI names a different board, so
    ///     this log stores a ref to it as a ``StoredRef/remote(_:)`` ref.
    ///   - txn: The transaction that the undo reverses.
    /// - Returns: The later transactions that refer to a node, in the order of their ULIDs.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func references(to uris: Set<NodeURI>, after txn: ULID) throws(KanbanError) -> [ULID] {
        guard !uris.isEmpty else {
            return []
        }
        let refs = uris.map(StoredRef.remote)
        return try transactions.indices.filter { index throws(KanbanError) in
            try CallCancellation.checkPoint()
            let transaction = transactions[index]
            guard isLaterChange(transaction, than: txn) else {
                return false
            }
            if transaction.events.contains(where: { event in refs.contains(where: event.patch.makesEdge(to:)) }) {
                return true
            }
            return try addsMarker(of: uris, inTransactionAt: index)
        }
        .map { index in transactions[index].txn }
    }

    /// Tells if a transaction counts as a later change for the undo of a transaction: it comes after the target, it
    /// is not undone, and it is not an undo or a redo of a transaction after the target. Such a pair cancels a later
    /// change.
    ///
    /// - Parameters:
    ///   - transaction: A transaction of the log.
    ///   - txn: The transaction that the undo reverses.
    /// - Returns: `true` when the transaction counts.
    private func isLaterChange(_ transaction: Transaction, than txn: ULID) -> Bool {
        transaction.txn > txn && !undoneState.isUndone(txn: transaction.txn)
            && !(transaction.undoes.map { target in target > txn } ?? false)
    }

    /// Tells if a transaction edits the body of a task so that the body gets a dependency marker of a URI that it did
    /// not have just before the transaction.
    ///
    /// - Parameters:
    ///   - uris: The full URIs to look for.
    ///   - index: The index of the transaction in ``transactions``.
    /// - Returns: `true` when the body of a task has a marker of a URI just after the transaction, and not just before.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    private func addsMarker(of uris: Set<NodeURI>, inTransactionAt index: Int) throws(KanbanError) -> Bool {
        let transaction = transactions[index]
        let editedTasks = OrderedSet(
            transaction.events.filter { event in event.patch.edit != nil && event.patch.node.nodeType == .task }
                .map(\.patch.node)
        )
        let earlier = transactions[..<index].flatMap(\.events)
        for task in editedTasks {
            try CallCancellation.checkPoint()
            let earlierEvents = events(of: task, in: earlier)
            let before = markerURIs(inBodyAfter: earlierEvents, of: task)
            let after = markerURIs(inBodyAfter: earlierEvents + events(of: task, in: transaction.events), of: task)
            guard after.subtracting(before).isDisjoint(with: uris) else {
                return true
            }
        }
        return false
    }

    /// Gives the URIs of the dependency markers in the body of a task after some of its events.
    ///
    /// - Parameters:
    ///   - events: The events of the task.
    ///   - task: The local ref of the task.
    /// - Returns: The URIs, or no URI when there is no event.
    private func markerURIs(inBodyAfter events: [Event], of task: LocalRef) -> Set<NodeURI> {
        let body = NodeSnapshot(folding: events, for: task)?.body ?? ""
        return Set(DependencyMarkers.all(in: body).map(\.uri))
    }
}
