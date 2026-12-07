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
    /// The searcher over the catalog of the tasks, live and tombstoned.
    private let searcher: MetadataSearcher<NodeSearchItem>

    /// Makes a search with an empty catalog. The search embeds nothing until the first update.
    ///
    /// - Parameter embedder: The embedder of the tasks and the queries, or `nil` for BM25 and trigram only.
    init(embeddingWith embedder: (any PooledEmbedding)?) {
        searcher = MetadataSearcher(
            items: [],
            mode: .retrieval,
            embedder: embedder
        )
    }

    /// Replaces the catalog with the tasks of a board, live and tombstoned, so that `is:deleted` can find
    /// a tombstone.
    ///
    /// Each search that starts after the call returns uses the new catalog. The embeddings of the tasks that changed
    /// are done in the background (``waitForEmbeddings()``).
    ///
    /// - Parameter view: The read view of the board.
    func update(from view: BoardView) async {
        await searcher.update(items: view.allTasks.map(NodeSearchItem.init(of:)))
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
    /// The filter only tests: each task must pass it, also each plain word in it, and it does not rank. The search gets
    /// the tasks that pass as the tasks that it can see, so the page is full when enough tasks pass. The default query
    /// (``BoardQuery/defaultQuery``) applies the same way, unless the query or the filter names its key.
    ///
    /// - Parameters:
    ///   - query: The query of the call.
    ///   - filter: The filter of the call, or `nil` for no filter.
    ///   - view: The read view of the board.
    ///   - first: The largest number of tasks of the page, 1 or more.
    ///   - after: The `nextCursor` of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/invalidSearchCursor(cursor:)`` when the cursor is not a cursor of this query.
    func page(
        for query: BoardQuery,
        filteredBy filter: BoardQuery?,
        in view: BoardView,
        first: Int,
        after: String?
    ) async throws -> TaskSearchPage {
        let cursor = after.flatMap(SearchCursor.init)
        if let after, cursor == nil {
            throw KanbanError.invalidSearchCursor(cursor: after)
        }
        await update(from: view)
        let showsDeleted = query.namesDeleted || filter?.namesDeleted == true
        let visible = Set(
            view.allTasks.map(NodeSearchItem.init(of:))
                .filter { item in filter.matches(item, showingDeleted: showsDeleted) }
                .map(\.id)
        )
        do {
            let page = try await searcher.search(
                query: query.query,
                limit: first,
                snippetLength: nil,
                cursor: cursor,
                visible: { id in visible.contains(id) }
            )
            let tasks = Dictionary(uniqueKeysWithValues: view.allTasks.map { task in (task.id.text, task) })
            return TaskSearchPage(
                items: page.hits.compactMap { hit in tasks[hit.id].map(TaskHit.init(task:)) },
                nextCursor: page.next?.description,
                unknownKeys: page.unknownKeys
            )
        } catch is SearchCursorMismatch {
            throw KanbanError.invalidSearchCursor(cursor: after ?? "")
        }
    }
}

/// One page of a search, as the GraphQL `TaskSearchPage` type.
struct TaskSearchPage: Sendable {
    /// The tasks that the search found, the best match first.
    let items: [TaskHit]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the query that no task has.
    let unknownKeys: [String]
}

/// One task that a search found, as the GraphQL `TaskHit` type (plan.md §6.4, result). It has no score.
struct TaskHit: Sendable {
    /// The task.
    let task: TaskObject
}
