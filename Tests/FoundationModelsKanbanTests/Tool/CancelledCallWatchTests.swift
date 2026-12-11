import FolderWatch
import FolderWatchTestSupport
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the file watches that a call starts and that the host keeps after the call: the watch of a folder that a path
/// ref named, and the watch of a related board that could not load. A cancel of the task of a call ends a wait of a
/// watch (``FolderWatchError/cancelled``), so the host must start each of these watches in a task of its own.
///
/// Each test runs the call in a task that is cancelled before the call (``CancelledCall``), and then checks what the
/// host kept. The test of the watch of a `git init` is in ``SessionGitInitTests``.
@Suite("Host: a cancel of a call does not stop a file watch that the host keeps", .watcherBudget)
struct CancelledCallWatchTests {
    @Test("A cancel of the call that names a folder by a path keeps the board of the folder for its key")
    func cancelledPathRefIsRecorded() async throws {
        let outside = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = ScanCacheTests.makeHost(reading: ScanKeyReader(), recordedBy: ScanRecorder(), watchingWith: watcher)
        _ = try await CancelledCall.run { try await host.board(ofFolderAt: folder) }
        let key = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        let copy = try await host.pathCopy(namedBy: key)
        #expect(copy?.directory.canonicalPath == folder.canonicalPath)
        await host.close()
    }

    @Test("A cancel of the call that names a folder again, after its watch stopped, runs no git")
    func cancelledPathRefResumesRecord() async throws {
        let outside = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let reader = ScanKeyReader()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = ScanCacheTests.makeHost(reading: reader, recordedBy: ScanRecorder(), watchingWith: watcher)
        let owner = ViewUseOwner()
        _ = try await host.board(ofFolderAt: folder, usedBy: owner)
        await host.releaseUses(of: owner)
        let reads = reader.count
        _ = try await CancelledCall.run { try await host.board(ofFolderAt: folder) }
        #expect(reader.count == reads)
        await host.close()
    }

    @Test("A cancel of the call that loads a related board that cannot load still marks the board")
    func cancelledLoadMarksUnreadableBoard() async throws {
        let dependency = try await UnreadableRelatedBoardTests.makeBrokenDependency(.noReadPermission)
        let lib = dependency.repos.lib
        let recorder = UnreadableBoardRecorder()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = UnreadableRelatedBoardTests.makeHost(recordedBy: recorder, watchingWith: watcher)
        await #expect(throws: (any Error).self) {
            try await CancelledCall.run { try await host.relatedEngine(ofBoardAt: lib, knownKey: nil) }
        }
        await #expect(throws: (any Error).self) {
            try await host.relatedEngine(ofBoardAt: lib, knownKey: nil)
        }
        #expect(recorder.loadCount(ofBoardAt: lib) == 1)
        await host.close()
    }
}

// MARK: - Cancelled call

/// Runs a call in a task that is cancelled before the call starts.
enum CancelledCall {
    /// Runs an operation in a new task, which cancels itself first, and waits for it.
    ///
    /// - Parameter operation: The call.
    /// - Returns: The value of the call.
    /// - Throws: The error of the call.
    static func run<Value: Sendable>(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let call = Task {
            withUnsafeCurrentTask { task in task?.cancel() }
            return try await operation()
        }
        return try await call.value
    }
}
