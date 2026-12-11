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

/// Tests that a caller's document cannot hang or crash the endpoint `kanban` (divergence.md §49): the ceilings of
/// Extras (`GraphQLDocumentCeiling`) refuse a document that is past one before the engine walks it, with the code
/// `DOCUMENT_TOO_LARGE`.
///
/// No test measures a time. Each case is a little past a ceiling.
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

    /// Gives a subscription that selects the field `txn` some times.
    static func subscription(selecting count: Int) -> String {
        "subscription { changes { " + Array(repeating: "txn", count: count).joined(separator: " ") + " } }"
    }

    @Test("A subscription whose fields times its bytes are past 1,048,576 gives one response with the error")
    func subscriptionOfTooManyFieldsForItsSize() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let stream = try await graph.subscribe(
            query: Self.subscription(selecting: 2_500), variables: [:], operationName: nil)
        await graph.close()
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        #expect(try responses.flatMap(NameRewriteTests.errorCodes(of:)) == [Self.tooLarge], "\(responses)")
    }

    @Test("A subscription of the same fields at a smaller size starts")
    func subscriptionBelowTheLimitStarts() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let stream = try await graph.subscribe(
            query: Self.subscription(selecting: 100), variables: [:], operationName: nil)
        await graph.close()
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        #expect(try responses.flatMap(CancelBoard.codes(of:)).isEmpty, "\(responses)")
    }
}
