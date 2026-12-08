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
    /// The tasks of the page, in the order of the list (``TaskPageOrder``).
    let items: [TaskObject]

    /// The cursor of the next page, or `nil` on the last page.
    let nextCursor: String?

    /// The metadata keys of the filter that no task of the list has. Only an empty first page with a filter has them
    /// (`SearchQuery.listPage` of the registry).
    let unknownKeys: [String]

    /// The count of the tasks of the whole list that the filter keeps (`Page.total` of the toolkit). The list counts
    /// them before it cuts the page, so the value is never `nil`. The optional type makes the GraphQL field nullable,
    /// as the shared page type has it.
    let total: Int?
}

extension TaskPage {
    /// Gives one page of a list of tasks: the tasks of a board, or the tasks that a column, an actor, or a tag holds.
    ///
    /// `SearchQuery.listPage` of the registry parses and applies the filter, pages the list, and gives the
    /// `unknownKeys` of an empty page (`QUERY.md`, "A list with a filter"). Thus a filter that does not parse gives
    /// `INVALID_QUERY`, the default of the registry hides a task in the Trash unless the filter names `trashed`, and a
    /// cursor of another filter gives `INVALID_CURSOR`. The page size and the cursor are read first, so a wrong
    /// `first` gives `INVALID_PAGE_SIZE` before a wrong filter.
    ///
    /// The cursor is a keyset of the toolkit: the order value of the last task of the page (``TaskPageOrder``) and its
    /// id. Thus a task that moves or goes away between two calls does not move the other tasks of the next page.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - scope: The query of the node that holds the list, or `nil` for a list of the board. It is a test with no
    ///     default, before the filter.
    ///   - holder: The full id of the node that holds the list, or `nil` for a list of the board. A cursor of the list
    ///     of another node is not a cursor of this list.
    ///   - filter: The `filter` argument of the call, or `nil` when the call gives no filter.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list, and
    ///   ``KanbanError/query(_:)`` (`INVALID_QUERY`) for a filter that is not blank and does not parse; a blank filter
    ///   is no filter. Another error of `SearchQuery.listPage` comes as it is.
    init(
        of view: BoardView,
        within scope: BoardQuery? = nil,
        heldBy holder: String? = nil,
        filter: String?,
        first: Int?,
        after: String?
    ) throws {
        let request: PageRequest
        do throws(PageError) {
            request = try PageRequest(size: first, cursor: after)
        } catch {
            throw KanbanError.page(error)
        }
        let items = view.allTasks.map(TaskListItem.init(of:)).filter { item in scope?.query.matches(item) ?? true }
        let order = TaskPageOrder(of: view)
        let page: Page<TaskListItem>
        do {
            page = try SearchQuery.listPage(
                of: order.sorted(items),
                filter: filter,
                order: order.pageOrder,
                request: request,
                list: PageList.Kind.tasks.rawValue,
                parts: [view.boardKey, holder ?? ""]
            )
        } catch let error as SearchQueryError {
            throw KanbanError.query(error)
        } catch let error as PageError {
            throw KanbanError.page(error)
        }
        self.init(
            items: page.items.map(\.task), nextCursor: page.nextCursor, unknownKeys: page.unknownKeys,
            total: page.total)
    }
}

/// One task of a list in pages, as an item of the registry: the task and its ``NodeSearchItem``.
struct TaskListItem: SearchableMetadata {
    /// The task.
    let task: TaskObject

    /// The item of the task, which the filter tests.
    private let item: NodeSearchItem

    /// Makes the item of a task.
    ///
    /// - Parameter task: A task of a board, live or in the Trash.
    init(of task: TaskObject) {
        self.task = task
        item = NodeSearchItem(of: task)
    }

    /// The full URI of the task: its id in the list and in a cursor.
    var id: String {
        item.id
    }

    /// The metadata and the cross references of the task.
    var searchMetadata: SearchMetadata {
        item.searchMetadata
    }

    /// The title and the long text of the task.
    ///
    /// - Returns: The rendered block of ``NodeSearchItem``.
    func renderBlock() -> String {
        item.renderBlock()
    }

    /// The long text of the task.
    ///
    /// - Parameter block: The rendered block.
    /// - Returns: The long text of ``NodeSearchItem``.
    func renderBody(from block: String) -> String? {
        item.renderBody(from: block)
    }
}

/// The one order of each list of tasks, as a keyset of the toolkit: the tasks in the Trash that the filter keeps come
/// first, the newest trash id first (the order of `Trash.isNewer(_:than:)` of FoundationModelsExtras); then the live
/// tasks in board order: the place of the column where the task shows, then the ordinal of the task, then its id (the
/// sort of the readiness). A list with no task in the Trash is in board order.
///
/// The order value of a task is one text that holds the part and the place in the part, so one ascending keyset holds
/// across the two parts.
struct TaskPageOrder {
    /// The first character of the order value of a task in the Trash: it sorts before ``livePart``.
    private static let trashPart = "0"

    /// The first character of the order value of a live task.
    private static let livePart = "1"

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

    /// The order of the page: ascending by ``orderText``.
    var pageOrder: PageOrder<TaskListItem> {
        let orderText = orderText
        return PageOrder { item in .text(orderText(item.task)) }
    }

    /// Sorts the items of a list in the order of the page: the tasks in the Trash, the newest first, and then the live
    /// tasks in board order.
    ///
    /// - Parameter items: The items in board order.
    /// - Returns: The items in the order of the page.
    func sorted(_ items: [TaskListItem]) -> [TaskListItem] {
        let trashed = items.filter { item in item.task.state.fields.isDeleted }
        let live = items.filter { item in !item.task.state.fields.isDeleted }
        let newestFirst = trashed.sorted { lhs, rhs in
            (Self.trashText(of: lhs.task), lhs.id) < (Self.trashText(of: rhs.task), rhs.id)
        }
        return newestFirst + live
    }

    /// The order value of a task: the part, and the place of the task in the part.
    private var orderText: @Sendable (TaskObject) -> String {
        let places = places
        let lastPlace = lastPlace
        return { task in
            if task.state.fields.isDeleted {
                return Self.trashPart + Self.trashText(of: task)
            }
            let place = task.view.readiness.column(ofTaskAt: task.slot).flatMap { slot in places[slot] } ?? lastPlace
            return Self.livePart + KanbanPaging.sortableHex(UInt64(place)) + task.state.ordinal.value
        }
    }

    /// The place of a task in the Trash: the page key of its trash id (`Trash.pageID(trashID:)`), whose ascending
    /// order is the order of `Trash.isNewer(_:than:)`, the newest first.
    ///
    /// - Parameter task: The task.
    /// - Returns: The text, or an empty text for a live task.
    private static func trashText(of task: TaskObject) -> String {
        task.state.fields.trashed.map { trashed in Trash.pageID(trashID: trashed.id.ulidString) } ?? ""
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
