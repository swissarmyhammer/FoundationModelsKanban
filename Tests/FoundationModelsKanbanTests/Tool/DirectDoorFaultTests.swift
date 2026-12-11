import Foundation
import FoundationModelsExtras
import GraphQL
import OrderedCollections
import Testing

@testable import FoundationModelsKanban

/// One document that the direct door must refuse with one error.
struct DocumentFault: Sendable, CustomTestStringConvertible {
    /// The name of the case.
    let testDescription: String

    /// The document.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]

    /// The code of the one error of the response.
    let code: String
}

/// Tests that a caller's document cannot end the process or hang the direct door of ``KanbanGraph`` in GraphQL 4.4.0
/// (divergence.md §51, cards ^d75n0yn and ^7xcvjv4). The gate of Extras refuses each one before the engine reads it.
///
/// A document that ends the process runs in an exit test, so a regression fails one test and not the whole run. No
/// test measures a time: each document that would hang is a little past a ceiling.
@Suite("The direct door of KanbanGraph refuses what ends or hangs the GraphQL engine", .watcherBudget)
struct DirectDoorFaultTests {
    /// The code of a text that does not parse.
    static let parseFailed = "GRAPHQL_PARSE_FAILED"

    /// The code of a document that is not valid.
    static let invalid = "GRAPHQL_VALIDATION_FAILED"

    /// The code of a document that is past a ceiling of size.
    static let tooLarge = "DOCUMENT_TOO_LARGE"

    /// Gives some aliased copies of one selection, one for each index.
    static func aliased(_ count: Int, _ selection: (Int) -> String) -> String {
        (0..<count).map { index in "a\(index): \(selection(index))" }.joined(separator: " ")
    }

    /// Gives the same operation some times.
    static func repeated(_ operation: String, _ count: Int) -> String {
        Array(repeating: operation, count: count).joined(separator: " ")
    }

    /// Gives a document with a chain of fragments on `Task`: each fragment spreads the next one below each field.
    static func nestedSpreads(levels: Int, fields: [String]) -> String {
        let chain = (0..<levels).map { level in
            let selections = fields.map { field in "\(field) { ...F\(level + 1) }" }.joined(separator: " ")
            return "fragment F\(level) on Task { \(selections) }"
        }
        let last = "fragment F\(levels) on Task { title }"
        return (["{ board { tasks { items { ...F0 } } } }"] + chain + [last]).joined(separator: " ")
    }

    /// Documents that ended the process: equal operations, a text that ends inside an escape, and a definition of a
    /// schema.
    static let fatalDocuments = [
        DocumentFault(testDescription: "{a} 10 times", document: repeated("{a}", 10), code: invalid),
        DocumentFault(
            testDescription: "one named query 200 times", document: repeated("query q{board{name}}", 200),
            code: invalid),
        DocumentFault(testDescription: "a text that ends after \\u", document: "{a(x:\"\\u", code: parseFailed),
        DocumentFault(testDescription: "a text that ends after \\u00", document: "{a(x:\"\\u00", code: parseFailed),
        DocumentFault(testDescription: "a schema definition", document: "schema { query: Query }", code: invalid),
        DocumentFault(
            testDescription: "a schema extension",
            document: "extend schema { query: Query } { board { name } }", code: invalid),
        DocumentFault(
            testDescription: "a chain of 70 fragments",
            document: nestedSpreads(levels: 70, fields: ["dependsOn"]), code: tooLarge),
    ]

    /// Documents past a ceiling, which hung the endpoint.
    static let slowDocuments = [
        DocumentFault(
            testDescription: "nested spreads that double 18 times",
            document: nestedSpreads(levels: 18, fields: ["a: dependsOn", "b: blockedBy"]), code: tooLarge),
        DocumentFault(
            testDescription: "3 lists of the introspection one in the other",
            document: "{ __type(name: \"Node\") { possibleTypes { interfaces { possibleTypes { name } } } } }",
            code: tooLarge),
        DocumentFault(
            testDescription: "a large variable that many fields read",
            document: "query($v: [ID!]!) { \(aliased(600) { _ in "nodes(ids: $v) { __typename }" }) }",
            variables: ["v": .array(Array(repeating: .string(""), count: 2_000))], code: tooLarge),
        DocumentFault(
            testDescription: "101 root fields that the schema does not have",
            document: "{ \(aliased(101) { index in "x\(index)" }) }", code: tooLarge),
        DocumentFault(
            testDescription: "101 keys of a variable that the input does not have",
            document: "mutation($input: AddTaskInput!) { addTask(input: $input) { id } }",
            variables: [
                "input": .dictionary(
                    OrderedDictionary(uniqueKeysWithValues: (0..<101).map { index in ("x\(index)", Map.int(1)) }))
            ], code: tooLarge),
    ]

    @Test("The execute door refuses a document that ended the process", arguments: fatalDocuments)
    func executeRefusesFatalDocument(fault: DocumentFault) async {
        await #expect(processExitsWith: .success) {
            [document = fault.document as String, code = fault.code as String] in
            try await Self.expectRefused(document, variables: [:], code: code)
        }
    }

    @Test("The subscribe door refuses a document that ended the process", arguments: fatalDocuments)
    func subscribeRefusesFatalDocument(fault: DocumentFault) async {
        await #expect(processExitsWith: .success) {
            [document = fault.document as String, code = fault.code as String] in
            let directory = try TemporaryDirectory()
            let graph = try Self.makeEmptyGraph(in: directory)
            let stream = try await graph.subscribe(
                query: document, variables: [:], operationName: nil, viewer: TestCaller.person)
            let responses = try await SubscriptionTests.allEvents(of: stream)
            await graph.close()
            #expect(try responses.flatMap(NameRewriteTests.errorCodes(of:)) == [code], "\(responses)")
        }
    }

    @Test("A document that would hang the endpoint runs no field", arguments: slowDocuments)
    func slowDocumentRunsNoField(fault: DocumentFault) async throws {
        try await Self.expectRefused(fault.document, variables: fault.variables, code: fault.code)
    }

    /// Makes the engine of a new empty repo. A refused call loads no board.
    ///
    /// - Parameter directory: The temporary directory.
    /// - Returns: The engine.
    private static func makeEmptyGraph(in directory: TemporaryDirectory) throws -> KanbanGraph {
        try KanbanGraphTests.makeGraph(at: try KanbanGraphTests.makeEmptyRepo(in: directory))
    }

    /// Runs one document of a person, and expects its one error and no data.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables.
    ///   - code: The code of the error.
    private static func expectRefused(_ document: String, variables: [String: Map], code: String) async throws {
        let directory = try TemporaryDirectory()
        let graph = try makeEmptyGraph(in: directory)
        let response = try await graph.execute(
            query: document, variables: variables, operationName: nil, viewer: TestCaller.person)
        await graph.close()
        #expect(try NameRewriteTests.errorCodes(of: response) == [code], "\(response.prefix(500))")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil)
    }
}
