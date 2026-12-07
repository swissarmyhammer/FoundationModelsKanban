import Foundation
import FoundationModelsMetadataRegistry

/// The name check of the filter agent (divergence.md §17 and §33): a filter passes only when it parses, has no plain
/// word, and each name in it names a node of the board.
///
/// English text parses as plain words, so a plain word tells that the text is not a filter. A phrase in quotes passes:
/// it is the way to search for words with no model.
///
/// The registry parses the filter and finds each name (``BoardQuery``), so the check reads a name as a task list reads
/// it. A name passes when a node of the board has it as an id, or when an item of the board matches the term, for
/// example a task with an assignee of a different board. The name of a virtual tag and the slug of the caller actor also
/// pass. The caller passes also when it is not yet an actor of the board: then "my tasks" is a filter that selects no
/// task. A URL of a different board passes, because the check does not read other boards. A deleted tag, actor, or
/// column does not pass, and a deleted task passes, because `is:deleted` shows it.
///
/// A name that names nothing gives `INVALID_FILTER` at the term, with the nearest name of the board, for example
/// ``"no tag named `urgnt`; the nearest tag is `urgent`"``. The filter of a task list does not use this check: there, a
/// name that names nothing gives no task.
struct FilterNameCheck {
    /// The largest edit distance from a name to a name of the board that the message gives as the nearest name.
    static let nearDistanceLimit = 2

    /// The node type that the value of a key names, by the key in lower case. The key `id` and a term with `@` can name
    /// a node of each type.
    private static let nodeTypes: [String: PatchNodeType] = [
        SearchMetadata.Key.tags: .tag,
        PatchNodeType.tag.pathSegment: .tag,
        PatchNodeType.column.pathSegment: .column,
        PatchNodeType.actor.pathSegment: .actor,
        NodeSearchItem.Role.assignee: .actor,
        NodeSearchItem.Role.author: .actor,
        PatchNodeType.task.pathSegment: .task,
        NodeSearchItem.Role.dependency.lowercased(): .task,
        PatchNodeType.comment.pathSegment: .comment,
    ]

    /// The key of the current board. A URL with a different key names a node that the check does not read.
    private let boardKey: String

    /// The nodes that a filter can name, each with its item.
    private let nodes: [(node: Node, item: NodeSearchItem)]

    /// The slug of the session actor of the call, or `nil` when the call has no caller actor. The vocabulary tells the
    /// model to write `@<slug>` for "me" (``FilterVocabulary``).
    private let callerSlug: String?

    /// Makes the name check of one board.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - caller: The session actor of the call, or `nil` when the call has no caller actor.
    init(over view: BoardView, for caller: SessionActor?) {
        boardKey = view.boardKey
        callerSlug = caller?.ref.localID
        nodes = view.graph.allSlots.compactMap { slot in
            guard let node = view.graph.node(at: slot),
                !(node.state.fields.isDeleted && node.state is any SlugNamedState)
            else {
                return nil
            }
            return (node, NodeSearchItem(of: node, at: slot, in: view))
        }
    }

    /// Parses a filter, and checks each term.
    ///
    /// - Parameter filter: The text of the filter, for example `#bug @alice !#DONE`.
    /// - Throws: ``KanbanError/invalidFilter(filter:position:detail:example:)`` when the filter does not parse, or at
    ///   the first term that is a plain word or whose name names nothing.
    func check(_ filter: String) throws(KanbanError) {
        let query = try BoardQuery(parsing: filter).query
        var rest = filter.startIndex..<filter.endIndex
        for term in query.expression.terms {
            // A term has no position. The terms are in the order of the text, so the search starts after the last term.
            // A term with quotes can differ from its text: then the error is at the rest of the filter.
            let found = filter.range(of: term.text, range: rest)
            if let problem = problem(of: term) {
                throw error(problem, at: found ?? rest, of: term, in: filter)
            }
            rest = (found?.upperBound ?? rest.lowerBound)..<filter.endIndex
        }
    }
}

// MARK: - Problems

extension FilterNameCheck {
    /// The problem of a term.
    private enum Problem {
        /// The term is a plain word.
        case plainWord

        /// The name of the term names no node. The type is the node type that the term names, or `nil` for each type.
        case unknownName(String, type: PatchNodeType?)
    }

    /// Finds the problem of a term.
    ///
    /// - Parameter term: The term.
    /// - Returns: The problem, or `nil` when the term passes.
    private func problem(of term: SearchQuery.Term) -> Problem? {
        switch term.test {
        case .word:
            return .plainWord
        case .reference(let name):
            return isKnown(name, as: nil, in: term) ? nil : .unknownName(name, type: nil)
        case .field(let key, let name):
            let type = Self.nodeTypes[key]
            guard type != nil || key == SearchMetadata.Key.id else {
                return nil
            }
            return isKnown(name, as: type, in: term) ? nil : .unknownName(name, type: type)
        case .phrase, .dates, .isTrue, .isNotTrue:
            return nil
        }
    }

    /// Tells if the name of a term names a node.
    ///
    /// - Parameters:
    ///   - name: The name as the term writes it: an id, a name, or a URL.
    ///   - type: The node type that the term names, or `nil` for each type.
    ///   - term: The term.
    /// - Returns: `true` when the name names a node.
    private func isKnown(_ name: String, as type: PatchNodeType?, in term: SearchQuery.Term) -> Bool {
        let uri = try? NodeURI(parsing: name)
        if let uri, uri.localRef(inBoard: boardKey) == nil {
            return true
        }
        if type == .tag, VirtualTag(named: name) != nil {
            return true
        }
        if type == .actor || type == nil, let callerSlug {
            let slug = uri.map { uri in uri.ref.nodeType == .actor ? uri.ref.localID : nil } ?? name
            if slug?.caseInsensitiveCompare(callerSlug) == .orderedSame {
                return true
            }
        }
        let id = SearchQuery.Term(text: name, test: .field(key: SearchMetadata.Key.id, value: name))
        return nodes.contains { node, item in
            (type == nil || node.ref.nodeType == type) && Self.matches(id, item) || Self.matches(term, item)
        }
    }

    /// Tells if an item passes one term.
    ///
    /// - Parameters:
    ///   - term: The term.
    ///   - item: The item.
    /// - Returns: `true` when the item passes.
    private static func matches(_ term: SearchQuery.Term, _ item: NodeSearchItem) -> Bool {
        SearchQuery(expression: .term(term), timeZone: .current).matches(item, defaultQuery: nil)
    }

    /// Makes the error of a term.
    ///
    /// - Parameters:
    ///   - problem: The problem of the term.
    ///   - range: The place of the term in the filter.
    ///   - term: The term.
    ///   - filter: The full filter.
    /// - Returns: The `INVALID_FILTER` error, with the place in characters. Its example is the filter with the nearest
    ///   name, or a general example when no name is near.
    private func error(
        _ problem: Problem,
        at range: Range<String.Index>,
        of term: SearchQuery.Term,
        in filter: String
    ) -> KanbanError {
        let detail: String
        var example = BoardQuery.example
        switch problem {
        case .plainWord:
            detail = "`\(term.text)` is a plain word; to search for words, write a phrase in quotes"
        case .unknownName(let name, let type):
            let noun = type?.pathSegment ?? "node"
            if let nearest = nearestName(to: name, ofType: type) {
                detail = "no \(noun) named `\(name)`; the nearest \(noun) is `\(nearest)`"
                if let nameRange = filter.range(of: name, range: range) {
                    example = filter.replacingCharacters(in: nameRange, with: nearest)
                }
            } else {
                detail = "no \(noun) named `\(name)`"
            }
        }
        let start = filter.distance(from: filter.startIndex, to: range.lowerBound)
        let end = filter.distance(from: filter.startIndex, to: range.upperBound)
        return .invalidFilter(filter: filter, position: start..<end, detail: detail, example: example)
    }

    /// Finds the near name of the board with the smallest edit distance to a name.
    ///
    /// - Parameters:
    ///   - name: The name as the term writes it.
    ///   - type: The node type that the term names, or `nil` for each type.
    /// - Returns: The slug of a tag, an actor, or a column, or the name of a virtual tag. `nil` when the smallest
    ///   distance is more than ``nearDistanceLimit``, or is not less than the length of the name.
    private func nearestName(to name: String, ofType type: PatchNodeType?) -> String? {
        let key = Slug.normalizedText(of: name)
        let slugs = nodes.filter { node, _ in type == nil || node.ref.nodeType == type }
            .compactMap { node, _ in node.state as? any SlugNamedState }
            .map { state in (name: state.slug, keys: [state.slug, Slug.normalizedText(of: state.name)]) }
            .sorted { first, second in first.name < second.name }
        let virtualTags = type == .tag
            ? VirtualTag.allCases.map { tag in (name: tag.rawValue, keys: [tag.rawValue.lowercased()]) } : []
        return (slugs + virtualTags)
            .map { candidate in
                (name: candidate.name, distance: candidate.keys.map(key.editDistance(to:)).min() ?? key.count)
            }
            .filter { candidate in
                candidate.distance <= Self.nearDistanceLimit && candidate.distance < key.count
            }
            .min { first, second in first.distance < second.distance }?
            .name
    }
}

extension SearchQuery.Expression {
    /// Each term, also an excluded one, in the order of the query.
    fileprivate var terms: [SearchQuery.Term] {
        switch self {
        case .term(let term): [term]
        case .and(let parts), .or(let parts): parts.flatMap(\.terms)
        case .not(let inner): inner.terms
        }
    }
}
