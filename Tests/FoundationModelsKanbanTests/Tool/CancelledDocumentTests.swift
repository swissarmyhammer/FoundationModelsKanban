import Foundation
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests what a cancel of the task of a call stops (divergence.md §58, card ^d6y9p5z).
///
/// Each test states the place of the cancel as a number: the probe counts the starts of the mutation fields of the
/// engine, and it cancels the task of the call at one of them. So the count of the starts after the cancel is the count
/// of the fields after the cancel, and no test reads a clock.
@Suite("KanbanGraph: a cancel of a call stops its work", .watcherBudget, .timeLimit(.minutes(1)))
struct CancelledDocumentTests {
    /// The number of `addTask` fields of the mutation document of the tests.
    static let fieldCount = 6

    /// The number of fields that ran when the cancel came at the next field.
    static let ranCount = 3

    /// The number of `addTask` fields of the long mutation document: the size of the measured case of the card.
    static let longFieldCount = 800

    /// The number of the mutation field start that cancels the long mutation document.
    static let longCancelPoint = 50

    /// The code of the error of a field that a cancel stopped.
    static let cancelledCode = "CANCELLED"

    /// A mutation document with ``fieldCount`` `addTask` fields.
    static let addTasks = addTasksDocument(count: fieldCount)

    /// The document of one `addTask` that runs after a cancelled document, to show what the next document commits.
    static let afterDocument = #"mutation { addTask(input: { title: "after" }) { title } }"#

    /// Builds a mutation document of `addTask` fields.
    ///
    /// - Parameters:
    ///   - count: The number of `addTask` fields.
    ///   - field: The field that each `addTask` selects.
    ///   - lastFields: Text of more fields, written after the `addTask` fields. The default has none.
    /// - Returns: The GraphQL document.
    static func addTasksDocument(count: Int, selecting field: String = "title", lastFields: String = "") -> String {
        "mutation { "
            + (0..<count).map { index in "a\(index): addTask(input: { title: \"t\(index)\" }) { \(field) }" }
            .joined(separator: " ")
            + lastFields + " }"
    }

    // MARK: - Helpers

    /// Runs a document in a task of its own, which the probe cancels at the start of one mutation field of the call. The
    /// task is in the ``TestTeardown`` of the test, so it ends, and the graph closes, on each exit of the test.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - point: The number of the mutation field start that cancels the call, from 1.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    ///   - atCancel: Runs when the probe cancels, after the cancel. The default does nothing.
    /// - Returns: The response JSON text.
    static func run(
        _ query: String,
        variables: [String: Map] = [:],
        cancellingAtPoint point: Int,
        on graph: KanbanGraph,
        observedBy probe: CancelAtPointProbe,
        atCancel: @escaping @Sendable () -> Void = {}
    ) async throws -> String {
        let armed = TestGate(named: "the arm of the probe")
        let call = TestTeardown.track(
            Task {
                try await armed.waitUntilReleased()
                return try await graph.execute(
                    query: query, variables: variables, operationName: nil, viewer: TestCaller.person)
            })
        probe.arm(atPoint: point) {
            call.cancel()
            atCancel()
        }
        armed.release()
        return try await HostTasksTests.requireValue(of: call, waitingFor: "the cancelled call at point \(point)")
    }

    /// Runs the document of ``afterDocument`` to its end, after a cancelled document.
    ///
    /// - Parameters:
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    static func runAfterCancel(on graph: KanbanGraph, observedBy probe: CancelAtPointProbe) async throws {
        _ = try await run(afterDocument, cancellingAtPoint: .max, on: graph, observedBy: probe)
    }

    /// Counts the task ids in the `added` list of a `changes` event.
    ///
    /// - Parameter event: The response JSON text of one event of the `changes` subscription.
    /// - Returns: The number of ids of tasks, of the ids that the change added.
    static func addedTaskCount(in event: String) throws -> Int {
        let change = try KanbanGraphTests.object(named: "changes", in: event)
        let added = try #require(change["added"] as? [String], "\(event)")
        return added.filter { id in id.contains("/task/") }.count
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

    @Test("A cancel at a mutation field runs no later field, and the answer is one CANCELLED with the count")
    func cancelStopsLaterFields() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let response = try await Self.run(
            Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)

        #expect(try DirectDoorGateTests.codes(of: response) == [Self.cancelledCode])
        #expect(try Self.ranCounts(of: response) == [Self.ranCount])
        // One start for each field of the document: after the cancel, each later field stops at its start.
        #expect(probe.pointCount == Self.fieldCount)
    }

    @Test("A cancelled mutation document of several fields commits none of them")
    func cancelCommitsNoField() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        _ = try await Self.run(Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)

        #expect(try await DirectDoorGateTests.titles(on: graph) == [DirectDoorGateTests.keptTitle])
    }

    @Test("A mutation document that no cancel stops commits each field")
    func uncancelledDocumentCommitsEachField() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let response = try await Self.run(Self.addTasks, cancellingAtPoint: .max, on: graph, observedBy: probe)

        #expect(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        let titles = try await DirectDoorGateTests.titles(on: graph)
        #expect(titles == [DirectDoorGateTests.keptTitle] + (0..<Self.fieldCount).map { index in "t\(index)" })
    }

    @Test("A cancelled document of 800 addTask fields stops at the cancel, commits none, and reports the count")
    func cancelStopsALongMutationDocument() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let document = Self.addTasksDocument(count: Self.longFieldCount, selecting: "id")
        let response = try await Self.run(
            document, cancellingAtPoint: Self.longCancelPoint, on: graph, observedBy: probe)

        #expect(try Self.ranCounts(of: response) == [Self.longCancelPoint - 1], "\(response.prefix(300))")
        // One start for each field: after the cancel, each later field stops at its start, and does no work.
        #expect(probe.pointCount == Self.longFieldCount)
        #expect(try await DirectDoorGateTests.titles(on: graph) == [DirectDoorGateTests.keptTitle])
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
    }

    // MARK: - Waits and subscriptions

    @Test("A cancelled call that waits for the board gate returns while the call before it still holds the gate")
    func cancelEndsTheWaitForTheGate() async throws {
        let directory = try TemporaryDirectory()
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let probe = HeldCallProbe(recordingIn: EventOrder())
        let graph = try KanbanGraphTests.makeGraph(at: root, reportingTo: probe)
        TestTeardown.atEnd { probe.start.release() }
        let held = TestTeardown.track(Task { try await KanbanGraphTests.execute(Self.addTasks, on: graph) })
        await probe.start.waitForArrival()
        let waiting = TestTeardown.track(Task { try await KanbanGraphTests.execute(Self.addTasks, on: graph) })
        let holding = try await graph.host.engine(ofBoardAt: root)
        let gate = holding.engine.gate
        // The cancel comes only when the second call is in the queue of the gate.
        try await EventLogTests.waitUntil(waitingFor: "the second call in the queue of the gate", at: root.path) {
            await gate.waitingCancellableCount == 1
        }
        waiting.cancel()
        let response = try await HostTasksTests.requireValue(
            of: waiting, waitingFor: "the call that waits at the gate, after its cancel")

        // The first call is still at its start: the release comes only here.
        #expect(!probe.start.isReleased)
        #expect(try Self.ranCounts(of: response) == [0])
        #expect(await gate.waitingCancellableCount == 0)
        probe.start.release()
        _ = try await HostTasksTests.requireValue(of: held, waitingFor: "the first call, after its release")
        await graph.host.release(holding.hold)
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

        let codes = try await SubscriptionTests.allEvents(of: stream).map { response in
            try DirectDoorGateTests.codes(of: response)
        }
        #expect(codes == [[Self.cancelledCode]])
    }

    @Test("A subscriber gets no change of a cancelled document: its first change is the next document that commits")
    func subscriberGetsNoChangeOfACancelledDocument() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let stream = try await graph.subscribe(
            query: "subscription { changes { added } }", variables: [:], operationName: nil,
            viewer: TestCaller.person)
        _ = try await Self.run(Self.addTasks, cancellingAtPoint: Self.ranCount + 1, on: graph, observedBy: probe)
        try await Self.runAfterCancel(on: graph, observedBy: probe)

        let event = try #require(try await SubscriptionTests.firstEvent(of: stream))
        #expect(try Self.addedTaskCount(in: event) == 1, "\(event)")
    }
}

/// Counts the starts of the mutation fields of the calls of a view, and cancels a call at one of them.
final class CancelAtPointProbe: KanbanCallObserver {
    /// The point of a cancel at the start of a call, inside the gate of the board, before its first run.
    static let callStart = 0

    /// The count of the starts, and the cancel that the probe waits to run.
    private struct State {
        /// The number of starts since the last ``CancelAtPointProbe/arm(atPoint:cancelling:)``.
        var pointCount = 0

        /// The number of the start that runs ``cancel``.
        var cancelPoint = Int.max

        /// Cancels the task of the call.
        var cancel: (@Sendable () -> Void)?
    }

    /// The state, behind a lock.
    private let state = Mutex(State())

    /// The number of starts of mutation fields since the last arm.
    var pointCount: Int {
        state.withLock { state in state.pointCount }
    }

    /// Sets the start at which the probe cancels a call, and starts the count again.
    ///
    /// - Parameters:
    ///   - point: The number of the start of a mutation field, from 1, or ``callStart``.
    ///   - cancel: Cancels the task of the call.
    func arm(atPoint point: Int, cancelling cancel: @escaping @Sendable () -> Void) {
        state.withLock { state in
            state = State(pointCount: 0, cancelPoint: point, cancel: cancel)
        }
    }

    /// Counts one start of a mutation field, and cancels the call at the start of the cancel.
    func reachedFieldStart() {
        let cancel = state.withLock { state in
            state.pointCount += 1
            return state.pointCount == state.cancelPoint ? state.cancel : nil
        }
        cancel?()
    }

    /// Cancels the call when the point of the cancel is ``callStart``. It does not hold the call.
    func callDidStart() async {
        let cancel = state.withLock { state in
            state.cancelPoint == Self.callStart ? state.cancel : nil
        }
        cancel?()
    }

    /// Does nothing: the probe does not follow the ends of the calls.
    func callDidFinish() {}
}
