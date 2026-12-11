import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// One document that a check of a host must not miss.
struct EarlyStopCall: Sendable, CustomTestStringConvertible {
    /// The place in a document, a variable, or ``deniedArgument`` where the test puts the id of the fixture task.
    static let taskMark = "TASK"

    /// The name of the case.
    let testDescription: String

    /// The document, with ``taskMark`` at each place of the id of the task.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]

    /// The op string of the operation that the check of the host denies.
    let denied: String

    /// A text that the arguments of the field must have for the check to deny it, or `nil` for each field of the
    /// operation.
    var deniedArgument: String?
}

/// Tests that no document turns the gate off for a check of a host (divergence.md §51, cards ^d75n0yn and ^7xcvjv4).
///
/// `validate` of GraphQL 4.4.0 stops its check of the values at a list or object literal for a custom scalar, or for
/// an unknown directive argument on a fragment. The engine then runs the document, also with a wrong value. Each test
/// runs the gate as a host runs it, with a check that denies the operation of one field.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The gate of the endpoint kanban gives each field to the checks of a host", .watcherBudget)
struct EarlyStopGateTests {
    /// A directive argument that no schema has, with an object value. It stops the check of the values.
    static let stop = "... @include(if: true, x: {})"

    /// An integer that does not fit in `Int`.
    static let hugeInt = "99999999999999999999999"

    /// The mark of the id of the task, short for a document.
    static let task = EarlyStopCall.taskMark

    /// Documents that read a number that the gate cannot hold, or that give an argument through a default of a
    /// variable.
    static let calls = [
        EarlyStopCall(
            testDescription: "a huge integer in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"\(task)\", junk: \(hugeInt) }) { id } } }",
            denied: "trash task", deniedArgument: task),
        EarlyStopCall(
            testDescription: "a float that is not finite in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"\(task)\", junk: 1e999 }) { id } } }",
            denied: "trash task", deniedArgument: task),
        EarlyStopCall(
            testDescription: "a huge integer after a list literal for Priority",
            document: """
                mutation { a: addTask(input: { title: "t", priority: [] }) { id } \
                addColumn(input: { name: "Sneak" }) { id } \
                b: addTask(input: { title: "u", priority: \(hugeInt) }) { id } }
                """,
            denied: "add column"),
        EarlyStopCall(
            testDescription: "a huge integer for a string argument of a read",
            document: "{ \(stop) { board(id: \(hugeInt)) { name } } }", denied: "show board"),
        EarlyStopCall(
            testDescription: "a huge integer for the order of a column",
            document: "mutation { \(stop) { addColumn(input: { name: \"Sneak\", order: \(hugeInt) }) { id } } }",
            denied: "add column"),
        EarlyStopCall(
            testDescription: "a variable that is not finite",
            document: "mutation($p: Priority) { updateTask(input: { id: \"\(task)\", priority: $p }) { id } }",
            variables: ["p": .double(.infinity)], denied: "edit task", deniedArgument: task),
        EarlyStopCall(
            testDescription: "the default of a variable gives the id of a read",
            document: "query($id: ID! = \"\(task)\") { task(id: $id) { title } }",
            denied: "show task", deniedArgument: task),
        EarlyStopCall(
            testDescription: "the default of a variable gives the id of a mutation",
            document: "mutation($id: ID! = \"\(task)\") { trashTask(input: { id: $id }) { id } }",
            denied: "trash task", deniedArgument: task),
        EarlyStopCall(
            testDescription: "the default of a variable gives a whole input object",
            document: "mutation($in: TrashTaskInput = { id: \"\(task)\" }) { trashTask(input: $in) { id } }",
            denied: "trash task", deniedArgument: task),
    ]

    @Test("A rule that denies the field stops the call", arguments: calls)
    func deniedFieldStopsCall(call: EarlyStopCall) async throws {
        let directory = try TemporaryDirectory()
        let (graph, task) = try ColumnActorTests.makeFixtureGraph(in: directory)
        let id = NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
        let check = DenyingFieldCheck(
            denying: call.denied,
            whenArgumentsContain: call.deniedArgument?
                .replacingOccurrences(of: EarlyStopCall.taskMark, with: task.ulidString))
        let denial = await Self.denial(
            of: call.document.replacingOccurrences(of: EarlyStopCall.taskMark, with: id),
            variables: call.variables, on: graph, checkedBy: check)
        await graph.close()
        #expect(denial != nil, "\(check.arguments)")
    }

    /// A mutation with an input field that no input has, after ``stop``: the engine does not see the field.
    static let unknownInputField = "mutation { \(stop) { addColumn(input: { name: \"Review\", junk: 1 }) { name } } }"

    @Test("A check gets the arguments that the engine runs: an input field that no input has is not in them")
    func checkGetsTheArgumentsThatRun() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let check = DenyingFieldCheck()
        let denial = await Self.denial(of: Self.unknownInputField, variables: [:], on: graph, checkedBy: check)
        await graph.close()
        #expect(denial == nil)
        #expect(check.arguments == [#"{"name":"Review"}"#])
    }

    @Test("The direct door runs a document that the validation stopped at, with no input field that no input has")
    func doorRunsWithoutTheUnknownInputField() async throws {
        let response = try await ColumnActorTests.respond(
            to: Self.unknownInputField, onFixtureIn: TemporaryDirectory())
        #expect(try KanbanGraphTests.object(named: "addColumn", in: response)["name"] as? String == "Review")
    }

    /// Runs the gate of a host on a document of the agent of the session.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables.
    ///   - graph: The endpoint.
    ///   - check: The check of each field.
    /// - Returns: The denial, or `nil` when the call can run.
    private static func denial(
        of document: String, variables: [String: Map], on graph: KanbanGraph, checkedBy check: DenyingFieldCheck
    ) async -> GraphQLFieldDenial? {
        await GraphQLGate.check(
            query: document, variables: variables, operationName: nil, endpoint: graph,
            schema: GraphQLGateSchema(endpoint: graph), viewer: nil, checks: [check], isChildRun: false,
            refusesUnknownCaller: false, nameHints: graph.nameHints)
    }
}

/// A check of the gate that records the arguments of each field, and denies the fields of one operation.
final class DenyingFieldCheck: GraphQLFieldCheck {
    /// The code of a denial of this check.
    static let denialCode = "TEST_DENIED"

    /// The op string of the operation that the check denies, or `nil` to deny nothing.
    private let deniedOperation: String?

    /// A text that the arguments of a field must have for the check to deny it, or `nil` for each field of the
    /// operation.
    private let deniedArgument: String?

    /// The recorded arguments, behind a lock, because the gate calls the check from its own task.
    private let recorded = Mutex<[String]>([])

    /// Makes a check.
    ///
    /// - Parameters:
    ///   - deniedOperation: The op string of the operation to deny, or `nil` to deny nothing.
    ///   - deniedArgument: A text that the arguments of a field must have, for example the id of a task, or `nil` to
    ///     deny each field of the operation.
    init(denying deniedOperation: String? = nil, whenArgumentsContain deniedArgument: String? = nil) {
        self.deniedOperation = deniedOperation
        self.deniedArgument = deniedArgument
    }

    /// The arguments of each field that the gate gave to the check, in order.
    var arguments: [String] {
        recorded.withLock { arguments in arguments }
    }

    /// Records the arguments, and denies the work when it runs the denied operation with the denied argument.
    ///
    /// - Parameter work: The field, its operation, and its arguments.
    /// - Returns: The denial, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        recorded.withLock { arguments in arguments.append(work.fieldArgumentsJSON) }
        guard work.operation.op == deniedOperation,
            deniedArgument.map({ text in work.fieldArgumentsJSON.contains(text) }) ?? true
        else {
            return nil
        }
        return GraphQLFieldDenial(code: Self.denialCode, message: "The test denies \(work.operation.op).")
    }
}
