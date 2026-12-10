import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the stop of the file watches of a board that no session view holds (card ^r5v2k7m; the ruling of 2026-12-09,
/// "Keep in memory, stop watching"). When the last view that holds a board closes, the watches of the board stop, and
/// the board stays in memory. When a view holds it again, its watches start again, and the board reads again the files
/// that changed while it was not watched, before the first read of that view.
///
/// A test that counts the watched folders, or that changes the files while no view holds the board, gives the host its
/// own folder watcher over a fake whose streams give no events. Thus the watched folders are only the folders of that
/// host, and a change of a file reaches memory only through the compare that the hold runs when the watcher starts
/// again: the watcher of a restart gives no compare batch of its own. Each test of a race
/// holds one step of the watches of a board at a ``WatchStepGate``, so the order of the steps is fixed.
@Suite("KanbanHost: the watches of a board stop when its last session view closes", .watcherBudget)
struct UnheldBoardTests {
    /// The number of boards of each kind (in a git repo, and outside git) that the watched-folder tests open and close.
    static let boardCountOfEachKind = 3

    /// The prefix of the name of each folder of the watched-folder tests. Each folder adds its number.
    static let folderNamePrefix = "board-"

    /// The name of the folder of a board that a test moves or replaces.
    static let movedFolderName = "moved"

    /// The title of a task that only the repo that a test replaces has.
    static let oldRepoTitle = "Close the old sprint"

    /// The actor of each session of the tests.
    static let actor = "Agent A"

    /// The actor of a second session on the same board.
    static let secondActor = "Agent B"

    // MARK: - Fixture

    /// Makes a folder watcher over a fake whose streams give no events.
    ///
    /// - Returns: The folder watcher.
    static func quietWatcher() -> FolderWatcher {
        FolderWatcher(events: QuietFolderEvents())
    }

    /// Makes a host with the fake readers of ``KanbanGraphTests`` and its own quiet folder watcher.
    ///
    /// - Parameter observer: Gets the calls of the loads and of the steps of the watches, or `nil` for no calls.
    /// - Returns: The host.
    static func makeQuietHost(observingLoadsWith observer: (any BoardLoadObserver)? = nil) -> KanbanHost {
        HostFixture.makeHost(observingLoadsWith: observer, watchingWith: quietWatcher())
    }

    /// Makes a host that reads git, with its own quiet folder watcher.
    ///
    /// - Parameter observer: Gets the calls of the loads and of the steps of the watches, or `nil` for no calls.
    /// - Returns: The host.
    static func makeQuietGitHost(observingLoadsWith observer: (any BoardLoadObserver)? = nil) -> KanbanHost {
        HostFixture.makeGitHost(observingLoadsWith: observer, watchingWith: quietWatcher())
    }

    /// Makes the folders of the watched-folder tests in a sandbox: ``boardCountOfEachKind`` git repos and
    /// ``boardCountOfEachKind`` folders outside git.
    ///
    /// - Parameter sandbox: The sandbox of the test. It is not in a git repo.
    /// - Returns: The folders.
    /// - Throws: An error when a folder cannot be made, or when a git command fails.
    static func makeBoardFolders(in sandbox: GitSandbox) async throws -> [URL] {
        var folders: [URL] = []
        for number in 0..<boardCountOfEachKind {
            folders.append(try await sandbox.makeRepo(named: "\(folderNamePrefix)git-\(number)"))
            folders.append(try GitSandbox.makeFolder(named: "\(folderNamePrefix)bare-\(number)", in: sandbox.root))
        }
        return folders
    }

    /// Opens a session view on each folder, and then closes each view.
    ///
    /// - Parameters:
    ///   - folders: The working directories.
    ///   - host: The host.
    /// - Returns: The number of watched folders of the host while each view was open.
    /// - Throws: An error when a board cannot load.
    @discardableResult
    static func openAndClose(_ folders: [URL], on host: KanbanHost) async throws -> Int {
        var views: [KanbanGraph] = []
        for folder in folders {
            views.append(try await host.session(workingDirectory: folder, actor: actor))
        }
        let openCount = host.watchedFolders.count
        for view in views {
            await view.close()
        }
        return openCount
    }

    /// Opens and closes a view of a board, changes the files of the board while no view holds it, and reads the board
    /// at once in a new view. The read does not wait for a batch of the watcher: the new view applies the compare
    /// before it returns.
    ///
    /// - Parameters:
    ///   - directory: The folder of the board.
    ///   - host: The host. The call closes it.
    ///   - change: Changes the files of the board.
    /// - Returns: The response of ``KanbanGraphTests/boardQuery`` on the new view.
    /// - Throws: An error when a board cannot load, or when the change fails.
    static func reopenAfterChange(
        of directory: URL,
        on host: KanbanHost,
        _ change: (URL) async throws -> Void
    ) async throws -> String {
        try await openAndClose([directory], on: host)
        try await change(directory)
        let view = try await host.session(workingDirectory: directory, actor: actor)
        let response = try await KanbanGraphTests.execute(KanbanGraphTests.boardQuery, on: view)
        await host.close()
        return response
    }

    /// Changes the title of a task through a session of a second host, which writes the log file of the task.
    ///
    /// - Parameters:
    ///   - task: The task.
    ///   - folder: The folder of the board.
    ///   - writer: The second host. The call closes it.
    /// - Throws: An error when the board cannot load, or when the write fails.
    static func retitle(_ task: ULID, in folder: URL, through writer: KanbanHost) async throws {
        let view = try await writer.session(workingDirectory: folder, actor: secondActor)
        _ = try await ChangeCursorTests.retitle(task, to: KanbanGraphTests.laterTitle, on: view)
        await writer.close()
    }

    /// Writes a new task with the later title to the board of a folder.
    ///
    /// - Parameters:
    ///   - folder: The folder of the board.
    ///   - ids: The ULID source of the board.
    /// - Returns: The ULID of the task.
    /// - Throws: An error when the log file cannot be written.
    @discardableResult
    static func addLaterTask(to folder: URL, mintingFrom ids: inout FixedULIDSource) throws -> ULID {
        try KanbanGraphTests.writeTask(
            titled: KanbanGraphTests.laterTitle,
            mintingFrom: &ids,
            to: EventLog(repositoryAt: folder)
        )
    }

    /// Makes a folder outside git with the fixture board.
    ///
    /// - Parameter sandbox: The sandbox of the test. It is not in a git repo.
    /// - Returns: The folder, the ULID of the fixture task, and the ULID source of the board.
    /// - Throws: An error when the folder or the board cannot be made.
    static func makeBareBoard(in sandbox: GitSandbox) throws -> (folder: URL, task: ULID, ids: FixedULIDSource) {
        let folder = try BareFolderBoardTests.makeBareFolder(in: sandbox)
        let (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: folder)
        return (folder, task, ids)
    }

    // MARK: - Watched folders

    @Test("Boards in git repos and outside git, opened and closed, leave the watched folders of the host as before")
    func closedBoardsStopTheirWatches() async throws {
        let sandbox = try GitSandbox()
        let folders = try await Self.makeBoardFolders(in: sandbox)
        let host = Self.makeQuietGitHost()
        let startCount = host.watchedFolders.count
        let openCount = try await Self.openAndClose(folders, on: host)
        #expect(host.watchedFolders.count == startCount, "The open boards watched \(openCount) folders")
        await host.close()
        withExtendedLifetime(sandbox) {}
    }

    @Test("Boards whose last view closed stay in memory: a new view of each board loads no board")
    func closedBoardsStayInMemory() async throws {
        let sandbox = try GitSandbox()
        let folders = try await Self.makeBoardFolders(in: sandbox)
        let recorder = LoadRecorder()
        let host = Self.makeQuietGitHost(observingLoadsWith: recorder)
        try await Self.openAndClose(folders, on: host)
        try await Self.openAndClose(folders, on: host)
        #expect(recorder.loadStarts.count == folders.count)
        await host.close()
        withExtendedLifetime(sandbox) {}
    }

    @Test("A board whose last hold was released keeps its engine: a new hold of the board gets the same engine object")
    func reopenedBoardKeepsEngine() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = Self.makeQuietHost()
        let first = try await host.engine(ofBoardAt: directory.url)
        await host.release(first.hold)
        let second = try await host.engine(ofBoardAt: directory.url)
        #expect(first.engine === second.engine)
        await host.close()
    }

    @Test("A close of one view keeps the watcher of the board for a second view of the same board")
    func secondViewKeepsWatches() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let first = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        let second = try await host.session(workingDirectory: directory.url, actor: Self.secondActor)
        await first.close()
        #expect(await host.runningWatcherCount == 1)
        await second.close()
        await host.close()
    }

    @Test("The watcher of the board stops when the last of two views of it closes")
    func lastViewStopsWatches() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let first = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        let second = try await host.session(workingDirectory: directory.url, actor: Self.secondActor)
        await first.close()
        await second.close()
        #expect(await host.runningWatcherCount == 0)
        await host.close()
    }

    // MARK: - Changes while not watched

    @Test("A task file changed while no view held a board in a repo shows in the first read of the next open")
    func changedFileShowsAtReopen() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let response = try await Self.reopenAfterChange(of: directory.url, on: Self.makeQuietHost()) { folder in
            try await Self.retitle(task, in: folder, through: Self.makeQuietHost())
        }
        #expect(response.contains(KanbanGraphTests.laterTitle), "\(response)")
    }

    @Test("A task file changed while no view held a board outside git shows in the first read of the next open")
    func changedFileOutsideGitShowsAtReopen() async throws {
        let sandbox = try GitSandbox()
        let board = try Self.makeBareBoard(in: sandbox)
        let response = try await Self.reopenAfterChange(of: board.folder, on: Self.makeQuietGitHost()) { folder in
            try await Self.retitle(board.task, in: folder, through: Self.makeQuietGitHost())
        }
        #expect(response.contains(KanbanGraphTests.laterTitle), "\(response)")
        withExtendedLifetime(sandbox) {}
    }

    @Test("A task file added while no view held a board in a repo shows in the first read of the next open")
    func addedFileShowsAtReopen() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let response = try await Self.reopenAfterChange(of: directory.url, on: Self.makeQuietHost()) { folder in
            try Self.addLaterTask(to: folder, mintingFrom: &ids)
        }
        #expect(response.contains(KanbanGraphTests.laterTitle), "\(response)")
    }

    @Test("A task file added while no view held a board outside git shows in the first read of the next open")
    func addedFileOutsideGitShowsAtReopen() async throws {
        let sandbox = try GitSandbox()
        var board = try Self.makeBareBoard(in: sandbox)
        let response = try await Self.reopenAfterChange(of: board.folder, on: Self.makeQuietGitHost()) { folder in
            try Self.addLaterTask(to: folder, mintingFrom: &board.ids)
        }
        #expect(response.contains(KanbanGraphTests.laterTitle), "\(response)")
        withExtendedLifetime(sandbox) {}
    }

    @Test("A task file removed while no view held the board is gone in the first read of the next open")
    func removedFileIsGoneAtReopen() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let added = try Self.addLaterTask(to: directory.url, mintingFrom: &ids)
        let response = try await Self.reopenAfterChange(of: directory.url, on: Self.makeQuietHost()) { folder in
            try FileManager.default.removeItem(at: EventLog(repositoryAt: folder).fileURL(for: .task(added)))
        }
        #expect(!response.contains(KanbanGraphTests.laterTitle), "\(response)")
    }

    // MARK: - Moved and replaced folders

    @Test("A board folder moved while no view held it opens at its new path in an engine of that path")
    func movedFolderOpensAtNewPath() async throws {
        let outside = try TemporaryDirectory()
        let folder = try GitSandbox.makeFolder(named: Self.folderNamePrefix, in: outside.url)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: folder)
        let host = Self.makeQuietHost()
        try await Self.openAndClose([folder], on: host)
        let moved = outside.url.appending(path: Self.movedFolderName, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: folder, to: moved)
        let view = try await host.session(workingDirectory: moved, actor: Self.actor)
        let watched = try #require(await view.activeWatch).directory.canonicalPath
        #expect(watched.hasPrefix(moved.canonicalPath), "\(watched)")
        await host.close()
    }

    @Test("A board folder replaced by a new repo while no view held it opens with the board of the new repo only")
    func replacedFolderOpensNewBoard() async throws {
        let outside = try TemporaryDirectory()
        let folder = try GitSandbox.makeFolder(named: Self.folderNamePrefix, in: outside.url)
        var oldIDs = try KanbanGraphTests.writeFixture(inRepoAt: folder).ids
        _ = try KanbanGraphTests.writeTask(
            titled: Self.oldRepoTitle,
            mintingFrom: &oldIDs,
            to: EventLog(repositoryAt: folder)
        )
        let host = Self.makeQuietHost()
        try await Self.openAndClose([folder], on: host)
        let moved = outside.url.appending(path: Self.movedFolderName, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: folder, to: moved)
        let replacement = try GitSandbox.makeFolder(named: Self.folderNamePrefix, in: outside.url)
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: replacement).ids
        _ = ids.makeULID()
        try Self.addLaterTask(to: replacement, mintingFrom: &ids)
        let view = try await host.session(workingDirectory: replacement, actor: Self.actor)
        let board = try await KanbanGraphTests.execute(KanbanGraphTests.boardQuery, on: view)
        let count = try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view)
        #expect(!board.contains(Self.oldRepoTitle), "\(board)")
        #expect(count == KanbanHostTests.countResponse(of: 2))
        #expect(await host.engineCount == 1)
        await host.close()
    }

    @Test("A board whose folder was replaced while no view held it is not a copy of its key in the list of the host")
    func replacedFolderIsNoLoadedCopy() async throws {
        let outside = try TemporaryDirectory()
        let staging = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: folder)
        let reader = ScanKeyReader()
        let host = HostFixture.makeHost(
            readingKeyWith: reader.keyReader,
            findingTopWith: reader.topReader,
            watchingWith: Self.quietWatcher()
        )
        let held = try await host.engine(ofBoardAt: folder)
        let oldKey = await held.engine.key.description
        await host.release(held.hold)
        _ = try PathRepo.moveAndMakeNewRepo(at: folder, movingOldRepoInto: staging.url, keyedBy: reader)
        #expect(await host.loadedCopies(withKey: oldKey).isEmpty)
        await host.close()
    }

    // MARK: - Races of the steps of the watches

    @Test("A hold that comes while the stop of the watches of a board outside git runs gets a running watcher")
    func holdDuringStopGetsWatcher() async throws {
        let sandbox = try GitSandbox()
        let folder = try Self.makeBareBoard(in: sandbox).folder
        let gate = WatchStepGate()
        let host = Self.makeQuietGitHost(observingLoadsWith: gate)
        let first = try await host.session(workingDirectory: folder, actor: Self.actor)
        gate.arm(holding: gate.stop)
        defer { gate.stop.release() }
        let closing = Task { await first.close() }
        try await gate.stop.waitForArrival()
        let opening = Task { try await host.session(workingDirectory: folder, actor: Self.secondActor) }
        try await gate.queuedHold.waitForArrival()
        gate.stop.release()
        await closing.value
        let second = try await opening.value
        #expect(await second.activeWatch != nil)
        await host.close()
        withExtendedLifetime(sandbox) {}
    }

    @Test("A start of a watcher that fails gives its error to the hold that waits for it, and leaves no hold")
    func failedStartFailsWaitingHold() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let events = HeldStartFolderEvents()
        let gate = WatchStepGate()
        let host = HostFixture.makeHost(observingLoadsWith: gate, watchingWith: FolderWatcher(events: events))
        let root = directory.url
        try await Self.openAndClose([root], on: host)
        try await events.streamEnd.waitForArrival()
        events.refuseLaterStarts()
        gate.arm(holding: gate.start)
        defer { gate.start.release() }
        let first = Task { try await host.session(workingDirectory: root, actor: Self.actor) }
        try await gate.start.waitForArrival()
        let second = Task { try await host.session(workingDirectory: root, actor: Self.secondActor) }
        try await gate.queuedHold.waitForArrival()
        gate.start.release()
        let failures = [await first.result, await second.result].filter { result in (try? result.get()) == nil }
        #expect(failures.count == [first, second].count)
        await host.close()
    }

    @Test("A call that holds the board again while the close of its view lets go of it keeps a running watcher")
    func callDuringReleaseKeepsWatcher() async throws {
        let (host, view) = try await Self.callDuringRelease()
        #expect(await view.activeWatch != nil)
        await host.close()
    }

    @Test("A call that holds the board again while the close of its view lets go of it keeps the view in the host")
    func callDuringReleaseKeepsViewRegistered() async throws {
        let (host, view) = try await Self.callDuringRelease()
        #expect(await host.hasView(view))
        await host.close()
    }

    /// Closes a view, and runs a call of the same view while the stop of the watches of its board is held at a gate.
    /// The call holds the board again before the stop runs.
    ///
    /// - Returns: The host and the view, after the close and the call ended. The caller closes the host.
    /// - Throws: An error when the board cannot load, or when the call fails.
    static func callDuringRelease() async throws -> (KanbanHost, KanbanGraph) {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let gate = WatchStepGate()
        let host = HostFixture.makeHost(observingLoadsWith: gate)
        let view = try await host.session(workingDirectory: directory.url, actor: actor)
        gate.arm(holding: gate.stop)
        defer { gate.stop.release() }
        let closing = Task { await view.close() }
        try await gate.stop.waitForArrival()
        let calling = Task { try await KanbanGraphTests.execute(KanbanHostTests.countQuery, on: view) }
        try await gate.queuedHold.waitForArrival()
        gate.stop.release()
        await closing.value
        _ = try await calling.value
        withExtendedLifetime(directory) {}
        return (host, view)
    }

    @Test("A close of the host during the start of a watcher that holds the board again leaves no watcher running")
    func closeDuringStartLeavesNoWatcher() async throws {
        let (host, engine, start) = try await Self.holdDuringHeldStart()
        await host.close()
        start.block.release()
        _ = try? await start.task.value
        #expect(await engine.activeWatch == nil)
    }

    @Test("A retire of the engine during the start of a watcher that holds the board again leaves no watcher running")
    func retireDuringStartLeavesNoWatcher() async throws {
        let (host, engine, start) = try await Self.holdDuringHeldStart()
        await host.retire(engine)
        start.block.release()
        _ = try? await start.task.value
        #expect(await engine.activeWatch == nil)
        await host.close()
    }

    /// Loads a board, releases its hold so that its watcher stops, waits until the stream of the folder watcher ended,
    /// and holds the board again while the fake events service holds the start of the new stream at a gate.
    ///
    /// FolderWatch ends a stream with no watched folder later, on the queue of its actor, and a watch of a folder whose
    /// path the stream still has starts no new stream. Thus the test waits for that end first: then the start of the
    /// watcher of the second hold needs a new stream, and it arrives at the gate.
    ///
    /// - Returns: The host, the engine, and the held start: the gate that blocks the stream start, at which the start
    ///   arrived, and the task of the second hold. The caller releases the gate.
    /// - Throws: An error when the board cannot load.
    static func holdDuringHeldStart() async throws -> (KanbanHost, BoardEngine, HeldStart) {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let events = HeldStartFolderEvents()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: events))
        let root = directory.url
        let first = try await host.engine(ofBoardAt: root)
        await host.release(first.hold)
        try await events.streamEnd.waitForArrival()
        let held = events.holdNextStart()
        let task = Task { try await host.engine(ofBoardAt: root) }
        do {
            try await held.arrival.waitForArrival()
        } catch {
            held.block.release()
            throw error
        }
        withExtendedLifetime(directory) {}
        return (host, first.engine, HeldStart(block: held.block, task: task))
    }

    // MARK: - Holders

    @Test("A subscription that starts after close() keeps the watcher of its board until the view closes again")
    func subscriptionKeepsWatches() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let view = try await host.session(workingDirectory: directory.url, actor: Self.actor)
        await view.close()
        let document = SubscriptionTests.subscription(SubscriptionTests.taskArguments)
        let stream = try await SubscriptionTests.subscribe(document, on: view)
        let whileOpen = await host.runningWatcherCount
        await view.close()
        let afterClose = await host.runningWatcherCount
        #expect([whileOpen, afterClose] == [1, 0] as [Int])
        withExtendedLifetime(stream) {}
        await host.close()
    }

    @Test("The watcher of a related board that a view loaded for a cross-board dependency stops when that view closes")
    func relatedBoardWatchStopsWithView() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let host = HostFixture.makeGitHost()
        let lib = try await host.session(workingDirectory: repos.lib, actor: Self.actor)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        await lib.close()
        let app = try await host.session(workingDirectory: repos.app, actor: Self.actor)
        _ = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        #expect(await host.runningWatcherCount == 2)
        await app.close()
        #expect(await host.runningWatcherCount == 0)
        await host.close()
    }

    @Test("A view that closes during its own call keeps the watcher of its board until the call ends")
    func closeDuringCallWaitsForCall() async throws {
        let (host, counts) = try await Self.closeDuringCall()
        #expect(counts.duringCall == 1)
        await host.close()
    }

    @Test("The view that closes during its own call stops the watcher of its board when the call ends")
    func closeDuringCallStopsAtEnd() async throws {
        let (host, counts) = try await Self.closeDuringCall()
        #expect(counts.afterCall == 0)
        await host.close()
    }

    /// Runs a call of a view, closes the view while the call is held at its start inside the serial gate, and then lets
    /// the call go.
    ///
    /// - Returns: The host, and the number of running board watchers after the close (during the call) and after the
    ///   call. The caller closes the host.
    /// - Throws: An error when the board cannot load, or when the call fails.
    static func closeDuringCall() async throws -> (KanbanHost, (duringCall: Int, afterCall: Int)) {
        let directory = try TemporaryDirectory()
        let host = HostFixture.makeHost()
        let probe = CallStartGate()
        let view = try await makeProbedView(at: directory.url, on: host, reportingTo: probe)
        defer { probe.start.release() }
        let calling = Task { try await CrossRepoFixture.addTask(with: "", on: view) }
        try await probe.start.waitForArrival()
        await view.close()
        let duringCall = await host.runningWatcherCount
        probe.start.release()
        _ = try await calling.value
        let afterCall = await host.runningWatcherCount
        withExtendedLifetime(directory) {}
        return (host, (duringCall, afterCall))
    }

    /// Makes a view of a folder with a call observer, and finds its board.
    ///
    /// - Parameters:
    ///   - folder: The working directory.
    ///   - host: The host.
    ///   - probe: The observer that holds each call at its start.
    /// - Returns: The view.
    /// - Throws: An error when the board cannot load.
    static func makeProbedView(
        at folder: URL,
        on host: KanbanHost,
        reportingTo probe: CallStartGate
    ) async throws -> KanbanGraph {
        let view = try KanbanGraph(
            host: host,
            owningHost: false,
            workingDirectory: folder,
            actingAs: KanbanGraph.sessionActor(named: actor),
            locatedBy: await host.locator,
            reportingTo: probe
        )
        try await view.prepareBoard()
        return view
    }
}

// MARK: - Async gate

/// A gate of an async step of a test, with no poll and no sleep: a held step records its arrival and waits until the
/// test releases the gate. The release is permanent: each later wait at the gate returns at once.
///
/// The wait of the test for an arrival has a second end: the time limit of each wait for an event of the tests
/// (``FolderEventWait/timeLimit``). Thus an arrival that does not come fails the test with ``GateArrivalMissed``, which
/// names the gate, and the test does not wait with no end. The wait of a held step until the release has no limit:
/// each test releases each of its gates in a `defer`.
final class AsyncGate: Sendable {
    /// The arrivals, the release, and the waits, behind a lock, because the steps and the test run on different
    /// threads.
    private struct State {
        /// `true` after the first arrival.
        var hasArrival = false

        /// `true` after the release.
        var isReleased = false

        /// The number of the last wait for an arrival. Each wait gets the next number.
        var lastWaitNumber = 0

        /// The tasks that wait for an arrival, by the number of their wait.
        var arrivalWaiters: [Int: CheckedContinuation<Void, Never>] = [:]

        /// The steps that wait for the release.
        var releaseWaiters: [CheckedContinuation<Void, Never>] = []
    }

    /// The name of the gate, for the error of a missed arrival.
    let name: String

    /// The state of the gate.
    private let state = Mutex(State())

    /// Makes a gate with no arrival and no release.
    ///
    /// - Parameter name: The name of the gate, for example "the stop of the watches".
    init(named name: String) {
        self.name = name
    }

    /// Records the arrival of a held step, and lets each wait for an arrival go.
    func recordArrival() {
        let waiters = state.withLock { state in
            state.hasArrival = true
            defer { state.arrivalWaiters = [:] }
            return Array(state.arrivalWaiters.values)
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Waits until a step arrived at the gate, at most ``FolderEventWait/timeLimit``.
    ///
    /// - Throws: ``GateArrivalMissed`` when no step arrived in that time.
    func waitForArrival() async throws {
        let name = name
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                await self.arrival()
            }
            group.addTask {
                try await Task.sleep(for: FolderEventWait.timeLimit)
                throw GateArrivalMissed(gate: name)
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    /// Waits until a step arrived at the gate, or until the task is cancelled.
    private func arrival() async {
        let number = state.withLock { state in
            state.lastWaitNumber += 1
            return state.lastWaitNumber
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let resumesNow = state.withLock { state in
                    guard !state.hasArrival, !Task.isCancelled else {
                        return true
                    }
                    state.arrivalWaiters[number] = waiter
                    return false
                }
                if resumesNow {
                    waiter.resume()
                }
            }
        } onCancel: {
            state.withLock { state in state.arrivalWaiters.removeValue(forKey: number) }?.resume()
        }
    }

    /// Waits until the test releases the gate. When the gate is released, the wait returns at once.
    func waitUntilReleased() async {
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let resumesNow = state.withLock { state in
                guard !state.isReleased else {
                    return true
                }
                state.releaseWaiters.append(waiter)
                return false
            }
            if resumesNow {
                waiter.resume()
            }
        }
    }

    /// Releases the gate: each held step goes on, and each later wait returns at once. A second release does nothing.
    func release() {
        let waiters = state.withLock { state in
            state.isReleased = true
            defer { state.releaseWaiters = [] }
            return state.releaseWaiters
        }
        for waiter in waiters {
            waiter.resume()
        }
    }
}

/// No step arrived at a gate of a test in the time limit of each wait for an event of the tests.
struct GateArrivalMissed: Error, CustomStringConvertible {
    /// The name of the gate.
    let gate: String

    /// Tells which gate missed its arrival.
    var description: String {
        "No step arrived at the gate \"\(gate)\" in \(FolderEventWait.timeLimit)"
    }
}

// MARK: - Watch step gate

/// Holds the steps of the file watches of a board at gates, after the test arms it (card ^r5v2k7m): each stop of the
/// watches waits at ``stop``, and each start of a watcher waits at ``start``, until the test releases the gate. Each
/// hold that waits for an earlier step records its arrival at ``queuedHold``. Thus a test fixes the order of a hold, a
/// release, and the steps of the watches.
final class WatchStepGate: BoardLoadObserver {
    /// The gate of each stop of the watches.
    let stop = AsyncGate(named: "the stop of the watches")

    /// The gate of each start of a watcher.
    let start = AsyncGate(named: "the start of a watcher")

    /// Records each hold that waits for an earlier step. No hold waits at it.
    let queuedHold = AsyncGate(named: "a hold that waits for an earlier step")

    /// `true` after ``arm(holding:)``: the steps before it, for example of the loads, do not wait.
    private let isArmed = Mutex(false)

    /// Makes the later steps of one kind wait at their gate. The steps of the other kind go on at once.
    ///
    /// - Parameter held: The gate that holds its steps: ``stop`` or ``start``.
    func arm(holding held: AsyncGate) {
        for gate in [stop, start] where gate !== held {
            gate.release()
        }
        isArmed.withLock { isArmed in isArmed = true }
    }

    /// Does nothing: the gate does not hold a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidStart(at root: URL) async {}

    /// Does nothing: the gate does not record a load.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardLoadDidFinish(at root: URL) {}

    /// Records a hold that waits for an earlier step, after the test armed the gate.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardHoldWillWait(at root: URL) {
        guard isArmed.withLock({ isArmed in isArmed }) else {
            return
        }
        queuedHold.recordArrival()
    }

    /// Holds a start of a watcher at ``start``, after the test armed the gate.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatcherWillStart(at root: URL) async {
        await wait(at: start)
    }

    /// Holds a stop of the watches at ``stop``, after the test armed the gate.
    ///
    /// - Parameter root: The root directory of the repo of the board.
    func boardWatchesWillStop(at root: URL) async {
        await wait(at: stop)
    }

    /// Records an arrival at a gate and waits until the test releases it, after the test armed this gate.
    ///
    /// - Parameter gate: The gate.
    private func wait(at gate: AsyncGate) async {
        guard isArmed.withLock({ isArmed in isArmed }) else {
            return
        }
        gate.recordArrival()
        await gate.waitUntilReleased()
    }
}

// MARK: - Call start gate

/// Holds each call of a view at its start, inside the serial gate, until the test releases ``start``. Thus a test can
/// close the view while its call runs.
final class CallStartGate: KanbanCallObserver {
    /// The gate of each call start. The release is permanent, so each later call goes on at once.
    let start = AsyncGate(named: "the start of a call")

    /// Records the arrival of a call at ``start``, and waits until the test releases it.
    func callDidStart() async {
        start.recordArrival()
        await start.waitUntilReleased()
    }

    /// Does nothing: the gate holds only the starts.
    func callDidFinish() {}
}

// MARK: - Held stream start

/// A start of a watcher that the fake events service holds, and the task that waits for it.
struct HeldStart: Sendable {
    /// The gate that blocks the start of the stream. The test releases it.
    let block: FolderWatchTestSupport.TestGate

    /// The task of the hold that started the watcher.
    let task: Task<HeldEngine, any Error>
}

/// The gates of one held stream start of ``HeldStartFolderEvents``.
struct HeldStreamStart: Sendable {
    /// The gate that blocks the start of the stream. Its ``FolderWatchTestSupport/TestGate/Entry`` has a second end:
    /// when the test lets go of the gate with no release, the block ends and records an issue that names the test.
    let block: FolderWatchTestSupport.TestGate

    /// The gate where the start of the stream records its arrival.
    let arrival: AsyncGate
}

/// A fake FSEvents service whose streams give no events, as ``QuietFolderEvents``. It records the end of each stream
/// at ``streamEnd``, and it holds the next stream start at a gate when the test asks for it (``holdNextStart()``). The
/// held start blocks the start queue of the folder watcher, the same as a start that waits for a slow fseventsd.
final class HeldStartFolderEvents: FolderEventService {
    /// The service that gives the streams.
    private let quiet = QuietFolderEvents()

    /// Records the end of each stream. A test waits for it so that the next watch needs a new stream: FolderWatch ends
    /// a stream with no watched folder later, and until then a watch of a folder of that stream starts no stream.
    let streamEnd = AsyncGate(named: "the end of a stream")

    /// The entry and the arrival gate of the next stream start, behind a lock, or `nil` when the next start does not
    /// wait.
    private let nextStart = Mutex<(entry: FolderWatchTestSupport.TestGate.Entry, arrival: AsyncGate)?>(nil)

    /// Makes the next stream start wait.
    ///
    /// - Returns: The gates of the held start. The test releases ``HeldStreamStart/block``.
    func holdNextStart() -> HeldStreamStart {
        let held = HeldStreamStart(
            block: FolderWatchTestSupport.TestGate(),
            arrival: AsyncGate(named: "the start of a stream")
        )
        nextStart.withLock { next in next = (held.block.entry, held.arrival) }
        return held
    }

    /// Makes each later start fail, the same as FSEvents that refuses a stream.
    func refuseLaterStarts() {
        quiet.refuseLaterStarts()
    }

    /// Gives the next event id of the quiet service.
    ///
    /// - Returns: The event id.
    func currentEventID() -> FSEventStreamEventId {
        quiet.currentEventID()
    }

    /// Starts a stream of the quiet service, after the gate of a held start when the test asked for one. The stream
    /// records its end at ``streamEnd``.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders of the stream.
    ///   - groupingLatency: The grouping latency of the stream.
    ///   - queue: The queue of the events.
    ///   - deliver: Gets each group of events.
    /// - Returns: The stream, or `nil` when the quiet service refuses it.
    func startStream(
        watching paths: [String],
        groupingLatency: Duration,
        on queue: DispatchQueue,
        delivering deliver: @escaping @Sendable ([FolderEvent]) -> Void
    ) -> (any FolderEventStream)? {
        if let held = nextStart.withLock({ next in next.take() }) {
            held.arrival.recordArrival()
            held.entry.blockUntilReleased()
        }
        let stream = quiet.startStream(watching: paths, groupingLatency: groupingLatency, on: queue, delivering: deliver)
        return stream.map { stream in EndRecordingStream(stream, recordingEndAt: streamEnd) }
    }

    /// Writes nothing: the streams give no event of a marker.
    ///
    /// - Parameters:
    ///   - path: The folder of the marker.
    ///   - access: The access that the marker keeps.
    func writeMarker(atFolder path: String, keeping access: FolderAccess) {
        quiet.writeMarker(atFolder: path, keeping: access)
    }
}

/// A stream of ``HeldStartFolderEvents``: a stream of the quiet service that records its end at a gate.
private final class EndRecordingStream: FolderEventStream {
    /// The stream of the quiet service.
    private let stream: any FolderEventStream

    /// The gate where the end is recorded.
    private let endGate: AsyncGate

    /// Makes the stream.
    ///
    /// - Parameters:
    ///   - stream: The stream of the quiet service.
    ///   - endGate: The gate where the end is recorded.
    init(_ stream: any FolderEventStream, recordingEndAt endGate: AsyncGate) {
        self.stream = stream
        self.endGate = endGate
    }

    /// Ends the stream of the quiet service, and records the end.
    func end() {
        stream.end()
        endGate.recordArrival()
    }
}
