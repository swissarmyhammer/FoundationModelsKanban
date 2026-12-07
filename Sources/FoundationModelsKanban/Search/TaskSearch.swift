import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// The ranked search over the tasks of one board (plan.md §6.4, §12 item 6): the one search of
/// FoundationModelsMetadataRegistry over a ``NodeSearchItem`` for each task.
///
/// The search uses `MetadataSearcher` in `.retrieval` mode: BM25, trigram, and embedding cosine (only with an
/// embedder), fused with reciprocal rank fusion. `.selection` is not used, because it calls a language model and its
/// result changes from call to call. The searchers keep their indexes in memory only. The result is the tasks in their
/// order, with no score (decision of the user, 2026-12-06).
///
/// The search holds two searchers (divergence.md §16, L4). The keyword searcher has no embedder, so its update returns
/// as soon as its BM25 and trigram indexes are ready. With an embedder, the ``EmbeddedTaskCatalog`` updates a second
/// searcher in the background, and embeds again only the tasks that changed. A search uses the second searcher when
/// it holds the newest catalog. Until then, the search uses the keyword searcher.
///
/// ``KanbanGraph`` keeps one search for each board for its life. The commit session calls ``update(from:)`` after
/// the first load and after each change of the live graph.
///
/// When the embedder fails, the searcher falls back to BM25 and trigram, and it records the diagnostic with swift-log.
/// The search gives no error.
struct TaskSearch: Sendable {
    /// The searcher with no embedder over the catalog of the tasks, live and tombstoned.
    private let keywordSearcher: MetadataSearcher<NodeSearchItem>

    /// The searcher with the embedder and its background update loop, or `nil` for BM25 and trigram only.
    private let embeddedCatalog: EmbeddedTaskCatalog?

    /// Makes a search with an empty catalog. The search embeds nothing until the first update.
    ///
    /// - Parameter embedder: The embedder of the tasks and the queries, or `nil` for BM25 and trigram only.
    init(embeddingWith embedder: (any PooledEmbedding)?) {
        keywordSearcher = MetadataSearcher(items: [], mode: .retrieval, defaultQuery: BoardQuery.defaultQuery)
        embeddedCatalog = embedder.map(EmbeddedTaskCatalog.init(embeddingWith:))
    }

    /// Replaces the catalog with the tasks of a board, live and tombstoned, so that `is:deleted` can find
    /// a tombstone.
    ///
    /// The call returns when the BM25 and trigram indexes of the new catalog are ready. The embeddings of the tasks
    /// that changed are done in the background (``waitForEmbeddings()``). The catalog goes to the embedding loop
    /// first, so that no search uses the searcher with the embedder while it holds an older catalog.
    ///
    /// - Parameter view: The read view of the board.
    func update(from view: BoardView) async {
        let items = view.allTasks.map(NodeSearchItem.init(of:))
        await embeddedCatalog?.submit(items)
        await keywordSearcher.update(items: items)
    }

    /// Waits until the embeddings of the newest catalog are done, or until ``stopEmbedding()`` stopped them. A search
    /// with no embedder returns at once.
    func waitForEmbeddings() async {
        await embeddedCatalog?.waitForEmbeddings()
    }

    /// Cancels the embeddings in the background. After the call, each search uses the keyword searcher only. The
    /// engine calls it when it closes, so that no embedding runs after the host closed.
    func stopEmbedding() async {
        await embeddedCatalog?.stop()
    }

    /// Gives one page of the tasks that the query selects and ranks.
    ///
    /// The catalog gets the tasks of the view first. A virtual tag of a task can depend on a related board, which only
    /// the view of the call has. The searchers index only the tasks that changed.
    ///
    /// - Parameters:
    ///   - query: The query of the call.
    ///   - view: The read view of the board.
    ///   - first: The largest number of tasks of the page, 1 or more.
    ///   - after: The `nextCursor` of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/invalidSearchCursor(cursor:)`` when the cursor is not a cursor of this query.
    func page(for query: BoardQuery, in view: BoardView, first: Int, after: String?) async throws -> TaskSearchPage {
        let cursor = after.flatMap(SearchCursor.init)
        if let after, cursor == nil {
            throw KanbanError.invalidSearchCursor(cursor: after)
        }
        await update(from: view)
        do {
            let page = try await page(for: query.query, limit: first, after: cursor)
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

    /// Searches with the searcher with the embedder when it holds the newest catalog, or else with the keyword
    /// searcher.
    ///
    /// - Parameters:
    ///   - query: The query.
    ///   - limit: The largest number of hits.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: `SearchCursorMismatch` for a cursor of a different query.
    private func page(
        for query: SearchQuery,
        limit: Int,
        after cursor: SearchCursor?
    ) async throws -> SearchPage<NodeSearchItem> {
        if let page = try await embeddedCatalog?.pageOfNewestCatalog(for: query, limit: limit, after: cursor) {
            return page
        }
        return try await keywordSearcher.search(query: query, limit: limit, snippetLength: nil, cursor: cursor)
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
