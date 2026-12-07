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
    /// The default query of a board: a deleted task is hidden. A query that names the key `deleted`, for example
    /// `is:deleted`, turns it off.
    static let defaultQuery = SearchQuery(
        expression: .term(
            SearchQuery.Term(text: "not:deleted", test: .isNotTrue(key: NodeSearchItem.Key.deleted))
        ),
        timeZone: .current
    )

    /// A correct query, for the error of a query that does not parse.
    static let example = "#bug @alice"

    /// The parsed query.
    let query: SearchQuery

    /// Makes the query of a call.
    ///
    /// - Parameter query: The parsed query.
    private init(_ query: SearchQuery) {
        self.query = query
    }

    /// Parses the text of a call.
    ///
    /// - Parameter text: The text, for example `#bug @alice`.
    /// - Throws: ``KanbanError/invalidFilter(filter:position:detail:example:)`` when the text is empty or does not
    ///   parse.
    init(parsing text: String) throws(KanbanError) {
        do {
            query = try SearchQuery(parsing: text, timeZone: .current)
        } catch {
            throw .invalidFilter(
                filter: text,
                position: error.position,
                detail: Self.detail(of: error),
                example: Self.example
            )
        }
    }

    /// Parses the `query` argument of a search.
    ///
    /// - Parameter text: The text, for example `login #bug`.
    /// - Throws: ``KanbanError/invalidQuery(query:position:detail:example:)`` when the text is empty or does not parse.
    init(parsingSearch text: String) throws(KanbanError) {
        do {
            query = try SearchQuery(parsing: text, timeZone: .current)
        } catch {
            throw .invalidQuery(
                query: text,
                position: error.position,
                detail: Self.detail(of: error),
                example: Self.example
            )
        }
    }

    /// Gives the text of a parse error with no period at its end, because the message of the error adds one.
    ///
    /// - Parameter error: The parse error.
    /// - Returns: The text.
    private static func detail(of error: SearchQueryError) -> String {
        let text = error.localizedDescription
        return text.hasSuffix(".") ? String(text.dropLast()) : text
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

    /// `true` when a term of the query names the key of the default query, for example `is:deleted` or
    /// `not:deleted`. Then the default query does not apply.
    var namesDeleted: Bool {
        query.expression.terms.contains { term in
            switch term.test {
            case .field(let key, _), .dates(let key, _), .isTrue(let key), .isNotTrue(let key):
                key == NodeSearchItem.Key.deleted
            case .word, .phrase, .reference:
                false
            }
        }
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
    /// - Parameters:
    ///   - item: The item of the node.
    ///   - showsDeleted: `true` when the default query does not apply.
    /// - Returns: `true` when the node passes. With no query, only the default query applies.
    func matches(_ item: NodeSearchItem, showingDeleted showsDeleted: Bool = false) -> Bool {
        let defaultQuery = showsDeleted ? nil : BoardQuery.defaultQuery
        guard let query = self?.query else {
            return defaultQuery?.matches(item) ?? true
        }
        return query.matches(item, defaultQuery: defaultQuery)
    }
}
