import Foundation

/// The tasks that one task list of a query selects (plan.md §6.3): the tasks that pass the ``BoardQuery`` of the call.
///
/// The selection applies to `Board.tasks`, to `Board.nextTask`, and to the `tasks` fields of `Column`, `Actor`, and
/// `Tag`. A filter that is empty or does not parse gives `INVALID_FILTER`. A name that names nothing gives no task. A
/// list leaves out the tasks in the Trash, unless the filter names the key `trashed` (``BoardQuery/defaultQuery``).
struct TaskSelection {
    /// The scope and the filter as one query, or `nil` when the list has neither.
    private let query: BoardQuery?

    /// Makes the selection of a list.
    ///
    /// - Parameters:
    ///   - text: The `filter` argument, or `nil` when the call gives no filter.
    ///   - scope: The query of the node that holds the list, for example of a column, or `nil` for a list of the
    ///     board.
    /// - Throws: ``KanbanError/invalidFilter(filter:position:detail:example:)`` when the filter is empty or does not
    ///   parse.
    init(filtering text: String?, within scope: BoardQuery? = nil) throws(KanbanError) {
        let filter = try text.map { text throws(KanbanError) in try BoardQuery(parsing: text) }
        query = BoardQuery.all(of: scope, filter)
    }

    /// Gives the selected tasks of a board, in board order.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - isIncluded: One more test that each task must pass, for example "the task has the virtual tag `READY`".
    /// - Returns: The tasks that pass `isIncluded` and the query.
    func tasks(in view: BoardView, where isIncluded: (TaskObject) -> Bool = { _ in true }) -> [TaskObject] {
        view.allTasks.filter { task in isIncluded(task) && query.matches(NodeSearchItem(of: task)) }
    }
}
