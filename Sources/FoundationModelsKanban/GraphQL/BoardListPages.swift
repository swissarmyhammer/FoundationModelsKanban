import FoundationModelsExtras

/// The pages of the lists of a board: `Board.columns`, `Board.actors`, `Board.tags`, and `Board.virtualTags`. Each
/// one is a page of the toolkit (``ListPaging``), with `first` and `after`, in a keyset order: a node that is added
/// or that goes away between two calls does not move the other nodes of the next page.
extension BoardObject {
    /// Resolves `Board.columns`: one page of the live columns, in board order. The order is the `order` of the column,
    /// then its slug (plan.md §5.3 step 5).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The page size and the cursor before the page.
    /// - Returns: The page. The value is never `nil`. The optional type makes the GraphQL field nullable, so that a
    ///   wrong page size or cursor gives `null` for this field only.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func columns(context _: KanbanContext, arguments: PageArguments) throws(KanbanError) -> Page<ColumnObject>? {
        try KanbanPaging.sortedPage(
            of: view.liveObjects(at: view.readiness.columnOrder.slots),
            id: \.state.slug,
            list: list(.columns),
            orderValue: { column in .integer(Int64(column.state.order)) },
            arguments: arguments
        )
    }

    /// Resolves `Board.actors`: one page of the live actors, in the order of their slugs.
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The page size and the cursor before the page.
    /// - Returns: The page. The value is never `nil`. The optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func actors(context _: KanbanContext, arguments: PageArguments) throws(KanbanError) -> Page<ActorObject>? {
        try KanbanPaging.sortedPage(
            of: view.liveObjects(at: view.graph.allSlots),
            id: \.state.slug,
            list: list(.actors),
            orderValue: { actor in .text(actor.state.slug) },
            arguments: arguments
        )
    }

    /// Resolves `Board.tags`: one page of the tags that the board lists, in the order of their slugs. The board lists
    /// each live tag that is not renamed (plan.md §6.2).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The page size and the cursor before the page.
    /// - Returns: The page. The value is never `nil`. The optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func tags(context _: KanbanContext, arguments: PageArguments) throws(KanbanError) -> Page<TagObject>? {
        try KanbanPaging.sortedPage(
            of: view.liveObjects(at: view.graph.boardTagSlots),
            id: \.state.slug,
            list: list(.tags),
            orderValue: { tag in .text(tag.state.slug) },
            arguments: arguments
        )
    }

    /// Resolves `Board.virtualTags`: one page of the virtual tags, with the color and the description of each one, in
    /// the order of ``VirtualTag/allCases`` (divergence.md Q19).
    ///
    /// - Parameters:
    ///   - context: The context of the call. The field does not read it.
    ///   - arguments: The page size and the cursor before the page.
    /// - Returns: The page. The value is never `nil`. The optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func virtualTags(context _: KanbanContext, arguments: PageArguments) throws(KanbanError) -> Page<VirtualTag>? {
        try KanbanPaging.sortedPage(
            of: VirtualTag.allCases,
            id: \.rawValue,
            list: list(.virtualTags),
            orderValue: { tag in tag.pageOrderValue },
            arguments: arguments
        )
    }

    /// Gives the identity of a list of this board, so that a cursor of the list of another board is not a cursor of
    /// this list.
    ///
    /// - Parameter kind: The kind of the list.
    /// - Returns: The identity.
    private func list(_ kind: PageList.Kind) -> PageList {
        PageList(kind: kind, parts: [view.boardKey])
    }
}

extension VirtualTag {
    /// The order value of the tag in the page of `Board.virtualTags`: its place in ``allCases``. Each case is in
    /// ``allCases``, so the search always finds the tag.
    var pageOrderValue: PageOrderValue {
        .integer(Int64(Self.allCases.firstIndex(of: self) ?? Self.allCases.endIndex))
    }
}

/// The arguments `first` and `after` of the toolkit are the arguments of a list of the board that has no other
/// argument.
extension PageArguments: PagedArguments {}
