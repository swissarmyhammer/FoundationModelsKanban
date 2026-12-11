import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// The ranked search over the tasks of one board (plan.md §6.4, §12 item 6): the one search of
/// FoundationModelsMetadataRegistry over a ``NodeSearchItem`` for each task.
///
/// The search uses `MetadataSearcher` in `.retrieval` mode, so it calls no language model, and its result does not
/// change from call to call. The registry ranks the short metadata and the long text of a task (`QUERY.md`). The
/// searcher keeps its index in memory only. The result is the tasks in their order, with no score (decision of the
/// user, 2026-12-06).
///
/// No search waits for the embeddings. Until they are done, and when the embedder fails, the keyword signals rank.
///
/// ``KanbanGraph`` keeps one search for each board for its life. The commit session calls ``update(from:)`` after
/// the first load and after each change of the live graph.
struct TaskSearch: Sendable {
    /// The searcher over the catalog of the live tasks.
    private let searcher: MetadataSearcher<NodeSearchItem>

    /// Makes a search with an empty catalog. The search embeds nothing until the first update.
    ///
    /// The searcher gets the plural `tasks`, so the registry refuses a search whose query or filter asks for the
    /// Trash (`is:trashed`): it throws `SearchQueryError` with the corrective of `Trash.searchCorrective(nouns:)`.
    /// The Trash is a list: `tasks(filter: "is:trashed")`.
    ///
    /// - Parameter embedder: The embedder of the tasks and the queries, or `nil` for BM25 and trigram only.
    init(embeddingWith embedder: (any PooledEmbedding)?) {
        searcher = MetadataSearcher(
            items: [],
            mode: .retrieval,
            embedder: embedder,
            nouns: KanbanNoun.taskNouns
        )
    }

    /// Replaces the catalog with the live tasks of a board. A task in the Trash is not in the index.
    ///
    /// Each search that starts after the call returns uses the new catalog. The embeddings of the tasks that changed
    /// are done in the background (``waitForEmbeddings()``).
    ///
    /// - Parameter view: The read view of the board.
    func update(from view: BoardView) async {
        await searcher.update(items: view.liveTasks.map(NodeSearchItem.init(of:)))
    }

    /// Waits until the embeddings of the newest catalog are done. A search with no embedder returns at once. Only a
    /// test needs the wait.
    func waitForEmbeddings() async {
        await searcher.waitForEmbeddings()
    }

    /// Gives one page of the tasks that the query selects and ranks.
    ///
    /// The catalog gets the tasks of the view first. A virtual tag of a task can depend on a related board, which only
    /// the view of the call has. The searcher indexes only the tasks that changed.
    ///
    /// The page is the standard page of the registry (`MetadataSearcher.searchPage`), the one form of the standard
    /// `search` field of a catalog group. It also gives the row of the unified search of each item, and the total. The
    /// search asks for no snippet, so the `snippet` of each row is `nil`. The filter only tests: each task must pass
    /// it, also each plain word in it, and it does not rank. The registry applies it before the rank and the limit, so
    /// the page is full when enough tasks pass. The cursor holds the two queries and the list of the board
    /// (``list(of:)``), so a cursor of another board gives `INVALID_CURSOR`. `unknownKeys` has the keys of the two
    /// queries.
    ///
    /// - Parameters:
    ///   - query: The query of the call.
    ///   - filter: The filter of the call, or `nil` for no filter.
    ///   - view: The read view of the board.
    ///   - first: The largest number of tasks of the page, 1 or more.
    ///   - after: The `nextCursor` of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` with ``PageError/invalidCursor`` when the cursor is not a cursor of this query
    ///   and this board. ``KanbanError/query(_:)`` (`INVALID_QUERY`) when the query or the filter asks for the Trash.
    func page(
        for query: BoardQuery,
        filteredBy filter: BoardQuery?,
        in view: BoardView,
        first: Int,
        after: String?
    ) async throws -> TaskSearchPage {
        // The same as ``update(from:)``, with a cancellation point for each task. The update of the search after a
        // commit has no point.
        let items = try view.liveTasks.map { task throws(KanbanError) in
            try CallCancellation.checkPoint()
            return NodeSearchItem(of: task)
        }
        await searcher.update(items: items)
        do {
            let page = try await searcher.searchPage(
                query: query.query,
                filter: filter?.query,
                first: first,
                after: after,
                list: Self.list(of: view),
                snippet: nil
            )
            let tasks = Dictionary(uniqueKeysWithValues: view.liveTasks.map { task in (task.id.text, task) })
            // A hit and its row are kept or dropped together, so the rows are in the order of the items.
            let found = page.items.compactMap { hit in
                tasks[hit.item.id].map { task in (TaskHit(task: task), hit.row(noun: KanbanNoun.taskNoun)) }
            }
            return TaskSearchPage(
                items: found.map(\.0),
                rows: found.map(\.1),
                nextCursor: page.nextCursor,
                unknownKeys: page.unknownKeys,
                total: page.total
            )
        } catch let error as PageError {
            throw KanbanError.page(error)
        } catch let error as SearchQueryError {
            throw KanbanError.query(error)
        }
    }

    /// Gives the identity of the search of a board: `Board.searchTasks` of that board. `Query.searchTasks` is the
    /// same list, because it gives `Board.searchTasks` of the board that it names.
    ///
    /// - Parameter view: The read view of the board.
    /// - Returns: The list, with the key of the board as its one part.
    private static func list(of view: BoardView) -> PageList {
        PageList(KanbanNoun.searchField, parts: [view.boardKey])
    }
}

/// One page of a search, as the GraphQL `TaskSearchPage` type.
struct TaskSearchPage: Sendable {
    /// The tasks that the search found, the best match first.
    let items: [TaskHit]

    /// The row of the unified search of each item (`SearchHit.row(noun:)` of the registry, the shared `SearchRow` of
    /// FoundationModelsExtras), in the order of ``items``, with the singular noun `task` of the noun table.
    let rows: [SearchRow]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query that no task has.
    let unknownKeys: [String]

    /// The count of the tasks that match the query and the filter: `Page.total` of the page of the registry. The
    /// optional type makes the GraphQL field nullable, as the shared page type has it.
    let total: Int?
}

/// One task that a search found, as the GraphQL `TaskHit` type (plan.md §6.4, result). It has no score.
struct TaskHit: Sendable {
    /// The task.
    let task: TaskObject
}
