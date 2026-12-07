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
    /// The cursor is a keyset of the toolkit (``ListPaging/page(of:id:order:request:)``): the order value of the last
    /// task of the page (``TaskPageOrder``) and its ULID. Thus a task that moves or goes away between two calls does
    /// not move the other tasks of the next page.
    ///
    /// - Parameters:
    ///   - view: The read view of the board.
    ///   - filter: The `filter` argument of the call, for `unknownKeys`, or `nil` when the call gives no filter.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func page(in view: BoardView, filter: String?, first: Int?, after: String?) throws(KanbanError) -> TaskPage {
        let tasks = tasks(in: view)
        let page = try KanbanPaging.page(
            of: tasks,
            id: TaskPageOrder.id,
            order: TaskPageOrder(of: view).order,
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

    /// The order of the page: ascending by the place of the column and the ordinal, as one text.
    var order: PageOrder<TaskObject> {
        let places = places
        let lastPlace = lastPlace
        return PageOrder { task in
            let place = task.view.readiness.column(ofTaskAt: task.slot).flatMap { slot in places[slot] } ?? lastPlace
            return .text(KanbanPaging.sortableHex(UInt64(place)) + task.state.ordinal.value)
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

/// The one way that the endpoint cuts a page: ``ListPaging/page(of:id:order:request:)`` of the toolkit, with its
/// errors as a ``KanbanError``.
enum KanbanPaging {
    /// The number of hex digits of a number in an order value: the digits of a 64-bit number, so that each number has
    /// the same length and the text sorts as the number.
    private static let hexDigits = UInt64.bitWidth / 4

    /// Gives the hex text of a number with ``hexDigits`` digits, so that two texts sort as their numbers. An order
    /// value of the toolkit is one value, so a list whose order has two parts joins them as one text.
    ///
    /// - Parameter number: The number.
    /// - Returns: The text.
    static func sortableHex(_ number: UInt64) -> String {
        let digits = String(number, radix: 16)
        return String(repeating: "0", count: hexDigits - digits.count) + digits
    }

    /// Cuts one page of a list.
    ///
    /// - Parameters:
    ///   - items: The present list, in its order.
    ///   - id: Gives the id of an item.
    ///   - order: The keyset order of the list.
    ///   - first: The `first` argument, or `nil` for ``ListPaging/defaultSize``.
    ///   - after: The `after` argument, or `nil` for the first page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    static func page<Item: Sendable>(
        of items: [Item],
        id: (Item) -> String,
        order: PageOrder<Item>,
        first: Int?,
        after: String?
    ) throws(KanbanError) -> Page<Item> {
        do {
            let request = try PageRequest(size: first, cursor: after)
            return try ListPaging.page(of: items, id: id, order: order, request: request)
        } catch {
            throw .page(error)
        }
    }
}
