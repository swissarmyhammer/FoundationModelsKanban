import Foundation
import Testing

@testable import FoundationModelsKanban

/// The board of the tests of the cancel and of the query snapshot: a new empty repo with a board that has one task,
/// and the helpers that add a task and read the titles and the error codes.
enum BoardFixture {
    /// The title of the task that a person adds before the test.
    static let keptTitle = "Kept task"

    /// The query that reads the title of each task of the board.
    static let titlesQuery = "{ board { tasks { items { title } } } }"

    /// Gives the mutation that adds a task.
    ///
    /// - Parameter title: The title of the task.
    /// - Returns: The mutation document.
    static func addTask(titled title: String) -> String {
        #"mutation { addTask(input: { title: "\#(title)" }) { title } }"#
    }

    /// Makes an engine on a new empty repo with a board that has one task, which a person added.
    ///
    /// - Parameters:
    ///   - directory: The temporary directory.
    ///   - observer: Gets a call when each call starts and ends, or `nil` for no calls.
    /// - Returns: The engine.
    static func makeBoard(
        in directory: TemporaryDirectory,
        reportingTo observer: (any KanbanCallObserver)? = nil
    ) async throws -> KanbanGraph {
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let graph = try KanbanGraphTests.makeGraph(at: root, reportingTo: observer)
        let kept = try await graph.execute(
            query: addTask(titled: keptTitle), variables: [:], operationName: nil, viewer: TestCaller.person)
        try #require(try codes(of: kept).isEmpty, "\(kept)")
        return graph
    }

    /// Gives the `extensions.code` of each error of a response, or an empty list for a response with no `errors`.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The codes.
    static func codes(of response: String) throws -> [String] {
        guard try KanbanGraphTests.object(of: response)["errors"] != nil else {
            return []
        }
        return try NameRewriteTests.errorCodes(of: response)
    }

    /// Gives the title of each task of the board.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The titles, in the order of the board.
    static func titles(on graph: KanbanGraph) async throws -> [String] {
        let response = try await graph.execute(query: titlesQuery, variables: [:], operationName: nil)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["tasks"] as? [String: Any], "\(response)")
        let items = try #require(page["items"] as? [[String: Any]], "\(response)")
        return items.compactMap { item in item["title"] as? String }
    }
}
