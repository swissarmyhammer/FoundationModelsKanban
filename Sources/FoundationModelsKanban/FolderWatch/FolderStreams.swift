import CoreServices
import Darwin
import Foundation
import Logging

/// The one FSEvents stream of all the folders that some watchers watch, and the proof that it gives their events.
///
/// The system gives a small number of FSEvents streams to all processes together. Thus a process does not start one
/// stream for each watched folder. Each watcher adds the ``BatchSink`` of its folder here, one stream watches all the
/// folders, and an ``EventRouter`` gives each group of events to each sink whose folder holds a path of the group.
///
/// Each stream starts at "now" and reads no history of FSEvents. A start at the id of the newest event was measured, and
/// it lost more changes.
///
/// ## The proof
///
/// A started stream can give no events for some seconds, or for a much longer time, and a change in that time is lost.
/// Thus each folder is "not watched" until an event of the folder itself comes (``FolderWatchState``):
///
/// 1. After a folder is added, and after each change of the stream, the folder is not watched.
/// 2. The streams write a marker to each such folder (``FolderEventService/writeMarker(atFolder:keeping:)``), and again
///    after pauses that double, with no end (``MarkerPause``). Only this timer writes a marker, and never an event. Thus
///    two watchers of one folder, also of two processes, cause no loop. An add starts the pauses again from the first.
/// 3. At the first event of the folder itself, the folder is live, and each of its sinks gets one batch with the folder,
///    the same as a batch of lost events. The receiver then compares the folder with its known state. The event can come
///    from the marker of a different watcher. A live folder gets no more markers.
/// 4. The event of a marker is no change, and no sink gets it.
/// 5. When a marker cannot be written, the state gives the reason, and the receiver compares the folder one time. The
///    stream still watches the folder, and its events still go to the sinks. The timer tries again.
///
/// Each folder needs its own proof: an event of one folder does not prove a different folder of the same stream.
///
/// ## The changes of the stream
///
/// Each change of the stream can lose an event, and each FSEvents call gives work to fseventsd. Thus the stream changes
/// only when a folder that it does not watch is added:
/// - A remove makes no new stream. The stream keeps the path of the removed folder, and the router gives no event of
///   that path, because no sink has it. When no folder is watched, the stream ends.
/// - An add of a folder that the stream watches makes no new stream: a folder in a watched folder, or a removed folder
///   whose path the stream keeps.
/// - The adds that wait while a stream starts share the next new stream (``add(_:)``).
///
/// When the stream changes, the new stream watches the folder of each sink, and starts first. Then the old stream gives
/// each event that FSEvents already sent to it, and stops. An event that both streams give has one id, and the router
/// gives it to the sinks one time only. A folder gets no event from before its add. When fseventsd is behind, an event
/// can be lost between the two streams. The compare after the new proof of each folder finds that change. Many adds in
/// a short time share the compares, because only the newest stream can give a proof.
///
/// Each FSEvents call is a synchronous message to fseventsd, and fseventsd can be slow to answer. Thus the actor runs
/// on its own serial queue, not on the Swift cooperative pool: each change of the set of folders, each FSEvents call of
/// the change, and each marker runs on that queue. An async caller waits for the change with no blocked thread of the
/// pool, so a slow fseventsd does not stop the other tasks of the process.
actor FolderStreams {
    /// The FSEvents calls.
    private let service: any FolderEventService

    /// The queue of each change of the set of folders: the executor of the actor.
    private let changes = DispatchSerialQueue(label: "FolderStreams.changes")

    /// Gives each group of events to the sinks of the folders.
    private let router = EventRouter()

    /// The queue of the events of each stream. The old and the new stream use the same queue, so their groups come
    /// one at a time.
    private let queue = DispatchQueue(label: "FolderStreams.events")

    /// The running stream and its folders.
    private var state = StreamState()

    /// Gets a record when the marker of a folder cannot be written.
    private let logger: Logger

    /// Waits for a pause between two markers. A test gives a wait that it controls.
    private let wait: @Sendable (Duration) async throws -> Void

    /// The task that writes the markers until each folder is live, or `nil` before the first add.
    private var markerTask: Task<Void, Never>?

    /// Makes the streams.
    ///
    /// - Parameters:
    ///   - service: The FSEvents calls. A test gives a fake.
    ///   - logger: Gets a record when the marker of a folder cannot be written.
    ///   - wait: Waits for a pause between two markers. The default sleeps. A test gives a wait that it controls.
    init(
        service: any FolderEventService = SystemFolderEvents(),
        reportingTo logger: Logger = Logger(label: "FolderStreams"),
        pausingWith wait: @escaping @Sendable (Duration) async throws -> Void = { pause in
            try await Task.sleep(for: pause)
        }
    ) {
        self.service = service
        self.logger = logger
        self.wait = wait
    }

    deinit {
        markerTask?.cancel()
    }

    /// The state of each watched folder, by its path as FSEvents gives it (``eventPath(of:)``).
    nonisolated var states: [URL: FolderWatchState] {
        router.states
    }

    /// Gives the states of the folders now, and again after each change of a state. A marker that changes no state gives
    /// nothing.
    ///
    /// - Returns: The states. A slow reader gets only the newest states. The stream ends when its reader ends.
    nonisolated func stateChanges() -> AsyncStream<[URL: FolderWatchState]> {
        router.stateChanges()
    }

    /// The executor of the actor: the serial queue ``changes``, so that no FSEvents call runs on the cooperative pool.
    nonisolated var unownedExecutor: UnownedSerialExecutor {
        changes.asUnownedSerialExecutor()
    }

    /// The number of FSEvents streams that run: 1 while a folder is watched, else 0. A test reads it to prove that
    /// one stream runs for all the folders, and that a remove makes no new stream.
    var streamCount: Int {
        state.stream == nil ? 0 : 1
    }

    /// The number of watched folders: one for each sink. A test reads it to prove that the one
    /// stream serves each folder.
    nonisolated var folderCount: Int {
        router.sinkCount
    }

    /// Adds the folder of a sink to the stream. Only the events after the add go to the sink.
    ///
    /// The router keeps the sink before the add waits for the actor, as a sink that gets no event yet. Thus each add
    /// that waits while a slow stream start runs is in the router, and the next change of the stream watches the
    /// folders of all of them: the adds that come at the same time share one new stream, with no added delay. The
    /// later adds then find their folders watched, and make no stream.
    ///
    /// - Parameter sink: The sink. Its directory is the folder.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when FSEvents cannot make or start the stream of the new
    ///   set of folders. Then the old stream stays, and the sink gets no events.
    nonisolated func add(_ sink: BatchSink) async throws(FolderWatchError) {
        router.insert(sink, at: Self.eventPath(of: sink.directory))
        do throws(FolderWatchError) {
            try await watchEachFolder(adding: sink.directory)
        } catch {
            router.remove(sink)
            throw error
        }
    }

    /// Removes the folder of a sink. After the call returns, the sink gets no events. The call makes no new stream:
    /// the stream keeps the path of the folder until it changes for an add. When no folder is watched, the stream
    /// ends. A second call does nothing.
    ///
    /// - Parameter sink: The sink.
    func remove(_ sink: BatchSink) {
        router.remove(sink)
        endStreamWithNoFolder()
    }

    /// Removes the folder of a sink with no wait, for a caller that cannot wait, for example a `deinit`. After the call
    /// returns, the sink gets no events. When no folder is watched, the stream ends later, on the queue of the actor.
    ///
    /// - Parameter sink: The sink.
    nonisolated func removeWithoutWait(_ sink: BatchSink) {
        router.remove(sink)
        changes.async { [self] in
            assumeIsolated { streams in streams.endStreamWithNoFolder() }
        }
    }

    /// Gives the path of a folder as FSEvents gives it in each event: the path of the open folder from the file
    /// system, with each symbolic link resolved and the letter case of the disk. Thus `/var/…` gives `/private/var/…`,
    /// and a path with other letter case on a disk that ignores case gives the path on the disk. A folder that cannot
    /// be opened, for example a folder that was removed just now, gives its path with the symbolic links resolved.
    ///
    /// - Parameter directory: The folder.
    /// - Returns: The path.
    static func eventPath(of directory: URL) -> String {
        let descriptor = open(directory.path, O_EVTONLY)
        guard descriptor >= 0 else {
            return directory.resolvingSymlinksInPath().path
        }
        defer { close(descriptor) }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) != -1 else {
            return directory.resolvingSymlinksInPath().path
        }
        let bytes = buffer.prefix { byte in byte != 0 }.map { byte in UInt8(bitPattern: byte) }
        return String(decoding: bytes, as: UTF8.self)
    }

    // MARK: - Stream change

    /// Ends the stream when the router has no sink. Else the stream stays: a remove makes no new stream.
    private func endStreamWithNoFolder() {
        guard router.sinkCount == 0, let stream = state.stream else {
            return
        }
        stream.end()
        state = StreamState()
        markerTask?.cancel()
        router.forgetProofs()
    }

    /// Makes the stream watch the folder of each sink of the router, after an add.
    ///
    /// First each sink that waits gets the id of the last event before this call: from then on it gets the later
    /// events. When the running stream watches each folder of the router, the call makes no new stream. Else a new
    /// stream of the folders of the router starts first, and then the old stream ends. The new stream does not watch
    /// the paths of removed folders. Each stream starts at "now" and reads no history of FSEvents. The new stream gives
    /// each event that FSEvents reads after its start. The end of the old stream gives each event that FSEvents already
    /// sent (``FolderEventStream/end()``). The router gives an event that both streams give one time only.
    ///
    /// When fseventsd is behind, it can hold an event that it read before the start of the new stream, and that it did
    /// not send to the old stream yet. The end of the old stream does not wait for that event, and the new stream does
    /// not get it, so the event is lost. Thus after the end of the old stream, each folder is not watched again, and the
    /// compare after its new proof finds the change of the lost event.
    ///
    /// - Parameter directory: The added folder. The error names it.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when FSEvents cannot make or start the new stream. Then
    ///   the old stream stays.
    private func watchEachFolder(adding directory: URL) throws(FolderWatchError) {
        router.startWaitingSinks(after: service.currentEventID())
        let paths = router.watchedPaths
        if !state.watchesEach(of: paths) {
            let next = try startStream(watching: paths, adding: directory)
            state.stream?.end()
            state = next
            router.forgetProofs()
        }
        startMarkers()
    }

    // MARK: - Markers

    /// Starts the task that writes the markers, from the first pause, in the place of the task that runs now. The task
    /// ends when each folder is live. It holds the streams only while it writes the markers.
    private func startMarkers() {
        markerTask?.cancel()
        let wait = wait
        markerTask = Task { [weak self] in
            var marker = 0
            while !Task.isCancelled, await self?.writeMarkers() == true {
                do {
                    try await wait(MarkerPause.pause(afterMarker: marker))
                } catch {
                    return
                }
                marker += 1
            }
        }
    }

    /// Writes a marker to each folder that is not live.
    ///
    /// - Returns: `true` when a folder was not live, so a next marker is necessary.
    private func writeMarkers() -> Bool {
        let paths = router.unprovedPaths
        for path in paths {
            writeMarker(atFolder: path)
        }
        return !paths.isEmpty
    }

    /// Writes a marker to one folder, and records a failure in the state of the folder. The log gets a record only when
    /// the failure is new.
    ///
    /// - Parameter path: The path of the folder.
    private func writeMarker(atFolder path: String) {
        do throws(FolderMarkerFailure) {
            let access = try FolderAccess(ofFolderAt: path)
            router.recordMarker(writing: access, at: path)
            try service.writeMarker(atFolder: path, keeping: access)
            router.recordResult(nil, ofMarkerAt: path)
        } catch {
            if router.recordResult(error, ofMarkerAt: path) {
                logger.warning(
                    "The watcher cannot write the marker of a folder, so it cannot prove that the folder is watched",
                    metadata: ["path": "\(path)", "error": "\(error)"]
                )
            }
        }
    }

    // MARK: - Stream start

    /// Makes and starts an FSEvents stream of some folders, at "now". The stream gives its events on ``queue``.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders.
    ///   - directory: The added folder. The error names it.
    /// - Returns: The state of the started stream.
    /// - Throws: ``FolderWatchError/streamNotStarted(path:)`` when FSEvents cannot make or start the stream.
    private func startStream(
        watching paths: [String],
        adding directory: URL
    ) throws(FolderWatchError) -> StreamState {
        guard let stream = service.startStream(watching: paths, routingTo: router, on: queue) else {
            throw .streamNotStarted(path: directory.path)
        }
        return StreamState(stream: stream, paths: paths)
    }
}

/// The running FSEvents stream of a ``FolderStreams`` and the paths of its folders.
private struct StreamState {
    /// The running stream, or `nil` when no folder is watched.
    var stream: (any FolderEventStream)?

    /// The paths of the folders of ``stream``, sorted. After a remove, the paths keep the removed folder.
    var paths: [String] = []

    /// Tells if the stream watches each of some folders: each path is a folder of the stream, or a path in one.
    ///
    /// - Parameter candidates: The paths of the folders.
    /// - Returns: `true` when the stream watches each folder. `false` when no stream runs and a folder is given.
    func watchesEach(of candidates: [String]) -> Bool {
        candidates.allSatisfy { candidate in Route.oneOf(paths, holds: candidate) }
    }
}
