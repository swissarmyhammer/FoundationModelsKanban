import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsKanban

/// One document that the endpoint must not run, and the check of a host that must not miss its field.
struct GateHole: Sendable, CustomTestStringConvertible {
    /// The place in a document, a variable, or ``deniedArgument`` where the test puts the URI of the fixture task.
    static let taskMark = "TASK"

    /// The code of the refusal of a document that the gate cannot read as the engine runs it.
    static let uncheckable = "UNCHECKABLE_DOCUMENT"

    /// The code of a document that the validation of the engine refuses.
    static let invalid = "GRAPHQL_VALIDATION_FAILED"

    /// The name of the case.
    let testDescription: String

    /// The document, with ``taskMark`` at each place of the URI of the task.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]

    /// The op string of the operation that the check of the host denies, or `nil` for a check that denies nothing.
    var denied: String?

    /// A text that the arguments of the field must have for the check to deny it, or `nil` for each field of the
    /// operation.
    var deniedArgument: String?

    /// The code of the one error of the response.
    var code = GateHole.uncheckable
}

/// Tests that no field runs that `GraphQLGate.check` did not see under its real coordinate with its real arguments
/// (divergence.md §49): the endpoint refuses each document that the gate cannot read, or cannot give to a check as
/// the engine runs it.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The endpoint kanban runs no field that the gate cannot read", .watcherBudget)
struct KanbanGateReadTests {
    /// A directive argument that no schema has, with an object value. Before the fix, it stopped the literal check of
    /// the engine for the rest of the document.
    static let stop = "... @include(if: true, x: {})"

    /// An integer that does not fit in `Int`.
    static let hugeInt = "99999999999999999999999"

    /// An integer that fits in `Int` and that a `Double` cannot hold exactly: the gate gives a check a different
    /// number.
    static let inexactInt = 9_007_199_254_740_993

    /// Documents for which the gate gives no denial, or gives a check other arguments than the engine runs.
    static let unreadableDocuments = [
        GateHole(
            testDescription: "a huge integer in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: \(hugeInt) }) { id } } }",
            denied: "trash task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "a float that is not finite in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: 1e999 }) { id } } }",
            denied: "trash task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "a huge integer after a list literal for Priority",
            document: """
                mutation { a: addTask(input: { title: "t", priority: [] }) { id } \
                addColumn(input: { name: "Sneak" }) { id } \
                b: addTask(input: { title: "u", priority: \(hugeInt) }) { id } }
                """,
            denied: "add column", code: GateHole.invalid),
        GateHole(
            testDescription: "a huge integer for a string argument of a read",
            document: "{ \(stop) { board(id: \(hugeInt)) { name } } }",
            denied: "show board"),
        GateHole(
            testDescription: "a huge integer in an unknown directive argument",
            document: """
                mutation { ... @include(if: true, x: \(hugeInt)) { trashTask(input: { id: "TASK" }) { id } } }
                """),
        GateHole(
            testDescription: "a huge integer for an Int field",
            document: "mutation { \(stop) { addColumn(input: { name: \"Sneak\", order: \(hugeInt) }) { id } } }",
            denied: "add column"),
        GateHole(
            testDescription: "a huge integer in the default of a variable that has a value",
            document: """
                fragment Stop on Mutation { \(stop) { __typename } } \
                mutation($n: Int = \(hugeInt)) { ...Stop addColumn(input: { name: "Sneak", order: $n }) { id } }
                """,
            variables: ["n": 1]),
        GateHole(
            testDescription: "an integer that the gate rounds",
            document: "mutation { updateTask(input: { id: \"TASK\", priority: \(inexactInt) }) { id } }"),
        GateHole(
            testDescription: "an integer variable that the gate rounds",
            document: "mutation($p: Priority) { updateTask(input: { id: \"TASK\", priority: $p }) { id } }",
            variables: ["p": .int(inexactInt)]),
        GateHole(
            testDescription: "a variable that is not finite",
            document: "mutation($p: Priority) { updateTask(input: { id: \"TASK\", priority: $p }) { id } }",
            variables: ["p": .double(.infinity)], denied: "update task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "a variable with no value in a list",
            document: "mutation($t: String!) { addTask(input: { title: \"t\", tags: [$t] }) { id } }"),
    ]

    /// Documents with a name or a literal that the schema does not take, which ran because the literal check of the
    /// engine stopped early.
    static let invalidDocuments = [
        GateHole(
            testDescription: "an unknown argument of a directive on an inline fragment",
            document: "mutation { ... @include(if: true, x: 1) { addColumn(input: { name: \"Sneak\" }) { id } } }"),
        GateHole(
            testDescription: "an unknown argument of a directive on a fragment spread",
            document: """
                mutation { ...Add @skip(if: false, x: 1) } \
                fragment Add on Mutation { addColumn(input: { name: "Sneak" }) { id } }
                """),
        GateHole(
            testDescription: "a string for an Int field",
            document: "mutation { \(stop) { addColumn(input: { name: \"Sneak\", order: \"first\" }) { id } } }"),
        GateHole(
            testDescription: "an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: \"x\" }) { id } } }"),
        GateHole(
            testDescription: "a string for an input object",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } b: addTask(input: "t") { id } } }
                """),
        GateHole(
            testDescription: "null for a required input field",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } \
                addTask(input: { title: null }) { id } } }
                """),
        GateHole(
            testDescription: "no value for a required input field",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } \
                addTask(input: { body: "b" }) { id } } }
                """),
        GateHole(
            testDescription: "an object literal for Priority",
            document: "mutation { addTask(input: { title: \"t\", priority: { a: 1 } }) { id } }",
            code: GateHole.invalid),
    ]

    /// Documents in which the default of a variable gives an argument of a field. The gate does not read the default,
    /// so a check does not see the argument that runs.
    static let defaultedArguments = [
        GateHole(
            testDescription: "the id of a read",
            document: "query($id: ID! = \"TASK\") { task(id: $id) { title } }",
            denied: "show task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "the id of a mutation",
            document: "mutation($id: ID! = \"TASK\") { trashTask(input: { id: $id }) { id } }",
            denied: "trash task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "the id of a mutation in a fragment",
            document: """
                mutation($id: ID! = "TASK") { ...Trash } \
                fragment Trash on Mutation { trashTask(input: { id: $id }) { id } }
                """,
            denied: "trash task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "a whole input object",
            document: "mutation($in: TrashTaskInput = { id: \"TASK\" }) { trashTask(input: $in) { id } }",
            denied: "trash task", deniedArgument: GateHole.taskMark),
        GateHole(
            testDescription: "an item of a list",
            document: "mutation($t: String = \"x\") { addTask(input: { title: \"t\", tags: [$t] }) { id } }",
            denied: "add task", deniedArgument: "tags"),
        GateHole(
            testDescription: "a null",
            document: "mutation($b: String = null) { updateTask(input: { id: \"TASK\", body: $b }) { id } }",
            denied: "update task", deniedArgument: "body"),
    ]

    /// Documents that break a rule of the engine that does not stop early. Each one also has ``stop``.
    static let documentsTheEngineRefuses = [
        "{ \(stop) { board(id: \"a\", id: \"b\") { name } } }",
        "{ ... @include(if: true, if: false) { board { name } } }",
        "mutation { \(stop) { addColumn(input: { name: \"a\", name: \"b\" }) { id } } }",
        "query($a: Int, $a: Int) { \(stop) { boards(first: $a) { items { key } } } }",
        "{ \(stop) { board { ...A } } } fragment A on Board { name } fragment A on Board { key }",
        "query A { \(stop) { board { name } } } query A { board { key } }",
        "{ \(stop) { ... on Nope { board { name } } } }",
        "{ \(stop) { ...Missing } }",
        "{ \(stop) { board { ...A } } } fragment A on Board { tasks { items { ...B } } } "
            + "fragment B on Task { dependsOn { ...B } }",
    ]

    /// Documents that use variables, defaults, directives, and short literal forms, and that run.
    static let documentsThatRun = [
        GateHole(
            testDescription: "a variable default that only a directive reads",
            document: "query($yes: Boolean = true) { board @include(if: $yes) { name } }"),
        GateHole(
            testDescription: "a variable with a default and a value",
            document: "query($id: ID! = \"none\") { task(id: $id) { title } }",
            variables: ["id": .string(GateHole.taskMark)]),
        GateHole(
            testDescription: "introspection and literals of each kind",
            document: """
                { __type(name: "Task") { fields(includeDeprecated: true) { name } } \
                board { __typename tasks(first: 2, filter: null) { items { title } } } }
                """),
        GateHole(
            testDescription: "one value for a list, an empty list, a word and an exact integer for Priority",
            document: """
                mutation { a: addTask(input: { title: "t", tags: "one", assignees: [], priority: high }) { id } \
                b: addTask(input: { title: "u", priority: \(inexactInt - 1) }) { id } }
                """),
    ]

    /// Subscriptions that the endpoint must not start.
    static let refusedSubscriptions = [
        "subscription { \(stop) { changes(board: \(hugeInt)) { txn } } }",
        "subscription { ... @include(if: true, x: 1) { changes { txn } } }",
        "subscription($board: String = \"other\") { changes(board: $board) { txn } }",
    ]

    /// Runs a document as a host runs it: first the gate with a check, then the endpoint when the gate gives no
    /// denial. Expects that no log file changes, and that the endpoint gives the one error of the case and no data.
    ///
    /// - Parameter hole: The case.
    static func expectNoFieldRuns(of hole: GateHole) async throws {
        let directory = try TemporaryDirectory()
        let (graph, task) = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        let log = EventLog(repositoryAt: directory.url)
        let before = try log.nodeFileSignatures()
        let id = NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
        let document = hole.document.replacingOccurrences(of: GateHole.taskMark, with: id)
        let check = RecordingFieldCheck(
            denying: hole.denied,
            whenArgumentsContain: hole.deniedArgument?.replacingOccurrences(of: GateHole.taskMark, with: id))
        let denial = await GraphQLGate.check(
            query: document, variables: hole.variables, operationName: nil, endpoint: graph, viewer: nil,
            checks: [check])
        var response: String?
        if denial == nil {
            response = try await KanbanGraphTests.execute(document, variables: hole.variables, on: graph)
        }
        await graph.close()
        #expect(try log.nodeFileSignatures() == before)
        if let response {
            #expect(try NameRewriteTests.errorCodes(of: response) == [hole.code], "\(response)")
            #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
        }
    }

    @Test("A document that the gate cannot read as it runs runs no field", arguments: unreadableDocuments)
    func unreadableDocumentRunsNoField(hole: GateHole) async throws {
        try await Self.expectNoFieldRuns(of: hole)
    }

    @Test("A document with a bad name or literal runs no field", arguments: invalidDocuments)
    func invalidDocumentRunsNoField(hole: GateHole) async throws {
        try await Self.expectNoFieldRuns(of: hole)
    }

    @Test("A variable default that gives an argument of a field runs no field", arguments: defaultedArguments)
    func defaultedArgumentRunsNoField(hole: GateHole) async throws {
        try await Self.expectNoFieldRuns(of: hole)
    }

    @Test("A document that the engine refuses stays refused", arguments: documentsTheEngineRefuses)
    func engineRefusalStays(document: String) async throws {
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: TemporaryDirectory())
        let codes = try NameRewriteTests.errorCodes(of: response)
        #expect(Set(codes) == [GateHole.invalid], "\(response)")
    }

    @Test("A document that the gate can read runs", arguments: documentsThatRun)
    func readableDocumentRuns(hole: GateHole) async throws {
        let directory = try TemporaryDirectory()
        let (graph, task) = try ColumnActorTests.makeFixtureGraph(in: directory)
        let id = NodeURI(boardKey: KanbanGraphTests.boardKey.description, ref: .task(task)).description
        let variables = hole.variables.mapValues { value in value == .string(GateHole.taskMark) ? .string(id) : value }
        let response = try await KanbanGraphTests.execute(hole.document, variables: variables, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
    }

    @Test("A rule check gets a literal as the caller wrote it, not as the engine coerces it")
    func checkGetsWrittenLiteral() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let document = """
            mutation { trashColumn(input: { id: 5 }) { id } addTask(input: { title: "t", tags: "one" }) { id } }
            """
        let check = RecordingFieldCheck()
        _ = await KanbanGateTests.gate(document, on: graph, checkedBy: check)
        await graph.close()
        #expect(check.works.map(\.argumentsJSON) == [#"{"id":5}"#, #"{"tags":"one","title":"t"}"#])
    }

    @Test("A subscription that the gate cannot read gives one response with the error", arguments: refusedSubscriptions)
    func unreadableSubscriptionDoesNotStart(document: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let stream = try await graph.subscribe(query: document, variables: [:], operationName: nil)
        // The close ends a stream that started, so the read below ends also when the endpoint refuses nothing.
        await graph.close()
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        #expect(try responses.flatMap(NameRewriteTests.errorCodes(of:)) == [GateHole.uncheckable], "\(responses)")
    }
}
