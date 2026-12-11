import Foundation
import FoundationModelsMetadataRegistry

/// The filter of the change feed: the `filter` argument of `Board.history`, `Subscription.changes`, and
/// `Change.updates` (plan.md §6.7, filters).
///
/// The filter keeps the updates whose node passes the ``BoardQuery``. A node of each type has a ``NodeSearchItem``, so
/// `type:column` keeps the updates of the columns. A change with no update after the filter is left out.
///
/// A task in the Trash is hidden, as in a task list: the registry gives that default. The update that moves a task to
/// the Trash is the exception: the default does not apply to it, so the feed shows the move to the Trash of each task
/// that the filter selects. `is:trashed` also keeps the other updates of a task in the Trash.
///
/// A node that `emptyTrash` removed for good (``Change/purged``) has no update and no node in the graph. The filter
/// tests the item of its id (``NodeSearchItem/init(purged:)``), which gives only the ids and the type of the node, so
/// `type:task` keeps the purged tasks of a change, and the change of `emptyTrash` stays when a purged node passes.
///
/// The filter reads the graph that ``applied(to:readingNodesOf:)`` gets, so a subscription tests each node as the node
/// is after the change.
struct ChangeFilter: Sendable {
    /// The query of the filter, or `nil` for no filter.
    private let query: BoardQuery?

    /// Parses the filter of a call.
    ///
    /// - Parameter filter: The filter text, for example `#bug || type:column`, or `nil` for no filter. A blank text
    ///   is no filter (``BoardQuery/filter(_:)``).
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a text that is not blank does not parse.
    init(parsing filter: String?) throws(KanbanError) {
        query = try BoardQuery.filter(filter)
    }

    /// Applies the filter to some changes.
    ///
    /// - Parameters:
    ///   - changes: The changes, each of one transaction.
    ///   - view: The read view of the graph whose nodes the filter tests.
    ///   - point: Runs before each change, and before the test of each update and each purged node. A call gives a
    ///     cancellation point here. The change feed gives a closure that does nothing: a cancel does not stop it.
    /// - Returns: Each change with the updates and the purged nodes that the filter keeps, in the order of `changes`.
    ///   A change with no update and no purged node after the filter is not in the list.
    /// - Throws: The error of `point`.
    func applied<Failure: Error>(
        to changes: some Sequence<Change>,
        readingNodesOf view: BoardView,
        beforeEachItem point: () throws(Failure) -> Void
    ) throws(Failure) -> [Change] {
        let keeps = test(over: view)
        var kept: [Change] = []
        for change in changes {
            try point()
            var updates: [NodeUpdate] = []
            for update in change.nodeUpdates {
                try point()
                if keeps(update) {
                    updates.append(update)
                }
            }
            var purged: [NodeID] = []
            for id in change.purged {
                try point()
                if self.keeps(purged: id) {
                    purged.append(id)
                }
            }
            if !updates.isEmpty || !purged.isEmpty {
                kept.append(change.keeping(nodeUpdates: updates, purged: purged))
            }
        }
        return kept
    }

    /// Gives the metadata keys that the filter names and that no node of some changes has: the `unknownKeys` of an
    /// empty filtered first page of `Board.history` (`SearchQuery.unknownKeys(in:parents:canSeeTarget:)` of the
    /// registry, the rule of the lists of tasks).
    ///
    /// - Parameters:
    ///   - changes: The changes before the filter.
    ///   - view: The read view of the graph whose nodes the filter tests.
    /// - Returns: The keys, in the order of the filter, or no key when there is no filter.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func unknownKeys(
        of changes: some Sequence<Change>,
        readingNodesOf view: BoardView
    ) throws(KanbanError) -> [String] {
        guard let query else {
            return []
        }
        var items: [NodeSearchItem] = []
        for change in changes {
            try CallCancellation.checkPoint()
            for update in change.nodeUpdates {
                try CallCancellation.checkPoint()
                if let found = item(of: update, in: view) {
                    items.append(found)
                }
            }
            for id in change.purged {
                try CallCancellation.checkPoint()
                items.append(NodeSearchItem(purged: id))
            }
        }
        return query.query.unknownKeys(in: items)
    }

    /// Tests a node that `emptyTrash` removed for good. The node was in the Trash, so the default query does not
    /// apply.
    ///
    /// - Parameter id: The full id of the node.
    /// - Returns: `true` when the item of the id passes the query.
    private func keeps(purged id: NodeID) -> Bool {
        query.matches(NodeSearchItem(purged: id), showingTrash: true)
    }

    /// Applies the filter to the updates of one change.
    ///
    /// - Parameters:
    ///   - updates: The updates.
    ///   - view: The read view of the graph whose nodes the filter tests.
    /// - Returns: The updates that the filter keeps, in the order of `updates`.
    func updates(of updates: [NodeUpdate], readingNodesOf view: BoardView) -> [NodeUpdate] {
        updates.filter(test(over: view))
    }

    /// Makes the test of the updates against the graph of a read view.
    ///
    /// - Parameter view: The read view of the graph whose nodes the filter tests.
    /// - Returns: The test. It keeps an update when the graph has the node of the update and the node passes the query.
    private func test(over view: BoardView) -> (NodeUpdate) -> Bool {
        { update in
            guard let item = item(of: update, in: view) else {
                return false
            }
            return query.matches(item, showingTrash: update.kind == .trashed)
        }
    }

    /// Gives the item of the node of an update, as the node is in the graph of a read view.
    ///
    /// - Parameters:
    ///   - update: The update.
    ///   - view: The read view of the graph.
    /// - Returns: The item, or `nil` when the graph does not have the node.
    private func item(of update: NodeUpdate, in view: BoardView) -> NodeSearchItem? {
        let graph = view.graph
        guard let slot = graph.slot(for: update.ref), let node = graph.node(at: slot) else {
            return nil
        }
        return NodeSearchItem(of: node, at: slot, in: view)
    }
}
