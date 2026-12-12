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

    /// The gate of the steps of this search: a catalog update, and the update and the search of one call
    /// (``page(for:filteredBy:in:first:after:)``). A step runs while it holds the gate, so a search never finds the
    /// catalog of a different state of the board (divergence.md §59). A test reads it to prove the waits.
    let exclusion = SerialGate()

    /// Makes a search with an empty catalog. The search embeds nothing until the first update.
    ///
    /// The searcher gets the plural `tasks` and the group `kanban` (``KanbanGraph/endpointName``), so the registry
    /// refuses a search whose query or filter asks for the Trash (`is:trashed`): it throws `SearchQueryError` with the
    /// corrective of `Trash.searchCorrective(group:)`, which names `list(filter: "is:trashed")` in the group `kanban`
    /// through the `graphql` tool. A model has no `list tasks` operation, so the corrective does not name one.
    ///
    /// - Parameter embedder: The embedder of the tasks and the queries, or `nil` for BM25 and trigram only.
    init(embeddingWith embedder: (any PooledEmbedding)?) {
        searcher = MetadataSearcher(
            items: [],
            mode: .retrieval,
            embedder: embedder,
            nouns: KanbanNoun.taskNouns,
            trashGroup: KanbanGraph.endpointName
        )
    }

    /// Replaces the catalog with the live tasks of a board. A task in the Trash is not in the index.
    ///
    /// Each search that starts after the call returns uses the new catalog. The embeddings of the tasks that changed
    /// are done in the background (``waitForEmbeddings()``). The update waits for the step of a search that runs now
    /// (``exclusion``), and it is not stopped by a cancel, because the commit that calls it already wrote.
    ///
    /// - Parameter view: The read view of the board.
    func update(from view: BoardView) async {
        await exclusion.run(inSlot: {
            await indexTasks(of: view)
        })
    }

    /// Replaces the catalog of the searcher with the live tasks of a view. It does not take ``exclusion``: the caller
    /// is a step that already holds the gate (``update(from:)`` and ``searchStep(for:filteredBy:in:first:after:)``), and
    /// taking the gate again would wait for itself.
    ///
    /// - Parameter view: The read view of the board.
    private func indexTasks(of view: BoardView) async {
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
    /// `search` field of a catalog group. It also gives the row of the unified search of each item. The search asks for
    /// no snippet, so the `snippet` of each row is `nil`. The filter only tests: each task must pass it, also each plain
    /// word in it, and it does not rank. The registry applies it before the rank and the limit, so the page is full when
    /// enough tasks pass. The cursor holds the two queries and the list of the board (``list(of:)``), so a cursor of
    /// another board gives `INVALID_CURSOR`.
    ///
    /// The tasks that the plain words and the phrases of the query find come first, the best match first. The other
    /// tasks of the result follow, the newest `updated` first.
    ///
    /// `unknownKeys` and `total` follow the texts of the shared page type (``sharedPage(of:isFirst:)``).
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
    ) async throws -> SearchRowPage<TaskHit> {
        do {
            return try await exclusion.runUnlessCancelled(inSlot: {
                try await searchStep(for: query, filteredBy: filter, in: view, first: first, after: after)
            })
        } catch is CancellationError {
            throw CallCancellation.cancelError
        }
    }

    /// Does the update and the search of ``page(for:filteredBy:in:first:after:)``, while the caller holds
    /// ``exclusion``.
    ///
    /// - Parameters:
    ///   - query: The query of the call.
    ///   - filter: The filter of the call, or `nil` for no filter.
    ///   - view: The read view of the board.
    ///   - first: The largest number of tasks of the page, 1 or more.
    ///   - after: The `nextCursor` of the page before, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: The errors of ``page(for:filteredBy:in:first:after:)``.
    private func searchStep(
        for query: BoardQuery,
        filteredBy filter: BoardQuery?,
        in view: BoardView,
        first: Int,
        after: String?
    ) async throws -> SearchRowPage<TaskHit> {
        await indexTasks(of: view)
        let tasks = Dictionary(uniqueKeysWithValues: view.liveTasks.map { task in (task.id.text, task) })
        do {
            let page = try await searcher.searchPage(
                query: query.query,
                filter: filter?.query,
                first: first,
                after: after,
                list: Self.list(of: view),
                snippet: nil,
                // No other step of this search runs while this step runs, so the catalog holds the tasks of this view.
                // The test hides each task that the view does not show.
                visible: { id in tasks[id] != nil }
            )
            let hits = page.map { hit in
                guard let task = tasks[hit.item.id] else {
                    preconditionFailure("The search gave the task \(hit.item.id), which is not visible in the view")
                }
                return TaskHit(task: task)
            }
            return SearchRowPage(
                page: Self.sharedPage(of: hits, isFirst: after == nil),
                rows: page.items.map { hit in hit.row(noun: KanbanNoun.taskNoun) }
            )
        } catch let error as PageError {
            throw KanbanError.page(error)
        } catch let error as SearchQueryError {
            throw KanbanError.query(error)
        }
    }

    /// Gives a page of the registry the `unknownKeys` and the `total` that the texts of the shared page type say
    /// (`GraphQLPage.unknownKeysText` and `GraphQLPage.totalText`).
    ///
    /// - `unknownKeys`: the registry gives the keys of the query and of the filter on each page, in the order of the
    ///   query. Only an empty first page keeps them, sorted.
    /// - `total`: the registry counts the matches of this page and of the pages after it. Only on the first page is that
    ///   the count of all matches. A later page cannot count them with no second search, so its `total` is `nil`.
    ///
    /// - Parameters:
    ///   - page: The page of the registry.
    ///   - isFirst: `true` for the first page: the call gave no `after`.
    /// - Returns: The page with the same items and cursors.
    private static func sharedPage<Item: Sendable>(of page: Page<Item>, isFirst: Bool) -> Page<Item> {
        guard !isFirst else {
            return page.withUnknownKeys(page.items.isEmpty ? page.unknownKeys : [])
        }
        // Only the `init` of a page can leave out `total`, and it takes the cursor after each item.
        // `cursor(afterShowing:)` gives each cursor that a caller can read. For the last item it gives `nextCursor`,
        // which is `nil` on the last page. No caller can read the cursor after the last item, so it is empty then.
        let cursors = page.items.indices.map { index in page.cursor(afterShowing: index + 1) ?? "" }
        return Page(items: page.items, nextCursor: page.nextCursor, cursors: cursors)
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

/// One task that a search found, as the GraphQL `TaskHit` type (plan.md §6.4, result). It has no score.
struct TaskHit: Sendable {
    /// The task.
    let task: TaskObject
}
