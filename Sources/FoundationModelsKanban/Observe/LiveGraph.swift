import Foundation
import ULID

/// The graph of one loaded board that stays current with its log files (plan.md §5.6, §12 item 25).
///
/// A log can change outside the tool: a manual edit, a `git pull`, a merge, a branch switch, or a write from a
/// different process. The file watcher and the commit check give the changed files to ``apply(changedPaths:)``,
/// which reads each changed file again and joins its node into the graph. The graph keeps the slot of each node, so
/// the edges of the other nodes stay correct.
///
/// The value also keeps the global event list and the signature of each node file that it read. The commit check
/// compares the signatures with the files on disk (plan.md §5.4 step 5).
struct LiveGraph: Sendable {
    /// The divisor of the file count of the board for a full reload: a batch that changes more than the file count
    /// divided by this value (more than half of the files, for example after a branch switch) loads the board again
    /// with the full parallel loader (plan.md §5.6, large changes).
    static let fullReloadDivisor = 2

    /// The loader of the board. It reads the changed files of a batch, and the full board for a full reload.
    private let loader: BoardLoader

    /// The graph of the board.
    private(set) var graph: Graph

    /// The events of all log files of the board whose transaction is complete, in the order of their event ids
    /// (plan.md §5.3, global order).
    private(set) var events: [Event]

    /// The events of ``events`` by node, and the target of each undo and redo transaction of them (divergence.md
    /// §23). `Task.timeline` reads the logs of one task and of its comments from it.
    private(set) var logs: NodeLogs

    /// The events of the transactions that are not complete in all their log files, in the order of their event ids
    /// (divergence.md Q23). The graph does not hold their state. The value keeps them, so that a reload that reads
    /// only the missing file of a transaction applies the transaction on all its nodes.
    private(set) var heldEvents: [Event]

    /// The signature of each node file that the graph read, by the local ref of its node. A node with no file has no
    /// entry.
    private(set) var signatures: [LocalRef: FileSignature]

    /// The largest event id that the graph read or wrote, or `nil` for a board with no event. Each call starts its ids
    /// after this id, so that the ids of the board increase from one call to the next (divergence.md S3). Each load,
    /// each commit, and each apply of changed files updates it, also when the files come from a different process or
    /// a merge. The value never goes down: an apply that removes events keeps it.
    private(set) var largestEventID: ULID?

    /// The changes of the graph that added events, in the order that they happened, until
    /// ``takeChanges()`` takes them. The engine makes the `Change` values of the change feed from them (plan.md §6.7).
    private var pendingChanges: [LiveGraphChange] = []

    /// The readiness of the tasks of the board, kept in memory with the graph (divergence.md §16 Gap 3). Each copy of
    /// the value shares it, and a full reload keeps it. The cache compares the graph that a read gives with the graph
    /// that it computed from, so it stays correct for each change of the graph.
    private(set) var readiness = ReadinessCache()

    /// The event log of the board.
    var log: EventLog {
        loader.log
    }

    /// Loads a board with the full parallel loader, and records the signature of each node file.
    ///
    /// The signatures are read before the files. Thus, a write between the two reads gives a different signature at
    /// the next check, and the change is not lost.
    ///
    /// - Parameter loader: The loader of the board.
    /// - Returns: The live graph of the board.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    static func load(using loader: BoardLoader) async throws(EventLogError) -> LiveGraph {
        try await join(using: loader).merged()
    }

    /// Reads a board with the full parallel loader and joins its nodes, and records the signature of each node file.
    /// The event lists of the files are not merged yet: ``Joined/merged()`` merges them.
    ///
    /// The signatures are read before the files, as in ``load(using:)``.
    ///
    /// - Parameter loader: The loader of the board.
    /// - Returns: The joined board.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    static func join(using loader: BoardLoader) async throws(EventLogError) -> Joined {
        let signatures = try loader.log.nodeFileSignatures()
        return Joined(loader: loader, board: try await loader.join(), signatures: signatures)
    }

    /// A board that the full parallel loader read and joined, before the merge of its event lists. The engine indexes
    /// the tasks of ``graph`` for the search while ``merged()`` runs (divergence.md §16, L4).
    struct Joined: Sendable {
        /// The loader of the board.
        fileprivate let loader: BoardLoader

        /// The joined graph and the event list of each file.
        fileprivate let board: JoinedBoard

        /// The signature of each node file, read before the files.
        fileprivate let signatures: [LocalRef: FileSignature]

        /// The graph of the board.
        var graph: Graph {
            board.graph
        }

        /// Merges the event lists into the global event list, and makes the live graph.
        ///
        /// - Returns: The live graph of the board.
        func merged() -> LiveGraph {
            let loaded = board.merged()
            return LiveGraph(
                loader: loader,
                graph: loaded.graph,
                events: loaded.events,
                logs: NodeLogs(of: loaded.events),
                heldEvents: loaded.heldEvents,
                signatures: signatures,
                largestEventID: [loaded.events.last?.id, loaded.heldEvents.last?.id].compactMap(\.self).max()
            )
        }
    }

    /// Applies a batch of changed files to the graph (plan.md §5.6, apply a batch).
    ///
    /// The apply uses the worker pool and the join order of the loader: board, actors, columns, tags, tasks,
    /// comments. For each changed node file:
    ///
    /// - A changed file is read again from the start, and its node is folded again. The new state replaces the state
    ///   in the slot of the node.
    /// - A new file gets a new slot. Each edge that waited for its node resolves to the new slot.
    /// - A removed file removes its node from its slot. Each edge to the node becomes unresolved.
    ///
    /// A line that does not parse is skipped, and the other lines of its file still apply. Then the apply updates
    /// the global event list and the signature of each changed file. When the batch changes more than half of the
    /// files of the board, the apply loads the full board again instead (plan.md §5.6, large changes). A path that
    /// is not a node log of the board (for example the lock file) changes nothing.
    ///
    /// The graph, the event list, and the signatures change only when the apply succeeds. An apply that adds events
    /// records a ``LiveGraphChange``, with the graph before and after the apply. A `union` merge can rewrite a file,
    /// so the change holds the events whose ids the graph did not have, and not the lines at the end of a file.
    ///
    /// - Parameter changedPaths: The changed files.
    /// - Returns: The ids of the events that the graph did not have before the apply, in the order of their ids.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    mutating func apply(changedPaths: some Sequence<URL>) async throws(EventLogError) -> [ULID] {
        let refs = Set(changedPaths.compactMap(loader.log.ref(ofFileAt:)))
        guard !refs.isEmpty else {
            return []
        }
        let (before, knownIDs) = (graph, Set(events.map(\.id)))
        if refs.count * Self.fullReloadDivisor > signatures.count {
            let (pending, largest, cache) = (pendingChanges, largestEventID, readiness)
            self = try await Self.load(using: loader)
            pendingChanges = pending
            readiness = cache
            raiseLargestEventID(to: largest)
        } else {
            try await reload(filesOf: refs)
        }
        let added = events.filter { event in !knownIDs.contains(event.id) }
        record(LiveGraphChange(before: before, after: graph, events: added))
        return added.map(\.id)
    }

    /// Gives the changes that added events since the last call, and forgets them.
    ///
    /// - Returns: The changes, in the order that they happened.
    mutating func takeChanges() -> [LiveGraphChange] {
        defer { pendingChanges = [] }
        return pendingChanges
    }

    /// Records a change for the change feed, when it added events.
    ///
    /// - Parameter change: The change.
    private mutating func record(_ change: LiveGraphChange) {
        guard !change.events.isEmpty else {
            return
        }
        pendingChanges.append(change)
    }

    /// Makes the graph of a commit the live graph, after the commit appended its events (plan.md §5.4 step 5.4).
    ///
    /// The call records the new signature of each log file that the commit appended to. Thus, the watcher event for
    /// this write finds no change, and the tool does not read its own write again. The call also records a
    /// ``LiveGraphChange`` with the written events, so the change feed sends the commit at once (plan.md §6.7).
    ///
    /// The call also forgets each event of a node that the commit removed for good (divergence.md §39): each event of
    /// the node that the purge removes (``PurgedNode/removes(_:)``) leaves the event list. A purged node whose file the
    /// commit removes has no signature.
    ///
    /// - Parameters:
    ///   - committed: The working graph of the call. It holds the state that the appended events give.
    ///   - written: The events that the commit appended, in the order of their ids.
    ///   - purged: The nodes that the call removed for good, with the id of the last event of each one at the time of
    ///     the purge. The default is none.
    ///   - removed: The purged nodes whose log file the commit removes after this call
    ///     (``WorkingCopy/removedLogs``). The default is none.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a log file cannot be read. Then nothing changes.
    mutating func adopt(
        _ committed: Graph,
        writing written: [Event],
        purging purged: [LocalRef: ULID] = [:],
        removing removed: Set<LocalRef> = []
    ) throws(EventLogError) {
        let newSignatures = try fileSignatures(of: Set(written.map(\.patch.node)).subtracting(removed))
            .merging(removed.map { ref in (ref, FileSignature?.none) }) { _, gone in gone }
        record(LiveGraphChange(before: graph, after: committed, events: written))
        let isPurged = { (event: Event) in
            purged[event.patch.node].map { last in PurgedNode(last: last, transactions: []).removes(event) } ?? false
        }
        let merged = CheckedEvents(applied: EventMerge.merged([events, written]), held: heldEvents)
        let newEvents = CheckedEvents(
            applied: merged.applied.filter { event in !isPurged(event) },
            held: merged.held.filter { event in !isPurged(event) }
        )
        let newLogs = purged.isEmpty ? logs.merging(written) : NodeLogs(of: newEvents.applied)
        install(committed, events: newEvents, logs: newLogs, signatures: newSignatures)
    }

    /// Lists the node files of the board that changed after the live graph read them (plan.md §5.4 step 5.2): a file
    /// with a different signature, a new file, and a removed file. The check reads the files, so it does not wait for
    /// the watcher.
    ///
    /// - Returns: The local refs of the nodes of the changed files.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    func changedRefs() throws(EventLogError) -> Set<LocalRef> {
        let onDisk = try log.nodeFileSignatures()
        let refs = Set(onDisk.keys).union(signatures.keys)
        return changedRefs(in: Dictionary(uniqueKeysWithValues: refs.map { ref in (ref, onDisk[ref]) }))
    }

    /// Lists the node files among some changed paths whose signature is not the recorded signature (plan.md §5.6,
    /// file signature). Thus, a write of this process and a repeated FSEvents event are not in the list.
    ///
    /// - Parameter paths: The changed paths, for example of one batch of the file watcher. A path that is not a node
    ///   log of the board (for example the lock file) is not in the list.
    /// - Returns: The local refs of the nodes of the changed files.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a file cannot be read.
    func changedRefs(among paths: some Sequence<URL>) throws(EventLogError) -> Set<LocalRef> {
        changedRefs(in: try fileSignatures(of: Set(paths.compactMap(log.ref(ofFileAt:)))))
    }

    /// Lists the nodes whose current file signature is not the recorded signature.
    ///
    /// - Parameter current: The current signature of the log file of each node to compare, by the local ref of its
    ///   node. A node with no file has a `nil` signature.
    /// - Returns: The local refs of the nodes whose current signature differs from the recorded one.
    private func changedRefs(in current: [LocalRef: FileSignature?]) -> Set<LocalRef> {
        Set(current.filter { ref, signature in signature != signatures[ref] }.keys)
    }

    /// Reads the files of some nodes again with one worker pool, checks the transactions, and joins the changed nodes
    /// into the graph, stage by stage (divergence.md Q23).
    ///
    /// The check reads the events of the read files and the events of all other files of the board, so a transaction
    /// that is not complete does not apply. A transaction whose missing lines the read files bring applies on all its
    /// nodes, also on a node whose file did not change. A transaction that loses the lines of a read file waits again
    /// on all its nodes.
    ///
    /// - Parameter refs: The local refs of the changed nodes.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a file cannot be read. Then nothing changes.
    private mutating func reload(filesOf refs: Set<LocalRef>) async throws(EventLogError) {
        let newSignatures = try fileSignatures(of: refs)
        var updated = graph
        let current = CheckedEvents(applied: events, held: heldEvents)
        let logs = try await loader.readStages(
            listingFilesWith: { type in Array(refs.filter { ref in ref.nodeType == type }) },
            besides: current,
            joiningInto: &updated
        )
        let kept = current.excluding(nodes: Set(logs.map(\.ref)))
        let merged = CheckedEvents(
            applied: EventMerge.merged([kept.applied] + logs.map(\.log.events)),
            held: EventMerge.merged([kept.held] + logs.map(\.held))
        )
        install(updated, events: merged, logs: NodeLogs(of: merged.applied), signatures: newSignatures)
    }

    /// Reads the signature of the log file of each of some nodes.
    ///
    /// - Parameter refs: The local refs of the nodes.
    /// - Returns: The signature of each file, by the local ref of its node. A node with no file gives `nil`.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a file cannot be read.
    private func fileSignatures(of refs: Set<LocalRef>) throws(EventLogError) -> [LocalRef: FileSignature?] {
        let pairs = try refs.map { ref throws(EventLogError) in (ref, try loader.log.signature(of: ref)) }
        return Dictionary(uniqueKeysWithValues: pairs)
    }

    /// Raises ``largestEventID`` to an id when the id is larger. A smaller id changes nothing.
    ///
    /// - Parameter id: The id, or `nil` for no id.
    private mutating func raiseLargestEventID(to id: ULID?) {
        guard let id, largestEventID.map({ largest in id > largest }) ?? true else {
            return
        }
        largestEventID = id
    }

    /// Replaces the graph, the event list, the node logs, and the held events, records the signatures of the changed
    /// files, and raises ``largestEventID`` to the largest id of the new events.
    ///
    /// - Parameters:
    ///   - newGraph: The new graph.
    ///   - newEvents: The new global event list and the new held events, each in the order of the event ids.
    ///   - newLogs: The events of the new global event list by node.
    ///   - newSignatures: The signature of each changed file, by the local ref of its node. A `nil` signature removes
    ///     the entry of a file that is gone.
    private mutating func install(
        _ newGraph: Graph,
        events newEvents: CheckedEvents,
        logs newLogs: NodeLogs,
        signatures newSignatures: [LocalRef: FileSignature?]
    ) {
        graph = newGraph
        events = newEvents.applied
        logs = newLogs
        heldEvents = newEvents.held
        raiseLargestEventID(to: newEvents.applied.last?.id)
        raiseLargestEventID(to: newEvents.held.last?.id)
        for (ref, signature) in newSignatures {
            signatures[ref] = signature
        }
    }
}

/// One change of a live graph that added events: an apply of changed files, or a commit of this process (plan.md
/// §5.6, change feed). The engine makes one `Change` for each transaction of the events (plan.md §6.7).
struct LiveGraphChange: Sendable {
    /// The graph just before the change.
    let before: Graph

    /// The graph just after the change.
    let after: Graph

    /// The events that the change added, in the order of their ids.
    let events: [Event]
}
