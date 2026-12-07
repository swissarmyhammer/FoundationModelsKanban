import Darwin
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the proof that the FSEvents stream gives the events of a folder: the markers, the states, and the compare
/// after the proof. Each test gives the events itself, and lets each pause between two markers end itself, so no test
/// waits for a time.
@Suite("Folder proof: a folder is live only after an event of the folder itself", .watcherBudget)
struct FolderProofTests {
    // MARK: - State

    @Test("A folder with no marker event stays not watched, and the event of its marker makes it live")
    func markerEventMakesFolderLive() async throws {
        let fixture = try ProofFixture()
        let watcher = try await fixture.watch(fixture.first.url)
        for _ in 0..<3 {
            try await fixture.waitForMarker(of: fixture.first.url)
            await fixture.pauses.end()
        }
        #expect(fixture.state(of: fixture.first.url) == .notWatched(nil))
        fixture.service.give(markerOf: fixture.first.url)
        #expect(fixture.state(of: fixture.first.url) == .live)
        #expect(await Self.finishedBatches(of: watcher) == [[fixture.first.url]])
    }

    @Test("The event of one folder does not prove a different folder of the same stream")
    func eventProvesOnlyItsFolder() async throws {
        let fixture = try ProofFixture()
        let first = try await fixture.watch(fixture.first.url)
        let second = try await fixture.watch(fixture.second.url)
        fixture.service.give(markerOf: fixture.first.url)
        #expect(fixture.state(of: fixture.first.url) == .live)
        #expect(fixture.state(of: fixture.second.url) == .notWatched(nil))
        await first.stop()
        #expect(await Self.finishedBatches(of: second).isEmpty)
    }

    @Test("A change of a file in the folder does not prove the folder")
    func fileEventProvesNothing() async throws {
        let fixture = try ProofFixture()
        let watcher = try await fixture.watch(fixture.first.url)
        fixture.service.give(changeAt: try FolderStreamsTests.writeMarker(in: fixture.first.url))
        #expect(fixture.state(of: fixture.first.url) == .notWatched(nil))
        await watcher.stop()
    }

    @Test("A new stream needs a new proof of each folder, and each proof gives one compare")
    func newStreamNeedsNewProof() async throws {
        let fixture = try ProofFixture()
        let first = try await fixture.watch(fixture.first.url)
        try await fixture.waitForMarker(of: fixture.first.url)
        fixture.service.give(markerOf: fixture.first.url)
        let second = try await fixture.watch(fixture.second.url)
        #expect(fixture.state(of: fixture.first.url) == .notWatched(nil))
        fixture.service.give(markerOf: fixture.first.url)
        #expect(fixture.state(of: fixture.first.url) == .live)
        await second.stop()
        #expect(await Self.finishedBatches(of: first) == [[fixture.first.url], [fixture.first.url]])
    }

    @Test("The states go to a reader at the start, after each change, and not after each marker")
    func readerGetsEachChangeOnce() async throws {
        let fixture = try ProofFixture()
        let path = fixture.key(of: fixture.first.url)
        var states = fixture.streams.stateChanges().makeAsyncIterator()
        #expect(await states.next() == [:])
        let watcher = try await fixture.watch(fixture.first.url)
        #expect(await states.next() == [path: .notWatched(nil)])
        for _ in 0..<3 {
            try await fixture.waitForMarker(of: fixture.first.url)
            await fixture.pauses.end()
        }
        fixture.service.give(markerOf: fixture.first.url)
        #expect(await states.next() == [path: .live])
        await watcher.stop()
        #expect(await states.next() == [:])
    }

    // MARK: - Marker

    @Test("A marker that the system refuses gives the reason and one compare, and the folder still gets its events")
    func refusedMarkerGivesReason() async throws {
        let failure = FolderMarkerFailure(code: EPERM)
        let fixture = try ProofFixture(service: GivenFolderEvents(refusingMarkersWith: failure))
        let watcher = try await fixture.watch(fixture.first.url)
        for _ in 0..<3 {
            try await fixture.waitForMarker(of: fixture.first.url)
            await fixture.pauses.end()
        }
        #expect(fixture.state(of: fixture.first.url) == .notWatched(failure))
        let file = try FolderStreamsTests.writeMarker(in: fixture.first.url)
        fixture.service.give(changeAt: file)
        let batches = await Self.finishedBatches(of: watcher)
        #expect(batches.count == 2)
        #expect(batches.first == [fixture.first.url])
        #expect(batches.last.map { batch in BoardWatcherTests.batch(batch, holds: file) } == true)
    }

    @Test("Only the timer writes a marker: two watchers of one folder that see each other's markers make no loop")
    func eventsCauseNoMarker() async throws {
        let service = GivenFolderEvents()
        let first = try ProofFixture(service: service)
        let second = FolderStreams(service: service, pausingWith: first.pauses.wait)
        let folder = first.first.url
        let watchers = [try await first.watch(folder), try await BoardWatcher(watching: folder, in: second)]
        try await first.waitForMarker(of: folder)
        try await first.waitForMarker(of: folder)
        for _ in 0..<3 {
            service.give(markerOf: folder)
        }
        #expect(first.state(of: folder) == .live)
        #expect(second.states == [first.key(of: folder): .live])
        // Each timer has one open pause. After it, the timer finds that the folder is live, and it writes no marker.
        await first.pauses.end()
        await first.pauses.end()
        for watcher in watchers {
            await watcher.stop()
        }
        #expect(first.markerCount == 2)
    }

    @Test("The event of a marker is no change, and the event of a new mode of the folder is a change")
    func markerIsNoChange() async throws {
        let fixture = try ProofFixture()
        let folder = fixture.first.url
        let watcher = try await fixture.watch(folder)
        try await fixture.waitForMarker(of: folder)
        fixture.service.give(markerOf: folder)
        fixture.service.give(markerOf: folder)
        try FileManager.default.setAttributes([.posixPermissions: 0o750], ofItemAtPath: folder.path)
        fixture.service.give(markerOf: folder)
        // The first batch is the compare of the proof, and the second batch is the new mode.
        #expect(await Self.finishedBatches(of: watcher).count == 2)
    }

    @Test("The pauses start at the grouping latency and double, so the cost goes to zero")
    func pausesDouble() {
        #expect(MarkerPause.pause(afterMarker: 0) == .milliseconds(50))
        #expect(MarkerPause.pause(afterMarker: 1) == .milliseconds(100))
        // After one hour, 17 markers are written. After one day, 21 markers are written.
        #expect(Self.lastPause(after: .seconds(3600)) == (17, .milliseconds(3_276_800)))
        #expect(Self.lastPause(after: .seconds(86400)) == (21, .milliseconds(52_428_800)))
    }

    @Test("The marker of the system changes only the status change time of the folder")
    func systemMarkerKeepsFolder() throws {
        let directory = try TemporaryDirectory()
        try FileManager.default.setAttributes([.posixPermissions: 0o710], ofItemAtPath: directory.url.path)
        let before = try #require(FileStamp(ofItemAt: directory.url))
        let access = try FolderAccess(ofFolderAt: directory.url.path)
        try SystemFolderEvents().writeMarker(atFolder: directory.url.path, keeping: access)
        let after = try #require(FileStamp(ofItemAt: directory.url))
        #expect(try FolderAccess(ofFolderAt: directory.url.path) == access)
        #expect(access.mode == 0o710)
        #expect(after.modified == before.modified)
        #expect(after.changed != before.changed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.url.path).isEmpty)
    }

    @Test("The marker of a folder that is not there gives the error number")
    func missingFolderGivesFailure() {
        #expect(throws: FolderMarkerFailure(code: ENOENT)) {
            try FolderAccess(ofFolderAt: "/no-such-folder-\(UUID().uuidString)")
        }
    }

    // MARK: - Board

    @Test("A change between the load of a board and the proof of its folder is found, with no event of the change")
    func changeBeforeProofIsFound() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let service = GivenFolderEvents()
        let recorder = BatchRecorder()
        let host = HostFixture.makeHost(observingBatchesWith: recorder, watchingWith: service)
        let graph = try await host.session(workingDirectory: directory.url, actor: nil)
        let log = EventLog(repositoryAt: directory.url)
        let folder = URL(filePath: FolderStreams.eventPath(of: log.directory), directoryHint: .isDirectory)
        #expect(host.watchedFolders[folder] == .notWatched(nil))
        var ids = GitGraphFixture.secondEngineIDs
        // The batch of this first change comes after the compare of the load, so that compare cannot find the next change.
        let first = log.fileURL(for: .task(try KanbanGraphTests.writeTask(titled: "First", mintingFrom: &ids, to: log)))
        service.give(changeAt: first)
        #expect(try await BoardWatcherTests.hasBatch(in: recorder.batches, holding: first))
        try BoardWatcherTests.writeLaterTitle(to: task, mintingFrom: &ids, in: log)
        service.give(markerOf: log.directory)
        #expect(host.watchedFolders[folder] == .live)
        #expect(try await BoardWatcherTests.hasBatch(in: recorder.batches, holding: log.fileURL(for: .task(task))))
        await graph.close()
        await host.close()
    }

    // MARK: - Helpers

    /// Stops a watcher, and gives each batch that it got.
    ///
    /// - Parameter watcher: The watcher.
    /// - Returns: The batches, in order.
    static func finishedBatches(of watcher: BoardWatcher) async -> [[URL]] {
        await watcher.stop()
        return await watcher.batches.reduce(into: []) { batches, batch in batches.append(batch) }
    }

    /// Gives the number of markers that a timer wrote in a time, and the pause that runs at the end of the time.
    ///
    /// - Parameter time: The time after the start of the timer.
    /// - Returns: The number of markers, and the pause.
    static func lastPause(after time: Duration) -> (Int, Duration) {
        var (marker, elapsed) = (0, Duration.zero)
        while elapsed + MarkerPause.pause(afterMarker: marker) <= time {
            elapsed += MarkerPause.pause(afterMarker: marker)
            marker += 1
        }
        return (marker + 1, MarkerPause.pause(afterMarker: marker))
    }
}

// MARK: - Fixture

/// Two folders, and the streams that watch them with given events and given pauses.
private final class ProofFixture {
    /// The first folder.
    let first: TemporaryDirectory

    /// The second folder.
    let second: TemporaryDirectory

    /// The service that gives the events of the test.
    let service: GivenFolderEvents

    /// The pauses between the markers.
    let pauses = GivenPauses()

    /// The streams.
    let streams: FolderStreams

    /// The number of markers that the test waited for.
    private var seenMarkers = 0

    /// Makes the folders and the streams.
    ///
    /// - Parameter service: The service that gives the events of the test.
    /// - Throws: An error when a folder cannot be made.
    init(service: GivenFolderEvents = GivenFolderEvents()) throws {
        (first, second) = (try TemporaryDirectory(), try TemporaryDirectory())
        self.service = service
        streams = FolderStreams(service: service, pausingWith: pauses.wait)
    }

    /// The number of markers that the streams wrote.
    var markerCount: Int {
        service.markerPaths.count
    }

    /// Starts a watcher on a folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The watcher.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when the stream cannot start.
    func watch(_ folder: URL) async throws -> BoardWatcher {
        try await BoardWatcher(watching: folder, in: streams)
    }

    /// Gives the key of a folder in the states.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The URL of its path as FSEvents gives it.
    func key(of folder: URL) -> URL {
        URL(filePath: FolderStreams.eventPath(of: folder), directoryHint: .isDirectory)
    }

    /// Gives the state of a folder.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: The state, or `nil` when no watcher watches the folder.
    func state(of folder: URL) -> FolderWatchState? {
        streams.states[key(of: folder)]
    }

    /// Waits until the streams wrote one more marker than the test waited for, and checks its folder.
    ///
    /// - Parameter folder: The folder of the marker.
    /// - Throws: `CancellationError` when the test is cancelled during the wait.
    func waitForMarker(of folder: URL) async throws {
        seenMarkers += 1
        let number = seenMarkers
        let service = service
        try await EventLogTests.waitUntil { service.markerPaths.count >= number }
        #expect(service.markerPaths[number - 1] == FolderStreams.eventPath(of: folder))
    }
}

/// Pauses that a test ends. Each call of ``end()`` ends one pause.
private final class GivenPauses: Sendable {
    /// The continuation that ends each pause that the streams started, in order.
    private let started: AsyncStream<AsyncStream<Void>.Continuation>

    /// The continuation of ``started``.
    private let continuation: AsyncStream<AsyncStream<Void>.Continuation>.Continuation

    /// Makes the pauses.
    init() {
        (started, continuation) = AsyncStream.makeStream()
    }

    /// Waits until the test ends the pause, or until the task of the wait is cancelled.
    ///
    /// - Parameter pause: The pause. The test ignores its length.
    /// - Throws: `CancellationError` when the task is cancelled.
    @Sendable func wait(_ pause: Duration) async throws {
        let (ended, end) = AsyncStream<Void>.makeStream()
        continuation.yield(end)
        for await _ in ended {}
        try Task.checkCancellation()
    }

    /// Waits until a pause runs, and ends it.
    func end() async {
        var iterator = started.makeAsyncIterator()
        await iterator.next()?.finish()
    }
}
