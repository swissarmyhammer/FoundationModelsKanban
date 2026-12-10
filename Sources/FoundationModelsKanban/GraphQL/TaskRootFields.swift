import FoundationModelsExtras

extension KanbanResolver {
    /// Resolves `Query.tasks` (catalog contract): `Board.tasks` of the board that `board` names, or of the current
    /// board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board, the filter, the page size, and the cursor.
    /// - Returns: The page.
    /// - Throws: An error of `Query.board` or of `Board.tasks`. ``KanbanError/unreadableBoard(reference:)`` when the
    ///   board gives no view, for example a related board that cannot be read.
    func tasks(context: KanbanContext, arguments: TasksArguments) async throws -> Page<TaskObject> {
        try await readableBoard(arguments.board, context: context).tasks(context: context, arguments: arguments)
            ?? Page(items: [], nextCursor: nil, cursors: [], total: 0)
    }

    /// Resolves `Query.task` (catalog contract): `Board.task` of the board that `board` names, or of the current board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board and the id of the task.
    /// - Returns: The task, or `nil` when no live task has the id.
    /// - Throws: An error of `Query.board` or of `Board.task`.
    func task(context: KanbanContext, arguments: RootTaskArguments) async throws(KanbanError) -> TaskObject? {
        try await board(context: context, arguments: BoardArguments(id: arguments.board))?
            .task(context: context, arguments: NodeArguments(id: arguments.id))
    }

    /// Resolves `Query.searchTasks` (catalog contract): `Board.searchTasks` of the board that `board` names, or of the
    /// current board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board, the query, the filter, the page size, and the cursor.
    /// - Returns: The page.
    /// - Throws: An error of `Query.board` or of `Board.searchTasks`. ``KanbanError/unreadableBoard(reference:)`` when the
    ///   board gives no view.
    func searchTasks(context: KanbanContext, arguments: SearchTasksArguments) async throws -> SearchRowPage<TaskHit> {
        try await readableBoard(arguments.board, context: context).searchTasks(context: context, arguments: arguments)
            ?? SearchRowPage(page: Page(items: [], nextCursor: nil, cursors: [], total: 0), rows: [])
    }

    /// Gives the board of a root field that must not give `null` (catalog contract: `<Noun>Page!`). A board that gives
    /// no view, for example a related board that cannot be read, gives an error, never an empty page that looks like
    /// a board with no task. `Query.board` gives `null` and the warning `BOARD_UNREADABLE` for the same board.
    ///
    /// - Parameters:
    ///   - reference: The `board` argument, or `nil` for the current board.
    ///   - context: The context of the call.
    /// - Returns: The board.
    /// - Throws: An error of `Query.board`, and ``KanbanError/unreadableBoard(reference:)`` when the board gives no
    ///   view.
    private func readableBoard(_ reference: String?, context: KanbanContext) async throws(KanbanError) -> BoardObject {
        guard let board = try await board(context: context, arguments: BoardArguments(id: reference)) else {
            throw .unreadableBoard(reference: reference ?? "")
        }
        return board
    }
}
