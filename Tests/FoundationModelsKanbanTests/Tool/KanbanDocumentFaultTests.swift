import Foundation
import FoundationModelsExtras
import GraphQL
import OrderedCollections
import Testing

@testable import FoundationModelsKanban

/// One call that the endpoint must refuse with one error.
struct RefusedCall: Sendable, CustomTestStringConvertible {
    /// The name of the case.
    let testDescription: String

    /// The document.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]

    /// The code of the one error of the response.
    var code = KanbanDocumentCeilingTests.tooLarge
}

/// Tests that a caller's document cannot end the process in GraphQL 4.4.0, or hang the endpoint `kanban`, with a text
/// or a value that the ceilings of the shape do not bound (divergence.md §49). The endpoint refuses each one before the
/// library code that fails reads it.
///
/// No test measures a time. Each case is a little past a ceiling.
@Suite("The endpoint kanban refuses what ends or hangs the GraphQL engine", .watcherBudget)
struct KanbanDocumentFaultTests {
    /// The code of a text that does not parse.
    static let parseFailed = "GRAPHQL_PARSE_FAILED"

    /// The code of a document that is not valid.
    static let invalid = "GRAPHQL_VALIDATION_FAILED"

    /// The most errors of a response for a document that does not validate.
    static let reportedErrors = 100

    /// Gives some aliased copies of one selection, one for each index.
    static func aliased(_ count: Int, _ selection: (Int) -> String) -> String {
        (0..<count).map { index in "a\(index): \(selection(index))" }.joined(separator: " ")
    }

    /// Gives the same operation some times.
    static func repeated(_ operation: String, _ count: Int) -> String {
        Array(repeating: operation, count: count).joined(separator: " ")
    }

    /// Gives a document that reads a list variable at some fields.
    static func listReads(fields: Int) -> String {
        "query($v: [ID!]!) { \(aliased(fields) { _ in "board(id: $v) { name }" }) }"
    }

    /// Gives a list of some strings.
    static func strings(_ count: Int) -> Map {
        .array(Array(repeating: .string(""), count: count))
    }

    /// Gives the JSON text of a list of some empty strings.
    static func jsonList(_ count: Int) -> String {
        "[" + Array(repeating: "\"\"", count: count).joined(separator: ",") + "]"
    }

    // MARK: - Calls that end the process

    /// Documents with two equal operations, and one with an anonymous operation beside another one.
    static let repeatedOperations = [
        RefusedCall(testDescription: "{a} 10 times", document: repeated("{a}", 10), code: invalid),
        RefusedCall(testDescription: "{a} 50 times", document: repeated("{a}", 50), code: invalid),
        RefusedCall(
            testDescription: "one query 200 times", document: repeated("{board{name}}", 200), code: invalid),
        RefusedCall(
            testDescription: "one named query 200 times", document: repeated("query q{board{name}}", 200),
            code: invalid),
        RefusedCall(
            testDescription: "an anonymous operation beside a named one",
            document: "{ board { name } } query q { board { name } }", code: invalid),
    ]

    /// Documents that end inside an escape of a string.
    static let unfinishedEscapes = [
        RefusedCall(testDescription: "after \\u", document: "{a(x:\"\\u", code: parseFailed),
        RefusedCall(testDescription: "after \\u00", document: "{a(x:\"\\u00", code: parseFailed),
        RefusedCall(testDescription: "after a backslash", document: "{a(x:\"\\", code: parseFailed),
    ]

    /// Documents with a definition that is no operation and no fragment.
    static let schemaDefinitions = [
        RefusedCall(testDescription: "a schema definition", document: "schema { query: Query }", code: invalid),
        RefusedCall(
            testDescription: "a schema definition with an operation",
            document: "schema { query: Query } { board { name } }", code: invalid),
        RefusedCall(
            testDescription: "a schema extension",
            document: "extend schema { query: Query } { board { name } }", code: invalid),
        RefusedCall(
            testDescription: "a type definition", document: "type T { a: Int } { board { name } }", code: invalid),
    ]

    // MARK: - Calls that hang

    /// Calls past a ceiling that the shape of the document does not bound.
    static let slowCalls = [
        RefusedCall(
            testDescription: "3 lists of the introspection one in the other",
            document: "{ __type(name: \"Node\") { possibleTypes { interfaces { possibleTypes { name } } } } }"),
        RefusedCall(
            testDescription: "3 lists of the introspection, through fragments",
            document: "{ __schema { types { fields { type { ...F } } } } } "
                + "fragment F on __Type { interfaces { ...G } } fragment G on __Type { possibleTypes { name } }"),
        RefusedCall(
            testDescription: "a large variable that many fields read", document: listReads(fields: 600),
            variables: ["v": strings(2_000)]),
        RefusedCall(
            testDescription: "more values in a variable than the ceiling", document: "{ board { name } }",
            variables: ["v": strings(1_048_576)]),
        RefusedCall(
            testDescription: "101 root fields that the schema does not have",
            document: "{ \(aliased(101) { index in "x\(index)" }) }"),
        RefusedCall(
            testDescription: "a name of 1,025 bytes that the schema does not have",
            document: "{ \(String(repeating: "x", count: 1_025)) }"),
        RefusedCall(
            testDescription: "101 keys of a variable that the input does not have",
            document: "mutation($input: AddTaskInput!) { addTask(input: $input) { id } }",
            variables: [
                "input": .dictionary(
                    OrderedDictionary(uniqueKeysWithValues: (0..<101).map { index in ("x\(index)", Map.int(1)) }))
            ]),
        RefusedCall(
            testDescription: "150,001 items in a JSON string at a field that only a Kanban alias names",
            document: "mutation { addTask(input: { title: \"t\", labels: "
                + "\"\(jsonList(150_001).replacingOccurrences(of: "\"", with: "\\\""))\" }) { id } }"),
    ]

    /// Runs a call that must write nothing, and expects its one error.
    static func expectRefused(_ call: RefusedCall) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let response = try await KanbanGraphTests.execute(call.document, variables: call.variables, on: graph)
        await graph.close()
        #expect(try NameRewriteTests.errorCodes(of: response) == [call.code], "\(response.prefix(500))")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil)
    }

    @Test("Equal operations run no field, and do not end the process", arguments: repeatedOperations)
    func repeatedOperationRunsNoField(call: RefusedCall) async throws {
        try await Self.expectRefused(call)
    }

    @Test("Equal fragments do not end the process: the engine refuses them itself")
    func equalFragmentsDoNotEndTheProcess() async throws {
        let document = "{ board { ...F } } " + Self.repeated("fragment F on Board { name }", 50)
        let response = try await ColumnActorTests.respond(to: document, onFixtureIn: TemporaryDirectory())
        #expect(Set(try NameRewriteTests.errorCodes(of: response)) == [Self.invalid], "\(response.prefix(500))")
    }

    @Test("A text that ends inside an escape does not end the process", arguments: unfinishedEscapes)
    func unfinishedEscapeRunsNoField(call: RefusedCall) async throws {
        try await Self.expectRefused(call)
    }

    @Test("A schema or type definition runs no field, and does not end the process", arguments: schemaDefinitions)
    func schemaDefinitionRunsNoField(call: RefusedCall) async throws {
        try await Self.expectRefused(call)
    }

    @Test("A call that would hang the endpoint runs no field", arguments: slowCalls)
    func slowCallRunsNoField(call: RefusedCall) async throws {
        try await Self.expectRefused(call)
    }

    @Test(
        "A document with many errors gives the first 100 of them",
        arguments: [150, 1_000])
    func manyErrorsAreCut(count: Int) async throws {
        let document = "{ \(Self.aliased(count) { index in "board(id: $v\(index)) { name }" }) }"
        let response = try await ColumnActorTests.respond(to: document, onFixtureIn: TemporaryDirectory())
        #expect(
            try NameRewriteTests.errorCodes(of: response)
                == Array(repeating: Self.invalid, count: Self.reportedErrors), "\(response.prefix(500))")
    }

    // MARK: - Legitimate calls

    /// The introspection query of graphql-js (`getIntrospectionQuery`, with its default options).
    static let introspectionQuery = """
        query IntrospectionQuery {
          __schema {
            queryType { name }
            mutationType { name }
            subscriptionType { name }
            types { ...FullType }
            directives { name description locations args { ...InputValue } }
          }
        }
        fragment FullType on __Type {
          kind
          name
          description
          fields(includeDeprecated: true) {
            name
            description
            args { ...InputValue }
            type { ...TypeRef }
            isDeprecated
            deprecationReason
          }
          inputFields { ...InputValue }
          interfaces { ...TypeRef }
          enumValues(includeDeprecated: true) { name description isDeprecated deprecationReason }
          possibleTypes { ...TypeRef }
        }
        fragment InputValue on __InputValue { name description type { ...TypeRef } defaultValue }
        fragment TypeRef on __Type {
          kind
          name
          ofType {
            kind
            name
            ofType {
              kind
              name
              ofType {
                kind
                name
                ofType {
                  kind
                  name
                  ofType {
                    kind
                    name
                    ofType { kind name ofType { kind name } }
                  }
                }
              }
            }
          }
        }
        """

    /// Calls near the new refusals, which run.
    static let callsThatRun = [
        RefusedCall(testDescription: "the introspection query of graphql-js", document: introspectionQuery),
        RefusedCall(
            testDescription: "2 lists of the introspection one in the other",
            document: "{ __type(name: \"Node\") { possibleTypes { interfaces { name } } } }"),
        RefusedCall(
            testDescription: "a unicode escape in a string", document: "{ __type(name: \"\\u0041\") { name } }"),
        RefusedCall(
            testDescription: "a variable that several fields read",
            document: "query($v: [ID!]!) { a: nodes(ids: $v) { id } b: nodes(ids: $v) { id } }",
            variables: ["v": .array([])]),
    ]

    @Test("A legitimate call near a refusal runs", arguments: callsThatRun)
    func legitimateCallRuns(call: RefusedCall) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let response = try await KanbanGraphTests.execute(call.document, variables: call.variables, on: graph)
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response.prefix(500))")
    }

    @Test("Two operations with two names run, each by its name")
    func namedOperationsRun() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let response = try await graph.execute(
            query: "query a { board { name } } query b { board { name } }", variables: [:], operationName: "b")
        await graph.close()
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response.prefix(500))")
    }
}
