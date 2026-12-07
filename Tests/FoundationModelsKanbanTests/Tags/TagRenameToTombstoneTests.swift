import Foundation
import GraphQL
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests `updateTag` with a name that renames a tag to the slug of a tag that exists (plan.md §6.2, §6.5). A rename
/// to a slug that exists is a merge. When the target is a tombstone, the rename writes `delete: false` on it, and the
/// tasks with the old tag show the target. `undoChange` of the rename reverses the two patches. When the target is
/// live, the rename writes no patch on it.
///
/// Each test runs ``ChangeBuilderTests/baseSetup``, which adds ``TagMutationTests/bug``, in a commit session of the
/// fixture board. Then the test runs a `tagTask` of the fixture task with `bug` and an `addTag` of
/// ``TagMutationTests/defect``. For a deleted target, the test also runs a `removeTag` of `defect`.
@Suite("Tag rename to a tag that exists")
struct TagRenameToTombstoneTests {
    /// The local ref of the rename target ``TagMutationTests/defect``.
    static let defectTag = LocalRef.tag(slug: TagMutationTests.defect)

    /// The selection of the `updateTag` field of the rename: the id of the tag and the time of its delete.
    static let renameSelection = "{ id deleted }"

    /// The `delete` values of the patches on a live target after the rename: none. A merge into a live tag writes no
    /// patch on the target.
    static let deletesAfterMerge: [Bool] = []

    /// The `delete` values of the patches on a deleted target after the rename: the `removeTag` of the setup, then the
    /// `delete: false` of the rename.
    static let deletesAfterRename = [true, false]

    /// The `delete` values of the patches on the target after the undo of the rename: ``deletesAfterRename``, then the
    /// `delete: true` of the undo.
    static let deletesAfterUndo = deletesAfterRename + [true]

    // MARK: - Helpers

    /// Runs ``HistoryTests/taggedSession(inRepoAt:running:)`` with the setup calls of this suite, each in its own
    /// transaction.
    ///
    /// - Parameters:
    ///   - isDeleted: `true` to delete the target after its `addTag`, `false` to keep it live.
    ///   - directory: The temporary repo directory.
    /// - Returns: The session after the setup, and the ULID of the fixture task.
    static func sessionWithTarget(
        isDeleted: Bool,
        inRepoAt directory: TemporaryDirectory
    ) async throws -> (session: CommitSession, task: ULID) {
        let deleteTarget = CommentTests.nodeField(MutationName.removeTag, naming: TagMutationTests.defect)
        return try await HistoryTests.taggedSession(inRepoAt: directory) { _ in
            [TagMutationTests.addTag(named: TagMutationTests.defect)] + (isDeleted ? [deleteTarget] : [])
        }
    }

    /// Runs ``sessionWithTarget(isDeleted:inRepoAt:)``, then ``renameBugToDefect(in:)``.
    ///
    /// - Parameters:
    ///   - isDeleted: `true` to delete the target before the rename, `false` to keep it live.
    ///   - directory: The temporary repo directory.
    /// - Returns: The session after the rename, the ULID of the fixture task, and the value of the `updateTag` field.
    static func renamedSession(
        isDeleted: Bool,
        inRepoAt directory: TemporaryDirectory
    ) async throws -> (session: CommitSession, task: ULID, renamed: Map) {
        let setup = try await sessionWithTarget(isDeleted: isDeleted, inRepoAt: directory)
        var session = setup.session
        let renamed = try await renameBugToDefect(in: &session)
        return (session, setup.task, renamed)
    }

    /// Runs ``renamedSession(isDeleted:inRepoAt:)`` in a new repo. Then expects that the rename returns the live
    /// target, and that the log of the target has exactly the patches of ``targetPatches(deleting:)``.
    ///
    /// - Parameters:
    ///   - isDeleted: `true` to delete the target before the rename, `false` to keep it live.
    ///   - deletes: The `delete` values of the patches on the target after its `addTag`, in log order.
    static func expectRename(isDeleted: Bool, writing deletes: [Bool]) async throws {
        let directory = try TemporaryDirectory()
        let renamed = try await renamedSession(isDeleted: isDeleted, inRepoAt: directory).renamed
        #expect(renamed == ["id": Map(ColumnActorTests.id(of: defectTag)), "deleted": .null])
        let patches = try ColumnActorTests.patches(of: defectTag, in: directory)
        #expect(try patches == targetPatches(deleting: deletes))
    }

    /// Runs `updateTag` that renames ``TagMutationTests/bug`` to ``TagMutationTests/defect`` in its own call.
    ///
    /// - Parameter session: The commit session.
    /// - Returns: The value of the `updateTag` field, with ``renameSelection``.
    @discardableResult
    static func renameBugToDefect(in session: inout CommitSession) async throws -> Map {
        let field = TagMutationTests.updateTag(
            renaming: TagMutationTests.bug,
            to: TagMutationTests.defect,
            selecting: renameSelection
        )
        let result = try await ChangeBuilderTests.run(AddUpdateTaskTests.mutation(of: field), in: &session)
        return result.data?[MutationName.updateTag] ?? .null
    }

    /// Gives the patches of the log of the target: the patch of the `addTag` of the setup, then one `delete` patch for
    /// each value.
    ///
    /// - Parameter deletes: The `delete` values of the patches after the `addTag`, in log order.
    /// - Returns: The patches.
    static func targetPatches(deleting deletes: [Bool]) throws -> [PatchInput] {
        let setting = TagMutationTests.autoColorSetting(of: TagMutationTests.defect)
        let added = try PatchInput(node: defectTag, set: setting)
        return try [added] + deletes.map { isDeleted in try PatchInput(node: defectTag, delete: isDeleted) }
    }

    // MARK: - Rename

    @Test("A rename to a deleted tag writes delete false on the target, and returns the live target")
    func renameRevivesTarget() async throws {
        try await Self.expectRename(isDeleted: true, writing: Self.deletesAfterRename)
    }

    @Test("A rename to a live tag writes no patch on the target, and returns the live target")
    func mergeIntoLiveTargetWritesNoTargetPatch() async throws {
        try await Self.expectRename(isDeleted: false, writing: Self.deletesAfterMerge)
    }

    @Test("After a rename to a deleted tag, the task with the old tag shows the target")
    func renamedTaskShowsTarget() async throws {
        let directory = try TemporaryDirectory()
        let renamed = try await Self.renamedSession(isDeleted: true, inRepoAt: directory)
        let task = UndoTests.projection(of: renamed.session)[.task(renamed.task)]
        #expect(task?["tags"] == .list([Map(ColumnActorTests.id(of: Self.defectTag))]))
    }

    // MARK: - Undo

    @Test("undo of a rename to a deleted tag gives the projection before the rename, and deletes the target again")
    func undoRestoresDeletedTarget() async throws {
        let directory = try TemporaryDirectory()
        var session = try await Self.sessionWithTarget(isDeleted: true, inRepoAt: directory).session
        let before = UndoTests.projection(of: session)
        try await Self.renameBugToDefect(in: &session)
        try await UndoTests.reverse(in: &session)
        #expect(UndoTests.projection(of: session) == before)
        let patches = try ColumnActorTests.patches(of: Self.defectTag, in: directory)
        #expect(try patches == Self.targetPatches(deleting: Self.deletesAfterUndo))
    }
}
