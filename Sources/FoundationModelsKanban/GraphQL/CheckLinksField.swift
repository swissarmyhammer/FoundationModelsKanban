import FoundationModelsExtras
import Graphiti

/// The arguments of `Query.checkLinks` (divergence.md M9): the boards whose links to check, and the page.
struct CheckLinksArguments: Codable, Sendable {
    /// The boards whose links to check: each a board key, a repo directory name, a path, or the URI of a board. `nil`
    /// or an empty list checks the current board.
    let boards: [String]?

    /// The most links of the page, or `nil` for ``ListPaging/defaultSize``. A value below 1 gives `INVALID_PAGE_SIZE`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

extension KanbanResolver {
    /// Resolves `Query.checkLinks`: one page of the stored links of the named boards, each with its class
    /// (divergence.md M9). The field reads only, and writes nothing.
    ///
    /// The order is a keyset: the key of the board, the URI of the task that holds the link, the field, the URI of
    /// the target, and then the count of the same link before it (``CountedLinkCheck``).
    /// The identity of the list is the set of the keys of the checked boards, so that two refs that name one board
    /// give one list.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The boards to check, and the page. No `boards` checks the current board.
    /// - Returns: The page. It is empty in a run that the engine runs again after it loads a board. The optional type
    ///   makes the GraphQL field nullable, so that an error gives `null` for this field only.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for a board ref.
    ///   ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func checkLinks(
        context: KanbanContext,
        arguments: CheckLinksArguments
    ) async throws(KanbanError) -> Page<LinkCheck>? {
        let checked = try await context.store.linkChecks(ofBoards: arguments.boards)
        return try KanbanPaging.sortedPage(
            of: CountedLinkCheck.counted(checked?.links ?? []),
            id: \.pageID,
            list: PageList(kind: .checkLinks, parts: (checked?.boards ?? []).sorted()),
            orderValue: { link in .text(link.orderText) },
            arguments: arguments
        )
        .map(\.check)
    }
}

/// One link of the list of `Query.checkLinks`, with the number of the same links before it, for the keyset of the
/// pages. A body can hold one task URL two times, so the board, the task, the field, and the target alone do not make
/// the id of a link unique.
private struct CountedLinkCheck: Sendable {
    /// The text between two parts of ``orderText``: a line break, which no part holds.
    static let orderSeparator = "\n"

    /// The checked link.
    let check: LinkCheck

    /// The number of links before this link in the list that have the same ``orderText``: 0 for the first one.
    let occurrence: Int

    /// The order text of the link: the key of the board, the URI of the task that holds the link, the field, and the
    /// URI of the target.
    var orderText: String {
        Self.orderText(of: check)
    }

    /// The id of the link in the pages, after its ``orderText``: its ``occurrence``, as a text that sorts as the
    /// number.
    var pageID: String {
        KanbanPaging.sortableHex(UInt64(occurrence))
    }

    /// Gives the order text of a checked link.
    ///
    /// - Parameter check: The checked link.
    /// - Returns: The key of the board, the URI of the task, the field, and the URI of the target, joined by
    ///   ``orderSeparator``.
    static func orderText(of check: LinkCheck) -> String {
        [check.board, check.node.text, check.field.rawValue, check.target].joined(separator: orderSeparator)
    }

    /// Gives each link its ``occurrence``: the number of links before it with the same order text.
    ///
    /// - Parameter links: The checked links.
    /// - Returns: The counted links, in the same order.
    static func counted(_ links: [LinkCheck]) -> [CountedLinkCheck] {
        var counts: [String: Int] = [:]
        return links.map { link in
            let text = orderText(of: link)
            let occurrence = counts[text, default: 0]
            counts[text] = occurrence + 1
            return CountedLinkCheck(check: link, occurrence: occurrence)
        }
    }
}

extension BoardStore {
    /// Checks each stored link of some boards (divergence.md M9): the `dependsOn` edges, the assignee URIs, and the
    /// task URLs in the bodies of the live tasks, and the line of each tombstone of a moved task
    /// (``Graph/storedLinks(inBoard:)``). A board that two refs name is checked one time.
    ///
    /// - Parameter references: The board refs, or `nil` or an empty list for the current board.
    /// - Returns: The keys of the checked boards, each one time, and the links, by board in the order of the refs, or
    ///   `nil` when the engine did not load a board yet. The store then records the requests, and the call runs again
    ///   after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for a ref.
    func linkChecks(ofBoards references: [String]?) throws(KanbanError) -> (boards: [String], links: [LinkCheck])? {
        let views = try Self.boardReferences(references).map { reference throws(KanbanError) in
            try CallCancellation.checkPoint()
            return try view(ofBoard: reference)
        }
        let boardViews = views.compactMap(\.self).firstByKey(\.boardKey)
        let checks = try boardViews.map { view throws(KanbanError) in
            try CallCancellation.checkPoint()
            return try checkedLinks(of: view)
        }
        guard views.allValues() != nil, let boards = checks.allValues() else {
            return nil
        }
        return (boardViews.map(\.boardKey), boards.flatMap { links in links.map(\.check) })
    }

    /// Gives the board refs of a field that names the boards of its links: `checkLinks` and `repairLinks`
    /// (divergence.md M9).
    ///
    /// - Parameter references: The board refs of the field, or `nil` or an empty list for the current board.
    /// - Returns: The board refs, or one `nil` ref for the current board.
    static func boardReferences(_ references: [String]?) -> [String?] {
        references.flatMap { refs in refs.isEmpty ? nil : refs.map(Optional.some) } ?? [nil]
    }

    /// Checks each stored link of one board (``Graph/storedLinks(inBoard:)``). The check of each link runs, also after
    /// a link whose board is not loaded, so that the store records the requests of all links in one run.
    ///
    /// - Parameters:
    ///   - view: The read view of the board that holds the links.
    ///   - ownNames: More names that name the board of the view itself, each as ``BoardKey/normalizedText(of:)``
    ///     gives it, for example the names of the source boards that `collectBoards` adds to it. A link with such a
    ///     name reads the graph of the view, and not the board that the scan finds for the name. The default is none.
    /// - Returns: Each link with its check, in the order of ``Graph/storedLinks(inBoard:)``, or `nil` when the engine
    ///   did not resolve or load the board of a link yet. The store then records the requests, and the call runs again
    ///   after the load.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func checkedLinks(
        of view: BoardView,
        naming ownNames: Set<String> = []
    ) throws(KanbanError) -> [(link: StoredLink, check: LinkCheck)]? {
        try view.graph.storedLinks(inBoard: view.boardKey).map { link throws(KanbanError) in
            try CallCancellation.checkPoint()
            return check(link, in: view, naming: ownNames).map { check in (link: link, check: check) }
        }
        .allValues()
    }

    /// Checks one stored link of a board. A link with the current key of its own board, or with one of the own names,
    /// reads the graph of that board.
    ///
    /// - Parameters:
    ///   - link: The link.
    ///   - view: The read view of the board that holds the link.
    ///   - ownNames: More names that name the board of the view itself, as ``checkedLinks(of:naming:)`` gives them.
    /// - Returns: The checked link, or `nil` when the engine did not resolve or load the board of the link yet.
    private func check(_ link: StoredLink, in view: BoardView, naming ownNames: Set<String>) -> LinkCheck? {
        let key = link.target.boardKey
        let linked =
            key == view.boardKey || ownNames.contains(BoardKey.normalizedText(of: key))
            ? LinkedBoard.loaded(KeyedBoard.make(key: view.boardKey, graph: view.graph, source: view.source))
            : linkedBoard(named: key)
        return linked.map { linked in LinkCheck(of: link, in: view, against: linked) }
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Adds the `LinkCheck` and `LinkCheckPage` types of `Query.checkLinks`, and the `LinkField` and `LinkStatus` enums
    /// (divergence.md M9).
    ///
    /// - Returns: This builder, for method chaining.
    func addLinkCheckTypes() -> Self {
        add {
            Self.enumType(LinkField.self)
            Self.enumType(LinkStatus.self)
            Graphiti.`Type`(
                resolver: KanbanResolver.self,
                context: KanbanContext.self,
                LinkCheck.self,
                fields: Self.linkCheckFields(of: \.self)
            )
            .description(SchemaDescription.linkCheck)
            GraphQLPage.objectType(of: LinkCheck.self, itemType: "LinkCheck").description(SchemaDescription.linkCheckPage)
        }
    }

    /// Gives the fields of a checked link, for the `LinkCheck` type and for the `LinkRepair` type of
    /// `Mutation.repairLinks` (divergence.md M9).
    ///
    /// - Parameter check: The key path from the object to its checked link.
    /// - Returns: The fields `board`, `node`, `field`, `target`, `status`, and `currentName`.
    @FieldComponentBuilder<Object, KanbanContext>
    static func linkCheckFields<Object: Sendable>(
        of check: KeyPath<Object, LinkCheck>
    ) -> [FieldComponent<Object, KanbanContext>] {
        Field("board", at: check.appending(path: \.board)).description(SchemaDescription.linkBoard)
        Field("node", at: check.appending(path: \.node)).description(SchemaDescription.linkNode)
        Field("field", at: check.appending(path: \.field)).description(SchemaDescription.linkField)
        Field("target", at: check.appending(path: \.target)).description(SchemaDescription.linkTarget)
        Field("status", at: check.appending(path: \.status)).description(SchemaDescription.linkStatus)
        Field("currentName", at: check.appending(path: \.currentName)).description(SchemaDescription.linkCurrentName)
    }
}

// MARK: - Enum descriptions

extension LinkField: DescribedGraphQLEnum {
    /// The description of the `LinkField` enum.
    static let typeDescription = "The field of a task that holds a stored link."

    /// The description of the value of this case.
    var valueDescription: String {
        switch self {
        case .dependsOn: "A dependsOn edge of the task."
        case .assignee: "An assignee that is the full URI of an actor of a different board."
        case .body: "A task URL in the body of a live task."
        case .trashed: "The line of a moved task in the Trash that points to the task that the move made."
        }
    }
}

extension LinkStatus: DescribedGraphQLEnum {
    /// The description of the `LinkStatus` enum.
    static let typeDescription = "The class of a stored link."

    /// The description of the value of this case.
    var valueDescription: String {
        switch self {
        case .ok:
            "The link names its board by a current name, and the board has the node, or the board cannot be read."
        case .oldName: "The link names its board by an old name, and the board has the node or cannot be read."
        case .dangling: "No reachable board has the name of the link."
        case .missingNode: "The board of the link is found, and the board does not have the node."
        }
    }
}
