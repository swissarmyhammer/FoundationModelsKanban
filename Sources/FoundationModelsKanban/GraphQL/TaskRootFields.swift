extension KanbanResolver {
    /// Resolves `Query.tasks` (catalog contract): `Board.tasks` of the board that `board` names, or of the current
    /// board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board, the filter, the page size, and the cursor.
    /// - Returns: The page.
    /// - Throws: An error of `Query.board` or of `Board.tasks`. ``KanbanError/notFound(type:reference:)`` when the
    ///   board gives no view, for example a related board that cannot be read.
    func tasks(context: KanbanContext, arguments: TasksArguments) async throws(KanbanError) -> TaskPage {
        // The field is not null (catalog contract: `<Noun>Page!`). A board that gives no view, for example a related
        // board that cannot be read, gives an error, never an empty page that looks like a board with no task. This is
        // the rule of `BoardStore.loadedView(ofBoard:)` for each field that must not give null.
        guard let board = try await board(context: context, arguments: BoardArguments(id: arguments.board)) else {
            throw .notFound(type: .board, reference: arguments.board ?? "")
        }
        return try board.tasks(context: context, arguments: arguments) ?? TaskPage(items: [], nextCursor: nil, unknownKeys: [])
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
    /// - Throws: An error of `Query.board` or of `Board.searchTasks`. ``KanbanError/notFound(type:reference:)`` when the
    ///   board gives no view.
    func searchTasks(context: KanbanContext, arguments: SearchTasksArguments) async throws -> TaskSearchPage {
        // The field is not null (catalog contract). A board that gives no view gives an error, as `tasks` does.
        guard let board = try await board(context: context, arguments: BoardArguments(id: arguments.board)) else {
            throw KanbanError.notFound(type: .board, reference: arguments.board ?? "")
        }
        return try await board.searchTasks(context: context, arguments: arguments)
            ?? TaskSearchPage(items: [], nextCursor: nil, unknownKeys: [])
    }
}
