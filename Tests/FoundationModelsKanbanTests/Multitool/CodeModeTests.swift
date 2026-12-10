import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMultitool
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the group `kanban` in a host of Multitool (plan.md §9, §10 step 18). The host mounts the tool `kanban`
/// (``KanbanOperationTool``) with the one mount of Multitool. The tool has no model operation, so the mount takes only
/// its group: a model reaches the board through the model tool `graphql`, and a `runCode` script through
/// `tools.graphql`.
///
/// Each test uses the empty repo of ``KanbanGraphTests``. The first mutation of the script makes the board with its
/// default columns.
@Suite("Code mode: the group kanban in the graphql tool and in a Multitool runCode script", .watcherBudget)
struct CodeModeTests {
    /// The title of the task that the script adds.
    private static let taskTitle = KanbanGraphTests.taskTitle

    /// The slug of the default column that the script moves the task to.
    private static let doingSlug = CrossRepoWriteTests.doingSlug

    /// The name of the default column ``doingSlug``.
    private static let doingName = "Doing"

    /// The name of the model tool that runs a GraphQL document on the one endpoint of the host.
    static let graphQLToolName = "graphql"

    /// The script of plan.md §9 in the group form. It adds a task with `variables` as a JS object, and reads
    /// `nextTask`. It reads the `id` of the next task directly in JS, as an object. It moves the task with `variables`
    /// as a JSON string. It returns the `data` of the two mutations and the task that it read.
    private static let script = """
        const added = await tools.graphql(
          `mutation($title: String!) { kanban { add(input: { title: $title }) { id } } }`,
          { title: "\(taskTitle)" }
        );
        const r = await tools.graphql(`{ kanban { board { nextTask { id shortId title } } } }`);
        const t = r.kanban.board.nextTask;
        if (!t) return "no task is ready";
        const moved = await tools.graphql(
          `mutation($id: ID!) { kanban { move(input: { id: $id, column: "\(doingSlug)" }) { id column { name } } } }`,
          JSON.stringify({ id: t.id })
        );
        return { added, next: t, moved };
        """

    // MARK: - Helpers

    /// Makes the registry of a host whose one mount is the tool `kanban` over an engine, with the noun `kanban`.
    ///
    /// - Parameter graph: The engine of the tool.
    /// - Returns: The registry.
    /// - Throws: The error of the tool or of the build of the registry.
    static func registry(on graph: KanbanGraph) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withOperationTool(noun: KanbanOperationTool.toolName, tool: KanbanOperationTool(graph: graph))
            .buildRegistry()
    }

    /// Makes the model tool `graphql` of a host whose one mount is the tool `kanban` over an engine.
    ///
    /// - Parameter graph: The engine of the tool `kanban`.
    /// - Returns: The tool `graphql`.
    /// - Throws: The error of the registry, or of `#require` when the host gives no tool `graphql`.
    static func graphQLTool(on graph: KanbanGraph) throws -> UnifiedGraphQLTool {
        let tools = try registry(on: graph).makeSessionTools(selection: nil)
        return try #require(tools.compactMap { tool in tool as? UnifiedGraphQLTool }.first)
    }

    /// Makes the context of one tool call of a session, as the session of a host binds it. The endpoint of the group
    /// `kanban` reads the folder of a session, so a document of the group runs only with the session of a context.
    ///
    /// - Parameters:
    ///   - tool: The name of the tool of the call.
    ///   - sink: The sink that gets each event of the call, for example the agent plan of a change.
    /// - Returns: The context, with a new session.
    static func toolContext(of tool: String, postingTo sink: RecordingSink) -> ToolContext {
        ToolContext(
            sessionID: ULID(), runPlane: FormerDefaults.runPlane(), sink: sink, tool: tool, op: tool,
            completionToken: ToolContext.makeCompletionToken(), isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace, correctiveRetryCap: FormerDefaults.correctiveRetryCap,
            personNoticeSink: DroppingPersonNoticeSink())
    }

    /// Runs one GraphQL document with the model tool `graphql`, as a model calls it in a session.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - tool: The tool `graphql`.
    ///   - sink: The sink of the events of the call. The default keeps them for no reader.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: An error when the arguments do not decode, or the fault of the tool.
    static func graphQL(
        _ document: String, with tool: UnifiedGraphQLTool, postingTo sink: RecordingSink = RecordingSink()
    ) async throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ["query": document])
        let arguments = try GraphQLArguments(GeneratedContent(json: String(decoding: data, as: UTF8.self)))
        return try await ToolContext.$current.withValue(toolContext(of: graphQLToolName, postingTo: sink)) {
            try await tool.call(arguments: arguments)
        }
    }

    /// Runs a script in the `runCode` tool of a host whose one mount is the tool `kanban` over an engine, as a model
    /// calls it in a session.
    ///
    /// - Parameters:
    ///   - code: The JavaScript snippet.
    ///   - graph: The engine of the tool `kanban`.
    ///   - sink: The sink of the events of the call. The default keeps them for no reader.
    /// - Returns: The rendered result of `runCode`.
    /// - Throws: The error of the registry or of `runCode`.
    static func run(
        _ code: String, on graph: KanbanGraph, postingTo sink: RecordingSink = RecordingSink()
    ) async throws -> String {
        let runCode = MultiTool(registry: try registry(on: graph))
        return try await ToolContext.$current.withValue(toolContext(of: runCode.name, postingTo: sink)) {
            try await runCode.call(arguments: RunCodeArguments(code: code))
        }
    }

    /// Reads the object of one group field of the `data` of a GraphQL response that the script returned.
    ///
    /// - Parameters:
    ///   - field: The name of the field of the group, for example `add`.
    ///   - data: The `data` value, or `nil` when the result has no such key.
    /// - Returns: The object of the field, or `nil` when the data has no object for it.
    private static func groupField(_ field: String, of data: Any?) -> [String: Any]? {
        ((data as? [String: Any])?[KanbanOperationTool.toolName] as? [String: Any])?[field] as? [String: Any]
    }

    /// Expects the result of ``script``: the script added a task, read it as the next task, and moved it to
    /// ``doingSlug``. The log of the task has the move.
    ///
    /// - Parameters:
    ///   - output: The rendered result of `runCode`.
    ///   - root: The repo of the engine of the script.
    private static func expectAddedReadAndMoved(_ output: String, inRepoAt root: URL) throws {
        let result = try KanbanGraphTests.object(of: output)
        let added = try #require(groupField("add", of: result["added"])?["id"] as? String, "\(output)")
        let next = try #require(result["next"] as? [String: Any], "\(output)")
        let moved = try #require(groupField("move", of: result["moved"]), "\(output)")
        #expect(next["title"] as? String == taskTitle)
        #expect(next["id"] as? String == added)
        #expect(moved["id"] as? String == added)
        #expect((moved["column"] as? [String: Any])?["name"] as? String == doingName)
        let patch = try #require(try CrossRepoWriteTests.events(ofTask: added, inRepoAt: root).last?.patch)
        #expect(patch.set[PropertyName.column] == .ref(.local(.column(slug: doingSlug))))
    }

    // MARK: - Tests

    @Test("The script adds a task, reads nextTask as an object, and moves the task to doing, with tools.graphql")
    func scriptAddsReadsAndMoves() async throws {
        let directory = try TemporaryDirectory()
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let output = try await Self.run(Self.script, on: KanbanGraphTests.makeGraph(at: root))
        try Self.expectAddedReadAndMoved(output, inRepoAt: root)
    }

    @Test("The host gives a model no function of the tool kanban: the registry has no entry of the noun kanban")
    func registryHasNoKanbanEntry() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: KanbanGraphTests.makeEmptyRepo(in: directory))
        let paths = try Self.registry(on: graph).surface.entries.map(\.path)
        await graph.close()
        #expect(paths.filter { path in path.hasPrefix(KanbanOperationTool.toolName) } == [])
    }

    @Test("The host takes the group kanban of the tool for the tool graphql")
    func registryHasKanbanGroup() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: KanbanGraphTests.makeEmptyRepo(in: directory))
        let groups = try Self.registry(on: graph).graphQLGroups.map(\.name)
        await graph.close()
        #expect(groups == [KanbanOperationTool.toolName])
    }

    @Test("The model tool graphql runs a document of the group kanban on the engine of the tool")
    func graphQLToolRunsGroupDocument() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: KanbanGraphTests.makeEmptyRepo(in: directory))
        let tool = try Self.graphQLTool(on: graph)
        let response = try await Self.graphQL("{ kanban { board { name } } }", with: tool)
        let direct = try await KanbanGraphTests.execute("{ board { name } }", on: graph)
        await graph.close()
        let board = Self.groupField("board", of: try KanbanGraphTests.object(of: response)["data"])
        let name = try KanbanGraphTests.object(named: "board", in: direct)["name"] as? String
        #expect(name != nil && board?["name"] as? String == name, "\(response)")
    }

    // MARK: - The agent plan

    /// The mutation of the plan tests: it adds one task, so the call posts the plan of the board.
    private static let planMutation = #"mutation { kanban { add(input: { title: "Plan me" }) { title } } }"#

    @Test("A mutation sent through the model tool graphql posts one agent plan of the board")
    func graphQLToolPostsPlan() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: KanbanGraphTests.makeEmptyRepo(in: directory))
        let sink = RecordingSink()
        _ = try await Self.graphQL(Self.planMutation, with: try Self.graphQLTool(on: graph), postingTo: sink)
        await graph.close()
        #expect(await sink.events.compactMap(\.plan).count == 1)
    }

    @Test("A mutation sent through tools.graphql in a runCode script posts one agent plan of the board")
    func scriptPostsPlan() async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: KanbanGraphTests.makeEmptyRepo(in: directory))
        let sink = RecordingSink()
        _ = try await Self.run("return await tools.graphql(`\(Self.planMutation)`);", on: graph, postingTo: sink)
        await graph.close()
        #expect(await sink.events.compactMap(\.plan).count == 1)
    }
}
