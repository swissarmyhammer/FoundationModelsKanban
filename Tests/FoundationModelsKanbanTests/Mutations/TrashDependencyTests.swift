import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests a dependency on a task in the Trash and on a purged task (design E of the Trash, decision of the coordinator,
/// 2026-12-07): `dependsOn` lists a dependency in the Trash with `trashedAt` set, `blockedBy` never lists it, and after
/// `emptyTrash` the dependency is in `unresolvedDependsOn` and does not stop the task.
///
/// Each test uses the fixture logs of ``KanbanGraphTests``: the board, the column `todo`, and one task in `todo`. The
/// test adds a second task that depends on the fixture task, and moves the fixture task to the Trash.
@Suite("Trash: a dependency on a task in the Trash or on a purged task", .watcherBudget)
struct TrashDependencyTests {
    /// Makes the fixture engine, adds a task that depends on the fixture task, and moves the fixture task to the Trash.
    ///
    /// - Parameter directory: The temporary repo directory.
    /// - Returns: The engine, the fixture task, and the task that depends on it.
    private static func trashedDependency(
        in directory: TemporaryDirectory
    ) async throws -> (graph: KanbanGraph, dependency: ULID, task: ULID) {
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let input = #"dependsOn: ["\#(AddUpdateTaskTests.sigilRef(of: fixture.task))"]"#
        let added = try await CommentTests.run(AddUpdateTaskTests.addTask(with: input), on: fixture.graph)
        let task = try AddUpdateTaskTests.firstTask(in: added)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        return (fixture.graph, fixture.task, task)
    }

    /// Reads one field of a task.
    ///
    /// - Parameters:
    ///   - field: The selection of the field, for example `dependsOn { id }`.
    ///   - task: The ULID of the task.
    ///   - graph: The engine.
    /// - Returns: The value of the field.
    private static func value(of field: String, ofTask task: ULID, on graph: KanbanGraph) async throws -> Any? {
        let response = try await CommentTests.respond(toQueryOf: task, selecting: "{ \(field) }", on: graph)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let object = try #require(board["task"] as? [String: Any], "\(response)")
        let name = String(field.prefix { character in character.isLetter })
        return object[name]
    }

    @Test("dependsOn lists a dependency in the Trash with trashedAt set")
    func dependsOnListsTrashedDependency() async throws {
        let directory = try TemporaryDirectory()
        let board = try await Self.trashedDependency(in: directory)
        let listed = try await Self.value(of: "dependsOn { id trashedAt }", ofTask: board.task, on: board.graph)
        let expected: [[String: String]] = [
            ["id": EmptyTrashTests.uri(of: .task(board.dependency)), "trashedAt": KanbanGraphTests.time.rfc3339]
        ]
        #expect(listed as? [[String: String]] == expected)
    }

    @Test("blockedBy never lists a dependency in the Trash")
    func blockedByLeavesOutTrashedDependency() async throws {
        let directory = try TemporaryDirectory()
        let board = try await Self.trashedDependency(in: directory)
        let blockers = try await Self.value(of: "blockedBy { id }", ofTask: board.task, on: board.graph)
        #expect((blockers as? [Any])?.isEmpty == true)
    }

    @Test("After emptyTrash, unresolvedDependsOn lists the purged dependency")
    func purgedDependencyIsUnresolved() async throws {
        let directory = try TemporaryDirectory()
        let board = try await Self.trashedDependency(in: directory)
        _ = try await CommentTests.run(EmptyTrashTests.emptyTrashField, on: board.graph)
        let unresolved = try await Self.value(of: "unresolvedDependsOn", ofTask: board.task, on: board.graph)
        #expect(unresolved as? [String] == [EmptyTrashTests.uri(of: .task(board.dependency))])
    }

    @Test("After emptyTrash, the purged dependency does not stop the task")
    func purgedDependencyDoesNotBlock() async throws {
        let directory = try TemporaryDirectory()
        let board = try await Self.trashedDependency(in: directory)
        _ = try await CommentTests.run(EmptyTrashTests.emptyTrashField, on: board.graph)
        #expect(try await Self.value(of: "ready", ofTask: board.task, on: board.graph) as? Bool == true)
    }

    @Test("After the related board of a dependency empties its Trash, the task is ready, with the URI unresolved")
    func purgedDependencyOnRelatedBoardDoesNotBlock() async throws {
        let dependency = try await UnreadableRelatedBoardTests.makeDependency()
        let lib = try GitGraphFixture.makeGraph(at: dependency.repos.lib, mintingFrom: GitGraphFixture.secondEngineIDs)
        _ = try await CommentTests.run(CommentTests.nodeField(MutationName.trashTask, naming: dependency.target), on: lib)
        _ = try await CommentTests.run(EmptyTrashTests.emptyTrashField, on: lib)
        await lib.close()
        let fields = try await UnresolvedDependsOnTests.fields(of: dependency.task, onNewEngineIn: dependency.repos)
        #expect(fields["ready"] as? Bool == true, "\(fields)")
        #expect(fields["unresolvedDependsOn"] as? [String] == [dependency.target], "\(fields)")
    }
}
