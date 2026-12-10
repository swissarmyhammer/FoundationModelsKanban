import FolderWatch
import FolderWatchTestSupport
import Foundation

/// The fake FSEvents service of one test, its folder watcher, and the start of each stream of the service.
///
/// ``GivenFolderEvents`` gives an event only to the streams that run when the test gives it, and a new stream gives no
/// earlier event. A test that gives an event before the stream of its folder starts thus loses the event. A test with
/// this service waits for the start of the stream of its folder (``waitForStream(watching:)``), and then gives the
/// event. The service is the test's own, so no host of a different test starts or stops its streams.
final class OwnFolderEvents: Sendable {
    /// The fake service. The test gives its events here.
    let service = GivenFolderEvents()

    /// The folder watcher over ``service``. The host or the engine of the test watches with it.
    let watcher: FolderWatcher

    /// The paths of the folders of each stream that started, in order, as FSEvents gives them.
    private let starts: AsyncStream<[String]>

    /// Makes the service, and records the paths of each stream that starts.
    init() {
        let (starts, continuation) = AsyncStream<[String]>.makeStream()
        self.starts = starts
        service.onStarted { paths in
            continuation.yield(paths)
        }
        watcher = FolderWatcher(events: service)
    }

    /// Waits for the start of a stream that watches a folder. A start before the call counts too. The wait has the
    /// time limit of ``FolderEventWait``. Call it from one task at a time: each call reads the starts after the start
    /// that the last call found.
    ///
    /// - Parameter folder: The folder.
    /// - Returns: `true` when a stream that watches the folder started.
    /// - Throws: ``FolderEventTimeout`` when no such stream starts before the time limit.
    func waitForStream(watching folder: URL) async throws -> Bool {
        let path = FolderWatcher.eventPath(of: folder)
        let starts = starts
        return try await FolderEventWait.withinTimeLimit(
            waitingFor: "the start of a stream that watches the folder", at: folder.path
        ) {
            await starts.contains { paths in paths.contains(path) }
        }
    }
}
