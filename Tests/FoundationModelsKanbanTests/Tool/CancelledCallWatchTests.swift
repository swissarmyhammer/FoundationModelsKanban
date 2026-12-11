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
        let fixture = try OutsideRepoHost.make(reading: ScanKeyReader())
        let host = fixture.host
        let folder = fixture.outside.repo
        _ = try await CancelledCall.run { try await host.board(ofFolderAt: folder) }
        let key = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        let copy = try await host.pathCopy(namedBy: key)
        #expect(copy?.directory.canonicalPath == folder.canonicalPath)
    }

    @Test("A cancel of the call that names a folder again, after its watch stopped, runs no git")
    func cancelledPathRefResumesRecord() async throws {
        let reader = ScanKeyReader()
        let fixture = try OutsideRepoHost.make(reading: reader)
        let host = fixture.host
        let folder = fixture.outside.repo
        let owner = ViewUseOwner()
        _ = try await host.board(ofFolderAt: folder, usedBy: owner)
        await host.releaseUses(of: owner)
        let reads = reader.count
        _ = try await CancelledCall.run { try await host.board(ofFolderAt: folder) }
        #expect(reader.count == reads)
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
    }
}

// MARK: - Fixture

/// A repo outside each scan place, and a host that can name it by a path. The folder watcher of the host gets no event.
private struct OutsideRepoHost {
    /// The repo, and the temporary directory that holds it.
    let outside: OutsideRepo

    /// The host.
    let host: KanbanHost

    /// Makes the repo and the host.
    ///
    /// - Parameter reader: Gives the key and the worktree top of each repo, and counts each read.
    /// - Returns: The fixture.
    /// - Throws: An error when a folder cannot be made.
    static func make(reading reader: ScanKeyReader) throws -> OutsideRepoHost {
        let outside = try OutsideRepo.make()
        let host = ScanCacheTests.makeHost(
            reading: reader,
            recordedBy: ScanRecorder(),
            watchingWith: FolderWatcher(events: QuietFolderEvents())
        )
        return OutsideRepoHost(outside: outside, host: host)
    }
}

// MARK: - Cancelled call

/// Runs a call in a task that is cancelled before the call starts.
enum CancelledCall {
    /// Runs an operation in a new task, which cancels itself first, and waits for it. The task is in the
    /// ``TestTeardown`` of the test: a cancel does not end a task at a non-cancellable gate, so the close of the hosts
    /// of the test ends it, and the folders of the test stay until then, also when the wait throws.
    ///
    /// - Parameter operation: The call.
    /// - Returns: The value of the call.
    /// - Throws: The error of the call.
    static func run<Value: Sendable>(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let call = TestTeardown.track(
            Task {
                withUnsafeCurrentTask { task in task?.cancel() }
                return try await operation()
            })
        return try await HostTasksTests.requireValue(
            of: call, waitingFor: "the call in a task that cancels itself first")
    }
}
