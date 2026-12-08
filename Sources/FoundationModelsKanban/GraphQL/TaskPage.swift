import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry

/// One page of a list of tasks, as the GraphQL `TaskPage` type (catalog contract, the search section): the tasks of
/// `Board.tasks`, `Query.tasks`, and the `tasks` fields of `Column`, `Actor`, and `Tag`.
///
/// The page has the shape of each page of the GraphQL toolkit of FoundationModelsExtras (``GraphQLPage``): `items` and
/// `nextCursor`. It also has `unknownKeys`, as the page of a search has, so that an empty list with a filter tells
/// why.
struct TaskPage: Sendable {
    /// The tasks of the page, in board order.
    let items: [TaskObject]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the filter that no task of the board has. Empty when the call gives no filter.
    let unknownKeys: [String]
}

extension TaskSelection {
    /// Gives one page of the selected tasks of a board, in board order.
    ///
    /// The cursor is a keyset of the toolkit (``ListPaging/page(of:id:order:request:list:)``): the order value of the
    /// last task of the page (``TaskPageOrder``) and its ULID. Thus a task that moves or goes away between two calls
    /// does not move the other tasks of the next page.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - holder: The node that holds the list, for example the URI of a column, or `nil` for a list of the board.
    ///     A cursor of the list of another node is not a cursor of this list.
    ///   - filter: The `filter` argument of the call, or `nil` when the call gives no filter. A cursor of the same list
    ///     with another filter is not a cursor of this list.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func page(
        in view: BoardView,
        heldBy holder: String? = nil,
        filter: String?,
        first: Int?,
        after: String?
    ) throws(KanbanError) -> TaskPage {
        let tasks = tasks(in: view)
        let page = try KanbanPaging.page(
            of: tasks,
            id: TaskPageOrder.id,
            list: PageList(kind: .tasks, parts: [view.boardKey, holder ?? "", filter ?? ""]),
            orderText: TaskPageOrder(of: view).orderText,
            first: first,
            after: after
        )
        return TaskPage(
            items: page.items,
            nextCursor: page.nextCursor,
            unknownKeys: TaskPageOrder.unknownKeys(of: filter, in: view)
        )
    }
}

/// The board order of the tasks as a keyset of the toolkit: the place of the column where the task shows, then the
/// ordinal of the task, then its ULID (the sort of the readiness).
struct TaskPageOrder {
    /// The place of each live column in board order, by the slot of the column.
    private let places: [Int: Int]

    /// The place of a task that shows in no live column: after each column, as the readiness sorts it.
    private let lastPlace: Int

    /// Reads the column order of a view.
    ///
    /// - Parameter view: The read view of the board.
    init(of view: BoardView) {
        let slots = view.readiness.columnOrder.slots
        places = Dictionary(uniqueKeysWithValues: zip(slots, slots.indices))
        lastPlace = slots.count
    }

    /// The id of a task in a cursor: its ULID text. The ULID text sorts as the ULID.
    ///
    /// - Parameter task: The task.
    /// - Returns: The ULID text.
    static func id(of task: TaskObject) -> String {
        task.state.id.ulidString
    }

    /// The order text of a task: the place of its column and its ordinal, as one text. The page is ascending by it.
    var orderText: @Sendable (TaskObject) -> String {
        let places = places
        let lastPlace = lastPlace
        return { task in
            let place = task.view.readiness.column(ofTaskAt: task.slot).flatMap { slot in places[slot] } ?? lastPlace
            return KanbanPaging.sortableHex(UInt64(place)) + task.state.ordinal.value
        }
    }

    /// Gives the metadata keys of a filter that no task of a board has (catalog contract: an empty list with a filter
    /// also gives `unknownKeys`).
    ///
    /// - Parameters:
    ///   - filter: The filter text, or `nil` for no filter.
    ///   - view: The read view of the board.
    /// - Returns: The keys, or an empty list for no filter or a filter that does not parse.
    static func unknownKeys(of filter: String?, in view: BoardView) -> [String] {
        guard let filter, let query = try? BoardQuery(parsing: filter) else {
            return []
        }
        return query.query.unknownKeys(in: view.allTasks.map(NodeSearchItem.init(of:)))
    }
}

extension PageList {
    /// The kind of a list of the endpoint: the name of its ``PageList``.
    enum Kind: String, Sendable {
        /// A list of tasks: of the board, or of a column, an actor, or a tag.
        case tasks

        /// The history of a board.
        case history

        /// The timeline of a task.
        case timeline

        /// The live columns of a board.
        case columns

        /// The live actors of a board.
        case actors

        /// The tags that a board lists.
        case tags

        /// The virtual tags of a board.
        case virtualTags

        /// The boards that the scan finds.
        case boards

        /// The checked links of some boards.
        case checkLinks
    }

    /// Makes the identity of a list of the endpoint, so that a cursor of one list is not a cursor of another list
    /// (catalog contract: "a cursor that is not a cursor of the list" gives `INVALID_CURSOR`). Each cursor holds the
    /// key of its list, and ``ListPaging/page(of:id:order:request:list:)`` of the toolkit checks it.
    ///
    /// - Parameters:
    ///   - kind: The kind of the list.
    ///   - parts: The values that make two lists of one kind different, for example the board key and the filter.
    init(kind: Kind, parts: [String]) {
        self.init(kind.rawValue, parts: parts)
    }
}

/// The one way that the endpoint cuts a page: ``ListPaging/page(of:id:order:request:list:)`` of the toolkit, with its
/// errors as a ``KanbanError``.
enum KanbanPaging {
    /// The radix of a hex text.
    private static let hexRadix = 16

    /// The number of bits of one hex digit.
    private static let bitsPerHexDigit = 4

    /// The number of hex digits of a number in an order value: the digits of a 64-bit number, so that each number has
    /// the same length and the text sorts as the number.
    private static let hexDigits = UInt64.bitWidth / bitsPerHexDigit

    /// Gives the hex text of a number with ``hexDigits`` digits, so that two texts sort as their numbers. An order
    /// value of the toolkit is one value, so a list whose order has two parts joins them as one text.
    ///
    /// - Parameter number: The number.
    /// - Returns: The text.
    static func sortableHex(_ number: UInt64) -> String {
        padded(String(number, radix: hexRadix), to: hexDigits)
    }

    /// Puts zeros before the digits of a number, so that the text has a length.
    ///
    /// - Parameters:
    ///   - digits: The digits.
    ///   - length: The length of the text.
    /// - Returns: The text.
    private static func padded(_ digits: String, to length: Int) -> String {
        String(repeating: "0", count: length - digits.count) + digits
    }

    /// Cuts one page of a list.
    ///
    /// - Parameters:
    ///   - items: The present list, in its order.
    ///   - id: Gives the id of an item.
    ///   - list: The identity of the list.
    ///   - descending: `true` when the largest order text comes first. The default is ascending.
    ///   - orderText: Gives the order text of an item.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1, or a text that is not a cursor of this list.
    static func page<Item: Sendable>(
        of items: [Item],
        id: (Item) -> String,
        list: PageList,
        descending: Bool = false,
        orderText: @escaping @Sendable (Item) -> String,
        first: Int?,
        after: String?
    ) throws(KanbanError) -> Page<Item> {
        try page(
            of: items,
            id: id,
            list: list,
            descending: descending,
            orderValue: { item in .text(orderText(item)) },
            first: first,
            after: after
        )
    }

    /// Sorts a list in the ascending order of the pair (order value, id), and cuts one page of it. The order of the
    /// list is then a keyset: an item that is added or that goes away between two calls does not move the other items
    /// of the next page.
    ///
    /// - Parameters:
    ///   - items: The present list, in any order.
    ///   - id: Gives the id of an item. Two items of the list have two different ids.
    ///   - list: The identity of the list.
    ///   - orderValue: Gives the order value of an item.
    ///   - arguments: The `first` and `after` arguments.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1, or a text that is not a cursor of this list.
    static func sortedPage<Item: Sendable>(
        of items: [Item],
        id: (Item) -> String,
        list: PageList,
        orderValue: @escaping @Sendable (Item) -> PageOrderValue,
        arguments: some PagedArguments
    ) throws(KanbanError) -> Page<Item> {
        let sorted = items.sorted { lhs, rhs in (orderValue(lhs), id(lhs)) < (orderValue(rhs), id(rhs)) }
        return try page(
            of: sorted,
            id: id,
            list: list,
            orderValue: orderValue,
            first: arguments.first,
            after: arguments.after
        )
    }

    /// Cuts one page of a list whose order value is of any kind of the toolkit.
    ///
    /// - Parameters:
    ///   - items: The present list, in its order.
    ///   - id: Gives the id of an item.
    ///   - list: The identity of the list.
    ///   - descending: `true` when the largest order value comes first. The default is ascending.
    ///   - orderValue: Gives the order value of an item.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1, or a text that is not a cursor of this list.
    private static func page<Item: Sendable>(
        of items: [Item],
        id: (Item) -> String,
        list: PageList,
        descending: Bool = false,
        orderValue: @escaping @Sendable (Item) -> PageOrderValue,
        first: Int?,
        after: String?
    ) throws(KanbanError) -> Page<Item> {
        let order = PageOrder<Item>(descending: descending, value: orderValue)
        do throws(PageError) {
            let request = try PageRequest(size: first, cursor: after)
            return try ListPaging.page(of: items, id: id, order: order, request: request, list: list)
        } catch {
            throw .page(error)
        }
    }
}
