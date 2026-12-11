import Foundation
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests what a cancel of the task of a call stops (divergence.md §58, card ^d6y9p5z).
///
/// Each test states the place of the cancel as a number: the probe counts the cancellation points of the engine, and
/// it cancels the task of the call at one of them. A cancellation point is the start of a field or one item of a loop.
/// So the count of the points after the cancel is the count of the work after the cancel, and no test reads a clock.
@Suite("KanbanGraph: a cancel of a call stops its work", .watcherBudget, .timeLimit(.minutes(1)))
struct CancelledDocumentTests {
    /// The number of `addTask` fields of the mutation document of the tests.
    static let fieldCount = 6

    /// The number of fields that ran when the cancel came at the next field.
    static let ranCount = 3

    /// The code of the error of a field that a cancel stopped.
    static let cancelledCode = "CANCELLED"

    /// A mutation document with ``fieldCount`` `addTask` fields.
    static let addTasks = "mutation { "
        + (0..<fieldCount).map { index in "a\(index): addTask(input: { title: \"t\(index)\" }) { title }" }
        .joined(separator: " ")
        + " }"

    // MARK: - Helpers

    /// Runs a document in a task of its own, which the probe cancels at one cancellation point of the call.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - point: The number of the cancellation point that cancels the call, from 1.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    /// - Returns: The response JSON text.
    static func run(
        _ query: String,
        variables: [String: Map] = [:],
        cancellingAtPoint point: Int,
        on graph: KanbanGraph,
        observedBy probe: CancelAtPointProbe
    ) async throws -> String {
        let armed = TestGate(named: "the arm of the probe")
        let call = Task {
            try await armed.waitUntilReleased()
            return try await graph.execute(
                query: query, variables: variables, operationName: nil, viewer: TestCaller.person)
        }
        probe.arm(atPoint: point) { call.cancel() }
        armed.release()
        return try await call.value
    }

    /// Gives the number of mutation fields that ran, as each `CANCELLED` error of a response states it.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The `extensions.mutationFieldsRan` of each error with the code ``cancelledCode``.
    static func ranCounts(of response: String) throws -> [Int] {
        try NameRewriteTests.errors(of: response).compactMap { error in
            let extensions = error["extensions"] as? [String: Any]
            guard extensions?["code"] as? String == cancelledCode else {
                return nil
            }
            return extensions?["mutationFieldsRan"] as? Int
        }
    }

    // MARK: - Mutation fields

    @Test("A cancel at a mutation field runs no later field, and each later field gives CANCELLED with the count")
    func cancelStopsLaterFields() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let response = try await Self.run(
            Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)

        let skipped = Self.fieldCount - Self.ranCount
        #expect(try DirectDoorGateTests.codes(of: response) == Array(repeating: Self.cancelledCode, count: skipped))
        #expect(try Self.ranCounts(of: response) == Array(repeating: Self.ranCount, count: skipped))
        // One point for each field of the document: after the cancel, each later field stops at its first point.
        #expect(probe.pointCount == Self.fieldCount)
        await graph.close()
    }

    @Test("A cancelled mutation document commits the fields that ran before the cancel, as for an error of a field")
    func cancelKeepsTheFieldsThatRan() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        _ = try await Self.run(Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)

        let titles = try await DirectDoorGateTests.titles(on: graph)
        #expect(titles == [DirectDoorGateTests.keptTitle] + (0..<Self.ranCount).map { index in "t\(index)" })
        await graph.close()
    }

    @Test("A call whose task is cancelled before the call writes nothing and gives CANCELLED with the count 0")
    func cancelledBeforeTheCallWritesNothing() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory)
        let response = try await CancelledCall.run {
            try await graph.execute(
                query: Self.addTasks, variables: [:], operationName: nil, viewer: TestCaller.person)
        }

        #expect(try Self.ranCounts(of: response) == [0])
        #expect(try await DirectDoorGateTests.titles(on: graph) == [DirectDoorGateTests.keptTitle])
        await graph.close()
    }

    @Test("A cancel in the item loop of a mutation field stops the loop, and the field keeps nothing")
    func cancelStopsAnItemLoop() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let ids = try await Self.run(
            "{ tasks { items { id } } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        let page = try KanbanGraphTests.object(named: "tasks", in: ids)
        let id = try #require((page["items"] as? [[String: Any]])?.first?["id"] as? String)
        let document = "mutation($ids: [ID!]!) { moveTasks(input: { id: $ids, column: \"done\" }) { id } }"
        let itemCount = 100
        let stopAt = 10
        let response = try await Self.run(
            document,
            variables: ["ids": .array(Array(repeating: .string(id), count: itemCount))],
            cancellingAtPoint: stopAt,
            on: graph,
            observedBy: probe
        )

        #expect(try Self.ranCounts(of: response) == [0])
        // The point of the cancel is the last point: the loop reads no later item.
        #expect(probe.pointCount == stopAt)
        let done = try await Self.run(
            "{ tasks(filter: \"column:done\") { total } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        #expect(try KanbanGraphTests.object(named: "tasks", in: done)["total"] as? Int == 0)
        await graph.close()
    }

    // MARK: - Query fields

    @Test("A cancel in the item loop of a query field stops the loop and gives CANCELLED")
    func cancelStopsTheNodeLoop() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let itemCount = 100
        let stopAt = 10
        let response = try await Self.run(
            "query($ids: [ID!]!) { nodes(ids: $ids) { __typename } }",
            variables: ["ids": .array(Array(repeating: .string("zzzzzzz"), count: itemCount))],
            cancellingAtPoint: stopAt,
            on: graph,
            observedBy: probe
        )

        #expect(try DirectDoorGateTests.codes(of: response) == [Self.cancelledCode])
        #expect(probe.pointCount == stopAt)
        await graph.close()
    }

    // MARK: - Waits and subscriptions

    @Test("A cancelled call that waits for the board gate returns while the call before it still holds the gate")
    func cancelEndsTheWaitForTheGate() async throws {
        let directory = try TemporaryDirectory()
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let probe = HeldCallProbe(recordingIn: EventOrder())
        let graph = try KanbanGraphTests.makeGraph(at: root, reportingTo: probe)
        let held = Task { try await KanbanGraphTests.execute(Self.addTasks, on: graph) }
        await probe.start.waitForArrival()
        let waiting = Task { try await KanbanGraphTests.execute(Self.addTasks, on: graph) }
        waiting.cancel()
        let response = try await waiting.value

        // The first call is still at its start: the release comes only here.
        #expect(!probe.start.isReleased)
        #expect(try Self.ranCounts(of: response) == [0])
        probe.start.release()
        _ = try await held.value
        await graph.close()
    }

    @Test("A cancelled subscription start gives a stream with one CANCELLED response, which then ends")
    func cancelledSubscriptionStartGivesOneResponse() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory)
        let stream = try await CancelledCall.run {
            try await graph.subscribe(
                query: "subscription { changes { txn } }", variables: [:], operationName: nil,
                viewer: TestCaller.person)
        }

        let codes = try await stream
            .map { response in try DirectDoorGateTests.codes(of: response) }
            .reduce(into: [[String]]()) { all, codes in all.append(codes) }
        #expect(codes == [[Self.cancelledCode]])
        await graph.close()
    }

    @Test("A subscriber gets the changes of the fields that ran before a cancel")
    func subscriberGetsTheChangesOfTheFieldsThatRan() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let stream = try await graph.subscribe(
            query: "subscription { changes { added } }", variables: [:], operationName: nil,
            viewer: TestCaller.person)
        _ = try await Self.run(Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)

        var events = stream.makeAsyncIterator()
        let event = try #require(try await events.next())
        let change = try KanbanGraphTests.object(named: "changes", in: event)
        let added = try #require(change["added"] as? [String], "\(event)")
        #expect(added.filter { id in id.contains("/task/") }.count == Self.ranCount, "\(event)")
        await graph.close()
    }
}

/// Counts the cancellation points of the calls of a view, and cancels a call at one of them.
final class CancelAtPointProbe: KanbanCallObserver {
    /// The count of the points, and the cancel that the probe waits to run.
    private struct State {
        /// The number of points since the last ``CancelAtPointProbe/arm(atPoint:cancelling:)``.
        var pointCount = 0

        /// The number of the point that runs ``cancel``.
        var cancelPoint = Int.max

        /// Cancels the task of the call.
        var cancel: (@Sendable () -> Void)?
    }

    /// The state, behind a lock, because the fields of a query run on different threads.
    private let state = Mutex(State())

    /// The number of cancellation points since the last arm.
    var pointCount: Int {
        state.withLock { state in state.pointCount }
    }

    /// Sets the point at which the probe cancels a call, and starts the count of the points again.
    ///
    /// - Parameters:
    ///   - point: The number of the point, from 1.
    ///   - cancel: Cancels the task of the call.
    func arm(atPoint point: Int, cancelling cancel: @escaping @Sendable () -> Void) {
        state.withLock { state in
            state = State(pointCount: 0, cancelPoint: point, cancel: cancel)
        }
    }

    /// Counts one point, and cancels the call at the point of the cancel.
    func reachedCancellationPoint() {
        let cancel = state.withLock { state in
            state.pointCount += 1
            return state.pointCount == state.cancelPoint ? state.cancel : nil
        }
        cancel?()
    }

    /// Does nothing: the probe does not hold a call at its start.
    func callDidStart() async {}

    /// Does nothing: the probe does not follow the ends of the calls.
    func callDidFinish() {}
}
