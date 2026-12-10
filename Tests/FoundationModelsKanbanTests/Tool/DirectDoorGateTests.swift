import Foundation
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the gate of the direct door of ``KanbanGraph`` (divergence.md §51): `execute` and `subscribe` run the gate
/// of Extras with `refusesUnknownCaller: true` before any resolver runs.
///
/// Each test sends one mutation, `addTask`, through the direct door, from one of the four origins: a person with a
/// viewer, a root model run, a child run, and an unknown caller (no viewer and no bound ``ToolContext``). Only the
/// unknown caller gets `UNKNOWN_CALLER`, and the board does not change.
@Suite("KanbanGraph: the direct door runs the gate, and refuses an unknown caller", .watcherBudget)
struct DirectDoorGateTests {
    /// The title of the task that a known caller adds before the test.
    static let keptTitle = "Kept task"

    /// The title of the task of the mutation of the test.
    static let addedTitle = "Added task"

    /// The code of the denial of an unknown caller.
    static let unknownCallerCode = GraphQLFieldDenial.unknownCallerCode

    /// The query that reads the title of each task of the board.
    static let titlesQuery = "{ board { tasks { items { title } } } }"

    /// Gives the mutation that adds a task.
    ///
    /// - Parameter title: The title of the task.
    /// - Returns: The mutation document.
    static func addTask(titled title: String) -> String {
        #"mutation { addTask(input: { title: "\#(title)" }) { title } }"#
    }

    /// Counts the calls that start on a board, inside the serial gate: a call that the gate denies starts none.
    final class CallCounter: KanbanCallObserver {
        /// The number of the calls that started, behind a lock, because the calls run on different threads.
        private let started = Mutex(0)

        /// The number of the calls that started.
        var count: Int {
            started.withLock { count in count }
        }

        /// Counts one call.
        func callDidStart() async {
            started.withLock { count in count += 1 }
        }

        /// Does nothing: the count reads only the starts.
        func callDidFinish() {}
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
        let response = try await TestCaller.asModelRun {
            try await graph.execute(query: titlesQuery, variables: [:], operationName: nil)
        }
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["tasks"] as? [String: Any], "\(response)")
        let items = try #require(page["items"] as? [[String: Any]], "\(response)")
        return items.compactMap { item in item["title"] as? String }
    }

    /// Runs the mutation of the test through the direct door with no viewer.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The response JSON text.
    static func addTaskWithNoViewer(on graph: KanbanGraph) async throws -> String {
        try await graph.execute(query: addTask(titled: addedTitle), variables: [:], operationName: nil, viewer: nil)
    }

    // MARK: - The four origins

    @Test("A person with a viewer adds a task through the direct door")
    func personAddsTask() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let response = try await graph.execute(
            query: Self.addTask(titled: Self.addedTitle), variables: [:], operationName: nil, viewer: TestCaller.person)
        await graph.close()
        #expect(try Self.codes(of: response).isEmpty, "\(response)")
    }

    @Test("A root model run adds a task through the direct door")
    func rootRunAddsTask() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let response = try await ToolContext.$current.withValue(TestCaller.rootRun()) {
            try await Self.addTaskWithNoViewer(on: graph)
        }
        await graph.close()
        #expect(try Self.codes(of: response).isEmpty, "\(response)")
    }

    @Test("A child run adds a task through the direct door")
    func childRunAddsTask() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let child = try await TestCaller.childRun()
        let response = try await ToolContext.$current.withValue(child) {
            try await Self.addTaskWithNoViewer(on: graph)
        }
        await graph.close()
        #expect(try Self.codes(of: response).isEmpty, "\(response)")
    }

    @Test("An unknown caller gets UNKNOWN_CALLER from the direct door")
    func unknownCallerIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let response = try await Self.addTaskWithNoViewer(on: graph)
        await graph.close()
        #expect(try Self.codes(of: response) == [Self.unknownCallerCode], "\(response)")
    }

    @Test("The direct door applies nothing for an unknown caller: the board keeps only its task")
    func unknownCallerChangesNothing() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        _ = try await Self.addTaskWithNoViewer(on: graph)
        let titles = try await Self.titles(on: graph)
        await graph.close()
        #expect(titles == [Self.keptTitle])
    }

    @Test("A mutation that the gate denies starts no call on the board, so no resolver runs")
    func deniedMutationRunsNoResolver() async throws {
        let directory = try TemporaryDirectory()
        let counter = CallCounter()
        let graph = try await Self.makeBoard(in: directory, reportingTo: counter)
        let before = counter.count
        _ = try await Self.addTaskWithNoViewer(on: graph)
        let after = counter.count
        await graph.close()
        #expect(after == before)
    }

    // MARK: - The subscribe door

    @Test("An unknown caller gets UNKNOWN_CALLER for a mutation through the subscribe door")
    func unknownCallerIsRefusedBySubscribe() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let stream = try await graph.subscribe(
            query: Self.addTask(titled: Self.addedTitle), variables: [:], operationName: nil, viewer: nil)
        let refusal = try await SubscriptionTests.errorCode(of: stream)
        await graph.close()
        #expect(refusal.code == Self.unknownCallerCode)
    }

    @Test("The subscribe door applies nothing for an unknown caller: the board keeps only its task")
    func unknownCallerChangesNothingBySubscribe() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await Self.makeBoard(in: directory)
        let stream = try await graph.subscribe(
            query: Self.addTask(titled: Self.addedTitle), variables: [:], operationName: nil, viewer: nil)
        _ = try await SubscriptionTests.allEvents(of: stream)
        let titles = try await Self.titles(on: graph)
        await graph.close()
        #expect(titles == [Self.keptTitle])
    }
}
