import Foundation
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests that the gate of a host (`GraphQLGate.check`) checks the document that the endpoint `kanban` runs
/// (divergence.md §49): the gate and the engine use the same name rewrite, and a document cannot use a response key
/// that the rewrite makes.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The gate of the endpoint kanban checks the document that the engine runs", .watcherBudget)
struct KanbanGateTests {
    /// The code of the refusal of a document that uses a reserved response key.
    static let reservedKeyCode = "RESERVED_RESPONSE_KEY"

    /// The op string of the operation of `Query.board`.
    static let showBoard = "show board"

    /// Documents whose root field only `Board` has, so that the engine reads each one in `board { … }`.
    static let boardReads = [
        "{ columns { items { name } } }",
        "{ nextTask { title } }",
        "{ next { title } }",
        "{ ...Names } fragment Names on Query { tags { items { name } } }",
    ]

    /// Documents that use a response key with the prefix of the keys of the rewrite: as an alias in an operation, in
    /// an inline fragment, in a fragment definition, below a root field, as a field name, and in a document with a
    /// raw line break in a string, which the rewrite repairs before the parse.
    static let reservedKeyReads = [
        #"{ _kanbanRoot0: board(id: "other") { name } columns { items { name } } }"#,
        "{ columns { items { name } } _kanbanRoot0: board { name } }",
        "{ ... on Query { _kanbanRoot7: board { name } } }",
        "{ ...Taken } fragment Taken on Query { _kanbanRoot0: board { name } }",
        "{ board { _kanbanRoot0: name } }",
        "{ board { ...Taken } } fragment Taken on Board { _kanbanRoot: name }",
        "{ _kanbanRoot0 }",
        "{ _kanbanRoot0: board(id: \"two\nlines\") { name } }",
    ]

    /// Subscriptions that use a reserved response key, in the operation and in a fragment definition.
    static let reservedKeySubscriptions = [
        "subscription { _kanbanRoot0: changes { txn } }",
        "subscription { ...Taken } fragment Taken on Subscription { _kanbanRoot0: changes { txn } }",
    ]

    /// Number literals that no number type holds: an integer that does not fit in `Int`, and a float that is not
    /// finite. The scalar `Priority` keeps the text of a number, so a check gets the text.
    static let unreadableNumbers = ["99999999999999999999999", "1e999"]

    /// Runs the gate of a host on a document of the agent of the session.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - graph: The endpoint.
    ///   - check: The check of each field.
    /// - Returns: The denial, or `nil` when the call can run.
    static func gate(
        _ document: String,
        on graph: KanbanGraph,
        checkedBy check: RecordingFieldCheck
    ) async -> GraphQLFieldDenial? {
        await GraphQLGate.check(
            query: document, variables: [:], operationName: nil, endpoint: graph, viewer: nil, checks: [check])
    }

    // MARK: - One name rewrite

    @Test("A rule that denies show board stops each root field that the engine reads from the board", arguments: boardReads)
    func gateDeniesBoardRead(document: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let check = RecordingFieldCheck(denying: Self.showBoard)
        let denial = await Self.gate(document, on: graph, checkedBy: check)
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "The engine runs the document: \(response)")
        #expect(denial?.code == RecordingFieldCheck.denialCode)
    }

    @Test("A rule check gets the canonical name of each argument that a Kanban alias names")
    func gateReadsCanonicalArguments() async throws {
        let directory = try TemporaryDirectory()
        let (graph, task) = try ColumnActorTests.makeFixtureGraph(in: directory)
        let id = NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
        let document = #"mutation { moveTask(input: { task_id: "\#(id)", status: "todo" }) { id } }"#
        let check = RecordingFieldCheck()
        let denial = await Self.gate(document, on: graph, checkedBy: check)
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "The engine runs the document: \(response)")
        #expect(denial == nil)
        #expect(check.works.map(\.fieldArgumentsJSON) == [#"{"column":"todo","id":"\#(id)"}"#])
    }

    @Test("A rule check gets the operation of a mutation that a Kanban verb names")
    func gateReadsKanbanVerb() async throws {
        let directory = try TemporaryDirectory()
        let (graph, task) = try ColumnActorTests.makeFixtureGraph(in: directory)
        let id = NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
        let document = #"mutation { doneTask(input: { id: "\#(id)" }) { id } }"#
        let check = RecordingFieldCheck()
        let denial = await Self.gate(document, on: graph, checkedBy: check)
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "The engine runs the document: \(response)")
        #expect(denial == nil)
        #expect(check.works.map(\.operation.op) == ["complete task"])
    }

    @Test("The gate takes a call that leaves out the optional priority, as the endpoint runs it")
    func gateTakesCallWithNoPriority() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let document = #"mutation { addTask(input: { title: "no priority" }) { id } }"#
        let check = RecordingFieldCheck()
        let denial = await Self.gate(document, on: graph, checkedBy: check)
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        #expect(denial == nil, "\(denial?.code ?? "") \(denial?.message ?? "")")
        #expect(check.works.map(\.operation.op) == ["add task"])
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
    }

    // MARK: - Reserved response keys

    @Test("A document with a reserved response key is refused, also when the gate lets it run", arguments: reservedKeyReads)
    func reservedKeyIsRefused(document: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let denial = await Self.gate(document, on: graph, checkedBy: RecordingFieldCheck())
        let response = try await KanbanGraphTests.execute(document, on: graph)
        await graph.close()
        // The gate can refuse some of these documents itself: Extras refuses two different fields under one response
        // key, and a field that the schema does not have.
        #expect([nil, GateHole.invalid].contains(denial?.code), "\(denial?.code ?? "") \(denial?.message ?? "")")
        #expect(try NameRewriteTests.errorCodes(of: response) == [Self.reservedKeyCode], "\(response)")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
    }

    @Test("A mutation with a reserved response key writes nothing, also for the field before that key")
    func reservedKeyStopsEachMutation() async throws {
        let document = """
            mutation { addTask(input: { title: "first" }) { id } \
            _kanbanRoot0: addTask(input: { title: "second" }) { id } }
            """
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: TemporaryDirectory())
        #expect(try NameRewriteTests.errorCodes(of: response) == [Self.reservedKeyCode], "\(response)")
    }

    @Test("A subscription with a reserved response key gives one response with the error", arguments: reservedKeySubscriptions)
    func reservedKeyStopsSubscription(document: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let stream = try await graph.subscribe(query: document, variables: [:], operationName: nil)
        // The close ends a stream that started, so the read below ends also when the endpoint refuses nothing.
        await graph.close()
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        #expect(try responses.flatMap(NameRewriteTests.errorCodes(of:)) == [Self.reservedKeyCode], "\(responses)")
    }

    @Test("A response key that only starts like the reserved prefix runs")
    func otherKeyRuns() async throws {
        let response = try await ColumnActorTests.respond(
            to: "{ _kanban: board { name } }", onFixtureIn: TemporaryDirectory())
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
    }

    // MARK: - Literals that the gate cannot hold as a number

    @Test("A priority number that a Double cannot hold reaches a check as its text", arguments: unreadableNumbers)
    func hugePriorityReachesCheckAsText(number: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let document = """
            mutation { addColumn(input: { name: "Review" }) { id } \
            addTask(input: { title: "t", priority: \(number) }) { id } }
            """
        let check = RecordingFieldCheck()
        let denial = await Self.gate(document, on: graph, checkedBy: check)
        await graph.close()
        #expect(denial == nil, "\(denial?.code ?? "") \(denial?.message ?? "")")
        #expect(check.works.map(\.operation.op) == ["add column", "add task"])
        #expect(check.works.last?.fieldArgumentsJSON == #"{"priority":"\#(number)","title":"t"}"#)
    }
}

/// A check of the gate that records the work of each field, and denies the fields of one operation.
final class RecordingFieldCheck: GraphQLFieldCheck {
    /// The code of a denial of this check.
    static let denialCode = "TEST_DENIED"

    /// The op string of the operation that the check denies, or `nil` to deny nothing.
    private let deniedOperation: String?

    /// A text that the arguments of a field must have for the check to deny it, or `nil` for each field of the
    /// operation.
    private let deniedArgument: String?

    /// The recorded work, behind a lock, because the gate calls the check from its own task.
    private let recorded = Mutex<[GraphQLFieldWork]>([])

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

    /// The work of each field that the gate gave to the check, in order.
    var works: [GraphQLFieldWork] {
        recorded.withLock { works in works }
    }

    /// Records the work, and denies it when it runs the denied operation with the denied argument.
    ///
    /// - Parameter work: The field, its operation, and its arguments.
    /// - Returns: The denial, or `nil`.
    func check(_ work: GraphQLFieldWork) async -> GraphQLFieldDenial? {
        recorded.withLock { works in works.append(work) }
        guard work.operation.op == deniedOperation,
            deniedArgument.map({ text in work.fieldArgumentsJSON.contains(text) }) ?? true
        else {
            return nil
        }
        return GraphQLFieldDenial(code: Self.denialCode, message: "The test denies \(work.operation.op).")
    }
}

extension GraphQLFieldWork {
    /// The operation and the arguments of the field that the check got, as `<op> <arguments as JSON>`.
    var text: String {
        "\(operation.op) \(fieldArgumentsJSON)"
    }
}
