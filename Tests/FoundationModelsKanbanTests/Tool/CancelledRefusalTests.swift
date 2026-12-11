import Foundation
import GraphQL
import OrderedCollections
import Testing

@testable import FoundationModelsKanban

/// One call whose size a test changes by one item, and the loops that the item must give a cancellation point.
struct RefusalLoop: Sendable, CustomTestStringConvertible {
    /// The name of the case.
    let testDescription: String

    /// The number of items of the smaller call. The larger call has one item more.
    var firstSize = 1

    /// The points that each item adds, by the function that has the point (`#function`). A function that has two
    /// overloads gives the sum of both.
    let pointsOfAnItem: [String: Int]

    /// Gives the call with a number of items.
    let call: @Sendable (Int) -> RefusalCall
}

/// A document, its variables, and its operation name.
struct RefusalCall: Sendable {
    /// The GraphQL document.
    let query: String

    /// The values of the variables of the document.
    var variables: [String: Map] = [:]

    /// The operation to run, or `nil`.
    var operationName: String?
}

/// Tests that each loop of the checks that the endpoint makes before it runs a field has a cancellation point
/// (divergence.md §50, card ^d6y9p5z): the text scan, the ceilings, the reads of the document and of its variables, and
/// the read of the gate. These points are reported apart from the points of the run, so that the number of the points
/// of a run does not depend on the size of its document.
///
/// As in ``CancelledDocumentTests``, no test reads a clock. A loop test counts the points of one call two times: with
/// some items, and with one more item. A loop with no point adds nothing.
@Suite("KanbanGraph: the checks of a document have cancellation points", .watcherBudget, .timeLimit(.minutes(1)))
struct CancelledRefusalTests {
    /// The mutation that adds one task. A cancel in the checks must leave the board as it was.
    static let addsATask = #"mutation { addTask(input: { title: "added" }) { id } }"#

    /// The functions of the two rules that walk a document node by node.
    static let walkRules = ["rule(context:)", "wholeDocumentRule(context:)"]

    // MARK: - Documents

    /// Gives a list of the same word.
    static func repeated(_ word: String, _ count: Int) -> String {
        Array(repeating: word, count: count).joined(separator: " ")
    }

    /// Gives a document with fields `a0`, `a1`, and so on, each with an argument.
    static func fieldsWithArguments(_ count: Int) -> String {
        "{ " + (0..<count).map { index in #"a\#(index): node(id: "x") { id }"# }.joined(separator: " ") + " }"
    }

    /// Gives a document with a variable, a default, and a field for each of some names.
    static func variablesAndFields(_ count: Int) -> RefusalCall {
        let definitions = (0..<count).map { index in #"$v\#(index): ID = "x""# }.joined(separator: " ")
        let fields = (0..<count).map { index in "a\(index): node(id: $v\(index)) { id }" }.joined(separator: " ")
        let values = (0..<count).map { index in ("v\(index)", Map.string("x")) }
        return RefusalCall(
            query: "query(\(definitions)) { \(fields) }", variables: Dictionary(uniqueKeysWithValues: values))
    }

    /// Gives an `AddTaskInput` object with some of its fields.
    static func taskInput(_ count: Int) -> Map {
        let fields: [(String, Map)] = [("title", .string("t")), ("body", .string("b"))]
        return .dictionary(OrderedDictionary(uniqueKeysWithValues: fields.prefix(count)))
    }

    /// The loops of the checks, each with the call that an item changes.
    static let loops: [RefusalLoop] = [
        RefusalLoop(
            testDescription: "the tokens of the text, and the fields of a selection set",
            pointsOfAnItem: [
                "addToken()": 1, "measure(_:at:)": 2, "reservedKey(in:prefix:)": 1, "init(of:in:values:)": 1,
                "rule(context:)": 2, "wholeDocumentRule(context:)": 2,
            ],
            call: { count in RefusalCall(query: "{ board { \(repeated("name", count)) } }") }),
        RefusalLoop(
            testDescription: "the values of a variable",
            pointsOfAnItem: [
                "nests(_:atMost:)": 1, "size(of:after:)": 1, "unknownKeys(in:of:)": 1, "numberFault(in:)": 1,
            ],
            call: { count in
                RefusalCall(
                    query: "query($ids: [ID!]!) { nodes(ids: $ids) { id } }",
                    variables: ["ids": .array(Array(repeating: .string("x"), count: count))])
            }),
        RefusalLoop(
            testDescription: "the keys of an object in a variable",
            pointsOfAnItem: [
                "nests(_:atMost:)": 1, "size(of:after:)": 1, "unknownKeys(in:of:)": 1, "numberFault(in:)": 1,
            ],
            call: { count in
                RefusalCall(
                    query: "mutation($input: AddTaskInput!) { addTask(input: $input) { id } }",
                    variables: ["input": taskInput(count)])
            }),
        RefusalLoop(
            testDescription: "the definitions of a document, and the spreads of its fragments",
            pointsOfAnItem: [
                "check(_:)": 1, "operation(of:named:)": 3, "init(reading:levels:variableSizes:)": 2,
                "reservedResponseKey(in:)": 1, "init(of:in:values:)": 3,
            ],
            call: { count in
                let spreads = (0..<count).map { index in "...F\(index)" }.joined(separator: " ")
                let fragments = (0..<count).map { index in "fragment F\(index) on Board { name }" }
                return RefusalCall(query: (["{ board { \(spreads) } }"] + fragments).joined(separator: " "))
            }),
        RefusalLoop(
            testDescription: "the operations of a document",
            firstSize: 2,
            pointsOfAnItem: ["check(_:)": 2, "operation(of:named:)": 3],
            call: { count in
                let operations = (0..<count).map { index in "query O\(index) { board { name } }" }
                return RefusalCall(query: operations.joined(separator: " "), operationName: "O\(count - 1)")
            }),
        RefusalLoop(
            testDescription: "the arguments and the values of a field",
            pointsOfAnItem: ["size(of:)": 4, "read(_:)": 1],
            call: { count in RefusalCall(query: fieldsWithArguments(count)) }),
        RefusalLoop(
            testDescription: "the items of a list literal",
            pointsOfAnItem: ["size(of:)": 2, "read(_:)": 1, "addToken()": 1],
            call: { count in
                let items = (0..<count).map { _ in #""x""# }.joined(separator: " ")
                return RefusalCall(query: "{ nodes(ids: [\(items)]) { id } }")
            }),
        RefusalLoop(
            testDescription: "the fields of an object literal",
            pointsOfAnItem: ["size(of:)": 2, "read(_:)": 1],
            call: { count in
                let fields = [#"title: "t""#, #"body: "b""#].prefix(count).joined(separator: " ")
                return RefusalCall(query: "mutation { addTask(input: { \(fields) }) { id } }")
            }),
        RefusalLoop(
            testDescription: "the directives of a field",
            pointsOfAnItem: ["size(of:)": 6],
            call: { count in
                RefusalCall(query: "{ board { name \(repeated("@include(if: true)", count)) } }")
            }),
        RefusalLoop(
            testDescription: "the variables of an operation",
            pointsOfAnItem: [
                "check(_:variables:operationName:schema:)": 1, "faultOfGateRead(of:variables:named:)": 1,
                "init(of:in:values:)": 3, "size(of:after:)": 1, "nests(_:atMost:)": 1, "numberFault(in:)": 1,
                "unknownKeys(in:of:)": 1,
            ],
            call: { count in variablesAndFields(count) }),
    ]

    // MARK: - Helpers

    /// Runs a call with no cancel, and gives the function of each point of the checks of its document.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    /// - Returns: The functions, in the order of the points.
    static func refusalFunctions(
        of call: RefusalCall,
        on graph: KanbanGraph,
        observedBy probe: CancelAtPointProbe
    ) async throws -> [String] {
        probe.arm(atRefusalPoint: .max) {}
        _ = try await graph.execute(
            query: call.query, variables: call.variables, operationName: call.operationName,
            viewer: CancelBoard.person)
        return probe.refusalFunctions
    }

    /// Runs a call in a task of its own, which the probe cancels at one point of the checks of its document.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - point: The number of the point of the checks that cancels the call, from 1.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine.
    /// - Returns: The response JSON text.
    static func run(
        _ call: RefusalCall,
        cancellingAtRefusalPoint point: Int,
        on graph: KanbanGraph,
        observedBy probe: CancelAtPointProbe
    ) async throws -> String {
        let armed = TestGate()
        let task = Task {
            try await armed.waitUntilReleased()
            return try await graph.execute(
                query: call.query, variables: call.variables, operationName: call.operationName,
                viewer: CancelBoard.person)
        }
        probe.arm(atRefusalPoint: point) { task.cancel() }
        armed.release()
        return try await task.value
    }

    // MARK: - The loops

    @Test("Each item of a loop of the checks of a document adds its cancellation points", arguments: loops)
    func eachItemOfALoopHasAPoint(_ loop: RefusalLoop) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await CancelBoard.makeBoard(in: directory, reportingTo: probe)
        let small = try await Self.refusalFunctions(of: loop.call(loop.firstSize), on: graph, observedBy: probe)
        let large = try await Self.refusalFunctions(of: loop.call(loop.firstSize + 1), on: graph, observedBy: probe)

        let added = loop.pointsOfAnItem.keys.reduce(into: [String: Int]()) { added, function in
            added[function] = large.filter { name in name == function }.count - small.filter { name in name == function }.count
        }
        #expect(added == loop.pointsOfAnItem)
        await graph.close()
    }

    // MARK: - The cancel

    @Test("A cancel at a point of the checks of a document runs no field and changes nothing", arguments: CancelPosition.allCases)
    func cancelInTheChecksRunsNoField(_ position: CancelPosition) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await CancelBoard.makeBoard(in: directory, reportingTo: probe)
        let call = RefusalCall(query: Self.addsATask)
        let points = try await Self.refusalFunctions(of: call, on: graph, observedBy: probe).count
        let titles = try await CancelBoard.titles(on: graph)

        let response = try await Self.run(
            call, cancellingAtRefusalPoint: position.point(of: points), on: graph, observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0], "\(response)")
        // No run began, so no point of a run was reached, and the call took no board.
        #expect(probe.pointCount == 0)
        #expect(try await CancelBoard.titles(on: graph) == titles)
        await graph.close()
    }

    @Test("A cancel in a rule that walks a document stops the walk of that rule", arguments: walkRules)
    func cancelInAWalkStopsTheWalk(_ rule: String) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await CancelBoard.makeBoard(in: directory, reportingTo: probe)
        let call = RefusalCall(query: "{ board { \(Self.repeated("name", 4)) } }")
        let functions = try await Self.refusalFunctions(of: call, on: graph, observedBy: probe)
        let firstPoint = try #require(functions.firstIndex(of: rule)) + 1
        try #require(functions.filter { name in name == rule }.count > 1)

        let response = try await Self.run(call, cancellingAtRefusalPoint: firstPoint, on: graph, observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0], "\(response)")
        // The walk ends at its first node, and the next point after the walk throws.
        #expect(probe.refusalPointCount(in: rule) == 1)
        #expect(probe.refusalFunctions.count == firstPoint + 1)
        await graph.close()
    }

    @Test("A cancelled start of a subscription in the checks gives a stream with one CANCELLED response")
    func cancelInTheChecksOfASubscriptionGivesOneResponse() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await CancelBoard.makeBoard(in: directory, reportingTo: probe)
        let armed = TestGate()
        let task = Task {
            try await armed.waitUntilReleased()
            return try await graph.subscribe(
                query: "subscription { changes { txn } }", variables: [:], operationName: nil,
                viewer: CancelBoard.person)
        }
        probe.arm(atRefusalPoint: 1) { task.cancel() }
        armed.release()
        let stream = try await task.value

        let codes = try await stream
            .map { response in try CancelBoard.codes(of: response) }
            .reduce(into: [[String]]()) { all, codes in all.append(codes) }
        #expect(codes == [[CancelledDocumentTests.cancelledCode]])
        await graph.close()
    }
}

/// Where in the checks of a document a test cancels the call.
enum CancelPosition: CaseIterable, CustomTestStringConvertible {
    /// At the first point.
    case first

    /// At a point in the middle.
    case middle

    /// At the last point, which comes before the run.
    case last

    var testDescription: String {
        switch self {
        case .first: "first"
        case .middle: "middle"
        case .last: "last"
        }
    }

    /// Gives the number of the point.
    ///
    /// - Parameter count: The number of points of the checks.
    /// - Returns: The number of the point, from 1.
    func point(of count: Int) -> Int {
        switch self {
        case .first: 1
        case .middle: count / 2
        case .last: count
        }
    }
}
