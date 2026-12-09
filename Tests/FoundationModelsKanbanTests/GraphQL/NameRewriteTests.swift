import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// One name that the schema does not have in one document, and the real name that its correction must give.
struct NearNameCase: Sendable, CustomTestStringConvertible {
    /// The document that writes the name.
    let document: String

    /// The name as the document writes it.
    let name: String

    /// The real name that the correction must ask for.
    let real: String

    /// The name of the case in the test report.
    var testDescription: String {
        "\(name) for \(real)"
    }
}

/// Tests that GraphQL is strict (divergence.md §49): FoundationModelsExtras changes no name of a document. A name in a
/// different case, style, number, or word order, or with a close spelling, fails the validation, and its error has
/// `extensions.correction` with one "Did you mean" sentence that names the real name. The other tests pin the root
/// field `tasks`, the location of a validation error, and the warnings of a call that fails.
@Suite("Strict names: a near name fails with a correction", .watcherBudget)
struct NameRewriteTests {
    /// The selection of the root query tests: the fields of a task list.
    private static let taskListSelection = " { items { id title } nextCursor }"

    /// A filter that does not parse.
    static let invalidFilter = "&&"

    /// The sentence of a correction that asks for a real name.
    private static let question = "Did you mean"

    /// The names that FoundationModelsExtras changed before it was strict: a top-level mutation, a selection field, an
    /// argument, and an `input` field, in a different case, style, number, or word order, or with a close spelling.
    static let nearNameCases = [
        ("AddTask", "addTask"), ("add_task", "addTask"), ("addTasks", "addTask"), ("taskAdd", "addTask"),
        ("addTsk", "addTask"),
    ].map { name, real in
        NearNameCase(document: #"mutation { \#(name)(input: { title: "t" }) { id } }"#, name: name, real: real)
    } + [("Title", "title"), ("short_id", "shortId"), ("titl", "title")].map { name, real in
        NearNameCase(document: "{ board { tasks { items { \(name) } } } }", name: name, real: real)
    } + [("Filter", "filter"), ("filtr", "filter")].map { name, real in
        NearNameCase(document: #"{ board { tasks(\#(name): "x") { nextCursor } } }"#, name: name, real: real)
    } + [("Title", "title"), ("depends_on", "dependsOn"), ("titl", "title")].map { name, real in
        NearNameCase(
            document: #"mutation { addTask(input: { title: "t", \#(name): "x" }) { id } }"#, name: name, real: real
        )
    }

    // MARK: - Helpers

    /// Gives the `errors` list of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The errors.
    /// - Throws: An error when the response has no `errors` list.
    static func errors(of response: String) throws -> [[String: Any]] {
        try #require(KanbanGraphTests.object(of: response)["errors"] as? [[String: Any]])
    }

    /// Gives the `extensions.code` of each error of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The codes, in the order of the errors.
    /// - Throws: An error when the response has no `errors` list.
    static func errorCodes(of response: String) throws -> [String] {
        try errors(of: response).compactMap { error in
            (error["extensions"] as? [String: Any])?["code"] as? String
        }
    }

    /// Runs a document and a reference document on one ``QueryFixture``, and expects the same `data` from both.
    ///
    /// - Parameters:
    ///   - document: The document under test.
    ///   - reference: The document that gives the expected result.
    ///   - key: The key of the expected result in the `data` of the reference.
    /// - Throws: An error when a response has no `data` object, or the reference has no object at `key`.
    private static func expectSameData(of document: String, as reference: String, under key: String) async throws {
        let fixture = try QueryFixture()
        let actual = try await KanbanGraphTests.data(of: fixture.respond(to: document))
        let referenceData = try await KanbanGraphTests.data(of: fixture.respond(to: reference))
        let expected = try #require(referenceData[key] as? [String: Any])
        #expect(NSDictionary(dictionary: actual).isEqual(to: expected))
    }

    /// Gives the `extensions.correction` of the only error of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The correction.
    /// - Throws: An error when the response does not have exactly one error with a correction.
    static func onlyCorrection(of response: String) throws -> String {
        let errors = try errors(of: response)
        try #require(errors.count == 1, "\(response)")
        #expect(ErrorCoverageTests.code(of: errors[0]) == "GRAPHQL_VALIDATION_FAILED", "\(response)")
        let extensions = try #require(errors[0]["extensions"] as? [String: Any], "\(response)")
        return try #require(extensions["correction"] as? String, "\(response)")
    }

    /// Gives the number of the "Did you mean" sentences of a text.
    ///
    /// - Parameter text: The text, for example a correction.
    /// - Returns: The number of the sentences.
    static func questionCount(in text: String) -> Int {
        text.components(separatedBy: question).count - 1
    }

    // MARK: - Near names

    @Test("A near name fails, and the correction asks for the real name in one Did-you-mean sentence",
          arguments: nearNameCases)
    func nearNameFailsWithCorrection(near: NearNameCase) async throws {
        let response = try await QueryFixture().respond(to: near.document)
        let correction = try Self.onlyCorrection(of: response)
        #expect(Self.questionCount(in: correction) == 1, "\(correction)")
        #expect(correction.contains("\"\(near.name)\""), "\(correction)")
        #expect(correction.contains("\(Self.question) \"\(near.real)\""), "\(correction)")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
    }

    // MARK: - Root query field

    @Test("{ tasks } gives the same result as { board { tasks } }, under data.tasks")
    func rootTasksGivesBoardTasksResult() async throws {
        try await Self.expectSameData(
            of: "{ tasks\(Self.taskListSelection) }",
            as: "{ board { tasks\(Self.taskListSelection) } }",
            under: "board"
        )
    }

    // MARK: - Validation errors

    @Test("A validation error has the location of the wrong name in the text that the caller wrote")
    func validationErrorHasCallerLocation() async throws {
        let document = "{ board { name nmae } }"
        let response = try await QueryFixture().respond(to: document)
        let location = try #require((Self.errors(of: response).first?["locations"] as? [[String: Int]])?.first)
        let column = try #require(document.range(of: "nmae")).lowerBound.utf16Offset(in: document) + 1
        #expect(location == ["line": 1, "column": column])
    }

    @Test("A variable that the operation does not read fails the validation, and the document does not run")
    func unreadVariableFailsValidation() async throws {
        let response = try await ColumnActorTests.respond(
            to: #"mutation ($u: String) { addTask(input: { title: "x" }) { title } }"#,
            onFixtureIn: try TemporaryDirectory()
        )
        #expect(try Self.errorCodes(of: response) == ["GRAPHQL_VALIDATION_FAILED"], "\(response)")
        #expect(try KanbanGraphTests.object(of: response)["data"] == nil, "\(response)")
    }

    // MARK: - Warnings of a failed call

    /// The `addTask` field of a call that fails: its priority value gives the warning `PRIORITY_IS_POSITION`.
    private static let warningAdd = #"addTask(input: { title: "x", priority: "high" }) { id }"#

    /// Expects that the response of a failed call has one error with a code, and the one warning of ``warningAdd``.
    ///
    /// - Parameters:
    ///   - code: The code of the error.
    ///   - response: The response JSON text.
    /// - Throws: An error when the response has no `errors` list or no warnings.
    private static func expectFailure(coded code: String, withPriorityWarningIn response: String) throws {
        let errors = try errors(of: response)
        #expect(errors.count == 1, "\(response)")
        #expect(errors.first.flatMap(ErrorCoverageTests.code(of:)) == code, "\(response)")
        let warnings = try ResponseWarningsTests.warnings(of: response)
        #expect(warnings.map(\.code) == [PriorityInputTests.warningCode], "\(response)")
    }

    @Test("A warning of a call whose other field fails stays in the response, and the next call gives none")
    func warningInFailedCallStays() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let update = #"updateTask(input: { id: "\#(AddUpdateTaskTests.unknownTask)" }) { id }"#
        let failed = try await KanbanGraphTests.execute("mutation { \(Self.warningAdd) \(update) }", on: graph)
        try Self.expectFailure(coded: "NOT_FOUND", withPriorityWarningIn: failed)
        let next = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: graph)
        #expect(try UnreadableRelatedBoardTests.hasNoWarning(next), "\(next)")
    }

    @Test("A warning of the last run of a BOARD_BUSY call stays in the response, and the next call gives none")
    func warningInBusyCallStays() async throws {
        let (harness, clock) = try AgentPlanPostTests.makeHarnessWithOtherProcess()
        try await harness.addTask(titled: AgentPlanPostTests.firstTitle)
        clock.arm(.writingAtEachRead)
        let busy = try await harness.call("mutation { \(Self.warningAdd) }")
        clock.arm(.idle)
        try Self.expectFailure(coded: "BOARD_BUSY", withPriorityWarningIn: busy)
        let next = try await harness.call(AgentPlanPostTests.addTask(titled: AgentPlanPostTests.secondTitle))
        #expect(try UnreadableRelatedBoardTests.hasNoWarning(next), "\(next)")
    }
}
