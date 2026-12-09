import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the operation marks of the root fields of the endpoint `kanban` (divergence.md §45): each root field has a
/// mark with its declared operations, and each mark has the facts of its operations.
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("The operation marks of the endpoint kanban", .watcherBudget)
struct KanbanFieldMarksTests {
    /// The root types of the endpoint.
    static let rootTypes = ["Query", "Mutation", "Subscription"]

    /// The root mutations that are a plain edit: they change the files of the board, and they do not use the
    /// network, send to a person, or start an agent.
    static let plainEdits = [
        "Mutation.addTask", "Mutation.updateTask", "Mutation.moveTask", "Mutation.completeTask",
        "Mutation.assignTask", "Mutation.unassignTask", "Mutation.tagTask", "Mutation.untagTask",
        "Mutation.copyTask", "Mutation.rejectTask", "Mutation.moveTasks", "Mutation.updateBoard",
        "Mutation.initBoard", "Mutation.addColumn", "Mutation.updateColumn", "Mutation.moveColumn",
        "Mutation.addActor", "Mutation.updateActor", "Mutation.addComment", "Mutation.updateComment",
        "Mutation.addTag", "Mutation.updateTag", "Mutation.addChecklistItem", "Mutation.updateChecklistItem",
        "Mutation.removeChecklistItem", "Mutation.undoChange", "Mutation.redoChange", "Mutation.repairLinks",
    ]

    /// The root mutations that move an item to the Trash, or back. The item stays on the board, so each one changes,
    /// as the catalog contract states for `trash` and `restore`.
    static let trashMoves = [
        "Mutation.trashTask", "Mutation.restoreTask", "Mutation.trashTasks", "Mutation.restoreTasks",
        "Mutation.trashColumn", "Mutation.restoreColumn", "Mutation.trashActor", "Mutation.restoreActor",
        "Mutation.trashComment", "Mutation.restoreComment", "Mutation.trashTag", "Mutation.restoreTag",
    ]

    /// The root mutations that remove data for good: no undoChange reverses them.
    static let deletes = ["Mutation.emptyTrash", "Mutation.collectBoards"]

    /// The facts that no mark of the endpoint has: the board is local files, and no field sends to a person or starts
    /// an agent.
    static let foreignFacts: Set<OperationFact> = [.network, .send, .delegate]

    /// The number of times that ``tableIsBuiltOnce()`` reads each value that holds the table of marks.
    static let readCount = 5

    /// The read operation of each root field that gives content, by the coordinate of the field.
    static let reads = [
        "Query.tasks": "list tasks", "Query.task": "show task", "Query.searchTasks": "search tasks",
        "Query.board": "show board", "Query.boards": "list boards", "Query.node": "show node",
        "Query.nodes": "show nodes", "Query.checkLinks": "check links", "Query.cursor": "show cursor",
        "Query.viewer": "show viewer",
    ]

    /// Gives the marks of the endpoint of the fixture board.
    ///
    /// - Returns: The marks.
    static func marks() async throws -> GraphQLFieldMarks {
        let directory = try TemporaryDirectory()
        let tool = try KanbanGroupTests.makeTool(in: directory)
        let marks = tool.graph.fieldMarks
        await tool.graph.close()
        return marks
    }

    /// Gives the coordinate of each root field of the SDL of the endpoint, for example `Query.tasks`.
    ///
    /// - Returns: The coordinates, sorted.
    /// - Throws: An error when the SDL does not parse.
    static func rootCoordinates() throws -> [String] {
        try rootTypes.flatMap { root in
            try KanbanGroupTests.rootFieldNames(of: root).map { name in "\(root).\(name)" }
        }.sorted()
    }

    /// Gives the union of the facts of the operations of the mark of a field.
    ///
    /// - Parameters:
    ///   - coordinate: The coordinate of the field.
    ///   - marks: The marks.
    /// - Returns: The facts, or none when the field has no mark.
    static func facts(of coordinate: String, in marks: GraphQLFieldMarks) -> Set<OperationFact> {
        Set((marks[coordinate]?.operations ?? []).flatMap(\.facts))
    }

    @Test("The graph builds its table of marks one time, also when fieldMarks, catalogGroup, and graphQLGroups read it many times")
    func tableIsBuiltOnce() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let builds = MarkBuildCounter()
        let graph = try KanbanGraphTests.makeGraph(
            at: directory.url,
            derivingMarksWith: {
                builds.countBuild()
                return KanbanGraph.derivedFieldMarks()
            })
        let tool = try KanbanOperationTool(graph: graph)
        for _ in 0..<Self.readCount {
            _ = (graph.fieldMarks, graph.catalogGroup, tool.graphQLGroups)
        }
        await graph.close()
        #expect(builds.count == 1)
    }

    @Test("Each root field of the endpoint has a mark that names at least one operation")
    func noUnmarkedField() async throws {
        let marks = try await Self.marks()
        let unmarked = try Self.rootCoordinates().filter { coordinate in
            marks[coordinate]?.operations.isEmpty ?? true
        }
        #expect(unmarked == [])
    }

    @Test("The check of the operations and the fields finds no root field with no mark and no mark of no root field")
    func tableCheckIsClean() async throws {
        let directory = try TemporaryDirectory()
        let tool = try KanbanGroupTests.makeTool(in: directory)
        let problems = GraphQLCatalogConformance.operationFieldProblems(
            tool: KanbanFieldOperations(tool: tool), endpoint: tool.graph)
        await tool.graph.close()
        #expect(problems.filter { problem in problem.contains("has no mark") || problem.contains("no root field") } == [])
    }

    @Test("A plain edit has the fact change, and no network, send, or delegate", arguments: plainEdits)
    func plainEditChanges(coordinate: String) async throws {
        let facts = Self.facts(of: coordinate, in: try await Self.marks())
        #expect(facts.contains(.change) && facts.isDisjoint(with: Self.foreignFacts))
    }

    @Test("A move to the Trash or back has only the fact change of the catalog contract", arguments: trashMoves)
    func trashMoveChanges(coordinate: String) async throws {
        #expect(Self.facts(of: coordinate, in: try await Self.marks()) == [.change])
    }

    @Test("A field that removes data for good has the fact delete, and no network or send", arguments: deletes)
    func deleteDeletes(coordinate: String) async throws {
        let facts = Self.facts(of: coordinate, in: try await Self.marks())
        #expect(facts.contains(.delete) && facts.isDisjoint(with: Self.foreignFacts))
    }

    @Test("A root field that gives content has its read operation, which only reads", arguments: reads.sorted { $0.key < $1.key })
    func contentFieldReads(coordinate: String, operation: String) async throws {
        let mark = try #require(try await Self.marks()[coordinate])
        #expect(mark.operations.map(\.op) == [operation] && mark.operations.allSatisfy(\.isReadOnly))
    }

    @Test("The feed changes, the field of kanbanChanged, has the read operation watch changes")
    func feedHasMark() async throws {
        let mark = try #require(try await Self.marks()["Subscription.changes"])
        #expect(mark.operations.map(\.op) == ["watch changes"] && mark.operations.allSatisfy(\.isReadOnly))
    }

    @Test("Each operation of a mark is an operation of the tool kanban")
    func marksNameTheKanbanTool() async throws {
        let marks = try await Self.marks()
        let tools = Set(marks.coordinates.flatMap { coordinate in (marks[coordinate]?.operations ?? []).map(\.tool) })
        #expect(tools == [KanbanOperationTool.toolName])
    }
}

/// Counts the builds of the table of marks of a graph.
private final class MarkBuildCounter: Sendable {
    /// The number of builds, behind a lock, because the build function of a graph is `@Sendable`.
    private let builds = Mutex(0)

    /// The number of builds so far.
    var count: Int {
        builds.withLock { builds in builds }
    }

    /// Counts one build.
    func countBuild() {
        builds.withLock { builds in builds += 1 }
    }
}
