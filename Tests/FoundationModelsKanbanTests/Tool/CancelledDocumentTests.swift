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

    /// The number of `addTask` fields of the long mutation document: the size of the measured case of the card.
    static let longFieldCount = 800

    /// The number of the point that cancels the long mutation document.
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

    /// Runs a document in a task of its own, which the probe cancels at one cancellation point of the call. The task
    /// is in the ``TestTeardown`` of the test, so it ends, and the graph closes, on each exit of the test.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - point: The number of the cancellation point that cancels the call, from 1.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    ///   - atCancel: Runs at the point of the cancel, after the cancel. The default does nothing.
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
        // One point for each field of the document: after the cancel, each later field stops at its first point.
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
        // One point for each field: after the cancel, each later field stops at its first point, and does no work.
        #expect(probe.pointCount == Self.longFieldCount)
        #expect(try await DirectDoorGateTests.titles(on: graph) == [DirectDoorGateTests.keptTitle])
    }

    @Test("A cancel stops 100 query fields that each read a variable of 1 MB, and gives CANCELLED")
    func cancelStopsFieldsThatReadALargeVariable() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let fieldCount = 100
        let document = "query($q: String!) { "
            + (0..<fieldCount).map { index in "a\(index): searchTasks(query: $q) { total }" }.joined(separator: " ")
            + " }"
        let response = try await Self.run(
            document, variables: ["q": .string(String(repeating: "x", count: 1_000_000))], cancellingAtPoint: 3,
            on: graph, observedBy: probe)

        #expect(try DirectDoorGateTests.codes(of: response).contains(Self.cancelledCode), "\(response.prefix(300))")
        #expect(probe.pointCount == fieldCount)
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

    @Test("A cancel in the item loop of a mutation field stops the loop, and the field keeps nothing")
    func cancelStopsAnItemLoop() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        _ = try await Self.run(Self.addTasks, cancellingAtPoint: .max, on: graph, observedBy: probe)
        let ids = try await Self.taskIDs(on: graph, observedBy: probe)
        let titles = try await DirectDoorGateTests.titles(on: graph)
        // One point for the start of the field, then one point for each ref of the list that the field resolves, and
        // then one for each task that the field moves to the Trash. So at this point the field made one patch.
        let stopAt = 1 + ids.count + 2
        let response = try await Self.run(
            "mutation($ids: [ID!]!) { trashTasks(input: { ids: $ids }) { id } }",
            variables: ["ids": Self.list(of: ids)],
            cancellingAtPoint: stopAt,
            on: graph,
            observedBy: probe
        )

        #expect(try Self.ranCounts(of: response) == [0])
        // The point of the cancel is the last point: the loop writes no later item.
        #expect(probe.pointCount == stopAt)
        // The task of the one patch is not in the Trash.
        #expect(try await DirectDoorGateTests.titles(on: graph) == titles)
    }

    @Test(
        "Each loop over a list of the call has one cancellation point for each item",
        arguments: ListCall.allCases)
    func eachItemOfAListHasAPoint(_ call: ListCall) async throws {
        let one = try await Self.pointCount(of: call, listing: 1)
        let two = try await Self.pointCount(of: call, listing: 2)

        // One more item gives one more point for each loop over the list, in each run of the call.
        #expect(two - one == call.loops * call.runs)
    }

    /// Counts the cancellation points of one call with a list of some length, on a new board.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - count: The number of items of each list of the call.
    /// - Returns: The number of the points.
    static func pointCount(of call: ListCall, listing count: Int) async throws -> Int {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let task = try #require(try await taskIDs(on: graph, observedBy: probe).first)
        if call.needsTrashedTask {
            _ = try await run(
                "mutation($ids: [ID!]!) { trashTasks(input: { ids: $ids }) { id } }",
                variables: ["ids": list(of: [task])],
                cancellingAtPoint: .max,
                on: graph,
                observedBy: probe)
        }
        if call.needsActor {
            _ = try await run(
                #"mutation { addActor(input: { id: "\#(ListCall.actorSlug)", name: "Alice" }) { id } }"#,
                cancellingAtPoint: .max,
                on: graph,
                observedBy: probe)
        }
        let board = try await boardKey(on: graph, observedBy: probe)
        let response = try await run(
            call.document,
            variables: call.variables(task: task, board: board, count: count),
            cancellingAtPoint: .max,
            on: graph,
            observedBy: probe)
        let points = probe.pointCount
        try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        await graph.close()
        return points
    }

    /// Gives the id of each task of the board.
    ///
    /// - Parameters:
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    /// - Returns: The full URIs.
    static func taskIDs(on graph: KanbanGraph, observedBy probe: CancelAtPointProbe) async throws -> [String] {
        let response = try await run(
            "{ tasks { items { id } } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        let page = try KanbanGraphTests.object(named: "tasks", in: response)
        return try #require(page["items"] as? [[String: Any]]).compactMap { item in item["id"] as? String }
    }

    /// Gives the key of the board.
    ///
    /// - Parameters:
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    /// - Returns: The key.
    static func boardKey(on graph: KanbanGraph, observedBy probe: CancelAtPointProbe) async throws -> String {
        let response = try await run("{ board { key } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        return try #require(try KanbanGraphTests.object(named: "board", in: response)["key"] as? String)
    }

    /// Gives a list of texts as the value of a variable.
    ///
    /// - Parameter texts: The texts.
    /// - Returns: The value.
    static func list(of texts: [String]) -> Map {
        .array(texts.map(Map.string))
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
    }

    @Test(
        "A cancel at a root query field or a single-item field gives CANCELLED",
        arguments: [("{ viewer { actor { id } } }", 1), ("{ board { nextTask { title } } }", 2)])
    func cancelStopsAOneItemField(query: String, point: Int) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let response = try await Self.run(query, cancellingAtPoint: point, on: graph, observedBy: probe)

        #expect(try DirectDoorGateTests.codes(of: response) == [Self.cancelledCode])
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

/// A document with lists of the call, and the number of loops of the engine over those lists.
enum ListCall: CaseIterable, Sendable {
    case untagTask, updateTaskTags, updateTaskRemovedTags, addTaskTags, addTaskAssignees, updateTaskAssignees,
        emptyTrash, undoChange, checkLinks, repairLinks, collectBoards

    /// The slug of the actor that the assignees of the calls name. The call needs an actor with this slug.
    static let actorSlug = "alice"

    /// The document of the call.
    var document: String {
        switch self {
        case .untagTask:
            "mutation($task: ID!, $names: [String!]!) { untagTask(input: { id: $task, tags: $names }) { title } }"
        case .updateTaskTags:
            "mutation($task: ID!, $names: [String!]!, $others: [String!]!) "
                + "{ updateTask(input: { id: $task, addTags: $names, removeTags: $others }) { title } }"
        case .updateTaskRemovedTags:
            "mutation($task: ID!, $names: [String!]!) "
                + "{ updateTask(input: { id: $task, removeTags: $names }) { title } }"
        case .addTaskTags:
            #"mutation($names: [String!]!) { addTask(input: { title: "x", tags: $names }) { title } }"#
        case .addTaskAssignees:
            #"mutation($actors: [ID!]!) { addTask(input: { title: "x", assignees: $actors }) { title } }"#
        case .updateTaskAssignees:
            "mutation($task: ID!, $actors: [ID!]!) { updateTask(input: { id: $task, assignees: $actors }) { title } }"
        case .emptyTrash:
            "mutation($tasks: [ID!]!) { emptyTrash(input: { ids: $tasks }) { count } }"
        case .undoChange:
            "mutation($boards: [String!]!) { undoChange(input: { boards: $boards }) { txn } }"
        case .checkLinks:
            "query($boards: [String!]!) { checkLinks(boards: $boards) { total } }"
        case .repairLinks:
            "mutation($boards: [String!]!) { repairLinks(input: { boards: $boards, dryRun: true }) { field } }"
        case .collectBoards:
            "mutation($boards: [String!]!) { collectBoards(input: { sources: $boards, dryRun: true }) { dryRun } }"
        }
    }

    /// The number of loops over the lists of the call in one run.
    var loops: Int {
        switch self {
        // The names that the field removes, the tags that a new task gets (`tagRefs`), and the assignees (`actorRefs`).
        case .untagTask, .updateTaskRemovedTags, .addTaskTags, .addTaskAssignees, .updateTaskAssignees: 1
        // The check of the removed names and of the added names, the removal, and the add.
        case .updateTaskTags: 4
        // The refs that name no task, the lookup of the tasks, and the tasks that are live.
        case .emptyTrash: 3
        // The board refs.
        case .undoChange, .checkLinks, .repairLinks, .collectBoards: 1
        }
    }

    /// The number of runs of the call. `undoChange` and `collectBoards` ask for the boards in their first run, so the
    /// engine discards that run and runs them again.
    var runs: Int {
        switch self {
        case .undoChange, .collectBoards: 2
        case .untagTask, .updateTaskTags, .updateTaskRemovedTags, .addTaskTags, .addTaskAssignees,
            .updateTaskAssignees, .emptyTrash, .checkLinks, .repairLinks:
            1
        }
    }

    /// `true` when the call needs a task in the Trash.
    var needsTrashedTask: Bool {
        self == .emptyTrash
    }

    /// `true` when the call needs the actor with the slug ``actorSlug``.
    var needsActor: Bool {
        self == .addTaskAssignees || self == .updateTaskAssignees
    }

    /// Gives the values of the variables of the document.
    ///
    /// - Parameters:
    ///   - task: The full URI of the task of the board.
    ///   - board: The key of the board.
    ///   - count: The number of items of each list.
    /// - Returns: The values.
    func variables(task: String, board: String, count: Int) -> [String: Map] {
        let names = CancelledDocumentTests.list(of: Array(repeating: "added", count: count))
        let others = CancelledDocumentTests.list(of: Array(repeating: "removed", count: count))
        let tasks = CancelledDocumentTests.list(of: Array(repeating: task, count: count))
        let boards = CancelledDocumentTests.list(of: Array(repeating: board, count: count))
        let actors = CancelledDocumentTests.list(of: Array(repeating: Self.actorSlug, count: count))
        return switch self {
        case .addTaskTags: ["names": names]
        case .addTaskAssignees: ["actors": actors]
        case .updateTaskAssignees: ["task": .string(task), "actors": actors]
        case .untagTask, .updateTaskRemovedTags: ["task": .string(task), "names": names]
        case .updateTaskTags: ["task": .string(task), "names": names, "others": others]
        case .emptyTrash: ["tasks": tasks]
        case .undoChange, .checkLinks, .repairLinks, .collectBoards: ["boards": boards]
        }
    }
}

/// Counts the cancellation points of the calls of a view, and cancels a call at one of them.
final class CancelAtPointProbe: KanbanCallObserver {
    /// The point of a cancel at the start of a call, inside the gate of the board, before its first run.
    static let callStart = 0

    /// The count of the points, and the cancel that the probe waits to run.
    private struct State {
        /// The number of points since the last ``CancelAtPointProbe/arm(atPoint:cancelling:)``.
        var pointCount = 0

        /// The number of the point that runs ``cancel``.
        var cancelPoint = Int.max

        /// Cancels the task of the call.
        var cancel: (@Sendable () -> Void)?

        /// The function of each point since the last arm, in the order of the points.
        var functions: [String] = []

        /// The number of points of derivations since the last arm. They are not in ``pointCount``.
        var derivationPointCount = 0

        /// The number of the point of a derivation that runs ``cancel``.
        var derivationCancelPoint = Int.max
    }

    /// The state, behind a lock, because the fields of a query run on different threads.
    private let state = Mutex(State())

    /// The number of cancellation points since the last arm.
    var pointCount: Int {
        state.withLock { state in state.pointCount }
    }

    /// The number of cancellation points of the derivations since the last arm. A derivation point is not a point of
    /// ``pointCount``, so the numbers of the loops do not depend on what a call derived.
    var derivationPointCount: Int {
        state.withLock { state in state.derivationPointCount }
    }

    /// Sets the point of a derivation at which the probe cancels, and starts the counts again.
    ///
    /// - Parameters:
    ///   - point: The number of the point of a derivation, from 1.
    ///   - cancel: Cancels the task of the derivation.
    func arm(atDerivationPoint point: Int, cancelling cancel: @escaping @Sendable () -> Void) {
        state.withLock { state in
            state = State(pointCount: 0, cancelPoint: Int.max, cancel: cancel, derivationCancelPoint: point)
        }
    }

    /// Counts one point of a derivation, and cancels the task at the point of the cancel.
    func reachedDerivationPoint() {
        let cancel = state.withLock { state in
            state.derivationPointCount += 1
            return state.derivationPointCount == state.derivationCancelPoint ? state.cancel : nil
        }
        cancel?()
    }

    /// Sets the point at which the probe cancels a call, and starts the count of the points again.
    ///
    /// - Parameters:
    ///   - point: The number of the point, from 1, or ``callStart``.
    ///   - cancel: Cancels the task of the call.
    func arm(atPoint point: Int, cancelling cancel: @escaping @Sendable () -> Void) {
        state.withLock { state in
            state = State(pointCount: 0, cancelPoint: point, cancel: cancel)
        }
    }

    /// Counts the points of one function in the last run of the last call since the last arm, for example
    /// `boards(of:foundIn:among:)`. A call that must load a board runs again, and a run stops at its request for the
    /// board, so only the last run has each loop. A run starts at the point of the start of its field.
    ///
    /// - Parameters:
    ///   - function: The name of the function, as `#function` gives it.
    ///   - start: The name of the function of the start point of a field of a document with one field.
    /// - Returns: The number of points.
    func pointCountInLastRun(of function: String, startingAt start: String = "cancellableField(_:)") -> Int {
        state.withLock { state in
            let lastStart = state.functions.lastIndex(of: start) ?? state.functions.startIndex
            return state.functions[lastStart...].filter { name in name == function }.count
        }
    }

    /// Counts one point, and cancels the call at the point of the cancel.
    func reachedCancellationPoint(in function: String) {
        let cancel = state.withLock { state in
            state.pointCount += 1
            state.functions.append(function)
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
