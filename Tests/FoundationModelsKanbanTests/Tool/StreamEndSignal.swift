import CoreServices
import FolderWatch
import FolderWatchTestSupport
import Foundation

/// A fake FSEvents service that gives each call to ``QuietFolderEvents``, and records an arrival at a gate each time
/// that its last running stream ends.
///
/// FolderWatch ends an old stream on its teardown queue, after the close of the host returns (FolderWatch 1a44470).
/// A test that must see each stream end waits at the gate for that arrival: the wait ends on the event, or fails at
/// its time limit (``FolderWatchTestSupport/TestGate/requireArrival(of:at:within:)``). The service keeps only the entry
/// of the gate, so a test that forgets the release gets the issue of the gate.
final class StreamEndSignal: FolderEventService {
    /// The service that makes the streams and counts them.
    let events: QuietFolderEvents

    /// The entry of the gate where the end of the last running stream records its arrival.
    private let allEnded: FolderWatchTestSupport.TestGate.Entry

    /// Makes the service.
    ///
    /// - Parameters:
    ///   - events: The service that makes the streams.
    ///   - allEnded: The entry of the gate of the end of the last running stream.
    init(wrapping events: QuietFolderEvents, signalling allEnded: FolderWatchTestSupport.TestGate.Entry) {
        self.events = events
        self.allEnded = allEnded
    }

    /// Gives the event id of ``events``.
    ///
    /// - Returns: The id.
    func currentEventID() -> FSEventStreamEventId {
        events.currentEventID()
    }

    /// Starts a stream of ``events``, whose end records an arrival at the gate when no stream runs any more.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders.
    ///   - start: Where the stream starts in the events: now, or after an event id.
    ///   - groupingLatency: The time that FSEvents collects events before it gives a group.
    ///   - queue: The queue of the groups.
    ///   - deliver: Gets each group of events.
    /// - Returns: The stream, or `nil` when ``events`` gives none.
    func startStream(
        watching paths: [String],
        from start: FolderStreamStart,
        groupingLatency: Duration,
        on queue: DispatchQueue,
        delivering deliver: @escaping @Sendable ([FolderEvent]) -> Void
    ) -> (any FolderEventStream)? {
        let stream = events.startStream(
            watching: paths, from: start, groupingLatency: groupingLatency, on: queue, delivering: deliver)
        return stream.map { stream in SignallingStream(stream: stream, service: self) }
    }

    /// Writes the marker of ``events``.
    ///
    /// - Parameters:
    ///   - path: The path of the folder.
    ///   - access: The access of the folder.
    func writeMarker(atFolder path: String, keeping access: FolderAccess) {
        events.writeMarker(atFolder: path, keeping: access)
    }

    /// Records an arrival at the gate when no stream of ``events`` runs any more.
    fileprivate func streamDidEnd() {
        guard events.runningCount == 0 else {
            return
        }
        allEnded.recordArrival()
    }
}

/// A stream of ``StreamEndSignal``: the stream of ``QuietFolderEvents``, whose end tells the service.
private final class SignallingStream: FolderEventStream {
    /// The stream of ``QuietFolderEvents``.
    private let stream: any FolderEventStream

    /// The service that the end tells.
    private let service: StreamEndSignal

    /// Makes a stream.
    ///
    /// - Parameters:
    ///   - stream: The stream of ``QuietFolderEvents``.
    ///   - service: The service that the end tells.
    init(stream: any FolderEventStream, service: StreamEndSignal) {
        self.stream = stream
        self.service = service
    }

    /// Gives each event of the stream that occurred before the call. The stream of ``QuietFolderEvents`` has none.
    func flush() {
        stream.flush()
    }

    /// Ends the stream, and then tells the service.
    func end() {
        stream.end()
        service.streamDidEnd()
    }
}
