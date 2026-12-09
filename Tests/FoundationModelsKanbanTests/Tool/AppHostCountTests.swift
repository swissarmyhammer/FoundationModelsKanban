import FolderWatch
import FolderWatchTestSupport
import Foundation
import Logging
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// The tests that make a host of an app: a host of ``KanbanHost/init(watchingWith:)``.
///
/// ``KanbanHost/liveAppHostCount`` is a count of the whole process. Thus each test that makes a host of an app is in
/// this suite, and the suite runs its tests one at a time (`.serialized`): no other test of this suite changes the
/// count during a test. Each other test makes its host with no `warningTo:` logger (`HostFixture.makeHost`, or
/// ``KanbanHost/testProcess``), and such a host is not in the count.
///
/// **Rule: a test that makes a host of an app goes into this suite**, and it releases the host before it ends. A host
/// that has had a session can stay alive for a moment after the test while a job of the host holds it. Thus each
/// test that reads the count first waits until no host of an app is alive (``waitForNoAppHost()``).
@Suite("App hosts: the tests that make a host of an app run one at a time", .serialized)
struct AppHostCountTests {
    /// The text of the warning that names the fix.
    static let fixText = "give the one host of the process to each package"

    /// The line of README example 1 that makes the one folder watcher of the process.
    static let readmeWatcherLine = "let folderWatcher = FolderWatcher()"

    /// The line of README example 1 that makes the one host of the process.
    static let readmeHostLine = "let host = KanbanHost(watchingWith: folderWatcher)"

    /// The line of README example 1 that gets a session from the host.
    static let readmeSessionLine = "let graph = try await host.session("

    /// A query that reads the ids of the tasks of the board.
    static let taskIDsQuery = "{ board { tasks { items { id } } } }"

    /// The response to ``taskIDsQuery`` on a folder with no board.
    static let noTasksResponse = #"{"data":{"board":{"tasks":{"items":[]}}}}"#

    /// Waits until no host of an app is alive in the process.
    ///
    /// The wait reads the count again at each change of the count (``KanbanHost/onAppHostCountChange(_:)``), with no
    /// poll. Its time limit is ``FolderEventWait/timeLimit``: only a host that a test keeps reaches it. When a host of
    /// an app is still alive at the limit, the wait records an issue that names the rule of this suite.
    static func waitForNoAppHost() async {
        let (changes, signal) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let token = KanbanHost.onAppHostCountChange { signal.yield() }
        defer {
            KanbanHost.removeAppHostCountAction(token)
            signal.finish()
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                var iterator = changes.makeAsyncIterator()
                // The action is in place before the first read, so a change after the read wakes the wait.
                while KanbanHost.liveAppHostCount > 0, await iterator.next() != nil {}
            }
            group.addTask {
                try? await Task.sleep(for: FolderEventWait.timeLimit)
            }
            await group.next()
            group.cancelAll()
        }
        #expect(
            KanbanHost.liveAppHostCount == 0,
            """
            \(KanbanHost.liveAppHostCount) hosts of an app are still alive at the time limit. Rule: a test that makes \
            a host of an app is in AppHostCountTests, and it releases the host.
            """
        )
    }

    /// Records the level and the message of each log record.
    final class RecordedLog: Sendable {
        /// The records, in order, behind a lock.
        private let records = Mutex<[(level: Logger.Level, message: String)]>([])

        /// The messages, in order.
        var messages: [String] {
            records.withLock { records in records.map(\.message) }
        }

        /// The levels, in order.
        var levels: [Logger.Level] {
            records.withLock { records in records.map(\.level) }
        }

        /// Records a message.
        ///
        /// - Parameters:
        ///   - message: The message.
        ///   - level: The level of the record.
        func record(_ message: String, level: Logger.Level) {
            records.withLock { $0.append((level, message)) }
        }

        /// A logger whose records go to this log.
        var logger: Logger {
            Logger(label: "FoundationModelsKanbanTests") { _ in RecordingHandler(log: self) }
        }
    }

    /// A log handler that gives each record to a ``RecordedLog``.
    struct RecordingHandler: LogHandler {
        /// The log of the records.
        let log: RecordedLog

        var metadata: Logger.Metadata = [:]

        var logLevel: Logger.Level = .trace

        subscript(metadataKey key: String) -> Logger.Metadata.Value? {
            get { metadata[key] }
            set { metadata[key] = newValue }
        }

        func log(event: LogEvent) {
            log.record(event.message.description, level: event.level)
        }
    }

    /// Makes a host of an app whose warning goes to a log.
    ///
    /// - Parameter log: The log of the warning.
    /// - Returns: The host.
    static func makeAppHost(loggingTo log: RecordedLog) -> KanbanHost {
        KanbanHost(
            configuration: HostConfiguration(),
            watchingWith: FolderWatcher(events: QuietFolderEvents()),
            warningTo: log.logger
        )
    }

    @Test("README example 1: the host package makes the watcher and the host, and a session of the host reads")
    func readmeExampleOneRuns() async throws {
        await Self.waitForNoAppHost()
        let directory = try TemporaryDirectory()
        do {
            // The code of README example 1, with a fake events service in place of the FSEvents service of the system.
            let folderWatcher = FolderWatcher(events: QuietFolderEvents())
            let host = KanbanHost(watchingWith: folderWatcher)
            let graph = try await host.session(workingDirectory: directory.url, actor: nil)
            let response = try await graph.execute(query: Self.taskIDsQuery, variables: [:], operationName: nil)
            await graph.close()
            await host.close()
            #expect(response == Self.noTasksResponse)
        }
        for line in [Self.readmeWatcherLine, Self.readmeHostLine, Self.readmeSessionLine] {
            try ReadmeExamplesTests.expectReadmeContains(line)
        }
    }

    @Test("A host that the host package makes watches with the folder watcher that the host package gives")
    func hostPackageHostWatchesWithGivenWatcher() async {
        await Self.waitForNoAppHost()
        let watcher = FolderWatcher(events: QuietFolderEvents())
        #expect(KanbanHost(watchingWith: watcher).folderWatcher === watcher)
    }

    @Test("A host of an app adds 1 to the count of the live hosts of apps, and its release removes 1")
    func appHostIsCounted() async {
        await Self.waitForNoAppHost()
        do {
            let host = Self.makeAppHost(loggingTo: RecordedLog())
            #expect(KanbanHost.liveAppHostCount == 1)
            withExtendedLifetime(host) {}
        }
        #expect(KanbanHost.liveAppHostCount == 0)
    }

    @Test("A host that a test makes with no warningTo: logger is not in the count of the live hosts of apps")
    func testHostIsNotCounted() async {
        await Self.waitForNoAppHost()
        let host = HostFixture.makeHost(watchingWith: FolderWatcher(events: QuietFolderEvents()))
        #expect(KanbanHost.liveAppHostCount == 0)
        withExtendedLifetime(host) {}
    }

    @Test("A second live host of an app logs one warning that names the fix; the first host logs nothing")
    func secondAppHostWarns() async {
        await Self.waitForNoAppHost()
        let (firstLog, secondLog) = (RecordedLog(), RecordedLog())
        let first = Self.makeAppHost(loggingTo: firstLog)
        let second = Self.makeAppHost(loggingTo: secondLog)
        #expect(firstLog.messages.isEmpty)
        #expect(secondLog.levels == [.warning])
        #expect(secondLog.messages.first?.contains(Self.fixText) == true, "\(secondLog.messages)")
        withExtendedLifetime((first, second)) {}
    }

    @Test("A host of an app made after the release of the first host logs nothing")
    func hostAfterReleaseDoesNotWarn() async {
        await Self.waitForNoAppHost()
        do {
            let first = Self.makeAppHost(loggingTo: RecordedLog())
            withExtendedLifetime(first) {}
        }
        let log = RecordedLog()
        let second = Self.makeAppHost(loggingTo: log)
        #expect(log.messages.isEmpty)
        withExtendedLifetime(second) {}
    }
}
