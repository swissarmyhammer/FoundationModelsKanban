import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the watches of the scan places, of the folders that a path ref named, and of the boards that could not load,
/// when no session view uses them any more (card ^xgnsy06, divergence.md §55): the watch stops, the host keeps what it
/// knows, and the next use starts the watch again first and then checks the files before it uses what it knows.
///
/// Each host watches with a folder watcher of its own over ``QuietFolderEvents``: no event comes, so only the check at
/// the next use can find a change that came while no watcher ran.
@Suite("KanbanHost: the watches of the folders that no session uses stop", .watcherBudget)
struct PlaceUseTests {
    /// The number of rounds of open and close of a session in ``closedSessionsLeaveNoWatch()``.
    static let sessionRounds = 3

    @Test("Sessions that open, scan, and close or go away leave no watched folder and no task of the host")
    func closedSessionsLeaveNoWatch() async throws {
        let place = try ScanPlace.make()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = Self.makeHost(reading: ScanKeyReader(), watchingWith: watcher)
        for _ in 1...Self.sessionRounds {
            let session = try await Self.scanningSession(at: place.app, on: host)
            #expect(Self.isWatched(place.directory.url, by: watcher))
            await session.close()
            #expect(watcher.states.isEmpty, "\(watcher.states.keys)")
        }
        try await Self.dropScanningSession(at: place.app, on: host)
        try await Self.waitForEachTask(of: host, at: place.directory.url)
        #expect(watcher.states.isEmpty, "\(watcher.states.keys)")
        #expect(host.tasks.runningWork.isEmpty)
        await host.close()
    }

    @Test("A repo that a scan place got while no session used it is found at the next use, and no other key is read")
    func newRepoWhileUnwatchedIsFound() async throws {
        let place = try ScanPlace.make()
        let reader = ScanKeyReader()
        let host = Self.makeHost(reading: reader, watchingWith: FolderWatcher(events: QuietFolderEvents()))
        try await Self.scanningSession(at: place.app, on: host).close()
        let readsBefore = Self.keyReads(of: reader)
        let built = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: place.directory.url)
        let session = try await host.session(workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let newKey = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        #expect(try await CrossRepoReadTests.board("path", of: newKey, on: session) == built.path)
        #expect(Self.keyReads(of: reader) == readsBefore)
        #expect(reader.keyReadCount(ofRepoNamed: ScanCacheTests.newName) == 1)
        await host.close()
    }

    @Test("A git remote that changed while no session used its scan place is read again at the next use")
    func changedRemoteWhileUnwatchedIsReadAgain() async throws {
        let place = try ScanPlace.make()
        let reader = ScanKeyReader()
        let host = Self.makeHost(reading: reader, watchingWith: FolderWatcher(events: QuietFolderEvents()))
        try await Self.scanningSession(at: place.app, on: host).close()
        let libReads = reader.keyReadCount(ofRepoNamed: ScanCacheTests.libName)
        reader.setOrigin(ScanCacheTests.newOrigin, ofRepoNamed: ScanCacheTests.libName)
        _ = try ScanCacheTests.writeOrigin(ScanCacheTests.newOrigin, intoConfigOfRepoAt: place.lib)
        let session = try await host.session(workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let newKey = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        #expect(try await CrossRepoReadTests.board("path", of: newKey, on: session) == place.lib.path)
        #expect(reader.keyReadCount(ofRepoNamed: ScanCacheTests.libName) == libReads + 1)
        await host.close()
    }

    @Test("A scan place that two sessions with different roots use stays watched until the second one closes")
    func sharedPlaceStaysWatched() async throws {
        let place = try ScanPlace.make()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = Self.makeHost(reading: ScanKeyReader(), watchingWith: watcher)
        let app = try await Self.scanningSession(at: place.app, on: host)
        let lib = try await Self.scanningSession(at: place.lib, on: host)
        await app.close()
        #expect(Self.isWatched(place.directory.url, by: watcher))
        await lib.close()
        #expect(!Self.isWatched(place.directory.url, by: watcher))
        await host.close()
    }

    @Test("A git init in a folder that a path ref named, while no session used it, shows at the next use")
    func gitInitWhileUnwatchedShows() async throws {
        let place = try ScanPlace.make()
        let outside = try TemporaryDirectory()
        let folder = try GitSandbox.makeFolder(named: ScanCacheTests.newName, in: outside.url)
        let reader = ScanKeyReader()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = Self.makeHost(reading: reader, watchingWith: watcher)
        let first = try await host.session(workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let bareKey = try #require(try await CrossRepoReadTests.board("key", of: folder.path, on: first))
        await first.close()
        #expect(!Self.isWatched(outside.url, by: watcher))
        try await GitSandbox.initializeRepo(at: folder, withIdentity: false)
        let second = try await host.session(workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let key = try await CrossRepoReadTests.board("key", of: folder.path, on: second)
        #expect(key != bareKey)
        #expect(key == (try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)))
        await host.close()
    }

    @Test("A related board that could not load is forgotten when no session uses it, and the next use loads it again")
    func unloadableBoardIsForgotten() async throws {
        let breakage = UnreadableRelatedBoardTests.Breakage.noReadPermission
        let dependency = try await UnreadableRelatedBoardTests.makeDependency()
        let changed = try breakage.apply(toTask: dependency.target, inRepoAt: dependency.repos.lib)
        let recorder = UnreadableBoardRecorder()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = UnreadableRelatedBoardTests.makeHost(recordedBy: recorder, watchingWith: watcher)
        let first = try await host.session(workingDirectory: dependency.repos.app, actor: KanbanHostTests.firstActor)
        let broken = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: first)
        try UnreadableRelatedBoardTests.expectUnreadableWarning(in: broken, for: dependency.repos)
        await first.close()
        #expect(watcher.states.isEmpty, "\(watcher.states.keys)")
        try breakage.repair(changed)
        let second = try await host.session(workingDirectory: dependency.repos.app, actor: KanbanHostTests.firstActor)
        let repaired = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: second)
        #expect(try UnreadableRelatedBoardTests.hasNoWarning(repaired), "\(repaired)")
        #expect(recorder.loadCount(ofBoardAt: dependency.repos.lib) == 2)
        await host.close()
    }

    @Test("A view that a caller drops with no close ends its subscriptions")
    func droppedViewEndsSubscriptions() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let stream = try await Self.subscriptionOfDroppedView(at: directory.url, on: host)
        let ended = "the end of the subscription of the dropped view"
        _ = try await FolderEventWait.withinTimeLimit(waitingFor: ended, at: directory.url.path) {
            try await stream.reduce(into: 0) { count, _ in count += 1 }
        }
        await host.close()
    }

    @Test("The drop of a view after the close of the host starts no task of the host")
    func dropAfterCloseStartsNoTask() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        let box = ViewBox(
            try await host.session(workingDirectory: directory.url, actor: KanbanHostTests.firstActor))
        await host.close()
        let work = await host.workAfterDrop(of: box)
        #expect(box.viewIsGone)
        #expect(work.isEmpty, "\(work)")
    }

    // MARK: - Helpers

    /// Opens a session view, starts a subscription on it, and drops the view with no close: the view goes away when
    /// the function returns.
    ///
    /// - Parameters:
    ///   - folder: The working directory of the session.
    ///   - host: The host.
    /// - Returns: The stream of the subscription.
    /// - Throws: An error when the board cannot load, or the subscription cannot start.
    static func subscriptionOfDroppedView(
        at folder: URL,
        on host: KanbanHost
    ) async throws -> AsyncThrowingStream<String, Error> {
        let view = try await host.session(workingDirectory: folder, actor: KanbanHostTests.firstActor)
        let document = SubscriptionTests.subscription(SubscriptionTests.taskArguments)
        return try await SubscriptionTests.subscribe(document, on: view)
    }

    /// Makes a host whose git reads come from a key reader, with a folder watcher and the observers of the test.
    ///
    /// - Parameters:
    ///   - reader: Gives the key and the worktree top of each repo, and counts each read. The default is a new reader.
    ///   - watcher: The folder watcher of the host.
    ///   - loadObserver: Gets a call at each load and each step of the watches of a board, or `nil` for no calls.
    ///   - scanObserver: Gets a call at each scan and each step of the watches of the places, or `nil` for no calls.
    /// - Returns: The host.
    static func makeHost(
        reading reader: ScanKeyReader = ScanKeyReader(),
        watchingWith watcher: FolderWatcher,
        observingLoadsWith loadObserver: (any BoardLoadObserver)? = nil,
        observingScansWith scanObserver: (any BoardScanObserver)? = nil
    ) -> KanbanHost {
        HostFixture.makeHost(
            readingKeyWith: reader.keyReader,
            findingTopWith: reader.topReader,
            observingLoadsWith: loadObserver,
            observingScansWith: scanObserver,
            watchingWith: watcher
        )
    }

    /// Opens a session view, and makes one call that scans the places around its board: a ref to a key that no repo
    /// has. The host then watches the scan places.
    ///
    /// - Parameters:
    ///   - folder: The working directory of the session.
    ///   - host: The host.
    /// - Returns: The session view.
    /// - Throws: An error when the board cannot load, or the call fails.
    static func scanningSession(at folder: URL, on host: KanbanHost) async throws -> KanbanGraph {
        let session = try await host.session(workingDirectory: folder, actor: KanbanHostTests.firstActor)
        _ = try await KanbanGraphTests.execute(ScanCacheTests.missingQuery, on: session)
        return session
    }

    /// Opens a session view that scans the places around its board, and drops it with no close: the view goes away
    /// when the function returns.
    ///
    /// - Parameters:
    ///   - folder: The working directory of the session.
    ///   - host: The host.
    /// - Throws: An error when the board cannot load, or the call fails.
    static func dropScanningSession(at folder: URL, on host: KanbanHost) async throws {
        _ = try await scanningSession(at: folder, on: host)
    }

    /// Waits until no task of the host runs, at most the time limit of ``FolderEventWait``: the release of a dropped
    /// view runs in a task of the host. At the limit, the wait ends (``HostTasks/waitUntilEmpty()`` ends at the cancel
    /// of the limit), and the test records an issue that names the work of each task that still runs.
    ///
    /// - Parameters:
    ///   - host: The host.
    ///   - folder: The folder that the failure message at the time limit names.
    /// - Throws: ``FolderEventTimeout`` when a task of the host still runs at the time limit.
    static func waitForEachTask(of host: KanbanHost, at folder: URL) async throws {
        do {
            _ = try await FolderEventWait.withinTimeLimit(
                waitingFor: "the end of each task of the host",
                at: folder.path
            ) {
                await host.tasks.waitUntilEmpty()
            }
        } catch let timeout as FolderEventTimeout {
            Issue.record("Tasks of the host still run: \(host.tasks.runningWork)")
            throw timeout
        }
    }

    /// Tells whether a folder watcher watches a folder.
    ///
    /// - Parameters:
    ///   - folder: The folder.
    ///   - watcher: The folder watcher.
    /// - Returns: `true` when the watcher has a state for the folder.
    static func isWatched(_ folder: URL, by watcher: FolderWatcher) -> Bool {
        watcher.states[FolderWatcher.folderURL(ofEventPath: FolderWatcher.eventPath(of: folder))] != nil
    }

    /// Gives the number of the key reads of the repos of a ``ScanPlace``.
    ///
    /// - Parameter reader: The key reader of the host.
    /// - Returns: The number of the key reads of each repo, by its name.
    static func keyReads(of reader: ScanKeyReader) -> [String: Int] {
        Dictionary(
            uniqueKeysWithValues: [ScanCacheTests.appName, ScanCacheTests.libName, ScanCacheTests.brokenName].map {
                name in (name, reader.keyReadCount(ofRepoNamed: name))
            }
        )
    }
}

// MARK: - Dropped view

/// Holds the only reference of a test to a session view, so that the test chooses where the view goes away.
final class ViewBox: Sendable {
    /// The view, or `nil` after ``drop()``.
    private let view: Mutex<KanbanGraph?>

    /// The view, with no reference that keeps it alive.
    private weak let dropped: KanbanGraph?

    /// Makes a box that holds a view.
    ///
    /// - Parameter view: The view.
    init(_ view: KanbanGraph) {
        self.view = Mutex(view)
        dropped = view
    }

    /// `true` when the view went away.
    var viewIsGone: Bool {
        dropped == nil
    }

    /// Lets go of the view.
    func drop() {
        view.withLock { view in view = nil }
    }
}

extension KanbanHost {
    /// Drops the view of a box, and reads the tasks of the host in the same step of the host. A task that the drop
    /// starts needs the host to release the holds of the view, so it cannot end before the read.
    ///
    /// - Parameter box: The box of the view.
    /// - Returns: The work of each task that runs directly after the drop.
    func workAfterDrop(of box: ViewBox) -> [HostWork] {
        box.drop()
        return tasks.runningWork
    }
}
