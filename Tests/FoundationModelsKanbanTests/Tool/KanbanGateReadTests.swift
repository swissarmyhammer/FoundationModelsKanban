import Foundation
import FoundationModelsExtras
import GraphQL
import Testing
import ULID

@testable import FoundationModelsKanban

/// One document, what the check of a host must see of it, and what the endpoint must do with it.
struct GateHole: Sendable, CustomTestStringConvertible {
    /// The place in a document, a variable, or ``deniedArgument`` where the test puts the URI of the fixture task.
    static let taskMark = "TASK"

    /// The code of a document that the validation of the engine refuses.
    static let invalid = "GRAPHQL_VALIDATION_FAILED"

    /// The code of a document that the gate cannot examine, which it refuses (`GraphQLFieldDenial.cannotCheckCode`).
    static let cannotCheck = GraphQLFieldDenial.cannotCheckCode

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

    /// The code of the denial that the gate gives, or `nil` when the gate lets the document run: the check of the host
    /// denies a field (``RecordingFieldCheck/denialCode``), or the gate refuses a document that it cannot examine.
    var gateCode: String?

    /// The work that the check gets for each field that runs, as `<op> <arguments as JSON>`, in the order of the
    /// fields, with ``taskMark`` at each place of the URI of the task. It is for a document that the gate lets run.
    var works: [String] = []

    /// The code of the one error that the endpoint gives when it runs the document itself, or `nil` for a document that
    /// runs, or that the test does not run on the endpoint.
    var endpointCode: String?
}

/// Tests that no field runs that `GraphQLGate.check` did not see under its real coordinate with its real arguments
/// (divergence.md §49). The gate of Extras reads the document as the engine runs it, and fails closed: it gives a check
/// the arguments that the resolver gets (the defaults of the schema and of the variables, each value coerced by the
/// engine), and it refuses a document that it cannot examine. So for each document the gate denies, no field runs, and
/// for each document that it lets run, the check got each field with the arguments that run.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The endpoint kanban runs no field that the gate did not see", .watcherBudget)
struct KanbanGateReadTests {
    /// A directive argument that no schema has, with an object value. The literal check of the engine stops for the
    /// rest of the document there, so it does not report a later bad literal.
    static let stop = "... @include(if: true, x: {})"

    /// An integer that does not fit in `Int`.
    static let hugeInt = "99999999999999999999999"

    /// An integer that fits in `Int` and that a `Double` cannot hold exactly. The scalar `Priority` keeps the text of a
    /// number, so a check gets this text and no rounded number.
    static let inexactInt = 9_007_199_254_740_993

    /// The code of the denial of the check of the test.
    static let denied = RecordingFieldCheck.denialCode

    /// Documents with a literal that the engine reads as `null` or leaves out, and with a number that no number type
    /// holds. The literal check of the engine does not report them after ``stop``, so the endpoint refuses ``stop``.
    static let literalHoles = [
        GateHole(
            testDescription: "a huge integer in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: \(hugeInt) }) { id } } }",
            denied: "trash task", deniedArgument: GateHole.taskMark, gateCode: denied, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a float that is not finite in an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: 1e999 }) { id } } }",
            denied: "trash task", deniedArgument: GateHole.taskMark, gateCode: denied, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a huge integer after a list literal for Priority",
            document: """
                mutation { a: addTask(input: { title: "t", priority: [] }) { id } \
                addColumn(input: { name: "Sneak" }) { id } \
                b: addTask(input: { title: "u", priority: \(hugeInt) }) { id } }
                """,
            denied: "add column", gateCode: GateHole.invalid, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a huge integer for a string argument of a read",
            document: "{ \(stop) { board(id: \(hugeInt)) { name } } }",
            denied: "show board", gateCode: denied, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a huge integer for an Int field",
            document: "mutation { \(stop) { addColumn(input: { name: \"Sneak\", order: \(hugeInt) }) { id } } }",
            denied: "add column", gateCode: denied, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a variable that is not finite",
            document: "mutation($p: Priority) { updateTask(input: { id: \"TASK\", priority: $p }) { id } }",
            variables: ["p": .double(.infinity)], denied: "edit task", deniedArgument: GateHole.taskMark,
            gateCode: denied),
        GateHole(
            testDescription: "a variable with no value in a list",
            document: "mutation($t: String!) { addTask(input: { title: \"t\", tags: [$t] }) { id } }",
            gateCode: GateHole.cannotCheck, endpointCode: GateHole.invalid),
    ]

    /// Documents that the gate lets run, and what the check gets of each field that runs. The engine reads a bad
    /// literal as `null`, ignores an unknown input field and an unknown directive argument, and reads the text of a
    /// `Priority`: the check gets that, and not what the caller wrote. A document with an unknown directive argument
    /// (``stop``) is refused by the endpoint: GraphQL for Swift reports it nowhere, and its literal check stops there.
    static let seenDocuments = [
        GateHole(
            testDescription: "a huge integer in an unknown directive argument",
            document: """
                mutation { ... @include(if: true, x: \(hugeInt)) { trashTask(input: { id: "TASK" }) { id } } }
                """,
            works: [#"trash task {"id":"TASK"}"#], endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a huge integer in the default of a variable that has a value",
            document: """
                fragment Stop on Mutation { \(stop) { __typename } } \
                mutation($n: Int = \(hugeInt)) { ...Stop addColumn(input: { name: "Sneak", order: $n }) { id } }
                """,
            variables: ["n": 1], works: [#"add column {"name":"Sneak","order":1}"#], endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "an integer that a Double cannot hold",
            document: "mutation { updateTask(input: { id: \"TASK\", priority: \(inexactInt) }) { id } }",
            works: [#"edit task {"id":"TASK","priority":"9007199254740993"}"#]),
        GateHole(
            testDescription: "an integer variable that a Double cannot hold",
            document: "mutation($p: Priority) { updateTask(input: { id: \"TASK\", priority: $p }) { id } }",
            variables: ["p": .int(inexactInt)], works: [#"edit task {"id":"TASK","priority":"9007199254740993"}"#]),
        GateHole(
            testDescription: "an unknown argument of a directive on an inline fragment",
            document: "mutation { ... @include(if: true, x: 1) { addColumn(input: { name: \"Sneak\" }) { id } } }",
            works: [#"add column {"name":"Sneak"}"#], endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "an unknown argument of a directive on a fragment spread",
            document: """
                mutation { ...Add @skip(if: false, x: 1) } \
                fragment Add on Mutation { addColumn(input: { name: "Sneak" }) { id } }
                """,
            works: [#"add column {"name":"Sneak"}"#], endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "a string for an Int field",
            document: "mutation { \(stop) { addColumn(input: { name: \"Sneak\", order: \"first\" }) { id } } }",
            works: [#"add column {"name":"Sneak","order":null}"#], endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "an unknown input field",
            document: "mutation { \(stop) { trashTask(input: { id: \"TASK\", junk: \"x\" }) { id } } }",
            works: [#"trash task {"id":"TASK"}"#], endpointCode: GateHole.invalid),
    ]

    /// Documents with a literal that the schema does not take, which the gate refuses because it cannot examine them.
    static let invalidDocuments = [
        GateHole(
            testDescription: "a string for an input object",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } b: addTask(input: "t") { id } } }
                """,
            gateCode: GateHole.cannotCheck, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "null for a required input field",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } \
                addTask(input: { title: null }) { id } } }
                """,
            gateCode: GateHole.cannotCheck, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "no value for a required input field",
            document: """
                mutation { \(stop) { addColumn(input: { name: "Sneak" }) { id } \
                addTask(input: { body: "b" }) { id } } }
                """,
            gateCode: GateHole.cannotCheck, endpointCode: GateHole.invalid),
        GateHole(
            testDescription: "an object literal for Priority",
            document: "mutation { addTask(input: { title: \"t\", priority: { a: 1 } }) { id } }",
            gateCode: GateHole.invalid, endpointCode: GateHole.invalid),
    ]

    /// Documents in which the default of a variable gives an argument of a field. The gate reads the default, so the
    /// check sees the argument that runs.
    static let defaultedArguments = [
        GateHole(
            testDescription: "the id of a read",
            document: "query($id: ID! = \"TASK\") { task(id: $id) { title } }",
            denied: "show task", deniedArgument: GateHole.taskMark, gateCode: denied),
        GateHole(
            testDescription: "the id of a mutation",
            document: "mutation($id: ID! = \"TASK\") { trashTask(input: { id: $id }) { id } }",
            denied: "trash task", deniedArgument: GateHole.taskMark, gateCode: denied),
        GateHole(
            testDescription: "the id of a mutation in a fragment",
            document: """
                mutation($id: ID! = "TASK") { ...Trash } \
                fragment Trash on Mutation { trashTask(input: { id: $id }) { id } }
                """,
            denied: "trash task", deniedArgument: GateHole.taskMark, gateCode: denied),
        GateHole(
            testDescription: "a whole input object",
            document: "mutation($in: TrashTaskInput = { id: \"TASK\" }) { trashTask(input: $in) { id } }",
            denied: "trash task", deniedArgument: GateHole.taskMark, gateCode: denied),
        GateHole(
            testDescription: "an item of a list",
            document: "mutation($t: String = \"x\") { addTask(input: { title: \"t\", tags: [$t] }) { id } }",
            denied: "add task", deniedArgument: "tags", gateCode: denied),
        GateHole(
            testDescription: "a null",
            document: "mutation($b: String = null) { updateTask(input: { id: \"TASK\", body: $b }) { id } }",
            denied: "edit task", deniedArgument: "body", gateCode: denied),
    ]

    /// The text that the refusal of ``UnknownDirectiveArguments`` has in each message, and that no message of the
    /// validation of the engine has.
    static let unknownDirectiveArgumentText = "has no argument"

    /// Documents that break a rule of the engine that does not stop early. None has ``stop``: the endpoint refuses
    /// ``stop`` with the same code (``stopIsRefusedByTheEndpointRule``), so a document with it would stay refused when
    /// the rule of the engine stopped refusing.
    static let documentsTheEngineRefuses = [
        "{ board(id: \"a\", id: \"b\") { name } }",
        "{ ... @include(if: true, if: false) { board { name } } }",
        "mutation { addColumn(input: { name: \"a\", name: \"b\" }) { id } }",
        "query($a: Int, $a: Int) { boards(first: $a) { items { key } } }",
        "{ board { ...A } } fragment A on Board { name } fragment A on Board { key }",
        "query A { board { name } } query A { board { key } }",
        "{ ... on Nope { board { name } } }",
        "{ ...Missing }",
        "{ board { ...A } } fragment A on Board { tasks { items { ...B } } } fragment B on Task { dependsOn { ...B } }",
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

    /// Runs a document as a host runs it: first the gate with a check, then the endpoint when the gate gives no
    /// denial. Expects the denial of the case. When the document runs, expects the work that the check got of each
    /// field, and no error. When the case has an ``GateHole/endpointCode``, also runs the document on the endpoint
    /// with no gate, and expects that no log file changes and that the endpoint gives the one error of the case and no
    /// data.
    ///
    /// - Parameter hole: The case.
    static func expectOnlySeenFieldsRun(of hole: GateHole) async throws {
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
        #expect(denial?.code == hole.gateCode, "\(denial?.code ?? "no denial"): \(denial?.message ?? "")")
        if denial == nil {
            let expected = hole.works.map { work in work.replacingOccurrences(of: GateHole.taskMark, with: id) }
            #expect(check.works.map(\.text) == expected)
        }
        if denial == nil || hole.endpointCode != nil {
            let response = try await KanbanGraphTests.execute(document, variables: hole.variables, on: graph)
            if let code = hole.endpointCode {
                #expect(try log.nodeFileSignatures() == before)
                #expect(try NameRewriteTests.errorCodes(of: response) == [code], "\(response)")
                #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
            } else {
                #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response)")
            }
        }
        await graph.close()
    }

    @Test("A literal that the engine reads in another form is seen by the gate, or refused", arguments: literalHoles)
    func literalRunsNoUnseenField(hole: GateHole) async throws {
        try await Self.expectOnlySeenFieldsRun(of: hole)
    }

    @Test("A document that the gate lets run gives a check the arguments that run", arguments: seenDocuments)
    func checkGetsWhatRuns(hole: GateHole) async throws {
        try await Self.expectOnlySeenFieldsRun(of: hole)
    }

    @Test("A document with a bad literal that the gate cannot examine runs no field", arguments: invalidDocuments)
    func invalidDocumentRunsNoField(hole: GateHole) async throws {
        try await Self.expectOnlySeenFieldsRun(of: hole)
    }

    @Test("A variable default that gives an argument of a field is seen by the check", arguments: defaultedArguments)
    func defaultedArgumentIsSeen(hole: GateHole) async throws {
        try await Self.expectOnlySeenFieldsRun(of: hole)
    }

    /// Gives the messages of the errors of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The messages, in the order of the errors.
    /// - Throws: An error when the response has no `errors` list.
    static func messages(of response: String) throws -> [String] {
        try NameRewriteTests.errors(of: response).compactMap { error in error["message"] as? String }
    }

    @Test("A document that the engine refuses is refused by a rule of the engine", arguments: documentsTheEngineRefuses)
    func engineRefusalStays(document: String) async throws {
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: TemporaryDirectory())
        #expect(Set(try NameRewriteTests.errorCodes(of: response)) == [GateHole.invalid], "\(response)")
        let rules = try Self.messages(of: response).filter { message in
            message.contains(Self.unknownDirectiveArgumentText)
        }
        #expect(rules.isEmpty, "\(response)")
    }

    @Test("A directive argument that its directive does not have is refused by the endpoint rule, with the engine code")
    func stopIsRefusedByTheEndpointRule() async throws {
        let document = "{ \(Self.stop) { board { name } } }"
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: TemporaryDirectory())
        #expect(try NameRewriteTests.errorCodes(of: response) == [GateHole.invalid], "\(response)")
        let rules = try Self.messages(of: response).filter { message in
            message.contains(Self.unknownDirectiveArgumentText)
        }
        #expect(rules.count == 1, "\(response)")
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

    @Test("A rule check gets a literal as the engine coerces it, not as the caller wrote it")
    func checkGetsCoercedLiteral() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let document = """
            mutation { trashColumn(input: { id: 5 }) { id } addTask(input: { title: "t", tags: "one" }) { id } }
            """
        let check = RecordingFieldCheck()
        _ = await KanbanGateTests.gate(document, on: graph, checkedBy: check)
        await graph.close()
        #expect(check.works.map(\.fieldArgumentsJSON) == [#"{"id":"5"}"#, #"{"tags":["one"],"title":"t"}"#])
    }

    @Test("A rule check of a root field gets the same arguments as its root arguments")
    func rootArgumentsEqualFieldArguments() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let check = RecordingFieldCheck()
        let document = #"mutation { addColumn(input: { name: "Review" }) { id } }"#
        _ = await KanbanGateTests.gate(document, on: graph, checkedBy: check)
        await graph.close()
        #expect(check.works.map(\.rootArgumentsJSON) == check.works.map(\.fieldArgumentsJSON))
        #expect(check.works.map(\.fieldArgumentsJSON) == [#"{"name":"Review"}"#])
    }
}
