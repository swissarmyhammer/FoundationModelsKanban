import Foundation
import FoundationModelsExtras
import OrderedCollections
import ULID

// MARK: - Event stamp

/// The envelope values of the events of one run of a call: the transaction, the actor, and the event ids (plan.md
/// §5.1, §5.4 step 4.2).
///
/// The event ids of one run increase. Replay sorts the events by id, and two patches of one body must apply in the
/// order that the call made them. A ULID source can give an id that is not larger than the last one (a system clock
/// that goes back, or two random ids in one millisecond). The stamp then gives the id after the last one.
///
/// The ids also increase from one call to the next (divergence.md S3). The transaction ULID is larger than the largest
/// event id of the board, and ``advance(past:)`` makes each later event id larger than the largest event id of each
/// other board that the run changes. Thus the replay order after a union merge of two copies of a board is the call
/// order, and an undo comes after its target.
struct EventStamp: Sendable {
    /// The transaction ULID of the patches that the stamp makes now. It is the transaction of the run (plan.md §6.5),
    /// except while an `emptyTrash` field runs: that field is a transaction of its own (``startOwnTransaction()``).
    private(set) var txn: ULID

    /// The local ref of the actor of the call, in the board of the log.
    let actor: LocalRef

    /// The source of the event ids. The caller takes it back after the run, so that the next run continues it.
    private(set) var ids: any ULIDSource

    /// The last id that the stamp gave: the transaction ULID, or the id of the last event.
    private var lastID: ULID

    /// Makes the stamp of one run, and mints its transaction ULID.
    ///
    /// - Parameters:
    ///   - actor: The local ref of the actor of the call.
    ///   - ids: The source of the transaction ULID and the event ids.
    ///   - largest: The largest event id of the board of the run, or `nil` for a board with no event. The
    ///     transaction ULID and each event id of the run are larger.
    init(actingAs actor: LocalRef, mintingFrom ids: any ULIDSource, after largest: ULID?) {
        var source = ids
        let minted = source.makeULID()
        txn = largest.map { floor in Self.id(minted, after: floor) } ?? minted
        self.actor = actor
        self.ids = source
        lastID = txn
    }

    /// Makes each later event id of the run larger than an id: the largest event id of a different board that the
    /// run changes. An id that is not larger than the last id changes nothing.
    ///
    /// - Parameter largest: The largest event id of the board, or `nil` for a board with no event.
    mutating func advance(past largest: ULID?) {
        guard let largest, largest > lastID else {
            return
        }
        lastID = largest
    }

    /// Makes the event of one patch. The event has no `ops` and no `files` yet: the commit writes the `ops` of the full
    /// call and the `files` of the transaction (``Event/recording(sortedFiles:)``).
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - time: The time of the change.
    ///   - target: The transaction that the patch reverses, for a patch of `undo` and `redo`, else `nil`.
    /// - Returns: The event, with an id larger than each id that the stamp gave before.
    mutating func makeEvent(of patch: PatchInput, at time: DateTime, undoing target: ULID?) -> Event {
        Event(id: nextID(), txn: txn, ops: [], at: time, actor: actor, undoes: target, files: [], patch: patch)
    }

    /// Starts a transaction of its own for the rest of one field, with a new transaction ULID after each id that the
    /// stamp gave (divergence.md §39). Only `emptyTrash` does this, so that its purge record never shares a
    /// transaction with a different field. ``resume(_:)`` goes back to the transaction of the run.
    ///
    /// - Returns: The ULID of the new transaction.
    mutating func startOwnTransaction() -> ULID {
        txn = nextID()
        return txn
    }

    /// Makes later patches part of a transaction again, for example of the run after an `emptyTrash` field.
    ///
    /// - Parameter transaction: The transaction ULID.
    mutating func resume(_ transaction: ULID) {
        txn = transaction
    }

    /// Mints the ULID of a new node from the source of the event ids (the mint rule of plan.md §3.2).
    ///
    /// - Parameter existing: The short ids that are already in the board.
    /// - Returns: The first ULID of the source whose short id is not in `existing`.
    mutating func mintULID(avoiding existing: Set<ShortID>) -> ULID {
        ids.makeULID(avoiding: existing)
    }

    /// Gives the next event id: the next id of the source, or the id after the last one when the source gives an id
    /// that is not larger.
    ///
    /// - Returns: The id.
    private mutating func nextID() -> ULID {
        lastID = Self.id(ids.makeULID(), after: lastID)
        return lastID
    }

    /// Gives a minted id when it is larger than a floor, else the id after the floor.
    ///
    /// - Parameters:
    ///   - minted: The id that the source gave.
    ///   - floor: The id that the result must be larger than.
    /// - Returns: The id.
    private static func id(_ minted: ULID, after floor: ULID) -> ULID {
        minted > floor ? minted : floor.successor
    }
}

extension ULID {
    /// The ULID after this one in sort order: the 128-bit value plus one.
    fileprivate var successor: ULID {
        var bytes = Array(ulidData)
        for index in bytes.indices.reversed() {
            let (sum, overflow) = bytes[index].addingReportingOverflow(1)
            bytes[index] = sum
            guard overflow else {
                break
            }
        }
        return ULID(ulidData: Data(bytes)) ?? self
    }
}

// MARK: - Working copy

/// The working copy of one run of a call (plan.md §5.4 steps 2 and 4, §12 item 25).
///
/// The working copy starts as a copy-on-write copy of the live graph. Each mutation field runs with
/// ``runField(as:reading:_:)``: it makes patches, applies them with ``apply(_:at:undoing:)``, checks the graph rules,
/// and keeps the patches. A field that throws discards only its own patches and its own changes to the graph. The
/// live graph does not change until the commit succeeds.
struct WorkingCopy: Sendable {
    /// The graph after the kept patches.
    private(set) var graph: Graph

    /// The events of the live graph, in the order of their ids: the global event list of the board. The working copy
    /// reads the events of a node from it the first time that a patch changes the node, and `Board.history` reads the
    /// transactions from it (plan.md §6.5).
    let liveEvents: [Event]

    /// The events of the live graph whose transaction is not complete in all its files, in the order of their ids
    /// (divergence.md Q23). The graph does not hold their state. A purge records them too, so that their transaction
    /// can complete after the file of the node is gone (divergence.md §39).
    let heldEvents: [Event]

    /// The events of each node that a kept patch changed: the live events of the node plus the kept events, in the
    /// order of their ids.
    private var nodeEvents: [LocalRef: [Event]] = [:]

    /// The kept events of the run, in the order that the fields made them.
    private(set) var kept: [Event] = []

    /// The names of the mutation fields that kept a patch, in call order, each one time. The commit writes them as
    /// the `ops` of each event.
    private(set) var operations: OrderedSet<String> = []

    /// The events of other boards that a `collectBoards` field added to this board, in the order that the field merged
    /// them (divergence.md M9). The commit writes them as they are: each keeps its id, its transaction, its `ops`, and
    /// its own `files` value, the same as a git union merge. Each line also names the transaction of the call as
    /// ``Event/copiedBy``, so that a failed commit drops it with its abort record.
    private(set) var merged: [Event] = []

    /// The nodes that an `emptyTrash` field of the run removed for good: tasks and comments (divergence.md §39). The
    /// commit removes the log file of each one after it appends the purge record. No later field of the run can write
    /// such a node again, because the working graph does not have it and no mutation makes a task or a comment with a
    /// ULID that the call gives.
    private(set) var purged: Set<LocalRef> = []

    /// The transaction of the `emptyTrash` fields of the run, or `nil` when no field of the run emptied the Trash
    /// (divergence.md §39). It is not the transaction of the run, so the purge record never shares a transaction with
    /// a different field.
    private(set) var purgeTransaction: ULID?

    /// The source boards of a `collectBoards` field (divergence.md M9). The commit locks them with this board, checks
    /// under the lock that they did not change, and removes their `.kanban/` after the write.
    private(set) var collectedSources: [CollectedSource] = []

    /// The envelope values of the events of the run.
    private(set) var stamp: EventStamp

    /// The largest event id of the board at the start of the run, or `nil` for a board with no event. Each event that
    /// the run makes for the board has a larger id (divergence.md S3).
    let largestLiveID: ULID?

    /// The local ref of the session actor when it is a live actor of the graph at the start of the run, else `nil`.
    /// An `addTask` with no assignee assigns this actor (plan.md §6, "Assignees"). An actor that the call itself makes
    /// is not known before the call, so it is not assigned.
    let knownSessionActor: LocalRef?

    /// The other boards as the graph rules of a field read them: the related boards of the run, with the working
    /// graph of each board that the run changed (plan.md §3.3 rule 6, §6.6). ``runField(as:reading:_:)`` gives them
    /// to each field. A working copy that runs no field reads no other board.
    private(set) var otherBoards = RelatedBoards.unavailable

    /// The canonical paths of the repo directories of the other boards that a graph rule of a kept field read. The
    /// commit locks and checks these boards too (plan.md §5.4 steps 4.4 and 5.1).
    private(set) var readBoards: Set<String> = []

    /// The keys that the board had in this process before its current key (``CommitSession/formerKeys``). A field
    /// that keeps a patch records them as names of the board (divergence.md M9).
    let formerKeys: [String]

    /// Makes the working copy of a run.
    ///
    /// - Parameters:
    ///   - graph: The graph at the start of the run. Each node must be the fold of its events in `events`.
    ///   - events: The events of the graph, in the order of their ids.
    ///   - stamp: The envelope values of the events of the run. Its actor is the session actor.
    ///   - largest: The largest event id of the board, or `nil` for a board with no event. Each event that the run
    ///     makes for the board gets a larger id.
    ///   - formerKeys: The keys that the board had in this process before its current key. The default is none.
    ///   - held: The events of the live graph whose transaction is not complete. The default is none.
    init(
        graph: Graph,
        events: [Event],
        stamp: EventStamp,
        after largest: ULID?,
        formerKeys: [String] = [],
        held: [Event] = []
    ) {
        self.graph = graph
        self.formerKeys = formerKeys
        liveEvents = events
        heldEvents = held
        self.stamp = stamp
        self.stamp.advance(past: largest)
        largestLiveID = largest
        let isKnown = graph.isLive(ActorNode.self, for: stamp.actor)
        knownSessionActor = isKnown ? stamp.actor : nil
    }

    /// Runs one mutation field on the working copy (plan.md §5.4 step 4).
    ///
    /// The body works on a copy-on-write copy of the working copy. When the body returns, the copy becomes the
    /// working copy. When the body throws, the copy is discarded, so the field keeps none of its patches.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field, for the `ops` of the events, or `nil` for a
    ///     field that is not a public mutation (the internal `patch` mutation).
    ///   - boards: The other boards as the graph rules of the field read them.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules.
    /// - Returns: The value of the body.
    /// - Throws: The error of the body. Then the working copy does not change.
    mutating func runField<Value, Failure: Error>(
        as operation: String?,
        reading boards: RelatedBoards,
        _ body: (inout WorkingCopy) throws(Failure) -> Value
    ) throws(Failure) -> Value {
        var field = self
        field.otherBoards = boards
        let value = try body(&field)
        field.stamp.resume(stamp.txn)
        if let operation, field.kept.count > kept.count {
            field.operations.append(operation)
        }
        self = field
        return value
    }

    /// Runs one mutation field on the working copy of a different board of the call: a related board (plan.md
    /// §6.6, one transaction, many boards).
    ///
    /// The field continues the stamp of this working copy, so all patches of the call have one `txn` and their
    /// event ids increase over all boards. Each event id of the field is also larger than the largest event id of the
    /// other board (divergence.md S3). This working copy records the operation of the field, because it holds the
    /// `ops` of the full call. When the body throws, neither working copy changes.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field, for the `ops` of the events.
    ///   - other: The working copy of the board that the field changes.
    ///   - boards: The other boards as the graph rules of the field read them.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules.
    /// - Returns: The value of the body.
    /// - Throws: The error of the body. Then the two working copies do not change.
    mutating func runField<Value, Failure: Error>(
        as operation: String,
        on other: inout WorkingCopy,
        reading boards: RelatedBoards,
        _ body: (inout WorkingCopy) throws(Failure) -> Value
    ) throws(Failure) -> Value {
        var field = other
        field.stamp = stamp
        field.stamp.advance(past: other.largestLiveID)
        field.otherBoards = boards
        let value = try body(&field)
        field.stamp.resume(stamp.txn)
        if field.kept.count > other.kept.count {
            operations.append(operation)
        }
        stamp = field.stamp
        other = field
        return value
    }

    /// Mints the ULID of a new task or comment: its short id is unique among the tasks and the comments of the graph,
    /// live or tombstoned (plan.md §3.2, mint rule). A call that runs again after a changed log mints from the new
    /// live graph, so a node that a different process wrote keeps its short id (plan.md §5.4 step 5.2).
    ///
    /// - Returns: The ULID.
    mutating func mintULID() -> ULID {
        stamp.mintULID(avoiding: graph.shortIDs)
    }

    /// Tells if the log has the node of a ref: a live event or a kept event changed it.
    ///
    /// The graph alone does not tell this. The graph of a repo with no board log holds an empty board in memory.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: `true` when an event changed the node.
    func hasEvents(of ref: LocalRef) -> Bool {
        nodeEvents[ref] != nil || liveEvents.contains { event in event.patch.node == ref }
    }

    /// Records the other boards that a graph rule of the field read, so that the commit locks and checks them
    /// (plan.md §5.4 steps 4.4 and 5.1).
    ///
    /// - Parameter paths: The canonical paths of the repo directories of the boards.
    mutating func record(readBoards paths: Set<String>) {
        readBoards.formUnion(paths)
    }

    /// `true` when the run kept a patch of the board, or merged an event of a different board into it: the commit
    /// then locks, checks, and writes the board.
    var hasChanges: Bool {
        !kept.isEmpty || !merged.isEmpty
    }

    /// Tells if the run of this working copy writes: it kept a patch of this board or of a related board, or merged
    /// an event of a different board into this board. A run that writes commits the transaction of ``stamp``.
    ///
    /// - Parameter related: The working copy of each related board that the run changed.
    /// - Returns: `true` when the commit of the run writes a board.
    func writes(along related: some Sequence<RelatedWork>) -> Bool {
        hasChanges || related.contains(where: \.hasPatches)
    }

    /// `true` when the run kept a patch of this board in the transaction of the run, or merged an event into it.
    private var wroteInRunTransaction: Bool {
        kept.contains { event in event.txn == stamp.txn } || !merged.isEmpty
    }

    /// Gives the transaction of the response of the run (divergence.md §19): the transaction of the run when it
    /// wrote in this board or in a related board, else the transaction of the `emptyTrash` fields, of this board or of a
    /// related board, when only they wrote (divergence.md §39). It is the `txn` of the change in the feed.
    ///
    /// - Parameter related: The working copy of each related board that the run changed.
    /// - Returns: The transaction, or `nil` when the run wrote nothing.
    func writtenTransaction(along related: some Collection<RelatedWork>) -> ULID? {
        guard writes(along: related) else {
            return nil
        }
        let runWrote = wroteInRunTransaction || related.contains { board in board.work.wroteInRunTransaction }
        return runWrote ? stamp.txn : purgeTransaction ?? related.lazy.compactMap(\.work.purgeTransaction).first
    }

    /// Adds the events of other boards to the nodes of this board as they are (divergence.md M9, `collectBoards`), the
    /// same as a git union merge: each node folds again from its events and the new events, by event order. An event
    /// that the node already has adds nothing. The commit writes the new events with no change. Each event that the
    /// run makes after the merge has a larger id than each new event (divergence.md S3), so a later patch of the run
    /// wins over a merged event in the event order.
    ///
    /// - Parameter events: The events of the node logs of the other boards, in any order.
    /// - Throws: ``CallCancellation/cancelError`` when the task is cancelled before the merge of a node.
    mutating func merge(_ events: [Event]) throws(KanbanError) {
        for (ref, foreign) in OrderedDictionary(grouping: events, by: \.patch.node) {
            try CallCancellation.checkPoint()
            let current = self.events(of: ref)
            let known = Set(current)
            let added = OrderedSet(foreign.filter { event in !known.contains(event) }).elements
            guard !added.isEmpty else {
                continue
            }
            nodeEvents[ref] = graph.update(folding: current + added, for: ref)
            merged.append(contentsOf: added)
            stamp.advance(past: added.map(\.id).max())
        }
    }

    /// Records a source board of a `collectBoards` field, so that the commit locks it, checks it, and removes its
    /// `.kanban/` after the write (divergence.md M9).
    ///
    /// - Parameter source: The source board.
    mutating func record(collected source: CollectedSource) {
        collectedSources.append(source)
    }

    /// Applies one patch to the working copy (plan.md §5.4 steps 4.2 and 4.3).
    ///
    /// The patch keeps only the parts that change the node (``PatchInput/changes(afterFolding:)``). A patch that
    /// changes nothing is not kept. Else the working copy makes its event, folds the node again from all its events,
    /// and puts the new state in the slot of the node. Thus, the graph is the state that a replay after the commit
    /// gives.
    ///
    /// - Parameters:
    ///   - patch: The patch.
    ///   - time: The time of the change. It becomes the `at` of the event.
    ///   - target: The transaction that the patch reverses, for a patch of `undo` and `redo`. It becomes the
    ///     `undoes` of the event. The default is `nil`.
    /// - Throws: An ``EventError`` from the change of the patch. A valid patch gives no error.
    mutating func apply(_ patch: PatchInput, at time: DateTime, undoing target: ULID? = nil) throws(EventError) {
        let ref = patch.node
        let current = events(of: ref)
        guard let change = try patch.changes(afterFolding: current) else {
            return
        }
        let event = stamp.makeEvent(of: change, at: time, undoing: target)
        nodeEvents[ref] = graph.update(folding: current + [event], for: ref)
        kept.append(event)
    }

    /// Removes nodes from the board for good (divergence.md §39): applies one board patch that sets the `purged`
    /// record of the nodes (``PurgeRecord``), and removes each node from the working graph. The rest of the field is a
    /// transaction of its own: the transaction of the `emptyTrash` fields of the run. The commit appends the record,
    /// and then removes the log file of each node. An empty list changes nothing.
    ///
    /// The record of each node holds its applied and its held events, so a held transaction of a purged node and a node
    /// that stays still applies to the node that stays when its missing file comes.
    ///
    /// - Parameters:
    ///   - refs: The local refs of the nodes. Each one has events.
    ///   - time: The time of the change.
    /// - Throws: ``CallCancellation/cancelError`` when the task is cancelled before the record of a node is made: the
    ///   board patch is then not applied, so no node goes. An ``EventError`` from the change of the patch. A valid patch
    ///   gives no error.
    mutating func purge(_ refs: [LocalRef], at time: DateTime) throws {
        var nodes: [LocalRef: PurgedNode] = [:]
        for ref in refs {
            // The last place that a cancel can stop the purge: the record below is applied for all nodes together.
            try CallCancellation.checkPoint()
            nodes[ref] = PurgedNode(
                purging: events(of: ref) + heldEvents.filter { event in event.patch.node == ref })
        }
        guard !nodes.isEmpty else {
            return
        }
        if let purgeTransaction {
            stamp.resume(purgeTransaction)
        } else {
            purgeTransaction = stamp.startOwnTransaction()
        }
        try apply(PatchInput(node: .board, set: [PropertyName.purged: PurgeRecord.value(of: nodes)]), at: time)
        for ref in nodes.keys {
            graph.remove(nodeAt: ref)
            nodeEvents[ref] = []
            purged.insert(ref)
        }
    }

    /// Gives the current events of one node: the events of the run when the run changed the node, else the live
    /// events of the node.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The events of the node, in the order of their ids.
    private func events(of ref: LocalRef) -> [Event] {
        nodeEvents[ref] ?? liveEvents.filter { event in event.patch.node == ref }
    }
}

// MARK: - Commit session

/// The live graph of one board, and the commit path of the calls of the board (plan.md §5.4 steps 2 to 6).
///
/// Each run of a call gets a new working copy of the live graph. At the end of the run, a call that kept patches
/// commits them: under the lock of the board, the session compares the signature of each log file and the list of
/// node files with the live graph. When a log changed, the session applies the changed files to the live graph,
/// discards the working copy, and runs the call again. After ``maximumRuns`` changed runs, the call fails with
/// ``KanbanError/boardBusy(attempts:)``. Else the session appends the kept patches, records the new signatures, and
/// the working copy becomes the live graph.
struct CommitSession: Sendable {
    /// The largest number of runs of one call. Each run after the first comes from a log that changed before the
    /// commit (plan.md §5.4 step 5.2).
    static let maximumRuns = 5

    /// The live graph of the board.
    private(set) var live: LiveGraph

    /// The key of the board. It orders the locks (plan.md §5.4 step 5.1), and the engine resolves the board refs of
    /// the related boards with it (plan.md §6.6). It changes when git gives a new key for the board
    /// (``changeKey(to:)``).
    private(set) var key: BoardKey

    /// The keys that the board had in this process before its current key, in the order of the changes
    /// (divergence.md M9). Each write records them as names of the board
    /// (``WorkingCopy/recordBoardNames(currentKey:at:)``), so that a ref with an old key still names the board.
    private(set) var formerKeys: [BoardKey] = []

    /// The cursor of the change log of the board when the engine gave this session to a read
    /// (``BoardEngine/readSession()``, ``BoardEngine/readSessionHoldingGate()``), or `nil` for a session that no read
    /// took (KANBAN-7). ``source`` gives it to the read views.
    private(set) var changeCursor: String?

    /// The source of the transaction ULIDs and the event ids.
    private var ids: any ULIDSource

    /// The clock that gives the time of an empty board.
    private let clock: @Sendable () -> DateTime

    /// The ranked search over the tasks of the board. The session updates it after each change of the live graph.
    private let search: TaskSearch

    /// The writer of the appends of a commit to the logs of the board.
    fileprivate let writer: any EventLogWriter

    /// Makes the session of a loaded board. The session has no actor: each run gives the actor of its call, because
    /// the session views of many working directories share one board (divergence.md §16).
    ///
    /// - Parameters:
    ///   - live: The live graph of the board.
    ///   - key: The key of the board.
    ///   - ids: The source of the transaction ULIDs and the event ids.
    ///   - clock: The clock that gives the time of an empty board.
    ///   - search: The ranked search over the tasks of the board.
    ///   - writer: The writer of the appends of a commit to the logs of the board.
    init(
        of live: LiveGraph,
        inBoard key: BoardKey,
        mintingFrom ids: any ULIDSource,
        timedBy clock: @escaping @Sendable () -> DateTime,
        searchingWith search: TaskSearch,
        writingWith writer: any EventLogWriter
    ) {
        self.live = live
        self.key = key
        self.ids = ids
        self.clock = clock
        self.search = search
        self.writer = writer
    }

    /// Gives the board a new key, when git gives a key that is not the current key: for example after a `git init` in
    /// the folder of a board outside git, or after a new `origin` (divergence.md M9). The current key becomes a former
    /// key, and the next write records it as a name of the board. The same key changes nothing.
    ///
    /// - Parameter newKey: The key that git gives now.
    mutating func changeKey(to newKey: BoardKey) {
        guard newKey != key else {
            return
        }
        formerKeys.removeAll { former in former == newKey }
        formerKeys.append(key)
        key = newKey
    }

    /// Takes the key and the former keys of a different session of the same board. The engine calls it when a call or
    /// a batch gives a new session that it made from a copy of the session before a key change
    /// (``BoardEngine/replaceSession(with:)``), so that the key change stays.
    ///
    /// - Parameter other: The session whose key is current.
    mutating func takeKey(of other: CommitSession) {
        key = other.key
        formerKeys = other.formerKeys
    }

    /// Gives the live tasks of the board to the search (plan.md §6.4, life of the searcher). The searcher embeds again
    /// only the tasks that changed.
    func updateSearch() async {
        await search.update(from: BoardView(of: live.graph, inBoard: key.description))
    }

    /// Gives the changes of the live graph that added events since the last call, and forgets them: the commits of
    /// this process and the applies of changed files (plan.md §6.7).
    ///
    /// - Returns: The changes, in the order that they happened.
    mutating func takeLiveChanges() -> [LiveGraphChange] {
        live.takeChanges()
    }

    /// Applies one batch of the file watcher to the live graph, and then updates the search (plan.md §5.6, batch).
    ///
    /// A file whose signature equals the recorded signature is not read again: a write of this process, or a
    /// repeated event. A batch with no other file changes nothing, and the search does not change. A batch that holds
    /// a directory compares each node file of the board, and not only the paths of the batch: the `.kanban/`
    /// directory itself (FSEvents dropped events, or the directory appeared), or a node directory in it, for example
    /// `.kanban/tasks/` (a tool moved the whole directory, and FSEvents reported only the directory).
    ///
    /// - Parameter paths: The changed paths of the batch.
    /// - Returns: The node files that the apply read again, in the sort order of their refs. The list is empty when
    ///   no file changed.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read. Then the live
    ///   graph does not change.
    mutating func apply(watchedPaths paths: [URL]) async throws(EventLogError) -> [URL] {
        let log = live.log
        let isFullCheck = paths.contains { path in log.isBoardDirectory(at: path) || log.isNodeDirectory(at: path) }
        let refs = isFullCheck ? try live.changedRefs() : try live.changedRefs(among: paths)
        guard !refs.isEmpty else {
            return []
        }
        let files = refs.sorted().map(log.fileURL(for:))
        _ = try await live.apply(changedPaths: files)
        await updateSearch()
        return files
    }

    /// The root directory of the repo of the board.
    private var directory: URL {
        live.log.directory.deletingLastPathComponent()
    }

    /// The directory, the search, the events, and the cursor of the board, for its read views.
    var source: BoardSource {
        BoardSource(
            directory: directory,
            search: search,
            events: live.events,
            logs: live.logs,
            readiness: live.readiness,
            cursor: changeCursor
        )
    }

    /// Gives this session as a read at one cursor of the change log of the board (KANBAN-7).
    ///
    /// - Parameter cursor: The cursor of the change log at the read, or `nil` for a session that no read took.
    /// - Returns: The session with the cursor.
    func read(atCursor cursor: String?) -> CommitSession {
        var read = self
        read.changeCursor = cursor
        return read
    }

    /// The board as a read of a related board sees it: the live graph, with an empty board in memory when the board
    /// has no board node (plan.md §6.6, board name).
    var snapshot: KeyedBoard {
        snapshot(with: displayGraph)
    }

    /// Gives the board with one of its graphs: the key and the source of this session, and the graph.
    ///
    /// - Parameter graph: The graph of the board, for example the live graph, the graph before or after a change, or
    ///   the working graph of a run.
    /// - Returns: The board.
    func snapshot(with graph: Graph) -> KeyedBoard {
        KeyedBoard.make(key: key.description, graph: graph, source: source)
    }

    /// The live graph, with an empty board in memory with the name of the repo directory when the board has no board
    /// node.
    private var displayGraph: Graph {
        live.graph.withBoard(named: directory.lastPathComponent, at: clock())
    }

    /// Runs one call on a working copy of the live graph, and commits the patches that the call kept (plan.md §5.4).
    ///
    /// A call that keeps no patch writes nothing and takes no lock (plan.md §5.4 step 6). A run that finds a changed
    /// log discards its response, and the call runs again on the new live graph.
    ///
    /// Before the first run, the loader loads the related boards that the cross-board dependencies of the live graph
    /// name (plan.md §6.6). A run that asks for a related board that the loader did not load, for example a board
    /// ref of `Query.board` or a dependency that the run adds, discards its response: the loader loads the board,
    /// and the call runs again before it commits.
    ///
    /// A call that changes related boards (plan.md §6.6) commits all boards together: one lock of each changed
    /// board and of each board that a graph rule of the call read, in the sort order of the board key, one check of
    /// each of these boards under the locks, and then the append to each changed board. The engine gets the related
    /// sessions after each commit attempt.
    ///
    /// Before each commit attempt, the session gives the boards of the commit to `admit`. A session view that does not
    /// hold the serial gate of each of these boards throws there, takes the gates in a fixed order, and runs the call
    /// again (divergence.md §16, locks across boards).
    ///
    /// - Parameters:
    ///   - actor: The session actor: the actor of each event of the call.
    ///   - load: Loads the related boards of some requests, and gives the new related boards of the run. The value
    ///     must answer each request. The default loads no board, so the run reads no related board.
    ///   - store: Stores the sessions of the related boards that a commit attempt changed, and gives the new related
    ///     boards of the next run. The default stores nothing.
    ///   - admit: Gets the canonical paths of the repo directories of the boards of a commit attempt, before the
    ///     attempt, and throws when the caller cannot commit them now. The default admits each commit.
    ///   - check: Gets the response of a run that kept patches, as the last step before each commit attempt, and
    ///     throws when the call must not commit, for example for a cancel of its task (divergence.md §58). The commit
    ///     is then not made, and the call wrote nothing. The default lets each commit go on.
    ///   - call: Runs the call against the store of the working copy, and gives the response.
    /// - Returns: The response of the run that committed, or of the run that kept no patch.
    /// - Throws: ``KanbanError/boardBusy(attempts:)`` when a log changed before the commit of each of the
    ///   ``maximumRuns`` runs. Then the call wrote nothing. An ``EventLogError`` when a log file cannot be read,
    ///   locked, or written. An error of the loader. The error of `admit`. The error of `check`. The error of the
    ///   call.
    mutating func run<Response: Sendable>(
        actingAs actor: SessionActor,
        readingRelatedBoardsWith load: RelatedBoardLoad = { _, _ in .unavailable },
        storingRelatedBoardsWith store: RelatedBoardStore = { _, related in related },
        admittingCommitsWith admit: CommitAdmission = { _ in },
        checkingBeforeCommitWith check: (Response) throws -> Void = { _ in },
        _ call: @Sendable (BoardStore) async throws -> Response
    ) async throws -> Response {
        var related = try await loadInitialRelatedBoards(with: load)
        for _ in 1...Self.maximumRuns {
            let (response, work, relatedWork) = try await runReading(
                &related,
                actingAs: actor,
                loadingWith: load,
                call
            )
            guard work.writes(along: relatedWork) else {
                return response
            }
            let readOnlyWork = readOnlyWork(of: work, along: relatedWork, in: related)
            let boards = relatedWork + readOnlyWork
            try await admit(Set(boards.map(\.path)).union([directory.canonicalPath]))
            try check(response)
            let attempt = try await commit(work, along: boards)
            await updateSearch()
            related = await store(attempt.relatedSessions, related)
            if case .committed = attempt {
                return response
            }
        }
        throw KanbanError.boardBusy(attempts: Self.maximumRuns)
    }

    /// Runs one query on a working copy of this session, and commits nothing (divergence.md §59). The session is a
    /// snapshot of the board that the engine gave for a read that holds no gate (``BoardEngine/readSession()``), so
    /// the run neither locks a log nor writes a file, and the caller does not give the session back to the engine.
    ///
    /// The related boards load as for a run of a mutation: before the run for the cross-board dependencies of the
    /// snapshot, and again for each request that the run adds. Each load reads the session that the change log of its
    /// board holds, so the call holds the gate of no board.
    ///
    /// - Parameters:
    ///   - actor: The session actor of the call.
    ///   - load: Loads the related boards of some requests, and gives the new related boards of the run.
    ///   - call: Runs the query against the store of the working copy, and gives the response.
    /// - Returns: The response of the run.
    /// - Throws: ``QueryWrote`` when the run kept a patch: no field of a query writes, and the caller must run the
    ///   document again with the gate. An error of the loader. The error of the call.
    mutating func runQuery<Response: Sendable>(
        actingAs actor: SessionActor,
        readingRelatedBoardsWith load: RelatedBoardLoad,
        _ call: @Sendable (BoardStore) async throws -> Response
    ) async throws -> Response {
        var related = try await loadInitialRelatedBoards(with: load)
        let (response, work, relatedWork) = try await runReading(&related, actingAs: actor, loadingWith: load, call)
        guard !work.writes(along: relatedWork) else {
            throw QueryWrote()
        }
        return response
    }

    /// Loads the related boards that the cross-board dependencies of the live graph name, before the first run of a
    /// call. A run that commits and a run that only reads load the same boards here.
    ///
    /// - Parameter load: Loads the related boards of some requests.
    /// - Returns: The related boards with an answer for each request of the live graph.
    /// - Throws: An error of the loader.
    private func loadInitialRelatedBoards(with load: RelatedBoardLoad) async throws -> RelatedBoards {
        let requests = RelatedBoards.loadable.crossBoardRequests(of: live.graph, inBoard: key.description)
        return try await load(.loadable, requests)
    }

    /// Runs one call on a new working copy, and runs it again while the run asks for related boards that the
    /// related boards of the run do not answer.
    ///
    /// Each load answers each request of the run, so each run after a load reads more boards than the run before.
    /// A run that is the same as the run before asks for nothing new, so the loop ends.
    ///
    /// - Parameters:
    ///   - related: The related boards of the run. The loop gives the related boards of the last run back.
    ///   - actor: The write actor of the call. Each run writes as the actor node of the actor in the graph of the
    ///     board (``SessionActor/resolved(in:)``): the actor of each event of the call.
    ///   - load: Loads the related boards of some requests.
    ///   - call: Runs the call against the store of the working copy, and gives the response.
    /// - Returns: The response, the working copy, and the working copy of each related board that the last run
    ///   changed, in the sort order of the path of the repo directory.
    /// - Throws: An error of the loader, or the error of the call.
    private mutating func runReading<Response: Sendable>(
        _ related: inout RelatedBoards,
        actingAs actor: SessionActor,
        loadingWith load: RelatedBoardLoad,
        _ call: @Sendable (BoardStore) async throws -> Response
    ) async throws -> (response: Response, work: WorkingCopy, relatedWork: [RelatedWork]) {
        while true {
            let actor = actor.resolved(in: displayGraph)
            let store = BoardStore(
                working: makeWorkingCopy(stampedBy: makeStamp(actingAs: actor)),
                boardKey: key.description,
                actingAs: actor,
                from: source,
                reading: related
            )
            let response = try await call(store)
            let work = await store.work
            let relatedWork = await store.relatedWork.values.sorted { lhs, rhs in lhs.path < rhs.path }
            ids = work.stamp.ids
            let changed = related.with(working: relatedWork)
            let crossBoard = changed.crossBoardRequests(of: work.graph, inBoard: key.description)
            let requests = await store.requests.union(crossBoard)
            guard !related.satisfies(requests) else {
                return (response, work, relatedWork)
            }
            related = try await load(related, requests)
            guard related.satisfies(requests) else {
                assertionFailure("The loader of the related boards did not answer the requests \(requests)")
                Log.kanban.error("The loader of the related boards did not answer each request; the run stays")
                return (response, work, relatedWork)
            }
        }
    }

    /// Gives a working copy with no patch of each related board that a graph rule of a run read and that the run
    /// did not change, so that the commit locks and checks the board too (plan.md §5.4 steps 4.4 and 5.1).
    ///
    /// - Parameters:
    ///   - work: The working copy of the current board at the end of the run.
    ///   - changed: The working copy of each related board that the run changed.
    ///   - related: The related boards of the run.
    /// - Returns: The working copies, in the sort order of the path of the repo directory.
    private func readOnlyWork(
        of work: WorkingCopy,
        along changed: [RelatedWork],
        in related: RelatedBoards
    ) -> [RelatedWork] {
        let known = Set(changed.map(\.path)).union([directory.canonicalPath])
        return work.boardsRead(along: changed).subtracting(known).sorted().compactMap { path in
            guard let session = related.session(atPath: path) else {
                assertionFailure("A graph rule read the board at \(path), and the engine did not load it")
                Log.kanban.error(
                    "A graph rule read a board that the engine did not load",
                    metadata: ["path": "\(path)"]
                )
                return nil
            }
            return RelatedWork(path: path, session: session, work: session.makeWorkingCopy(stampedBy: work.stamp))
        }
    }

    /// Makes the stamp of a new run of a call on this board: its transaction ULID and each event id are larger than
    /// the largest event id of the board (divergence.md S3).
    ///
    /// - Parameter actor: The session actor: the actor of each event of the call.
    /// - Returns: The stamp.
    private func makeStamp(actingAs actor: SessionActor) -> EventStamp {
        EventStamp(actingAs: actor.ref, mintingFrom: ids, after: live.largestEventID)
    }

    /// Makes a working copy of the live graph, with an empty board in memory when the board has no board node.
    ///
    /// - Parameter stamp: The envelope values of the events of the run. A working copy of a related board gets the
    ///   stamp of the run, so that its patches continue the transaction of the call. Each event that the run makes
    ///   for this board gets an id larger than the largest event id of the board.
    /// - Returns: The working copy.
    func makeWorkingCopy(stampedBy stamp: EventStamp) -> WorkingCopy {
        WorkingCopy(
            graph: displayGraph,
            events: live.events,
            stamp: stamp,
            after: live.largestEventID,
            formerKeys: formerKeys.map(\.description),
            held: live.heldEvents
        )
    }

    /// Writes the kept patches of a run under the locks of the boards that the run changed or read for a graph rule
    /// (plan.md §5.4 step 5).
    ///
    /// The commit locks each of these boards in the sort order of the board key. Under the locks, it compares the
    /// signatures of the log files of each locked board with its live graph. When a log of one board changed, the
    /// commit applies the changed files to the live graph of each locked board and writes nothing. Else it appends
    /// the kept patches of each changed board with the `ops` of the full call and the keys of the other changed
    /// boards, and each working copy becomes the live graph of its board. When an append fails, the commit appends
    /// the abort record of its transaction to each log file that it began to write, and no live graph changes.
    ///
    /// A run of `collectBoards` also gives source boards (divergence.md M9). The commit locks them with the other
    /// boards, in the same order. A source whose node files changed after the run read them counts as a changed log,
    /// so the call runs again and reads the source again. After each append succeeds, with the fsync of each of its
    /// lines, the commit removes the `.kanban/` of each source, while it still holds the locks. Thus a crash before
    /// the removal leaves each source as it was, and a crash after it leaves each event in the target.
    ///
    /// - Parameters:
    ///   - work: The working copy of the current board at the end of the run.
    ///   - related: The working copy of each related board that the run changed or read for a graph rule.
    /// - Returns: The result: the patches are written, or a log changed and the call must run again. The result
    ///   holds the session of each related board after the attempt.
    /// - Throws: An ``EventLogError`` when a log file cannot be read, locked, or written. Then each log file that the
    ///   commit began to write ends with the abort record of the transaction, replay skips the transaction, and no
    ///   live graph changes.
    private mutating func commit(
        _ work: WorkingCopy,
        along related: [RelatedWork]
    ) async throws(EventLogError) -> CommitAttempt {
        let reads = work.boardsRead(along: related)
        var writes = [BoardWrite(key: key, path: directory.canonicalPath, live: live, work: work, writer: writer)]
            + related.map(\.boardWrite)
        let lockedBoards = writes.indices.filter { index in
            writes[index].hasPatches || reads.contains(writes[index].path)
        }
        let sources = writes.flatMap(\.work.collectedSources)
        let lock = try await EventLog.lock(
            sortedByKey: lockedBoards.map { index in writes[index].lockEntry } + writes.flatMap(\.collectedLocks)
        )
        var isLogChanged = try sources.map { source throws(EventLogError) in try !source.isUnchanged() }.contains(true)
        for index in lockedBoards {
            let isChanged = try await writes[index].applyChangedFiles()
            isLogChanged = isLogChanged || isChanged
        }
        if !isLogChanged {
            try Self.append(&writes, recording: Array(work.operations))
            for source in sources {
                source.removeBoardDirectory()
            }
            await Self.applyRemoval(of: sources, to: &writes)
        }
        lock.unlock()
        live = writes[0].live
        let sessions = Dictionary(
            uniqueKeysWithValues: zip(related, writes.dropFirst()).map { board, write in
                (board.path, board.session.replacing(live: write.live))
            }
        )
        return isLogChanged ? .logChanged(sessions) : .committed(sessions)
    }

    /// Applies the removal of the `.kanban/` of each source of a `collectBoards` field to the live graph of each board
    /// of the commit at the folder of the source (divergence.md M9). The engine of that board then holds no event of
    /// the removed board after the commit, and its file watcher finds no change for the removal. A board whose folder
    /// cannot be read keeps its live graph: the removal records the fault with swift-log, and the watcher applies the
    /// removal later.
    ///
    /// - Parameters:
    ///   - sources: The source boards. The commit removed the `.kanban/` of each of them.
    ///   - writes: The boards of the commit. Each board at the folder of a source gets its new live graph.
    private static func applyRemoval(of sources: [CollectedSource], to writes: inout [BoardWrite]) async {
        let roots = Set(sources.map(\.root.canonicalPath))
        for index in writes.indices where roots.contains(writes[index].path) {
            do {
                _ = try await writes[index].applyChangedFiles()
            } catch {
                Log.kanban.error(
                    "collectBoards removed the .kanban folder of a source and cannot read the folder again",
                    metadata: ["path": "\(writes[index].path)", "error": "\(error)"]
                )
            }
        }
    }

    /// Appends the kept patches of each changed board, and then makes each working copy the live graph of its board
    /// (plan.md §5.4 steps 5.3 to 5.5). No live graph changes until each append of each board succeeds.
    ///
    /// When an append or the read of a new signature fails, the commit aborts its transaction while it holds the
    /// locks (``abort(_:)``): each log file that it began to write gets the abort record of the transaction, and no
    /// live graph changes. Replay then skips each line of the transaction. No log file shrinks.
    ///
    /// Each append calls fsync after each line that it writes (divergence.md Q23). Each line records the local refs of
    /// the files of its board that the transaction writes, so that a load after a crash between two files does not
    /// apply a part of the transaction.
    ///
    /// When each board has its new live graph, the commit removes the log file of each node that an `emptyTrash` field
    /// purged (divergence.md §39). The purge record is then on the disk, so a crash before a removal leaves a file that
    /// the load reads as purged.
    ///
    /// - Parameters:
    ///   - writes: The boards of the commit. Each changed board gets its new live graph.
    ///   - operations: The names of the public mutations of the full call.
    /// - Throws: The ``EventLogError`` of the append or the signature read that failed, after the abort records.
    private static func append(_ writes: inout [BoardWrite], recording operations: [String]) throws(EventLogError) {
        let changedBoards = writes.indices.filter { index in writes[index].hasPatches }
        let keys = changedBoards.map { index in writes[index].key.description }
        var touched: [TouchedLog] = []
        do throws(EventLogError) {
            let written = try changedBoards.map { index throws(EventLogError) in
                try writes[index].append(recording: operations, changing: keys, touching: &touched)
            }
            var adopted = writes
            for (index, events) in zip(changedBoards, written) {
                try adopted[index].adopt(writing: events)
            }
            writes = adopted
        } catch {
            abort(touched)
            throw error
        }
        for index in changedBoards {
            writes[index].removePurgedLogs()
        }
    }

    /// Aborts the transaction of a failed commit (plan.md §5.4 step 5.5): appends the abort record of the transaction
    /// to each log file that the commit began to write. No file is cut, rewritten, or removed.
    ///
    /// A record that cannot be written does not stop the records of the other files. The failure is recorded with
    /// swift-log. The transaction check at load (``IncompleteTransactions``) is then the fallback: it holds the
    /// transaction when one of the files that its lines name has no line of it.
    ///
    /// - Parameter touched: Each log file that the commit began to write.
    private static func abort(_ touched: [TouchedLog]) {
        for log in touched {
            do {
                try log.appendAbort()
            } catch {
                Log.kanban.error(
                    "A failed commit cannot append the abort record of its transaction",
                    metadata: ["path": "\(log.file.path)", "txn": "\(log.txn.ulidString)", "error": "\(error)"]
                )
            }
        }
    }

    /// Gives this session with a different live graph.
    ///
    /// - Parameter newLive: The live graph after a commit attempt.
    /// - Returns: The session with the live graph.
    private func replacing(live newLive: LiveGraph) -> CommitSession {
        var session = self
        session.live = newLive
        return session
    }
}

/// The result of one commit attempt of a call (plan.md §5.4 step 5). Each case holds the session of each related
/// board that the run changed, after the attempt, by the canonical path of its repo directory.
private enum CommitAttempt {
    /// The patches are written, and each working copy is the live graph of its board.
    case committed([String: CommitSession])

    /// A log changed after the live graph read it. The changed files are applied, and the call must run again.
    case logChanged([String: CommitSession])

    /// The session of each related board that the run changed, after the attempt.
    var relatedSessions: [String: CommitSession] {
        switch self {
        case .committed(let sessions), .logChanged(let sessions): sessions
        }
    }
}

/// One board of a commit: its key, its repo directory, its live graph, and the working copy of the run (plan.md §5.4
/// step 5).
private struct BoardWrite {
    /// The key of the board.
    let key: BoardKey

    /// The canonical path of the repo directory of the board.
    let path: String

    /// The live graph of the board.
    var live: LiveGraph

    /// The working copy of the board at the end of the run.
    let work: WorkingCopy

    /// The writer of the appends to the logs of the board.
    let writer: any EventLogWriter

    /// `true` when the run kept a patch of the board or merged an event into it, so the commit locks, checks, and
    /// writes the board.
    var hasPatches: Bool {
        work.hasChanges
    }

    /// The key and the event log of the board, for the lock of many boards.
    var lockEntry: (key: BoardKey, value: EventLog) {
        (key, live.log)
    }

    /// The key and the event log of each source board of a `collectBoards` field of the board, for the lock of many
    /// boards (divergence.md M9). A source with no board ID takes the key of this board.
    var collectedLocks: [(key: BoardKey, value: EventLog)] {
        work.collectedSources.map { source in source.lockEntry(besides: key) }
    }

    /// Applies the log files of the board that changed after the live graph read them (plan.md §5.4 step 5.2).
    ///
    /// - Returns: `true` when a file changed. The changed files are then applied to the live graph.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a directory or a file cannot be read.
    mutating func applyChangedFiles() async throws(EventLogError) -> Bool {
        let changed = try live.changedRefs()
        guard !changed.isEmpty else {
            return false
        }
        _ = try await live.apply(changedPaths: changed.map(live.log.fileURL(for:)))
        return true
    }

    /// The local refs of the nodes whose log files the kept patches of the board append to.
    private var keptNodes: [ULID: Set<LocalRef>] {
        Dictionary(grouping: work.kept, by: \.txn).mapValues { events in Set(events.map(\.patch.node)) }
    }

    /// Gives the `ops` and the keys of the other boards of the events of one transaction of the run: the `emptyTrash`
    /// transaction names only `emptyTrash` and only this board (divergence.md §39), and the transaction of the run
    /// names each other public mutation of the full call.
    ///
    /// - Parameters:
    ///   - txn: The transaction of the events.
    ///   - operations: The names of the public mutations of the full call.
    ///   - keys: The keys of all boards that the call changed.
    /// - Returns: The `ops` and the keys of the events.
    private func envelope(
        of txn: ULID,
        recording operations: [String],
        changing keys: [String]
    ) -> (operations: [String], keys: [String]) {
        guard txn == work.purgeTransaction else {
            return (operations.filter { operation in operation != MutationName.emptyTrash }, keys)
        }
        return ([MutationName.emptyTrash], [key.description])
    }

    /// Appends the kept patches of the board, and the events that a `collectBoards` field merged into the board, to
    /// their node logs (plan.md §5.4 step 5.3, divergence.md M9). The live graph does not change:
    /// ``adopt(writing:)`` changes it after each append of each board succeeds.
    ///
    /// Each kept patch records the sorted local refs of the log files of the board that the kept patches of its
    /// transaction write (divergence.md Q23). The patches of an `emptyTrash` field are a transaction of their own, with
    /// the `ops` `emptyTrash` only (divergence.md §39). A merged event keeps its own transaction, its `ops`, and its own `files` value, so the list
    /// of the transaction does not name a file that holds only merged events. Its line also names the transaction of
    /// the call as ``Event/copiedBy``, so that the abort record of the call drops the line too. The returned events
    /// do not hold that value: they are the events that a read of the files gives.
    ///
    /// The purge line of an `emptyTrash` transaction goes last, in an append of its own, after each other line of the
    /// run (divergence.md §39). So a crash before it leaves no purge on the disk, and the purge is on the disk only when
    /// each line of the run is, for example the line that moved a purged task to the Trash.
    ///
    /// Before the append to each file, the file goes into `touched`, so that a failed commit aborts its transaction in
    /// each file that it began to write, also in the file whose append failed.
    ///
    /// - Parameters:
    ///   - operations: The names of the public mutations of the full call.
    ///   - keys: The keys of all boards that the call changed. Each event records the keys of the other boards.
    ///   - touched: The log files that the commit began to write. The call adds each file of this board.
    /// - Returns: The written events, in the order of their ids.
    /// - Throws: An ``EventLogError`` when a log file cannot be written.
    func append(
        recording operations: [String],
        changing keys: [String],
        touching touched: inout [TouchedLog]
    ) throws(EventLogError) -> [Event] {
        let files = keptNodes.mapValues(Event.sortedFiles)
        let recorded = work.kept.map { event in
            let envelope = envelope(of: event.txn, recording: operations, changing: keys)
            return event.recording(operations: envelope.operations, changing: envelope.keys, inBoard: key.description)
                .recording(sortedFiles: files[event.txn] ?? [])
        }
        let copies = work.merged.map { event in event.copied(by: work.stamp.txn) }
        let isPurgeLine = { (event: Event) in event.txn == work.purgeTransaction && event.patch.node == .board }
        let runLines = OrderedDictionary(grouping: (copies + recorded).filter { event in !isPurgeLine(event) }, by: \.patch.node)
        let purgeLines = recorded.filter(isPurgeLine)
        let appends = runLines.map { ref, lines in (ref, lines) } + (purgeLines.isEmpty ? [] : [(LocalRef.board, purgeLines)])
        for (ref, lines) in appends {
            let transactions = OrderedSet(lines.map(\.txn).map { txn in txn == work.purgeTransaction ? txn : work.stamp.txn })
            touched += transactions.map { txn in TouchedLog(ref: ref, log: live.log, txn: txn, writer: writer) }
            try writer.append(contentsOf: lines, toLogOf: ref, in: live.log)
        }
        return (work.merged + recorded).sorted { lhs, rhs in lhs.id < rhs.id }
    }

    /// Makes the working copy the live graph, and records the new signature of each log file that the commit
    /// appended to (plan.md §5.4 step 5.4).
    ///
    /// - Parameter written: The events that ``append(recording:changing:touching:)`` wrote.
    /// - Throws: ``EventLogError/fileSystem(path:detail:)`` when a log file cannot be read. Then the live graph does
    ///   not change.
    mutating func adopt(writing written: [Event]) throws(EventLogError) {
        try live.adopt(work.graph, writing: written, purging: work.purged)
    }

    /// Removes the log file of each node that the run removed for good (divergence.md §39). The commit calls it after
    /// the purge record is on the disk, so a file that a removal leaves is read as purged (the purge wins). A file
    /// that cannot be removed is recorded with swift-log, and the call goes on with the next file.
    func removePurgedLogs() {
        for ref in work.purged.sorted() {
            do {
                try writer.removeLog(of: ref, in: live.log)
            } catch {
                Log.kanban.error(
                    "emptyTrash cannot remove the log file of a purged node; the load reads it as purged",
                    metadata: ["node": "\(ref)", "error": "\(error)"]
                )
            }
        }
    }
}

/// One log file that a commit began to write: a file that gets the abort record of the transaction when the commit
/// fails (plan.md §5.4 step 5.5).
private struct TouchedLog {
    /// The local ref of the node of the file.
    let ref: LocalRef

    /// The event log of the board of the file.
    let log: EventLog

    /// The transaction ULID of the commit.
    let txn: ULID

    /// The writer of the appends to the logs of the board.
    let writer: any EventLogWriter

    /// The log file.
    var file: URL {
        log.fileURL(for: ref)
    }

    /// Appends the abort record of the transaction to the file.
    ///
    /// - Throws: The ``EventLogError`` of the writer when the record cannot be written.
    func appendAbort() throws(EventLogError) {
        try writer.appendAbort(of: txn, toLogOf: ref, in: log)
    }
}

// MARK: - Related work

/// The working copy of one related board that a run changes, or that a graph rule of the run reads (plan.md §5.4,
/// §6.6).
struct RelatedWork: Sendable {
    /// The canonical path of the repo directory of the board.
    let path: String

    /// The session of the board at the start of the run: its live graph and its key.
    let session: CommitSession

    /// The working copy of the board.
    var work: WorkingCopy

    /// `true` when the run kept a patch of the board or merged an event into it.
    var hasPatches: Bool {
        work.hasChanges
    }

    /// The board as the reads of the run see it now: the working graph.
    var snapshot: KeyedBoard {
        session.snapshot(with: work.graph)
    }

    /// The board as the commit writes it.
    fileprivate var boardWrite: BoardWrite {
        BoardWrite(key: session.key, path: path, live: session.live, work: work, writer: session.writer)
    }
}

extension WorkingCopy {
    /// Gives the other boards that a graph rule of the run read: in this working copy, or in the working copy of a
    /// related board of the run.
    ///
    /// - Parameter related: The working copy of each related board of the run.
    /// - Returns: The canonical paths of the repo directories of the boards.
    fileprivate func boardsRead(along related: [RelatedWork]) -> Set<String> {
        related.reduce(readBoards) { reads, board in reads.union(board.work.readBoards) }
    }
}

extension Event {
    /// Gives this event with the `ops` and the `boards` of the full call (plan.md §5.1). The `boards` value holds the
    /// sorted keys of the other boards that the call changes, or `nil` when the call changes one board.
    ///
    /// - Parameters:
    ///   - operations: The names of the public mutations of the call.
    ///   - keys: The keys of all boards that the call changes.
    ///   - key: The key of the board of the log of the event. The `boards` value does not hold it.
    /// - Returns: The event with the operations and the boards, and the same other values.
    func recording(operations: [String], changing keys: [String], inBoard key: String) -> Event {
        let others = Set(keys).subtracting([key]).sorted()
        return Event(
            id: id,
            txn: txn,
            ops: operations,
            at: at,
            actor: actor,
            boards: others.isEmpty ? nil : others,
            undoes: undoes,
            files: files,
            patch: patch
        )
    }
}

extension Graph {
    /// The short ids of the tasks and the comments of the graph, live or tombstoned.
    fileprivate var shortIDs: Set<ShortID> {
        Set(
            allSlots.compactMap { slot in
                (node(at: slot)?.state as? any ULIDNodeState).map { state in ShortID(of: state.id) }
            }
        )
    }

    /// Gives the graph with a board node. A graph that has no board node (a repo with no `.kanban/`, or no
    /// `board.jsonl`) gets an empty board in memory only, with the default columns that the auto-init of the first
    /// mutation writes. Thus a read shows the columns that a task can go to. No file is written.
    ///
    /// - Parameters:
    ///   - name: The name of the empty board: the name of the repo directory.
    ///   - time: The `created` and `updated` time of the empty board and its columns.
    /// - Returns: This graph when it has a board node, else this graph with the empty board.
    fileprivate func withBoard(named name: String, at time: DateTime) -> Graph {
        guard boardNode == nil else {
            return self
        }
        var graph = self
        let fields = NodeFields(created: time, updated: time)
        graph.update(with: .board(BoardNode(fields: fields, name: name)))
        for (order, column) in DefaultColumn.all.enumerated() where graph.slot(for: .column(slug: column.slug)) == nil {
            graph.update(with: .column(ColumnNode(slug: column.slug, fields: fields, name: column.name, order: order)))
        }
        return graph
    }
}
