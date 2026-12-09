import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the group `kanban` of the unified GraphQL namespace (Extras `docs/SHARED-SURFACES.md`, "The unified
/// namespace", parts 3 to 5): its standard fields, its other fields, its feed, its form, and its endpoint.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The group kanban of the unified namespace", .watcherBudget)
struct KanbanGroupTests {
    /// The standard fields of the group, with the root field of the endpoint of each one.
    static let standardFields = GraphQLCatalogGroup.Fields(
        query: ["list": "tasks", "show": "task", "search": "searchTasks", "cursor": "cursor"],
        mutation: [
            "add": "addTask", "update": "updateTask", "trash": "trashTask", "restore": "restoreTask",
            "emptyTrash": "emptyTrash",
        ])

    /// The root queries of the endpoint that are not standard. Each one keeps its name in the group.
    static let extraQueries = ["board", "node", "nodes", "boards", "checkLinks", "viewer"]

    /// The root mutations of the endpoint that are not standard, each with its name in the group: a field of the noun
    /// `task` has its verb as its name, and each other field keeps the name of its root field.
    static let extraMutations = [
        "move": "moveTask", "complete": "completeTask", "assign": "assignTask", "unassign": "unassignTask",
        "tag": "tagTask", "untag": "untagTask", "copy": "copyTask", "reject": "rejectTask",
    ].merging(
        sameNames([
            "initBoard", "updateBoard", "addColumn", "updateColumn", "trashColumn", "restoreColumn", "addActor",
            "updateActor", "trashActor", "restoreActor", "moveColumn", "moveTasks", "trashTasks", "restoreTasks",
            "updateChecklistItem", "addChecklistItem", "removeChecklistItem", "addComment", "updateComment",
            "trashComment", "restoreComment", "addTag", "updateTag", "trashTag", "restoreTag", "undoChange",
            "redoChange", "repairLinks", "collectBoards",
        ])
    ) { short, _ in short }

    /// Gives the fields that keep the names of the root fields of the endpoint.
    ///
    /// - Parameter names: The names of the root fields.
    /// - Returns: Each name, with the same name as its root field.
    static func sameNames(_ names: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: names.map { name in (name, name) })
    }

    /// Makes the model tool over the fixture board.
    ///
    /// - Parameter directory: The repo directory.
    /// - Returns: The tool.
    static func makeTool(in directory: TemporaryDirectory) throws -> KanbanOperationTool {
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        return try KanbanOperationTool(graph: try KanbanGraphTests.makeGraph(at: directory.url))
    }

    /// Gives the names of the fields of one root type of the SDL of the endpoint.
    ///
    /// - Parameter root: The root type, for example `Query`.
    /// - Returns: The names of its fields.
    /// - Throws: An error when the SDL does not parse.
    static func rootFieldNames(of root: String) throws -> Set<String> {
        let definitions = try parse(source: KanbanGraph.schemaSDL).definitions
        let object = definitions.compactMap { definition in definition as? ObjectTypeDefinition }
            .first { object in object.name.value == root }
        return Set(try #require(object).fields.map(\.name.value))
    }

    @Test("The tool gives one group, kanban")
    func oneGroup() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let groups = tool.graphQLGroups
        await tool.graph.close()
        #expect(groups.map(\.name) == ["kanban"])
    }

    @Test("The standard fields of the group are those of the noun task with the columns search and trash")
    func standardFieldsOfGroup() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        #expect(group.standardFields == Self.standardFields)
    }

    @Test("A field of the noun task has its verb as its name in the group, and each other field keeps its name")
    func extraFieldsOfGroup() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        #expect(
            group.extraFields
                == GraphQLCatalogGroup.Fields(
                    query: Self.sameNames(Self.extraQueries), mutation: Self.extraMutations))
    }

    @Test("The feed of the group is kanbanChanged, which delegates to changes")
    func feed() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        #expect(group.feeds == ["kanbanChanged": "changes"])
    }

    @Test("The group states the form catalog with changes, and its noun is task")
    func formAndNoun() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        #expect(group.form == .catalog && group.hasChanges && group.noun?.singular == "task")
    }

    @Test("The group states its owner, the package FoundationModelsKanban")
    func owner() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        #expect(group.owner == "FoundationModelsKanban")
    }

    @Test("The group has the SDL, the scope, and the marks of the endpoint")
    func endpointValues() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        let marks = tool.graph.fieldMarks
        await tool.graph.close()
        #expect(group.sdl == KanbanGraph.schemaSDL && group.scope == .sessionFolder && group.fieldMarks == marks)
    }

    @Test("Each root query of the endpoint is one field of the group")
    func queriesDelegate() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        let rootFields = try Self.rootFieldNames(of: "Query")
        let fields = Array(group.standardFields.query.values) + Array(group.extraFields.query.values)
        #expect(fields.sorted() == rootFields.sorted())
    }

    @Test("Each root mutation of the endpoint is one field of the group")
    func mutationsDelegate() async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let group = tool.graph.catalogGroup
        await tool.graph.close()
        let rootFields = try Self.rootFieldNames(of: "Mutation")
        let fields = Array(group.standardFields.mutation.values) + Array(group.extraFields.mutation.values)
        #expect(fields.sorted() == rootFields.sorted())
    }

    @Test("The group gives the engine of the tool, with a session and with no session", arguments: [nil, "session-1"])
    func endpoint(session: String?) async throws {
        let directory = try TemporaryDirectory()
        let tool = try Self.makeTool(in: directory)
        let endpoint = tool.graph.catalogGroup.endpoint(session) as? KanbanGraph
        await tool.graph.close()
        #expect(endpoint === tool.graph)
    }
}
