import Foundation

/// The tasks that one task list of a query selects with no page (plan.md §6.3): the tasks that pass the ``BoardQuery``
/// of the call.
///
/// The selection applies to `Board.nextTask` and to the count of the live tasks of a column. A list in pages uses
/// ``Page/init(of:within:heldBy:filter:first:after:)``. A filter that is not blank and does not parse gives
/// `INVALID_QUERY`, and a blank filter is no filter. A name that names nothing gives no task. The selection leaves out
/// the tasks in the Trash, unless the filter names the key `trashed`: the registry gives that default.
struct TaskSelection {
    /// The scope and the filter as one query, or `nil` when the list has neither.
    private let query: BoardQuery?

    /// Makes the selection of a list.
    ///
    /// - Parameters:
    ///   - text: The `filter` argument, or `nil` when the call gives no filter.
    ///   - scope: The query of the node that holds the list, for example of a column, or `nil` for a list of the
    ///     board.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a filter that is not blank does not parse. A blank
    ///   filter is no filter.
    init(filtering text: String?, within scope: BoardQuery? = nil) throws(KanbanError) {
        let filter = try BoardQuery.filter(text)
        query = BoardQuery.all(of: scope, filter)
    }

    /// Gives the selected tasks of a board, in board order.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - isIncluded: One more test that each task must pass, for example "the task has the virtual tag `READY`".
    /// - Returns: The tasks that pass `isIncluded` and the query.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled before the test of a task.
    func tasks(
        in view: BoardView,
        where isIncluded: (TaskObject) -> Bool = { _ in true }
    ) throws(KanbanError) -> [TaskObject] {
        try view.allTasks.filter { task throws(KanbanError) in
            try CallCancellation.checkPoint()
            return isIncluded(task) && query.matches(NodeSearchItem(of: task))
        }
    }
}
