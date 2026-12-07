import CoreServices
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the FSEvents stream of the system: its folders, its start, and its release. No test waits for an event of
/// fseventsd, because such a test tests macOS under load. The other tests give their events with ``GivenFolderEvents``.
@Suite("System folder events: the folders, the start, and the release of the stream", .watcherBudget)
struct SystemFolderEventsTests {
    @Test("The stream watches the given folders, and starts at the event id of now")
    func streamHasFoldersAndStart() throws {
        let (first, second) = (try TemporaryDirectory(), try TemporaryDirectory())
        let paths = [first.url, second.url].map(FolderStreams.eventPath(of:))
        let stream = try #require(SystemFolderEvents.makeStream(watching: paths, routingTo: EventRouter()))
        defer { FSEventStreamRelease(stream) }
        #expect(FSEventStreamCopyPathsBeingWatched(stream) as? [String] == paths)
        // Before its first event, the latest id of a stream is the id that the stream starts at.
        #expect(FSEventStreamGetLatestEventId(stream) == SystemFolderEvents.sinceNow)
    }

    @Test("A started stream keeps its router, and the end of the stream releases it")
    func endReleasesRouter() async throws {
        let directory = try TemporaryDirectory()
        let queue = DispatchQueue(label: "SystemFolderEventsTests")
        weak var router: EventRouter?
        let stream = try {
            let made = EventRouter()
            router = made
            let paths = [FolderStreams.eventPath(of: directory.url)]
            return try #require(SystemFolderEvents().startStream(watching: paths, routingTo: made, on: queue))
        }()
        #expect(router != nil)
        stream.end()
        // FSEvents releases the context on a queue of its own, after the stop.
        try await EventLogTests.waitUntil { router == nil }
    }
}
