import CoreServices
import Foundation
import OrderedCollections
import Synchronization

/// One event of an FSEvents stream: the path, the flags, and the id of the event.
struct FolderEvent: Sendable {
    /// The changed path.
    let path: String

    /// The flags of the event.
    let flags: FSEventStreamEventFlags

    /// The id of the event. Two streams that see one event give it the same id.
    let id: FSEventStreamEventId

    /// The flags of a change of the status of an item, for example of its mode: the flags of a marker.
    private static let statusFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemChangeOwner
    )

    /// The flag of an item that is a folder.
    private static let folderFlag = FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir)

    /// `true` when the event tells a change of the status of its item. Such an event of a watched folder itself proves
    /// that the stream gives the events of the folder. FSEvents can join a marker with a different change of the
    /// folder, so other flags can be there too.
    var isProof: Bool {
        flags & Self.statusFlags != 0
    }

    /// `true` when the event tells only a change of the status of a folder.
    var isStatusOnly: Bool {
        isProof && flags & ~(Self.statusFlags | Self.folderFlag) == 0
    }
}

/// Gives each group of events of the FSEvents stream of a ``FolderStreams`` to the sink of each folder that holds a path
/// of the group, and keeps the proof of each folder (``FolderWatchState``).
///
/// Each sink gets one batch for each group: the paths of the group in its folder. When a flag tells that events of
/// its folder are lost, the batch also holds the folder itself, so that the receiver compares each file of the folder.
/// A sink whose folder has no path in the group and lost no events gets no batch.
///
/// An event of a watched folder itself, with a flag of a change of its status, proves that the stream gives the events
/// of that folder. Then the folder is live, and each of its sinks gets one batch with the folder itself, so that the
/// receiver finds each change that the stream lost before the proof. The event can come from the marker of a different
/// watcher of the same folder: it is the same proof. The router never causes a marker.
///
/// The FSEvents stream holds the router as the `info` pointer of its context, and retains it with the retain and
/// release callbacks of the context.
final class EventRouter: Sendable {
    /// The version of the `FSEventStreamContext` structure. FSEvents knows only version 0.
    private static let contextVersion: CFIndex = 0

    /// The flag of the mark that a stream gave each event of its history: the mark is no change of a file.
    private static let historyDoneFlag = FSEventStreamEventFlags(kFSEventStreamEventFlagHistoryDone)

    /// Gives the events of one group to the router in the context of the stream.
    static let receiveEvents: FSEventStreamCallback = { _, info, count, paths, flags, ids in
        receive(count: count, paths: paths, flags: flags, ids: ids, inContext: info)
    }

    /// Retains the router while a stream holds it.
    private static let retainContext: CFAllocatorRetainCallBack = { info in
        retain(context: info)
    }

    /// Releases the router when a stream does not hold it any more.
    private static let releaseContext: CFAllocatorReleaseCallBack = { info in
        release(context: info)
    }

    /// The sink of each folder, by the identity of the sink, and the ids of the recent events, behind a lock.
    private let table = Mutex(RouteTable())

    /// The number of sinks, the sinks that wait included.
    var sinkCount: Int {
        table.withLock { table in table.routes.count + table.waiting.count }
    }

    /// The path of each folder, sorted, with no repeat: the paths that the stream must watch. The folders of the
    /// sinks that wait are included.
    var watchedPaths: [String] {
        table.withLock { table in
            Set(table.routes.values.map(\.path) + table.waiting.values.map(\.path)).sorted()
        }
    }

    /// Adds the sink of a folder as a sink that waits: it gets no event until ``startWaitingSinks(after:)``.
    ///
    /// - Parameters:
    ///   - sink: The sink.
    ///   - path: The path of the folder, as FSEvents gives it (``FolderStreams/eventPath(of:)``).
    func insert(_ sink: BatchSink, at path: String) {
        let waiting = WaitingSink(sink: sink, path: path)
        table.withLock { table in table.waiting[ObjectIdentifier(sink)] = waiting }
    }

    /// Gives each sink that waits the events after an id, also when a stream gives an older event later.
    ///
    /// - Parameter since: The id of the last event before the start.
    func startWaitingSinks(after since: FSEventStreamEventId) {
        table.withLock { table in
            let started = table.waiting.mapValues { waiting in
                Route(sink: waiting.sink, path: waiting.path, since: since)
            }
            table.routes.merge(started) { _, route in route }
            table.waiting.removeAll()
            table.publishStates()
        }
    }

    /// Removes the sink of a folder. After the call returns, the router gives the sink no batch.
    ///
    /// - Parameter sink: The sink.
    /// - Returns: `true` when the router had the sink.
    @discardableResult
    func remove(_ sink: BatchSink) -> Bool {
        let key = ObjectIdentifier(sink)
        return table.withLock { table in
            let route = table.routes.removeValue(forKey: key)
            let waiting = table.waiting.removeValue(forKey: key)
            table.publishStates()
            return route != nil || waiting != nil
        }
    }

    // MARK: Proof

    /// The folders with a sink that are not live, sorted: the folders that need a marker.
    var unprovedPaths: [String] {
        table.withLock { table in
            Set(table.routes.values.map(\.path)).filter { path in table.proofs[path]?.state != .live }.sorted()
        }
    }

    /// The state of each folder that has a sink.
    var states: [URL: FolderWatchState] {
        table.withLock { table in table.states }
    }

    /// Gives the states of the folders now, and again after each change of a state.
    ///
    /// - Returns: The states. A slow reader gets only the newest states. The stream ends when its reader ends.
    func stateChanges() -> AsyncStream<[URL: FolderWatchState]> {
        let (changes, continuation) = AsyncStream<[URL: FolderWatchState]>.makeStream(
            bufferingPolicy: .bufferingNewest(1)
        )
        let reader = UUID()
        continuation.onTermination = { [weak self] _ in
            _ = self?.table.withLock { table in table.readers.removeValue(forKey: reader) }
        }
        table.withLock { table in
            table.readers[reader] = continuation
            continuation.yield(table.states)
        }
        return changes
    }

    /// Forgets the proof of each folder, because a new stream runs or no stream runs. An event of an old stream proves
    /// nothing for the new stream, so the caller ends the old stream first.
    func forgetProofs() {
        table.withLock { table in
            table.forgetProofs()
        }
    }

    /// Records the access of a folder, directly before the marker of the folder. An event of the folder that changes
    /// no access is then a marker, and not a change (``route(_:)``).
    ///
    /// - Parameters:
    ///   - access: The access that the marker writes again.
    ///   - path: The path of the folder.
    func recordMarker(writing access: FolderAccess, at path: String) {
        table.withLock { table in table.proofs[path, default: FolderProof()].access = access }
    }

    /// Records the result of the marker of a folder that is not live. At the first failure, each sink of the folder
    /// gets one batch with the folder itself: possibly no proof comes later, so this is the compare that finds the
    /// changes from before the stream.
    ///
    /// - Parameters:
    ///   - failure: The failure, or `nil` for a marker that was written.
    ///   - path: The path of the folder.
    /// - Returns: `true` when the state of the folder changed.
    @discardableResult
    func recordResult(_ failure: FolderMarkerFailure?, ofMarkerAt path: String) -> Bool {
        let (isNew, sinks) = table.withLock { table -> (Bool, [BatchSink]) in
            let earlier = table.proofs[path, default: FolderProof()].state
            let state = FolderWatchState.notWatched(failure)
            guard earlier != .live, earlier != state else {
                return (false, [])
            }
            table.proofs[path, default: FolderProof()].state = state
            table.publishStates()
            return (true, earlier == .notWatched(nil) ? table.sinks(at: [path]) : [])
        }
        for sink in sinks {
            sink.receive([], losingEvents: true)
        }
        return isNew
    }

    /// Gives one group of events to the sinks: to each sink, the paths in its folder, as one batch.
    ///
    /// FSEvents gives each event one id. Thus an id that the router gave before is the same event from a second
    /// stream, and the router drops it (``RecentEventIDs``). The mark that a stream gave each event of its history is
    /// no change of a file, so the router skips it.
    ///
    /// The event of a marker is no change either, so no sink gets it. An event of a watched folder is a marker when it
    /// has only flags of a change of status, and the access of the folder is the access that the last marker wrote. When
    /// a person changes the access of the folder, the access is different, and the event is a change.
    ///
    /// After the batches of the group, each sink of a folder that the group proved gets one batch with the folder
    /// itself.
    ///
    /// - Parameter group: The events of the group, in order.
    func route(_ group: [FolderEvent]) {
        let events = group.filter { event in event.flags & Self.historyDoneFlag == 0 }
        // The read of the access is a file system call, so it runs outside the lock.
        let marked = table.withLock { table in
            Set(events.filter(\.isStatusOnly).map(\.path)).filter { path in table.proofs[path]?.access != nil }
        }
        let accesses = marked.reduce(into: [:]) { accesses, path in
            accesses[path] = try? FolderAccess(ofFolderAt: path)
        }
        let (deliveries, proved) = table.withLock { table in
            let fresh = table.recent.firstDeliveries(of: events)
            let changes = fresh.filter { event in !table.isMarker(event, accesses: accesses) }
            let deliveries = table.routes.values.compactMap { route in route.delivery(of: changes) }
            // A new stream can give an event again that the old stream gave. That event is a proof for the new stream.
            return (deliveries, table.sinks(at: table.prove(with: events)))
        }
        for delivery in deliveries {
            delivery.sink.receive(delivery.paths, losingEvents: delivery.isLost)
        }
        for sink in proved {
            sink.receive([], losingEvents: true)
        }
    }

    /// Makes the context of an FSEvents stream that gives its events to this router.
    ///
    /// - Returns: The context. The stream retains the router.
    func makeContext() -> FSEventStreamContext {
        FSEventStreamContext(
            version: Self.contextVersion,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: Self.retainContext,
            release: Self.releaseContext,
            copyDescription: nil
        )
    }

    /// Gives one group of events of an FSEvents stream to the router of the context of the stream.
    ///
    /// - Parameters:
    ///   - count: The number of events.
    ///   - paths: The paths of the events, as a `CFArray` of `CFString` values.
    ///   - flags: The flags of the events.
    ///   - ids: The ids of the events.
    ///   - info: The `info` pointer of the context: the router.
    private static func receive(
        count: Int,
        paths: UnsafeMutableRawPointer,
        flags: UnsafePointer<FSEventStreamEventFlags>,
        ids: UnsafePointer<FSEventStreamEventId>,
        inContext info: UnsafeMutableRawPointer?
    ) {
        guard let info else {
            return
        }
        let router = Unmanaged<EventRouter>.fromOpaque(info).takeUnretainedValue()
        let names = (Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as NSArray) as? [String] ?? []
        let events = (0..<min(count, names.count)).map { index in
            FolderEvent(path: pathWithNoEndSlash(names[index]), flags: flags[index], id: ids[index])
        }
        router.route(events)
    }

    /// Removes the slash at the end of a path, so that the event of a watched folder has the path of the folder.
    ///
    /// - Parameter path: The path of an event.
    /// - Returns: The path with no slash at its end. The path `/` stays.
    private static func pathWithNoEndSlash(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    /// Retains the router of a context.
    ///
    /// - Parameter info: The `info` pointer of the context: the router.
    /// - Returns: The same pointer.
    private static func retain(context info: UnsafeRawPointer?) -> UnsafeRawPointer? {
        guard let info else {
            return nil
        }
        _ = Unmanaged<EventRouter>.fromOpaque(info).retain()
        return info
    }

    /// Releases the router of a context.
    ///
    /// - Parameter info: The `info` pointer of the context: the router.
    private static func release(context info: UnsafeRawPointer?) {
        guard let info else {
            return
        }
        Unmanaged<EventRouter>.fromOpaque(info).release()
    }
}

/// The sinks of an ``EventRouter`` and the ids of the events that it gave last.
private struct RouteTable {
    /// The sink of each folder that gets events, by the identity of the sink.
    var routes: [ObjectIdentifier: Route] = [:]

    /// The sink of each folder that waits for the change of the stream of its add, by the identity of the sink. It
    /// gets no event yet.
    var waiting: [ObjectIdentifier: WaitingSink] = [:]

    /// The ids of the events that the router gave last.
    var recent = RecentEventIDs()

    /// The proof of each folder of the running stream, by path. A folder with no entry is not live. The entry stays
    /// when the sink of the folder goes away, because the stream still watches the path.
    var proofs: [String: FolderProof] = [:]

    /// The readers of the states, by an id of their own.
    var readers: [UUID: AsyncStream<[URL: FolderWatchState]>.Continuation] = [:]

    /// The states that the readers got last.
    private var published: [URL: FolderWatchState] = [:]

    /// The state of each folder that has a sink.
    var states: [URL: FolderWatchState] {
        routes.values.reduce(into: [:]) { states, route in
            let folder = URL(filePath: route.path, directoryHint: .isDirectory)
            states[folder] = proofs[route.path]?.state ?? .notWatched(nil)
        }
    }

    /// Makes each folder that has a sink not live, and keeps its access: the new stream can still give the event of the
    /// last marker. The proof of each other folder goes away.
    mutating func forgetProofs() {
        let watched = Set(routes.values.map(\.path))
        proofs = proofs.filter { path, _ in watched.contains(path) }
            .mapValues { proof in FolderProof(access: proof.access) }
        publishStates()
    }

    /// Gives the states to each reader, when a state changed.
    mutating func publishStates() {
        let states = states
        guard states != published else {
            return
        }
        published = states
        for reader in readers.values {
            reader.yield(states)
        }
    }

    /// Gives the sinks of some folders.
    ///
    /// - Parameter paths: The paths of the folders.
    /// - Returns: The sinks.
    func sinks(at paths: Set<String>) -> [BatchSink] {
        routes.values.filter { route in paths.contains(route.path) }.map(\.sink)
    }

    /// Makes each folder live that a group of events proves.
    ///
    /// - Parameter events: The events of the group.
    /// - Returns: The paths of the folders that were not live before.
    mutating func prove(with events: [FolderEvent]) -> Set<String> {
        let proved = Set(events.filter(\.isProof).map(\.path)).filter { path in
            proofs[path]?.state != .live && routes.values.contains { route in route.path == path }
        }
        guard !proved.isEmpty else {
            return []
        }
        for path in proved {
            proofs[path, default: FolderProof()].state = .live
        }
        publishStates()
        return proved
    }

    /// Tells if an event is the event of a marker. When the access of the folder is not the access of the last marker,
    /// the event is a change, and the new access is the access to compare with later.
    ///
    /// - Parameters:
    ///   - event: The event.
    ///   - accesses: The access of each marked folder now, by path.
    /// - Returns: `true` when the event is no change.
    mutating func isMarker(_ event: FolderEvent, accesses: [String: FolderAccess]) -> Bool {
        guard event.isStatusOnly, let written = proofs[event.path]?.access, let access = accesses[event.path] else {
            return false
        }
        proofs[event.path]?.access = access
        return access == written
    }
}

/// The proof of one folder of the running stream.
struct FolderProof {
    /// The state of the folder.
    var state = FolderWatchState.notWatched(nil)

    /// The access that the last marker wrote, or `nil` when no marker was written.
    var access: FolderAccess?
}

/// The sink of one folder in an ``EventRouter`` that waits for the change of the stream of its add.
private struct WaitingSink {
    /// The sink.
    let sink: BatchSink

    /// The path of the folder, as FSEvents gives it.
    let path: String
}

/// The ids of the last events that an ``EventRouter`` gave, so that it gives an event one time only.
///
/// While the set of folders changes, an old and a new stream run, and both give the events that they both see. Each
/// event has one id, so a repeated id is the same event. The set keeps only the last ``capacity`` ids, so that its
/// size has a limit.
struct RecentEventIDs {
    /// The maximum number of ids that the set keeps. It is much larger than the number of events that two streams
    /// both give while the set of folders changes.
    static let capacity = 4096

    /// The ids, from the oldest to the newest.
    private var ids = OrderedSet<FSEventStreamEventId>()

    /// Keeps each event whose id the set does not have, and records its id. Above ``capacity``, the set forgets the
    /// oldest ids.
    ///
    /// - Parameter events: The events of one group.
    /// - Returns: The events to give.
    mutating func firstDeliveries(of events: [FolderEvent]) -> [FolderEvent] {
        let fresh = events.filter { event in ids.append(event.id).inserted }
        let excess = ids.count - Self.capacity
        if excess > 0 {
            ids.removeFirst(excess)
        }
        return fresh
    }
}

/// The sink of one folder in an ``EventRouter``.
struct Route {
    /// The flags that tell that FSEvents dropped events. The events of each folder can be lost.
    private static let droppedFlags = FSEventStreamEventFlags(
        kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped
    )

    /// The flag that tells that the receiver must scan the folder of the event, and each folder in it, again.
    private static let rescanFlag = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)

    /// The sink.
    let sink: BatchSink

    /// The path of the folder, as FSEvents gives it.
    let path: String

    /// The id of the last event before the add of the sink: the sink gets only the later events.
    let since: FSEventStreamEventId

    /// Gives the batch of one group for the sink: the paths in the folder, and whether events of the folder are lost.
    /// An event from before the add of the sink is no event of the sink.
    ///
    /// - Parameter group: The events of the group.
    /// - Returns: The batch, or `nil` when no path is in the folder and no event of the folder is lost.
    func delivery(of group: [FolderEvent]) -> Delivery? {
        let events = group.filter { event in event.id > since }
        let paths = events.map(\.path).filter { eventPath in Self.folder(path, holds: eventPath) }
        let isLost = events.contains { event in losesEvents(event) }
        guard !paths.isEmpty || isLost else {
            return nil
        }
        return Delivery(sink: sink, paths: paths, isLost: isLost)
    }

    /// Tells if an event tells that events of the folder are lost: FSEvents dropped events, or the receiver must scan
    /// again a folder that holds the folder or is in it.
    ///
    /// - Parameter event: The event.
    /// - Returns: `true` when events of the folder are lost.
    private func losesEvents(_ event: FolderEvent) -> Bool {
        if event.flags & Self.droppedFlags != 0 {
            return true
        }
        guard event.flags & Self.rescanFlag != 0 else {
            return false
        }
        return Self.folder(path, holds: event.path) || Self.folder(event.path, holds: path)
    }

    /// Tells if a folder holds a path: the path is the folder, or a path in it.
    ///
    /// - Parameters:
    ///   - folder: The path of the folder.
    ///   - candidate: The path.
    /// - Returns: `true` when the folder holds the path.
    private static func folder(_ folder: String, holds candidate: String) -> Bool {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return candidate == folder || candidate.hasPrefix(prefix)
    }

    /// Tells if one of some folders holds a path: the path is one of the folders, or a path in one.
    ///
    /// - Parameters:
    ///   - folders: The paths of the folders.
    ///   - candidate: The path.
    /// - Returns: `true` when a folder holds the path.
    static func oneOf(_ folders: [String], holds candidate: String) -> Bool {
        folders.contains { folder in Self.folder(folder, holds: candidate) }
    }
}

/// The batch of one group of events for one sink.
struct Delivery: Sendable {
    /// The sink.
    let sink: BatchSink

    /// The paths of the group in the folder of the sink, in order.
    let paths: [String]

    /// `true` when events of the folder are lost.
    let isLost: Bool
}
