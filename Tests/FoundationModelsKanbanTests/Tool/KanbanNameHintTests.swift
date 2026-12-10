import Foundation
import Testing

@testable import FoundationModelsKanban

/// One wrong name of the group `kanban` that a name hint names: the document with the name, and the real name.
struct NameHintCase: Sendable, CustomTestStringConvertible {
    /// The document of the group that writes the wrong name.
    let document: String

    /// The real name that the correction must ask for.
    let real: String

    /// The name of the case in the test report.
    var testDescription: String {
        "\(document) for \(real)"
    }
}

/// Tests the name hints of the group `kanban` (card ^syjgmhy, divergence.md §49): a wrong name that is far in spelling
/// from its real name still fails, and the correction of the `graphql` tool asks for the real name that the hint gives.
@Suite("The name hints of the group kanban", .watcherBudget)
struct KanbanNameHintTests {
    /// The selection of a page of tasks of the group with one field of a task.
    ///
    /// - Parameter field: The field of the task.
    /// - Returns: The document.
    private static func taskField(_ field: String) -> String {
        "{ kanban { list { items { \(field) } } } }"
    }

    /// Each wrong name that a hint of the group names, with its real name.
    static let hintCases = [
        NameHintCase(document: taskField("description"), real: "body"),
        NameHintCase(document: taskField("labels"), real: "tags"),
        NameHintCase(document: taskField("label"), real: "tags"),
        NameHintCase(document: taskField("status"), real: "column"),
        NameHintCase(document: taskField("state"), real: "column"),
        NameHintCase(
            document: #"mutation { kanban { assign(input: { id: "x", actor: "a", assignee: "a" }) { id } } }"#,
            real: "actor"
        ),
        NameHintCase(document: #"mutation { kanban { done(input: { id: "x" }) { id } } }"#, real: "complete"),
        NameHintCase(document: "mutation { kanban { createBoard(input: {}) { name } } }", real: "initBoard"),
        NameHintCase(document: #"mutation { kanban { removeTask(input: { id: "x" }) { id } } }"#, real: "trash"),
        NameHintCase(document: #"mutation { kanban { deleteTask(input: { id: "x" }) { id } } }"#, real: "trash"),
    ]

    /// Each wrong name of the group that has no hint, because the near search of Extras gives its real name first.
    static let nearCases = [
        NameHintCase(document: "mutation { kanban { newBoard(input: {}) { name } } }", real: "initBoard"),
    ]

    @Test("A wrong name of a hint fails, and the correction asks for the real name in one sentence", arguments: hintCases)
    func hintShowsInCorrection(hint: NameHintCase) async throws {
        try await Self.expectCorrection(asking: hint)
    }

    @Test("A wrong name with no hint fails, and the near search asks for the real name first", arguments: nearCases)
    func nearNameShowsFirstInCorrection(near: NameHintCase) async throws {
        try await Self.expectCorrection(asking: near)
    }

    /// Sends the document of a case to the `graphql` tool, and expects one correction whose first question is the
    /// real name of the case.
    ///
    /// - Parameter hint: The case.
    /// - Throws: An error when the board cannot be made, or the response has not exactly one correction.
    static func expectCorrection(asking hint: NameHintCase) async throws {
        let board = try await ReadmeExamplesTests.ExampleBoard(actor: KanbanSkillTests.actorName)
        let tool = try CodeModeTests.graphQLTool(on: board.graph)
        let response = try await CodeModeTests.graphQL(hint.document, with: tool)
        await board.graph.close()
        let correction = try NameRewriteTests.onlyCorrection(of: response)
        #expect(NameRewriteTests.questionCount(in: correction) == 1, "\(correction)")
        #expect(correction.contains(#"Did you mean "\#(hint.real)""#), "\(correction)")
    }
}
