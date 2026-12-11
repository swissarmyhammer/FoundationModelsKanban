import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests that a subscriber of the changes of a board folder never misses a change because of the start of the watch
/// (card ^rwsx52k, ^82cjrrr): a change that comes before the stream gives the events of the folder comes to the
/// subscriber with the compare of the proof of the folder. A change after the proof whose file event is lost comes with
/// the compare of lost events, when the stream tells of them.
///
/// Each test uses a service of its own that gives only the events that the test gives, so no event of the system
/// arrives, and the order of the events is the order of the test.
@Suite("Board folder changes: a change with no file event comes with a compare of the folder", .watcherBudget)
struct BoardFolderProofTests {
    /// Waits for the first change of a stream that is a change of one task.
    ///
    /// - Parameters:
    ///   - changes: The stream of changes.
    ///   - task: The ULID of the task.
    ///   - path: The file or the folder that the test changed, for the failure message at the time limit.
    /// - Returns: The change, or `nil` when the stream ended first.
    static func change(
        of task: ULID,
        in changes: AsyncStream<BoardFolderChange>,
        at path: URL
    ) async throws -> BoardFolderChange? {
        let id = task.ulidString
        return try await BoardFolderChangesTests.firstChange(
            of: changes, waitingFor: "a change of task \(id)", at: path
        ) { change in
            guard case .tasksChanged(let ids) = change.kind else {
                return false
            }
            return ids.contains { changed in changed.hasSuffix(id) }
        }
    }

    /// Reads the changes of a stream until a change of the sentinel task, with the time limit of ``FolderEventWait``.
    ///
    /// - Parameters:
    ///   - changes: The stream of changes.
    ///   - sentinel: The task whose change ends the read.
    ///   - path: The path of the sentinel, for the failure message at the time limit.
    /// - Returns: The changes before the change of the sentinel, in order.
    /// - Throws: When the stream ends before the change of the sentinel comes, because the changes before it are then
    ///   not all of the changes of the batches before the sentinel.
    static func changes(
        in changes: AsyncStream<BoardFolderChange>,
        before sentinel: ULID,
        at path: URL
    ) async throws -> [BoardFolderChange] {
        let seen = Mutex<[BoardFolderChange]>([])
        let id = sentinel.ulidString
        let sentinelChange = try await BoardFolderChangesTests.firstChange(
            of: changes, waitingFor: "a change of the sentinel task \(id)", at: path
        ) { change in
            if case .tasksChanged(let ids) = change.kind, ids.contains(where: { changed in changed.hasSuffix(id) }) {
                return true
            }
            seen.withLock { seen in seen.append(change) }
            return false
        }
        try #require(sentinelChange != nil, "The stream ended before the change of the sentinel task \(id)")
        return seen.withLock { seen in seen }
    }

    /// Gives the ids of the changed tasks of some changes.
    ///
    /// - Parameter changes: The changes.
    /// - Returns: The ids, sorted in each change, in the order of the changes.
    static func changedTasks(in changes: [BoardFolderChange]) -> [String] {
        changes.flatMap { change -> [String] in
            guard case .tasksChanged(let ids) = change.kind else {
                return []
            }
            return ids.sorted()
        }
    }

    @Test("A write with no file event before the proof of the folder comes to the subscriber with the proof")
    func lostEventComesWithProof() async throws {
        let directory = try TemporaryDirectory()
        var fixture = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let service = GivenFolderEvents()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: service))
        let changes = try await host.boardChanges(inFolder: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        // The write gives no file event: the stream does not give the events of the folder yet.
        try BoardWatcherTests.writeLaterTitle(to: fixture.task, mintingFrom: &fixture.ids, in: log)
        // The first event of the watched folder itself: the folder is live, and each receiver compares it.
        service.give(markerOf: directory.url)
        let change = try await Self.change(of: fixture.task, in: changes, at: directory.url)
        #expect(change != nil)
        #expect(change?.stamp == host.boardStamp(ofFolder: directory.url))
        await host.close()
    }

    @Test("A write after the proof whose file event is lost comes to the subscriber when the stream tells of lost events")
    func lostEventAfterProofComesWithLostEvents() async throws {
        let directory = try TemporaryDirectory()
        var fixture = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let service = GivenFolderEvents()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: service))
        let changes = try await host.boardChanges(inFolder: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        service.give(markerOf: directory.url)
        try BoardWatcherTests.writeLaterTitle(to: fixture.task, mintingFrom: &fixture.ids, in: log)
        // The event of the write is lost, and the stream tells it: a group with the flag of lost events.
        Self.giveLostEvents(at: directory.url, by: service)
        let change = try await Self.change(of: fixture.task, in: changes, at: directory.url)
        #expect(change != nil)
        #expect(change?.stamp == host.boardStamp(ofFolder: directory.url))
        await host.close()
    }

    @Test("A change between the load of a board and the proof of its folder is found, with no event of the change")
    func changeBeforeProofIsFound() async throws {
        let directory = try TemporaryDirectory()
        let task = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        let service = GivenFolderEvents()
        let recorder = BatchRecorder()
        let host = HostFixture.makeHost(observingBatchesWith: recorder, watchingWith: FolderWatcher(events: service))
        let graph = try await host.session(workingDirectory: directory.url, actor: nil)
        let log = EventLog(repositoryAt: directory.url)
        let folder = FolderWatcher.folderURL(ofEventPath: FolderWatcher.eventPath(of: log.directory))
        #expect(host.watchedFolders[folder] == .notWatched(nil))
        var ids = GitGraphFixture.secondEngineIDs
        // The batch of this first change comes after the compare of the load, so that compare cannot find the next
        // change.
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

    @Test("A live board folder stays live when the host starts to watch one more folder")
    func secondWatchKeepsFirstFolderLive() async throws {
        let first = try TemporaryDirectory()
        let second = try TemporaryDirectory()
        let service = GivenFolderEvents()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: service))
        // The test holds each stream, because the release of a stream stops its watch. Without `firstChanges`, the
        // first folder is not watched. A stop of the second watch can start a new stream, and the new stream of a stop
        // keeps no proof, so the test holds `secondChanges` too.
        let firstChanges = try await host.boardChanges(inFolder: first.url)
        service.give(markerOf: first.url)
        let folder = FolderWatcher.folderURL(ofEventPath: FolderWatcher.eventPath(of: first.url))
        try #require(host.watchedFolders[folder] == .live)
        // The second folder needs a new stream. The first folder keeps its proof, with no new event.
        let secondChanges = try await host.boardChanges(inFolder: second.url)
        #expect(host.watchedFolders[folder] == .live)
        withExtendedLifetime((firstChanges, secondChanges)) {}
        await host.close()
    }

    /// The flags of a group whose events FSEvents dropped: the receiver must compare each file under the path.
    static let lostEventFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagMustScanSubDirs
    )

    /// Gives the event that tells that the stream lost events at a path: FSEvents dropped events, so each receiver
    /// compares each file of its folder.
    ///
    /// - Parameters:
    ///   - path: The path whose events were lost.
    ///   - service: The service whose streams give the event.
    static func giveLostEvents(at path: URL, by service: GivenFolderEvents) {
        service.give([service.event(lostEventFlags, at: FolderWatcher.eventPath(of: path))])
    }

    // MARK: - The stamp of a change

    @Test("A write between the read of the stamp and the read of a file still gives a change with the stamp after it")
    func writeDuringReadGivesChangeWithLaterStamp() async throws {
        let directory = try TemporaryDirectory()
        var fixture = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let service = GivenFolderEvents()
        let hold = ReadHold()
        let host = HostFixture.makeHost(reportingWorkersTo: hold, watchingWith: FolderWatcher(events: service))
        let changes = try await host.boardChanges(inFolder: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        let file = log.fileURL(for: .task(fixture.task))
        service.give(markerOf: directory.url)
        // The hold is armed before the write, so that the first read of the file after the write is the held read,
        // also when a compare batch of the start reads it.
        hold.arm(at: .task(fixture.task))
        TestTeardown.atEnd { hold.gate.release() }
        // The first write. The reader of its batch reads the stamp, and then stops at the read of the file.
        try BoardWatcherTests.writeLaterTitle(to: fixture.task, mintingFrom: &fixture.ids, in: log)
        let afterFirst = try #require(host.boardStamp(ofFolder: directory.url))
        service.give(changeAt: file)
        await hold.gate.waitForArrival()
        // The second write comes after the read of the stamp and before the read of the file.
        let patch = try ReplayTests.titlePatch(setting: Self.secondTitle, of: .task(fixture.task))
        try KanbanGraphTests.append(patch, mintingFrom: &fixture.ids, to: log)
        hold.gate.release()
        let expected = try #require(host.boardStamp(ofFolder: directory.url))
        service.give(changeAt: file)
        // The gate: the held batch gives its changes only after its last read of the stamp entries. So the test writes
        // the sentinel only after that change came. Else a read of the entries of the held batch can come between the
        // create of the sentinel file and the write of its line, and the change then holds the stamp of that partial
        // write: a true state of the board, but none of the stamps that the test reads (card ^87c0hvr).
        let held = try #require(try await Self.change(of: fixture.task, in: changes, at: file))
        // A sentinel: a change of a different task, after each batch of the two writes.
        let sentinel = try KanbanGraphTests.writeTask(titled: Self.sentinelTitle, mintingFrom: &fixture.ids, to: log)
        let sentinelFile = log.fileURL(for: .task(sentinel))
        service.give(changeAt: sentinelFile)
        let before = try await Self.changes(in: changes, before: sentinel, at: sentinelFile)
        let stampsOfTask = ([held] + before).filter { change in
            Self.changedTasks(in: [change]).contains { id in id.hasSuffix(fixture.task.ulidString) }
        }.map(\.stamp)
        await host.close()
        // Each change of the task holds the stamp after the two writes: no write came during the last read of the
        // entries of the held batch. It is never the stamp of the board before the second write, whose content the
        // change already holds.
        #expect(stampsOfTask.allSatisfy { stamp in stamp == expected }, "\(stampsOfTask)")
        #expect(!stampsOfTask.contains(afterFirst), "\(stampsOfTask)")
    }

    @Test("A file that cannot be read during the read again keeps the change that the first read found")
    func unreadableFileDuringRepeatKeepsChange() async throws {
        let directory = try TemporaryDirectory()
        var fixture = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let service = GivenFolderEvents()
        let hold = ReadHold()
        let host = HostFixture.makeHost(reportingWorkersTo: hold, watchingWith: FolderWatcher(events: service))
        let changes = try await host.boardChanges(inFolder: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        service.give(markerOf: directory.url)
        hold.arm(at: .task(fixture.task))
        TestTeardown.atEnd { hold.gate.release() }
        try BoardWatcherTests.writeLaterTitle(to: fixture.task, mintingFrom: &fixture.ids, in: log)
        service.give(changeAt: log.fileURL(for: .task(fixture.task)))
        await hold.gate.waitForArrival()
        // During the held read, a new task file comes. The read again after the first read reads it, and that one
        // read fails: the seam of the loader throws, as for a file that cannot be read now.
        let locked = try KanbanGraphTests.writeTask(titled: Self.lockedTitle, mintingFrom: &fixture.ids, to: log)
        hold.failFirstRead(of: .task(locked))
        hold.gate.release()
        // The sentinel: the next event of the new file, after the batch of the first write. Its read does not fail.
        let lockedFile = log.fileURL(for: .task(locked))
        service.give(changeAt: lockedFile)
        let before = try await Self.changes(in: changes, before: locked, at: lockedFile)
        let boardStamp = host.boardStamp(ofFolder: directory.url)
        await host.close()
        let changedTasks = Self.changedTasks(in: before)
        let stampOfTask = before.last { change in
            Self.changedTasks(in: [change]).contains { id in id.hasSuffix(fixture.task.ulidString) }
        }?.stamp
        // The read again failed, so the stamp of the change is not a stamp of the board: a reader that keeps it reads
        // the board again.
        #expect(stampOfTask != nil)
        #expect(stampOfTask != boardStamp, "\(String(describing: stampOfTask))")
        #expect(hold.failedReadCount == 1)
        #expect(changedTasks.contains { id in id.hasSuffix(fixture.task.ulidString) }, "\(changedTasks)")
    }

    /// The title of the task whose file cannot be read for a time.
    static let lockedTitle = "Locked"

    /// The title of the second write.
    static let secondTitle = "The second title"

    /// The title of the sentinel task.
    static let sentinelTitle = "Sentinel"
}

/// Holds the read of one log file by a worker of the loader, one time, after the test arms it: a gate between the read
/// of the stamp of a batch and the read of its files.
final class ReadHold: LoaderWorkerObserver {
    /// The gate that the held read blocks at.
    let gate = TestGate()

    /// The node whose file read is held, or `nil` while the hold is not armed or after it held one read.
    private let armedRef = Mutex<LocalRef?>(nil)

    /// Arms the hold for the next read of the file of a node.
    ///
    /// - Parameter ref: The node.
    func arm(at ref: LocalRef) {
        armedRef.withLock { armed in armed = ref }
    }

    func workerDidStart() {}

    func workerDidFinish() {}

    /// The node whose next file read fails one time, or `nil`.
    private let failingRef = Mutex<LocalRef?>(nil)

    /// The number of reads that the hold made fail.
    private let failures = Mutex(0)

    /// The number of reads that the hold made fail.
    var failedReadCount: Int {
        failures.withLock { failures in failures }
    }

    /// Makes the next read of the file of a node fail one time, as a file that cannot be read now.
    ///
    /// - Parameter ref: The node.
    func failFirstRead(of ref: LocalRef) {
        failingRef.withLock { failing in failing = ref }
    }

    /// Holds the read when the hold is armed for the node, and disarms it. Fails the read one time when the test asked
    /// for a failure of the read of the node.
    ///
    /// - Parameter ref: The node whose file the worker reads.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` for the read that the test made fail.
    func workerWillRead(fileOf ref: LocalRef) throws(EventLogError) {
        let fails = failingRef.withLock { failing in
            defer { if failing == ref { failing = nil } }
            return failing == ref
        }
        if fails {
            failures.withLock { failures in failures += 1 }
            throw .fileSystem(path: "\(ref)", detail: "The test made this read fail.")
        }
        let isHeld = armedRef.withLock { armed in
            defer { if armed == ref { armed = nil } }
            return armed == ref
        }
        guard isHeld else {
            return
        }
        gate.recordArrival()
        gate.blockUntilReleased()
    }
}
