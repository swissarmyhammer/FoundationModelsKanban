import Foundation

/// The filter of the change feed: the `filter` argument of `Board.history`, `Subscription.changes`, and
/// `Change.updates` (plan.md §6.7, filters).
///
/// The filter keeps the updates whose node passes the ``BoardQuery``. A node of each type has a ``NodeSearchItem``, so
/// `type:column` keeps the updates of the columns. A change with no update after the filter is left out.
///
/// A task in the Trash is hidden, as in a task list. The update that moves a task to the Trash is the exception: the
/// default query does not apply to it, so the feed shows the move to the Trash of each task that the filter selects.
/// `is:trashed` also keeps the other updates of a task in the Trash.
///
/// The filter reads the graph that ``applied(to:readingNodesOf:)`` gets, so a subscription tests each node as the node
/// is after the change.
struct ChangeFilter: Sendable {
    /// The query of the filter, or `nil` for no filter.
    private let query: BoardQuery?

    /// Parses the filter of a call.
    ///
    /// - Parameter filter: The filter text, for example `#bug || type:column`, or `nil` for no filter.
    /// - Throws: ``KanbanError/invalidFilter(filter:position:detail:example:)`` when the filter is empty or does not
    ///   parse.
    init(parsing filter: String?) throws(KanbanError) {
        query = try filter.map { text throws(KanbanError) in try BoardQuery(parsing: text) }
    }

    /// Applies the filter to some changes.
    ///
    /// - Parameters:
    ///   - changes: The changes, each of one transaction.
    ///   - view: The read view of the graph whose nodes the filter tests.
    /// - Returns: Each change with the updates that the filter keeps, in the order of `changes`. A change with no
    ///   update after the filter is not in the list.
    func applied(to changes: some Sequence<Change>, readingNodesOf view: BoardView) -> [Change] {
        let keeps = test(over: view)
        return changes.compactMap { change in
            let updates = change.nodeUpdates.filter(keeps)
            return updates.isEmpty ? nil : change.replacingNodeUpdates(updates)
        }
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
        let graph = view.graph
        return { update in
            guard let slot = graph.slot(for: update.ref), let node = graph.node(at: slot) else {
                return false
            }
            return query.matches(
                NodeSearchItem(of: node, at: slot, in: view),
                showingTrash: update.kind == .trashed
            )
        }
    }
}
