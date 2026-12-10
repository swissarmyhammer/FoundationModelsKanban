import FolderWatch
import FolderWatchTestSupport
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the public close of a ``KanbanHost`` at the exit of a process (card ^tz2k7k4): after ``KanbanHost/close()``,
/// each board watch and each change feed of the host has ended, a folder event does no board work, and each call fails
/// with ``KanbanHostClosedError``.
@Suite("KanbanHost: close at the exit of a process", .watcherBudget)
struct HostCloseTests {
    /// The actor of each session of the tests.
    static let actor = "Agent A"

    @Test("After close, the host watches no folder: no board, no git-init watch, and no change feed of a folder")
    func closeEndsEachWatch() async throws {
        let sandbox = try GitSandbox()
        let bare = try BareFolderBoardTests.makeBareFolder(in: sandbox)
        let feedFolder = try TemporaryDirectory()
        let host = HostFixture.makeGitHost(watchingWith: FolderWatcher(events: QuietFolderEvents()))
        _ = try await host.session(workingDirectory: bare, actor: Self.actor)
        let changes = try await host.boardChanges(inFolder: feedFolder.url)
        await host.close()
        #expect(host.watchedFolders.isEmpty)
        withExtendedLifetime((sandbox, changes)) {}
    }

    @Test("After close, a folder event of a board applies no batch to the board")
    func folderEventAfterCloseAppliesNothing() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let log = EventLog(repositoryAt: directory.url)
        let recorder = BatchRecorder()
        let host = HostFixture.makeHost(observingBatchesWith: recorder)
        _ = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await host.close()
        let probe = try await BoardWatcher(watching: log.directory, in: .testHosts)
        let task = try KanbanGraphTests.writeTask(titled: KanbanGraphTests.laterTitle, mintingFrom: &ids, to: log)
        #expect(try await BoardWatcherTests.hasBatch(in: probe.batches, holding: log.fileURL(for: .task(task))))
        await probe.stop()
        #expect(recorder.appliedBatches.isEmpty)
    }

    @Test("After close, a call of a session view of the host fails with the closed error")
    func callAfterCloseFails() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let view = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await host.close()
        await #expect(throws: KanbanHostClosedError.self) {
            try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: view)
        }
    }

    @Test("After close, a new session of the host fails with the closed error")
    func sessionAfterCloseFails() async throws {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        await host.close()
        await #expect(throws: KanbanHostClosedError.self) {
            try await host.session(workingDirectory: directory.url, actor: Self.actor)
        }
    }
}
