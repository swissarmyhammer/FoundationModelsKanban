import Foundation
import FoundationModelsMetadataRegistry

/// The query of one call: the text of a `filter` or a `query` argument, read by FoundationModelsMetadataRegistry.
///
/// `QUERY.md` of the registry is the one definition of the syntax. This package has no parser and no test of its own:
/// it gives a ``NodeSearchItem`` for each node, and the registry applies the query. `Board.tasks`, `Board.nextTask`, the
/// `tasks` fields of `Column`, `Actor`, and `Tag`, `Board.history`, `Change.updates`, and `Subscription.changes` test
/// one node at a time, so each plain word is a test of the text. `Board.searchTasks` ranks, so a plain word of its query only
/// ranks; a plain word of its filter is a test. Thus the two can give different tasks for a query with a plain word.
struct BoardQuery: Sendable {
    /// The parsed query.
    let query: SearchQuery

    /// Makes the query of a call.
    ///
    /// - Parameter query: The parsed query.
    private init(_ query: SearchQuery) {
        self.query = query
    }

    /// Parses the text of a `filter` or a `query` argument.
    ///
    /// - Parameter text: The text, for example `#bug @alice`.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when the text is empty or does not parse.
    init(parsing text: String) throws(KanbanError) {
        do {
            query = try SearchQuery(parsing: text, timeZone: .current)
        } catch {
            throw .query(error)
        }
    }

    /// Parses the `filter` argument of a call. A filter that is `nil`, empty, or only white space is no filter, the
    /// same as in `SearchQuery.listPage` of the registry, so each list, `nextTask`, `history`, `changes`, and the
    /// filter of `searchTasks` read a blank filter in one way.
    ///
    /// - Parameter text: The text of the filter, or `nil`.
    /// - Returns: The query, or `nil` for no filter.
    /// - Throws: ``KanbanError/query(_:)`` (`INVALID_QUERY`) when a text that is not blank does not parse.
    static func filter(_ text: String?) throws(KanbanError) -> BoardQuery? {
        guard let text, !text.allSatisfy(\.isWhitespace) else {
            return nil
        }
        return try BoardQuery(parsing: text)
    }

    /// Makes the query that gives the nodes with a cross reference to one node.
    ///
    /// - Parameter uri: The URI of the node, for example of a column.
    init(referringTo uri: NodeURI) {
        let key = uri.ref.nodeType.pathSegment
        let term = SearchQuery.Term(
            text: "\(key):\(uri)",
            test: .field(key: key, value: uri.description)
        )
        self.init(SearchQuery(expression: .term(term), timeZone: .current))
    }

    /// Joins some queries: a node must pass each of them.
    ///
    /// - Parameter queries: The queries of a call. A `nil` is an argument that the call does not give.
    /// - Returns: The one query, or `nil` when the call gives none.
    static func all(of queries: BoardQuery?...) -> BoardQuery? {
        let parts = queries.compactMap(\.self).map(\.query.expression)
        guard !parts.isEmpty else {
            return nil
        }
        // An "and" of one part is the part, and an "and" in an "and" is one "and".
        return BoardQuery(SearchQuery(expression: .and(parts), timeZone: .current))
    }
}

extension BoardQuery? {
    /// Tells if a node passes the query of a call, with no index and no ranking.
    ///
    /// The registry gives the default of each catalog: a task in the Trash is hidden unless the query names the key
    /// `trashed` (`QUERY.md`). So this package writes no default query.
    ///
    /// - Parameters:
    ///   - item: The item of the node.
    ///   - showsTrash: `true` when the default does not apply, so a task in the Trash can pass. The query then uses
    ///     `SearchQuery.matches(_:)`, the test of the registry with no default, as the change feed needs it.
    /// - Returns: `true` when the node passes. With no query, only the default applies.
    func matches(_ item: NodeSearchItem, showingTrash showsTrash: Bool = false) -> Bool {
        let query = self?.query ?? SearchQuery(expression: .and([]), timeZone: .current)
        return showsTrash ? query.matches(item) : query.matches(item, defaultQuery: nil)
    }
}
