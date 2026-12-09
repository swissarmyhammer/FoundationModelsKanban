import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMultitool
import Testing

@testable import FoundationModelsKanban

/// Tests the `kanban` tool in code mode: a `runCode` script of Multitool calls the tool as `tools.kanban(...)`
/// (plan.md §9, §10 step 18).
///
/// Each test uses the empty repo of ``KanbanGraphTests``. The first mutation of the script makes the board with its
/// default columns.
@Suite("Code mode: the kanban tool in a Multitool runCode script", .watcherBudget)
struct CodeModeTests {
    /// The title of the task that the script adds.
    private static let taskTitle = KanbanGraphTests.taskTitle

    /// The slug of the default column that the script moves the task to.
    private static let doingSlug = CrossRepoWriteTests.doingSlug

    /// The name of the default column ``doingSlug``.
    private static let doingName = "Doing"

    /// The function of the operation tool that the script of ``script(calling:)`` calls: `run`, the function of the
    /// operation `run kanban` (the short model name of Multitool).
    private static let operationFunction = "tools.kanban.run"

    /// The function of ``KanbanTool`` that the script of ``script(calling:)`` calls: the tool itself.
    private static let documentFunction = "tools.kanban"

    /// Makes the script of plan.md §9. It adds a task with `variables` as a JS object, and reads `nextTask`. It reads
    /// the `id` of `r.data.board.nextTask` directly in JS, as an object. It moves the task with `variables` as a JSON
    /// string. It returns the task that it read, and the two mutation responses whole. Thus a GraphQL error in a
    /// response shows in the result.
    ///
    /// - Parameter function: The JS function that runs one GraphQL document, for example ``operationFunction``.
    /// - Returns: The script.
    private static func script(calling function: String) -> String {
        """
        const added = await \(function)({
          query: `mutation($title: String!) { addTask(input: { title: $title }) { id } }`,
          variables: { title: "\(taskTitle)" }
        });
        const r = await \(function)({ query: `{ board { nextTask { id shortId title } } }` });
        const t = r.data.board.nextTask;
        if (!t) return "no task is ready";
        const moved = await \(function)({
          query: `mutation($id: ID!) { moveTask(input: { id: $id, column: "\(doingSlug)" }) { id column { name } } }`,
          variables: JSON.stringify({ id: t.id })
        });
        return { added, next: t, moved };
        """
    }

    // MARK: - Helpers

    /// Runs a script in a `runCode` tool whose one tool is the `kanban` tool that a host mounts
    /// (``KanbanOperationTool``) over an engine.
    ///
    /// - Parameters:
    ///   - code: The JavaScript snippet.
    ///   - graph: The engine of the `kanban` tool.
    /// - Returns: The rendered result of `runCode`.
    static func run(_ code: String, on graph: KanbanGraph) async throws -> String {
        try await run(code, mounting: KanbanOperationTool(graph: graph))
    }

    /// Runs a script in a `runCode` tool that mounts an operation tool under the noun `kanban`, as a host mounts the
    /// `kanban` tool: one function for each operation, for example `tools.kanban.run`.
    ///
    /// - Parameters:
    ///   - code: The JavaScript snippet.
    ///   - tool: The operation tool.
    /// - Returns: The rendered result of `runCode`.
    static func run(_ code: String, mounting tool: some OperationDescribing) async throws -> String {
        try await run(code) { builder in builder.withOperationTool(noun: KanbanOperationTool.toolName, tool: tool) }
    }

    /// Runs a script in a `runCode` tool whose one tool is a given tool.
    ///
    /// - Parameters:
    ///   - code: The JavaScript snippet.
    ///   - tool: The one tool of the `runCode` tool, for example a tool that wraps the `kanban` tool.
    /// - Returns: The rendered result of `runCode`.
    static func run(_ code: String, with tool: some Tool) async throws -> String {
        try await run(code) { builder in builder.addTool(tool) }
    }

    /// Runs a script in a `runCode` tool of an open registry.
    ///
    /// - Parameters:
    ///   - code: The JavaScript snippet.
    ///   - addTools: Adds the tools of the registry to a new builder, and gives the builder.
    /// - Returns: The rendered result of `runCode`.
    private static func run(
        _ code: String,
        adding addTools: (MultiTool.Builder) -> MultiTool.Builder
    ) async throws -> String {
        let registry = try addTools(MultiTool.Builder(mode: .open)).buildRegistry()
        return try await MultiTool(registry: registry).call(arguments: RunCodeArguments(code: code))
    }

    /// Reads one root field of the `data` of a GraphQL response that the script returned.
    ///
    /// - Parameters:
    ///   - field: The name of the root field, for example `addTask`.
    ///   - response: The response value, or `nil` when the result has no such key.
    /// - Returns: The object of the field, or `nil` when the response has no object for it.
    private static func dataField(_ field: String, of response: Any?) -> [String: Any]? {
        ((response as? [String: Any])?["data"] as? [String: Any])?[field] as? [String: Any]
    }

    /// Expects the result of the script of ``script(calling:)``: the script added a task, read it as the next task,
    /// and moved it to ``doingSlug``. The log of the task has the move.
    ///
    /// - Parameters:
    ///   - output: The rendered result of `runCode`.
    ///   - root: The repo of the engine of the script.
    private static func expectAddedReadAndMoved(_ output: String, inRepoAt root: URL) throws {
        let result = try KanbanGraphTests.object(of: output)
        let added = try #require(dataField("addTask", of: result["added"])?["id"] as? String, "\(output)")
        let next = try #require(result["next"] as? [String: Any], "\(output)")
        let moved = try #require(dataField("moveTask", of: result["moved"]), "\(output)")
        #expect(next["title"] as? String == taskTitle)
        #expect(next["id"] as? String == added)
        #expect(moved["id"] as? String == added)
        #expect((moved["column"] as? [String: Any])?["name"] as? String == doingName)
        let patch = try #require(try CrossRepoWriteTests.events(ofTask: added, inRepoAt: root).last?.patch)
        #expect(patch.set[PropertyName.column] == .ref(.local(.column(slug: doingSlug))))
    }

    // MARK: - Tests

    @Test("The script adds a task, reads nextTask as an object, and moves the task to doing")
    func scriptAddsReadsAndMoves() async throws {
        let directory = try TemporaryDirectory()
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let script = Self.script(calling: Self.operationFunction)
        let output = try await Self.run(script, on: KanbanGraphTests.makeGraph(at: root))
        try Self.expectAddedReadAndMoved(output, inRepoAt: root)
    }

    @Test("KanbanTool alone takes one GraphQL document with no op, and runs the same script")
    func documentToolRunsScript() async throws {
        let directory = try TemporaryDirectory()
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let script = Self.script(calling: Self.documentFunction)
        let output = try await Self.run(script, with: KanbanTool(graph: KanbanGraphTests.makeGraph(at: root)))
        try Self.expectAddedReadAndMoved(output, inRepoAt: root)
    }
}
