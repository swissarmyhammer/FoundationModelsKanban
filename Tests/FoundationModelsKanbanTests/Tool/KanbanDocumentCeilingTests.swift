import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// One call that is past a ceiling of a caller's document.
struct OversizedCall: Sendable, CustomTestStringConvertible {
    /// The name of the case.
    let testDescription: String

    /// The document.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]
}

/// Tests that a caller's document cannot hang or crash the endpoint `kanban` (divergence.md §49): the endpoint
/// refuses a document past a ceiling before it walks it, and its own walks read each part of a document one time.
///
/// No test measures a time. A walk that reads a part two times gives a larger count.
@Suite("The endpoint kanban reads a caller's document in a time that its size bounds", .watcherBudget)
struct KanbanDocumentCeilingTests {
    /// The code of a document that is past a ceiling of size.
    static let tooLarge = "DOCUMENT_TOO_LARGE"

    /// The fields of one level of ``nestedSpreads(levels:fields:leaf:)`` of the security review: two nested fields.
    static let twoFields = ["a: dependsOn", "b: blockedBy"]

    /// Gives a document with a chain of fragments on `Task`: each fragment spreads the next one below each of its
    /// fields. With each spread written out, the document has `fields.count` to the power `levels` leaves.
    ///
    /// The selection set of the last fragment is at level `5 + 2 * levels`, with a spread as a level.
    ///
    /// - Parameters:
    ///   - levels: The number of fragments before the last one.
    ///   - fields: The fields of each of these fragments, each with its alias.
    ///   - leaf: The selections of the last fragment.
    /// - Returns: The document.
    static func nestedSpreads(levels: Int, fields: [String] = twoFields, leaf: String = "title") -> String {
        let chain = (0..<levels).map { level in
            let selections = fields.map { field in "\(field) { ...F\(level + 1) }" }.joined(separator: " ")
            return "fragment F\(level) on Task { \(selections) }"
        }
        let last = "fragment F\(levels) on Task { \(leaf) }"
        return (["{ board { tasks { items { ...F0 } } } }"] + chain + [last]).joined(separator: " ")
    }

    /// Gives a text with some brackets one in the other around a middle.
    static func nested(_ levels: Int, _ opening: String, _ closing: String, around middle: String) -> String {
        String(repeating: opening, count: levels) + middle + String(repeating: closing, count: levels)
    }

    /// Calls that are past a ceiling.
    static let oversizedCalls = [
        OversizedCall(testDescription: "the nested spreads of the review", document: nestedSpreads(levels: 18)),
        OversizedCall(
            testDescription: "more fields than the ceiling, with each spread written out",
            document: nestedSpreads(levels: 11, fields: ["a: dependsOn", "b: blockedBy", "c: dependsOn"])),
        OversizedCall(
            testDescription: "31 levels with a spread",
            document: nestedSpreads(levels: 12, leaf: "... { ... { title } }")),
        OversizedCall(
            testDescription: "31 selection sets in the text",
            document: "{ board " + nested(30, "{ a ", "}", around: "") + " }"),
        OversizedCall(
            testDescription: "selection sets after a string with a line break",
            document: "{ board(id: \"a\nb\") " + nested(31, "{ a ", "}", around: "") + " }"),
        OversizedCall(
            testDescription: "a list that nests 11 deep",
            document: "{ board(id: " + nested(11, "[", "]", around: "1") + ") { name } }"),
        OversizedCall(
            testDescription: "a variable that nests 11 deep",
            document: "query($v: JSON) { board { name } }",
            variables: ["v": (0..<11).reduce(Map.int(1)) { value, _ in .array([value]) }]),
        OversizedCall(
            testDescription: "more than 15,000 tokens, which are comments",
            document: String(repeating: "#\n", count: 15_000) + "{ board { name } }"),
        OversizedCall(
            testDescription: "more than 1 MiB of text",
            document: "{ board(id: \"" + String(repeating: "a", count: 1_048_576) + "\") { name } }"),
    ]

    /// Calls at a ceiling, which run.
    static let callsThatRun = [
        OversizedCall(testDescription: "nested spreads to level 29", document: nestedSpreads(levels: 12)),
        OversizedCall(
            testDescription: "30 levels with a spread", document: nestedSpreads(levels: 12, leaf: "... { title }")),
        OversizedCall(
            testDescription: "brackets in a string and in a comment",
            document: "# " + String(repeating: "{ [", count: 40) + "\n{ __type(name: \""
                + String(repeating: "{ [", count: 40) + "\") { name } }"),
        OversizedCall(testDescription: "700 variables with a default and no value", document: defaulted(700)),
    ]

    /// Gives a document with some variables that have a default and no value, each read by a directive.
    static func defaulted(_ count: Int) -> String {
        let definitions = (0..<count).map { index in "$v\(index): Boolean = true" }.joined(separator: " ")
        let reads = (0..<count).map { index in "a\(index): board @include(if: $v\(index)) { name }" }
        return "query(\(definitions)) { \(reads.joined(separator: " ")) }"
    }

    /// Gives the one operation of a document.
    static func operation(of document: Document) throws -> OperationDefinition {
        try #require(document.definitions.compactMap { definition in definition as? OperationDefinition }.first)
    }

    /// Runs a call that must write nothing, and expects the one error of a document that is too large.
    static func expectTooLarge(_ call: OversizedCall) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let response = try await KanbanGraphTests.execute(call.document, variables: call.variables, on: graph)
        await graph.close()
        #expect(try NameRewriteTests.errorCodes(of: response) == [Self.tooLarge], "\(response.prefix(500))")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil)
    }

    // MARK: - Ceilings

    @Test("A document past a ceiling runs no field", arguments: oversizedCalls)
    func oversizedDocumentRunsNoField(call: OversizedCall) async throws {
        try await Self.expectTooLarge(call)
    }

    @Test("A chain of 70 fragments runs no field, and does not end the process")
    func longFragmentChainRunsNoField() async throws {
        try await Self.expectTooLarge(
            OversizedCall(testDescription: "70", document: Self.nestedSpreads(levels: 70, fields: ["dependsOn"])))
    }

    @Test("A document at a ceiling runs", arguments: callsThatRun)
    func documentAtCeilingRuns(call: OversizedCall) async throws {
        let response = try await ColumnActorTests.respond(to: call.document, onFixtureIn: TemporaryDirectory())
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil, "\(response.prefix(500))")
    }

    @Test("A subscription past a ceiling gives one response with the error")
    func oversizedSubscriptionDoesNotStart() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let document = "subscription { changes " + Self.nested(31, "{ a ", "}", around: "") + " }"
        let stream = try await graph.subscribe(query: document, variables: [:], operationName: nil)
        // The close ends a stream that started, so the read below ends also when the endpoint refuses nothing.
        await graph.close()
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        #expect(try responses.flatMap(NameRewriteTests.errorCodes(of:)) == [Self.tooLarge], "\(responses)")
    }

    // MARK: - One read of each part

    @Test("The depth walk reads each selection one time, also below many spreads")
    func shapeReadsEachSelectionOneTime() throws {
        let shape = try DocumentShape(reading: parse(source: Self.nestedSpreads(levels: 12)))
        // 4 selections of the operation, 2 fields and 2 spreads in each of 12 fragments, 1 field in the last one.
        #expect(shape.selectionsRead == 4 + 12 * 4 + 1)
    }

    @Test("The gate walk reads each field one time, also below many spreads")
    func gateReadsEachFieldOneTime() throws {
        let document = try parse(source: Self.nestedSpreads(levels: 12))
        let reads = try GateFieldReads(of: try Self.operation(of: document), in: document, values: [:])
        // 3 fields of the operation, 2 in each of 12 fragments, 1 in the last one.
        #expect(reads.fieldCount == 3 + 12 * 2 + 1)
    }

    @Test("The gate walk finds each variable of the field arguments in one read of the document")
    func gateFindsVariablesInOneRead() throws {
        let count = 700
        let definitions = (0..<count).map { index in "$v\(index): ID = \"x\"" }.joined(separator: " ")
        let fields = (0..<count).map { index in "a\(index): task(id: $v\(index)) { title }" }.joined(separator: " ")
        let document = try parse(source: "query(\(definitions)) { \(fields) }")
        let reads = try GateFieldReads(of: try Self.operation(of: document), in: document, values: [:])
        #expect(reads.fieldCount == 2 * count)
        #expect(reads.variables.count == count)
    }
}
