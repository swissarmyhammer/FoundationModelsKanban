extension KanbanResolver {
    /// Resolves `Query.tasks` (catalog contract): `Board.tasks` of the board that `board` names, or of the current
    /// board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board, the filter, the page size, and the cursor.
    /// - Returns: The page, or `nil` in a run that the engine runs again after it loads the board.
    /// - Throws: An error of `Query.board` or of `Board.tasks`.
    func tasks(context: KanbanContext, arguments: TasksArguments) async throws(KanbanError) -> TaskConnection? {
        try await board(context: context, arguments: BoardArguments(id: arguments.board))?
            .tasks(context: context, arguments: arguments)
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
    /// - Returns: The page, or `nil` in a run that the engine runs again after it loads the board.
    /// - Throws: An error of `Query.board` or of `Board.searchTasks`.
    func searchTasks(context: KanbanContext, arguments: SearchTasksArguments) async throws -> TaskSearchPage? {
        try await board(context: context, arguments: BoardArguments(id: arguments.board))?
            .searchTasks(context: context, arguments: arguments)
    }
}
