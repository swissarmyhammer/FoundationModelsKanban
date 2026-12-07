import CoreServices
import Foundation
import Synchronization

@testable import FoundationModelsKanban

/// A fake FSEvents service whose streams give the events that a test gives, and no other event.
///
/// A test that waits for an event of fseventsd tests macOS under load: on a busy machine, the event comes late or does
/// not come. Thus each host of the tests uses this service (``HostFixture``, ``KanbanGraphTests``), and a wait of
/// ``FolderEventWait`` gives the event of the path that the test changed. The router, the watcher, and the engine are
/// the real ones. `SystemFolderEventsTests` checks the stream of the system.
///
/// All the hosts share one service. Each test changes its own temporary folder, and the router gives an event only to
/// the watchers of the folder of the event, so a test gets no event of a different test.
final class GivenFolderEvents: FolderEventService {
    /// The service of each host of the test run.
    static let shared = GivenFolderEvents()

    /// The last event id and the streams that run.
    private struct State {
        /// The last event id that the service gave.
        var lastEventID: FSEventStreamEventId = 0

        /// The router of each stream that runs, by the identity of the stream.
        var routers: [ObjectIdentifier: EventRouter] = [:]

        /// The path of each marker, in order.
        var markerPaths: [String] = []
    }

    /// The failure of each marker, or `nil` when a marker can be written.
    private let markerFailure: FolderMarkerFailure?

    /// Makes a service.
    ///
    /// - Parameter markerFailure: The failure of each marker. The default writes each marker.
    init(refusingMarkersWith markerFailure: FolderMarkerFailure? = nil) {
        self.markerFailure = markerFailure
    }

    /// The path of each marker that the streams wrote, also a marker that the service refused, in order. The shared
    /// service records none.
    var markerPaths: [String] {
        state.withLock { state in state.markerPaths }
    }

    /// The state, behind a lock.
    private let state = Mutex(State())

    /// Gives the id of the last event. The next event has a larger id.
    ///
    /// - Returns: The id.
    func currentEventID() -> FSEventStreamEventId {
        state.withLock { state in state.lastEventID }
    }

    /// Starts a stream that gives the later events of ``give(changeAt:)`` to a router.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders. The router selects the events by folder, so the fake ignores them.
    ///   - router: The router that gets each event.
    ///   - queue: The queue of the events. The fake gives each event on the thread of the test, and ignores it.
    /// - Returns: The stream.
    func startStream(
        watching paths: [String],
        routingTo router: EventRouter,
        on queue: DispatchQueue
    ) -> (any FolderEventStream)? {
        let stream = GivenStream(of: self)
        state.withLock { state in state.routers[ObjectIdentifier(stream)] = router }
        return stream
    }

    /// Gives one event of a changed path to each stream, in one group.
    ///
    /// The event of a folder tells the receiver to compare each file of the folder, so it stands for each change in the
    /// folder. The event of a file, or of a removed path, stands for that path only.
    ///
    /// - Parameter changed: The file or folder that the test changed.
    func give(changeAt changed: URL) {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: changed.path, isDirectory: &isDirectory)
        let flag = exists && isDirectory.boolValue ? kFSEventStreamEventFlagMustScanSubDirs : kFSEventStreamEventFlagNone
        give(flag, at: Self.eventPath(of: changed))
    }

    /// Records the marker, and gives no event. The test gives the event with ``give(markerOf:)``, so a folder of a test
    /// is not live until the test makes it live.
    ///
    /// - Parameters:
    ///   - path: The path of the folder.
    ///   - access: The access of the folder. The fake writes nothing.
    /// - Throws: The failure that the test gave to the service.
    func writeMarker(atFolder path: String, keeping access: FolderAccess) throws(FolderMarkerFailure) {
        if self !== Self.shared {
            state.withLock { state in state.markerPaths.append(path) }
        }
        if let markerFailure {
            throw markerFailure
        }
    }

    /// Gives the event of the marker of a folder to each stream.
    ///
    /// - Parameter folder: The folder.
    func give(markerOf folder: URL) {
        give(kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemIsDir, at: Self.eventPath(of: folder))
    }

    /// Gives the event that tells that the stream lost events at a path, to each stream: FSEvents dropped events
    /// (`kFSEventStreamEventFlagUserDropped`), so the receiver must compare each file under the path.
    ///
    /// - Parameter path: The path whose events were lost.
    func give(lostEventsAt path: URL) {
        give(kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagMustScanSubDirs, at: Self.eventPath(of: path))
    }

    /// Gives one event to each stream, in one group.
    ///
    /// - Parameters:
    ///   - flag: The flags of the event.
    ///   - path: The path of the event, as FSEvents gives it.
    private func give(_ flag: Int, at path: String) {
        let (id, routers) = state.withLock { state in
            state.lastEventID += 1
            return (state.lastEventID, Array(state.routers.values))
        }
        let event = FolderEvent(path: path, flags: FSEventStreamEventFlags(flag), id: id)
        for router in routers {
            router.route([event])
        }
    }

    /// Ends a stream: it gives no later event.
    ///
    /// - Parameter stream: The identity of the stream.
    fileprivate func end(_ stream: ObjectIdentifier) {
        state.withLock { state in state.routers[stream] = nil }
    }

    /// Gives the path of a changed item as FSEvents gives it (``FolderStreams/eventPath(of:)``). The path of an item
    /// that does not exist comes from the nearest folder that exists.
    ///
    /// - Parameter item: The file or folder.
    /// - Returns: The path.
    private static func eventPath(of item: URL) -> String {
        let parent = item.deletingLastPathComponent()
        guard !FileManager.default.fileExists(atPath: item.path), parent.path != item.path else {
            return FolderStreams.eventPath(of: item)
        }
        return URL(filePath: eventPath(of: parent)).appending(path: item.lastPathComponent).path
    }
}

/// A stream of ``GivenFolderEvents``.
private final class GivenStream: FolderEventStream {
    /// The service that gives the events.
    private let service: GivenFolderEvents

    /// Makes the stream.
    ///
    /// - Parameter service: The service that gives the events.
    init(of service: GivenFolderEvents) {
        self.service = service
    }

    /// A stream that its owner releases with no end gives no later event.
    deinit {
        service.end(ObjectIdentifier(self))
    }

    /// Ends the stream.
    func end() {
        service.end(ObjectIdentifier(self))
    }
}
