import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the orders of the uses, the releases, and the watch starts of the scan places, of the folders that a path ref
/// named, and of the boards that could not load (card ^xgnsy06, divergence.md §55). Each test holds one step at a gate,
/// and lets a second step come during it.
///
/// Each host watches with a folder watcher of its own, and no event comes. Thus only the check of a host can find a
/// change that came while no watcher ran.
@Suite("KanbanHost: the orders of the uses and the watch starts", .watcherBudget)
struct PlaceRaceTests {
    @Test(
        "A second view of a paused scan place waits for the check of the place that the first view started"
    )
    func secondViewWaitsForResume() async throws {
        let place = try ScanPlace.make()
        let events = HeldStartFolderEvents()
        let probe = PlaceStepProbe()
        let host = PlaceUseTests.makeHost(watchingWith: FolderWatcher(events: events), observingScansWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(place) {}
        }
        let board = try await Self.pauseScanPlace(of: place, on: host)
        let built = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: place.directory.url)
        let start = events.holdNextStart()
        defer { start.block.release() }
        let app = place.app
        let first = Task { try await host.session(workingDirectory: app, actor: KanbanHostTests.firstActor) }
        await start.arrival.waitForArrival()
        let second = Task { try await host.session(workingDirectory: app, actor: KanbanHostTests.secondActor) }
        await probe.queuedStep.waitForArrival()
        start.block.release()
        let view = try await HostTasksTests.requireValue(
            of: second, waitingFor: "the second session, until the held start went on")
        let newKey = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        #expect(try await CrossRepoReadTests.board("path", of: newKey, on: view) == built.path)
        _ = try await HostTasksTests.requireValue(
            of: first, waitingFor: "the first session, until the held start went on")
        await host.release(board.hold)
        try await HostTasksTests.requireClose(of: host, waitingFor: "the close of the host, after the second session")
    }

    @Test(
        "A watch of a scan place whose start ends after the last view let go of the place ends at once")
    func lateStartEndsAtOnce() async throws {
        let place = try ScanPlace.make()
        let events = HeldStartFolderEvents()
        let watcher = FolderWatcher(events: events)
        let host = PlaceUseTests.makeHost(watchingWith: watcher)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(place) {}
        }
        let start = try await Self.holdScanStart(of: place, on: host, holdingWith: events)
        defer { start.stream.block.release() }
        try await Self.requireRelease(of: start.user, on: host)
        start.stream.block.release()
        _ = try await HostTasksTests.requireValue(
            of: start.scan, waitingFor: "the scan, after the late start of the watch")
        #expect(!PlaceUseTests.isWatched(place.directory.url, by: watcher))
        await host.release(start.board)
        try await HostTasksTests.requireClose(of: host, waitingFor: "the close of the host, after the late start")
    }

    @Test(
        "A view that uses a scan place while the host ends a late watch of the place gets a running watch"
    )
    func useDuringEndOfLateWatchGetsWatch() async throws {
        let place = try ScanPlace.make()
        let events = HeldStartFolderEvents()
        let watcher = FolderWatcher(events: events)
        let probe = PlaceStepProbe()
        defer { probe.lateEnd.release() }
        let host = PlaceUseTests.makeHost(watchingWith: watcher, observingScansWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            probe.lateEnd.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(place) {}
        }
        let start = try await Self.holdScanStart(of: place, on: host, holdingWith: events)
        defer { start.stream.block.release() }
        try await Self.requireRelease(of: start.user, on: host)
        probe.holdLateEnds()
        start.stream.block.release()
        await probe.lateEnd.waitForArrival()
        let app = place.app
        let using = Task { try await host.engine(ofSessionBoardAt: app) }
        await probe.queuedStep.waitForArrival()
        probe.lateEnd.release()
        let used = try await HostTasksTests.requireValue(
            of: using, waitingFor: "the use of the scan place during the end of the late watch")
        _ = try await HostTasksTests.requireValue(
            of: start.scan, waitingFor: "the scan, until the late watch ended")
        #expect(PlaceUseTests.isWatched(place.directory.url, by: watcher))
        await host.release(used.hold)
        await host.release(start.board)
        try await HostTasksTests.requireClose(of: host, waitingFor: "the close of the host, after the use of the place")
    }

    @Test("A scan place whose watch cannot start at the next use is checked again at each later use")
    func failedStartKeepsPlacePaused() async throws {
        let place = try ScanPlace.make()
        let events = RefusingFolderEvents()
        let reader = ScanKeyReader()
        let host = PlaceUseTests.makeHost(reading: reader, watchingWith: FolderWatcher(events: events))
        try await PlaceUseTests.scanningSession(at: place.app, on: host).close()
        events.refuseStreams(watching: place.directory.url)
        try await host.session(workingDirectory: place.app, actor: KanbanHostTests.firstActor).close()
        reader.setOrigin(ScanCacheTests.newOrigin, ofRepoNamed: ScanCacheTests.libName)
        _ = try ScanCacheTests.writeOrigin(ScanCacheTests.newOrigin, intoConfigOfRepoAt: place.lib)
        let view = try await host.session(
            workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let newKey = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        #expect(try await CrossRepoReadTests.board("path", of: newKey, on: view) == place.lib.path)
        await host.close()
    }

    @Test(
        "A close of a view keeps the watch of a folder that a call of the view named during the close")
    func callDuringReleaseKeepsItsFolderWatch() async throws {
        let place = try ScanPlace.make()
        let outside = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let gate = WatchStepGate()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = PlaceUseTests.makeHost(watchingWith: watcher, observingLoadsWith: gate)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime((place, outside)) {}
        }
        let view = try await host.session(
            workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let libKey = try CrossRepoFixture.keyText(of: ScanCacheTests.libOrigin)
        #expect(try await CrossRepoReadTests.board("path", of: libKey, on: view) == place.lib.path)
        gate.arm(holding: gate.stop)
        defer { gate.stop.release() }
        // The close lets go of the related board first, and the stop of its watches holds the close there.
        let closing = Task { await view.close() }
        await gate.stop.waitForArrival()
        #expect(try await CrossRepoReadTests.board("path", of: folder.path, on: view) == folder.path)
        gate.stop.release()
        try await HostTasksTests.requireEnd(of: closing, waitingFor: "the close of the view, until the held stop ended")
        #expect(PlaceUseTests.isWatched(outside.url, by: watcher))
    }

    @Test("A folder watch whose start ends after its only user let go ends at once")
    func folderWatchWithNoUserEnds() async throws {
        let outside = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let hold = TestGate(named: "the key read of the folder")
        defer { hold.release() }
        let reader = ScanKeyReader(holdingKeyReadsOfRepoNamed: ScanCacheTests.newName, at: hold)
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = PlaceUseTests.makeHost(reading: reader, watchingWith: watcher)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            hold.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(outside) {}
        }
        let owner = ViewUseOwner()
        let naming = Task { try await host.board(ofFolderAt: folder, usedBy: owner) }
        await hold.waitForArrival()
        await host.releaseUses(of: owner)
        hold.release()
        _ = try await HostTasksTests.requireValue(
            of: naming, waitingFor: "the board of the folder, until the held key read ended")
        #expect(!PlaceUseTests.isWatched(outside.url, by: watcher))
    }

    @Test("A board whose load fails after its only user let go gets no watch")
    func unloadableWatchWithNoUserEnds() async throws {
        let dependency = try await UnreadableRelatedBoardTests.makeBrokenDependency(.noReadPermission)
        let probe = RecordingLoadProbe(holding: .load, recordingIn: EventOrder())
        defer { probe.held.release() }
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = HostFixture.makeGitHost(observingLoadsWith: probe, watchingWith: watcher)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            probe.held.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(dependency) {}
        }
        let owner = ViewUseOwner()
        let lib = dependency.repos.lib
        let loading = Task {
            try await host.relatedEngine(ofBoardAt: lib, knownKey: nil, usedBy: owner)
        }
        await probe.held.waitForArrival()
        await host.releaseUses(of: owner)
        probe.held.release()
        await #expect(throws: (any Error).self) {
            try await HostTasksTests.requireValue(
                of: loading, waitingFor: "the load of the related board, until the held load ended")
        }
        #expect(watcher.states.isEmpty, "\(watcher.states.keys)")
    }

    @Test(
        "A view that uses a board by its key keeps the watch of its folder after the view that named the path closed"
    )
    func keyUserKeepsFolderWatched() async throws {
        let named = try await NamedFolder.make()
        #expect(try await named.pathOfKey(on: named.keyUser) == named.folder.path)
        await named.pathUser.close()
        #expect(PlaceUseTests.isWatched(named.outside.url, by: named.watcher))
        await named.keyUser.close()
        #expect(!PlaceUseTests.isWatched(named.outside.url, by: named.watcher))
        await named.host.close()
    }

    @Test("A new session resolves the key of a folder that a path ref named and that no session uses")
    func keyResolvesThroughPausedRecord() async throws {
        let named = try await NamedFolder.make()
        await named.pathUser.close()
        await named.keyUser.close()
        let later = try await named.host.session(
            workingDirectory: named.place.app, actor: KanbanHostTests.firstActor)
        #expect(try await named.pathOfKey(on: later) == named.folder.path)
        #expect(PlaceUseTests.isWatched(named.outside.url, by: named.watcher))
        await named.host.close()
    }

    @Test("A release of a view keeps the watch of a second folder that a call named during the first stop")
    func callDuringStopKeepsSecondFolderWatched() async throws {
        let folders = [try OutsideRepo.make(), try OutsideRepo.make()]
        let probe = PlaceStepProbe()
        defer { probe.unusedStop.release() }
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = PlaceUseTests.makeHost(watchingWith: watcher, observingScansWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            probe.unusedStop.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(folders) {}
        }
        let released = ViewUseOwner()
        for named in folders {
            _ = try await host.board(ofFolderAt: named.repo, usedBy: released)
        }
        probe.holdFirstUnusedStop()
        let releasing = Task { await host.releaseUses(of: released) }
        await probe.unusedStop.waitForArrival()
        let stopped = probe.firstUnusedDirectory?.canonicalPath
        let second = try #require(folders.first { named in named.outside.url.canonicalPath != stopped })
        _ = try await host.board(ofFolderAt: second.repo, usedBy: ViewUseOwner())
        probe.unusedStop.release()
        try await HostTasksTests.requireEnd(of: releasing, waitingFor: "the release of the uses, until the stop ended")
        #expect(PlaceUseTests.isWatched(second.outside.url, by: watcher))
    }

    @Test("A release of a view keeps the mark of a second unloadable board that a call asked for during the first stop")
    func callDuringStopKeepsSecondUnloadableBoardWatched() async throws {
        let breakage = UnreadableRelatedBoardTests.Breakage.noReadPermission
        let dependencies = [
            try await UnreadableRelatedBoardTests.makeBrokenDependency(breakage),
            try await UnreadableRelatedBoardTests.makeBrokenDependency(breakage),
        ]
        let probe = PlaceStepProbe()
        defer { probe.unusedStop.release() }
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = HostFixture.makeHost(
            readingKeyWith: BoardKey.read(fromRepoAt:),
            findingTopWith: BoardKey.worktreeTop(of:),
            observingScansWith: probe,
            watchingWith: watcher
        )
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            probe.unusedStop.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(dependencies) {}
        }
        let released = ViewUseOwner()
        for dependency in dependencies {
            await #expect(throws: (any Error).self) {
                try await host.relatedEngine(ofBoardAt: dependency.repos.lib, knownKey: nil, usedBy: released)
            }
        }
        probe.holdFirstUnusedStop()
        let releasing = Task { await host.releaseUses(of: released) }
        await probe.unusedStop.waitForArrival()
        let stopped = probe.firstUnusedDirectory?.canonicalPath
        let boards = dependencies.map { dependency in EventLog(repositoryAt: dependency.repos.lib).directory }
        let index = try #require(boards.firstIndex { board in board.canonicalPath != stopped })
        await #expect(throws: (any Error).self) {
            try await host.relatedEngine(
                ofBoardAt: dependencies[index].repos.lib, knownKey: nil, usedBy: ViewUseOwner())
        }
        probe.unusedStop.release()
        try await HostTasksTests.requireEnd(of: releasing, waitingFor: "the release of the uses, until the stop ended")
        #expect(PlaceUseTests.isWatched(boards[index], by: watcher))
    }

    @Test("A second retire of an engine keeps the git init watch of the new engine of its folder")
    func secondRetireKeepsGitInitWatchOfNewEngine() async throws {
        let before = try TemporaryDirectory()
        let after = try TemporaryDirectory()
        let folder = try GitSandbox.makeFolder(named: ScanCacheTests.newName, in: before.url)
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = PlaceUseTests.makeHost(watchingWith: watcher)
        let first = try await host.engine(ofSessionBoardAt: folder)
        let moved = after.url.appending(path: ScanCacheTests.newName, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: folder, to: moved)
        // The identity of the folder gives the first engine, which is not at its root: the host retires it.
        let second = try await host.engine(ofSessionBoardAt: moved)
        await host.retire(first.engine)
        #expect(PlaceUseTests.isWatched(after.url, by: watcher))
        await host.release(second.hold)
        await host.release(first.hold)
        await host.close()
    }

    // MARK: - Helpers

    /// Opens a session that scans the places around the current repo, holds the current board, and closes the session.
    /// Thus no session view uses the scan place, and its watch stopped, but the board stays watched: a later session
    /// starts only the watch of the place.
    ///
    /// - Parameters:
    ///   - place: The scan place.
    ///   - host: The host.
    /// - Returns: The hold of the board. The caller releases it.
    /// - Throws: An error when the board cannot load, or the call fails.
    static func pauseScanPlace(of place: ScanPlace, on host: KanbanHost) async throws -> HeldEngine {
        let session = try await PlaceUseTests.scanningSession(at: place.app, on: host)
        let board = try await host.engine(ofBoardAt: place.app)
        await session.close()
        return board
    }

    /// Holds the current board, counts one session hold as a user of its scan place, and starts a scan whose start of
    /// the watch of the place waits at a gate.
    ///
    /// - Parameters:
    ///   - place: The scan place.
    ///   - host: The host.
    ///   - events: The events service of the folder watcher of the host.
    /// - Returns: The holds, the held start, and the task of the scan.
    /// - Throws: An error when the board cannot load.
    static func holdScanStart(
        of place: ScanPlace,
        on host: KanbanHost,
        holdingWith events: HeldStartFolderEvents
    ) async throws -> HeldScanStart {
        let board = try await host.engine(ofBoardAt: place.app)
        let user = try await host.engine(ofSessionBoardAt: place.app)
        let stream = events.holdNextStart()
        let app = place.app
        let scan = Task { try await host.currentScanIndex(around: app) }
        await stream.arrival.waitForArrival()
        return HeldScanStart(board: board.hold, user: user.hold, stream: stream, scan: scan)
    }

    /// Releases a hold of a host while the start of a watch is held, and requires that the release ends before the time
    /// limit of ``HostTasksTests/ends(_:)``. Thus a release that waits for the held start fails the test, and does not
    /// hang it.
    ///
    /// - Parameters:
    ///   - hold: The hold.
    ///   - host: The host of the hold.
    /// - Throws: An error when the release did not end before the limit.
    static func requireRelease(of hold: EngineHold, on host: KanbanHost) async throws {
        try await HostTasksTests.requireEnd(
            of: Task { await host.release(hold) }, waitingFor: "the release of a hold, while a start is held")
    }
}

/// A scan whose start of the watch of its scan place waits at a gate.
struct HeldScanStart {
    /// The hold of the current board that counts in no scan place. It keeps the board watched.
    let board: EngineHold

    /// The hold that counts as a user of the scan place.
    let user: EngineHold

    /// The gates of the held start.
    let stream: HeldStreamStart

    /// The task of the scan.
    let scan: Task<BoardIndex, any Error>
}

/// A repo in a temporary directory of its own, outside each scan place. The watch of a path ref to the repo is on that
/// directory.
struct OutsideRepo {
    /// The temporary directory that holds ``repo``.
    let outside: TemporaryDirectory

    /// The repo.
    let repo: URL

    /// Makes the directory and the repo.
    ///
    /// - Returns: The repo.
    /// - Throws: An error when a folder cannot be made.
    static func make() throws -> OutsideRepo {
        let outside = try TemporaryDirectory()
        let repo = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        return OutsideRepo(outside: outside, repo: repo)
    }
}

/// A host with two session views of one repo, after the first view named a repo outside the scan places by its path.
struct NamedFolder {
    /// The scan place of the sessions.
    let place: ScanPlace

    /// The folder outside the scan place that holds ``folder``.
    let outside: TemporaryDirectory

    /// The repo that the first view named by its path.
    let folder: URL

    /// The folder watcher of the host.
    let watcher: FolderWatcher

    /// The host.
    let host: KanbanHost

    /// The view that named the path.
    let pathUser: KanbanGraph

    /// A second view, which names the folder only by the key of its board.
    let keyUser: KanbanGraph

    /// Makes the folders, the host, and the views, and names the path on the first view.
    ///
    /// - Returns: The fixture.
    /// - Throws: An error when a folder cannot be made, a board cannot load, or the call fails.
    static func make() async throws -> NamedFolder {
        let place = try ScanPlace.make()
        let outside = try TemporaryDirectory()
        let folder = try ScanPlace.makeRepoFolder(named: ScanCacheTests.newName, in: outside.url)
        let watcher = FolderWatcher(events: QuietFolderEvents())
        let host = PlaceUseTests.makeHost(watchingWith: watcher)
        let pathUser = try await host.session(
            workingDirectory: place.app, actor: KanbanHostTests.firstActor)
        let keyUser = try await host.session(
            workingDirectory: place.app, actor: KanbanHostTests.secondActor)
        #expect(
            try await CrossRepoReadTests.board("path", of: folder.path, on: pathUser) == folder.path)
        return NamedFolder(
            place: place,
            outside: outside,
            folder: folder,
            watcher: watcher,
            host: host,
            pathUser: pathUser,
            keyUser: keyUser
        )
    }

    /// Reads the path of the board that the key of ``folder`` names.
    ///
    /// - Parameter view: The view that reads.
    /// - Returns: The path, or `nil` when the key names no board.
    /// - Throws: An error when the call fails.
    func pathOfKey(on view: KanbanGraph) async throws -> String? {
        let key = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        return try await CrossRepoReadTests.board("path", of: key, on: view)
    }
}

// MARK: - Probes

/// Records each step of the watches of the scan places that waits for an earlier step, and holds each end of a late
/// watch of a scan place, or the first stop of a watch with no user, when the test asks for it. It records nothing of
/// the scans.
final class PlaceStepProbe: BoardScanObserver {
    /// Records each step that waits for an earlier step. No step waits at it.
    let queuedStep = TestGate(named: "a step of a scan place that waits for an earlier step")

    /// The gate of each end of a late watch, after ``holdLateEnds()``.
    let lateEnd = TestGate(named: "the end of a late watch of a scan place")

    /// `true` after ``holdLateEnds()``.
    private let holdsLateEnds = Mutex(false)

    /// The gate of the first stop of a watch with no user, after ``holdFirstUnusedStop()``.
    let unusedStop = TestGate(named: "the first stop of a watch with no user")

    /// The state of the held stop of a watch with no user.
    private struct UnusedStop {
        /// `true` after ``PlaceStepProbe/holdFirstUnusedStop()``.
        var isArmed = false

        /// The watched directory of the held stop, or `nil` before it.
        var directory: URL?
    }

    /// The held stop, behind a lock.
    private let unused = Mutex(UnusedStop())

    /// The watched directory of the stop that waits at ``unusedStop``, or `nil` before it.
    var firstUnusedDirectory: URL? {
        unused.withLock { unused in unused.directory }
    }

    /// Makes the next stop of a watch with no user wait at ``unusedStop``. Each stop after it goes on at once.
    func holdFirstUnusedStop() {
        unused.withLock { unused in unused.isArmed = true }
    }

    /// Holds the first stop of a watch with no user at ``unusedStop``, after ``holdFirstUnusedStop()``.
    ///
    /// - Parameter directory: The watched directory of the watch.
    func unusedWatchWillStop(watching directory: URL) async {
        let isHeld = unused.withLock { unused in
            guard unused.isArmed, unused.directory == nil else {
                return false
            }
            unused.directory = directory
            return true
        }
        guard isHeld else {
            return
        }
        unusedStop.recordArrival()
        // A cancel of the task of the release ends the hold.
        try? await unusedStop.waitUntilReleased()
    }

    /// Makes each later end of a late watch wait at ``lateEnd``.
    func holdLateEnds() {
        holdsLateEnds.withLock { holds in holds = true }
    }

    /// Records a step that waits for an earlier step.
    ///
    /// - Parameter paths: The places of the step.
    func placeStepWillWait(inPlaces paths: [String]) {
        queuedStep.recordArrival()
    }

    /// Holds the end of a late watch at ``lateEnd``, after ``holdLateEnds()``.
    ///
    /// - Parameter path: The place of the watch.
    func latePlaceWatchWillEnd(atPlace path: String) async {
        guard holdsLateEnds.withLock({ holds in holds }) else {
            return
        }
        lateEnd.recordArrival()
        // A cancel of the task of the step ends the hold.
        try? await lateEnd.waitUntilReleased()
    }

    /// Does nothing: the probe records no scan.
    ///
    /// - Parameter places: The places of the scan.
    func scanDidStart(inPlaces places: [URL]) {}

    /// Does nothing: the probe records no scan.
    ///
    /// - Parameter places: The places of the scan.
    func scanWaitDidStart(inPlaces places: [URL]) {}

    /// Does nothing: the probe records no change.
    ///
    /// - Parameter change: The change.
    func scanPlaceDidChange(_ change: ScanChange) {}

    /// Does nothing: the probe records no change.
    ///
    /// - Parameter change: The change.
    func pathRefDidChange(_ change: ScanChange) {}

    /// Does nothing: the probe records no change.
    ///
    /// - Parameter change: The change.
    func bareBoardDidChange(_ change: ScanChange) {}
}

/// A fake FSEvents service whose streams give no events, as ``QuietFolderEvents``, and which refuses each stream that
/// watches one folder, after the test asks for it.
final class RefusingFolderEvents: FolderEventService {
    /// The service that gives the streams.
    private let quiet = QuietFolderEvents()

    /// The event path of the folder whose streams the service refuses, or `nil` while it refuses none.
    private let refused = Mutex<String?>(nil)

    /// Makes each later start of a stream that watches a folder fail.
    ///
    /// - Parameter folder: The folder.
    func refuseStreams(watching folder: URL) {
        let path = Self.comparable(FolderWatcher.eventPath(of: folder))
        refused.withLock { refused in refused = path }
    }

    /// Gives the next event id of the quiet service.
    ///
    /// - Returns: The event id.
    func currentEventID() -> FSEventStreamEventId {
        quiet.currentEventID()
    }

    /// Starts a stream of the quiet service, unless the stream watches the refused folder.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders of the stream.
    ///   - start: Where the stream starts in the events: now, or after an event id.
    ///   - groupingLatency: The grouping latency of the stream.
    ///   - queue: The queue of the events.
    ///   - deliver: Gets each group of events.
    /// - Returns: The stream, or `nil` for a stream of the refused folder.
    func startStream(
        watching paths: [String],
        from start: FolderStreamStart,
        groupingLatency: Duration,
        on queue: DispatchQueue,
        delivering deliver: @escaping @Sendable ([FolderEvent]) -> Void
    ) -> (any FolderEventStream)? {
        let refusedPath = refused.withLock { refused in refused }
        guard !paths.contains(where: { path in Self.comparable(path) == refusedPath }) else {
            return nil
        }
        return quiet.startStream(
            watching: paths, from: start, groupingLatency: groupingLatency, on: queue, delivering: deliver
        )
    }

    /// Writes nothing: the streams give no event of a marker.
    ///
    /// - Parameters:
    ///   - path: The folder of the marker.
    ///   - access: The access that the marker keeps.
    func writeMarker(atFolder path: String, keeping access: FolderAccess) {
        quiet.writeMarker(atFolder: path, keeping: access)
    }

    /// Gives a path with no slash at its end, so that two spellings of one folder are equal.
    ///
    /// - Parameter path: The path.
    /// - Returns: The path with no slash at its end.
    private static func comparable(_ path: String) -> String {
        URL(filePath: path).path(percentEncoded: false).trimmingCharacters(
            in: CharacterSet(charactersIn: "/"))
    }
}
