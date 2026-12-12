import FoundationModelsExtras
import Synchronization

/// A cursor of a change log that a reader still needs the changes after (card ^w7qcgdy, divergence.md §60): the cursor
/// that a live subscriber holds, or the cursor of a read in flight.
///
/// The cursor of the toolkit `ChangeLog` is opaque, so two cursors compare only through their ``ChangeLogPosition``.
struct HeldCursor: Sendable {
    /// The cursor text, for `ChangeLog.dropEntries(through:)`.
    let cursor: String

    /// The position of the cursor in its log, to compare it with the position of another cursor.
    let position: ChangeLogPosition

    /// Holds a cursor.
    ///
    /// - Parameter cursor: The cursor text.
    /// - Returns: The held cursor, or `nil` when the text is not a cursor of a ``ChangeLog``: no log can resume it, so
    ///   it needs no change.
    init?(cursor: String) {
        guard let position = ChangeLogPosition(cursor: cursor) else {
            return nil
        }
        self.cursor = cursor
        self.position = position
    }

    /// Gives the oldest of some held cursors that the log of one run can still resume: a cursor at or before the newest
    /// position of that run. A cursor of another run, or after the newest change, is left out: the log cannot resume
    /// it, so a drop through the oldest of the others is safe for it.
    ///
    /// - Parameters:
    ///   - cursors: The held cursors.
    ///   - newest: The position of the newest change of the log.
    /// - Returns: The oldest cursor, or `nil` when no cursor is left.
    static func oldest(of cursors: [HeldCursor], notAfter newest: ChangeLogPosition) -> HeldCursor? {
        cursors
            .filter { held in held.position.isAtOrBefore(newest) == true }
            .reduce(nil) { (oldest: HeldCursor?, held) in
                guard let oldest, oldest.position.isAtOrBefore(held.position) == true else {
                    return held
                }
                return oldest
            }
    }
}

/// The cursor of one subscriber in the change log of its feed, behind a lock. The feed keeps each change after the
/// oldest cursor of its live subscribers (``ChangeFeed/dropReadChanges()``), so the cursor stays before each change
/// that the subscriber still needs, and moves over each change that it does not need (card ^wx6nhha).
///
/// A subscriber needs a change when its filter keeps it and its stream did not get its event yet. So the cursor is
///
/// - the cursor of the change whose event the stream got last, while a change that the filter keeps waits for its
///   event: the stream gets that event next, and each later change is behind it;
/// - the cursor of the newest change that the log took, when no such change waits: the filter left out each change
///   after the last event, so the subscriber needs none of them.
///
/// The cursor moves forward only, and only while a run of the relay reads the log (``beginRun()``) and the run armed
/// (``PositionRun/arm(through:)``): before that, the replay of the log may still hold a change that the filter keeps.
final class SubscriberPosition: Sendable {
    /// The state of the position.
    private struct State {
        /// The held cursor, or `nil` when the subscriber needs no change of the log: it resumes after a text that is
        /// no cursor, and its stream ends with `RESYNC_REQUIRED`.
        var held: HeldCursor?

        /// The cursor of the newest change that the log took, as far as this position knows.
        var newest: HeldCursor?

        /// The number of changes that the filter keeps, that the log took, and whose event the stream did not get yet.
        var pending = 0

        /// The number of the run that reads the log now.
        var generation = 0

        /// `true` when the run that reads the log now has seen each change that the log took before it started.
        var isArmed = false

        /// Moves the held cursor to the newest cursor when no change that the filter keeps waits.
        mutating func settle() {
            guard isArmed, pending == 0, let held, let newest,
                held.position.isAtOrBefore(newest.position) == true
            else {
                return
            }
            self.held = newest
        }

        /// Records the cursor of a change that the log took, when it is newer than the newest that the position knows.
        ///
        /// - Parameter cursor: The cursor.
        mutating func see(_ cursor: HeldCursor) {
            guard let newest, let isOrdered = newest.position.isAtOrBefore(cursor.position) else {
                self.newest = cursor
                return
            }
            self.newest = isOrdered ? cursor : newest
        }
    }

    /// The state, behind a lock.
    private let state = Mutex(State())

    /// The held cursor, or `nil` when the subscriber needs no change.
    var current: HeldCursor? {
        state.withLock { state in state.held }
    }

    /// Sets the cursor of the start of the subscriber, or of its start in a new feed. The position is not armed until a
    /// run of the relay arms it. The run that came before no longer counts or delivers, as with ``beginRun()``: the
    /// old relay may still read the log of the old feed.
    ///
    /// - Parameter cursor: The held cursor, or `nil` when the subscriber needs no change.
    func set(_ cursor: HeldCursor?) {
        state.withLock { state in
            state.generation += 1
            state.held = cursor
            state.newest = cursor
            state.pending = 0
            state.isArmed = false
        }
    }

    /// Starts a run of the relay on the log: the changes that the filter keeps, which the run counts, are those of the
    /// log that the new stream reads. The run that came before no longer counts or delivers.
    ///
    /// - Returns: The run.
    func beginRun() -> PositionRun {
        state.withLock { state in
            state.generation += 1
            state.pending = 0
            state.isArmed = false
            return PositionRun(position: self, generation: state.generation)
        }
    }

    /// Tells the position that the log took a change: the feed calls it for each live subscriber, after each append.
    ///
    /// - Parameter cursor: The cursor of the change.
    func appended(through cursor: String) {
        guard let appended = HeldCursor(cursor: cursor) else {
            return
        }
        state.withLock { state in
            state.see(appended)
            state.settle()
        }
    }

    /// Counts a change that the filter keeps, in a run.
    fileprivate func keep(inRun generation: Int) {
        state.withLock { state in
            guard state.generation == generation else {
                return
            }
            state.pending += 1
        }
    }

    /// Arms a run: it has seen each change that the log took before it started.
    fileprivate func arm(through cursor: String, inRun generation: Int) {
        state.withLock { state in
            guard state.generation == generation else {
                return
            }
            state.isArmed = true
            if let seen = HeldCursor(cursor: cursor) {
                state.see(seen)
            }
            state.settle()
        }
    }

    /// Moves the cursor to a change whose event the stream got, or that the stream passed.
    fileprivate func delivered(at cursor: String, inRun generation: Int) {
        state.withLock { state in
            guard state.generation == generation, let delivered = HeldCursor(cursor: cursor) else {
                return
            }
            state.pending = max(state.pending - 1, .zero)
            state.held = delivered
            state.see(delivered)
            state.settle()
        }
    }
}

/// One run of the relay of a subscriber on a change log: the calls that the run makes on the position of the
/// subscriber. A call of a run that a new run replaced does nothing (``SubscriberPosition/beginRun()``).
struct PositionRun: Sendable {
    /// The position of the subscriber.
    fileprivate let position: SubscriberPosition

    /// The number of the run.
    fileprivate let generation: Int

    /// Counts a change that the filter of the subscriber keeps and that the stream did not get yet. The log asks the
    /// filter for each change that it replays and for each change that it takes, in order.
    func keep() {
        position.keep(inRun: generation)
    }

    /// Arms the run: it has seen each change that the log took before the relay started, and the filter counted each
    /// one that it keeps.
    ///
    /// - Parameter cursor: The cursor of the newest change of the log now.
    func arm(through cursor: String) {
        position.arm(through: cursor, inRun: generation)
    }

    /// Moves the cursor to a change that the relay got from the log, after its event went to the stream, or when the
    /// subscriber gets no event for it.
    ///
    /// - Parameter cursor: The cursor of the change.
    func delivered(at cursor: String) {
        position.delivered(at: cursor, inRun: generation)
    }
}

/// The reads in flight of one feed, each with the cursor that it gave to its caller: a query, a mutation, or the start
/// of a subscription. The caller may subscribe after that cursor when the read ends, so the log keeps each change
/// after the cursor until then (card ^w7qcgdy).
final class ReadHolds: Sendable {
    /// The holds by id, and the id of the next hold.
    private struct State {
        var nextID = 0
        var byID: [Int: HeldCursor] = [:]
    }

    /// The holds, behind a lock.
    private let state = Mutex(State())

    /// The cursors of the reads in flight.
    var cursors: [HeldCursor] {
        state.withLock { state in Array(state.byID.values) }
    }

    /// Adds a hold.
    ///
    /// - Parameter cursor: The cursor of the read.
    /// - Returns: The id of the hold, or `nil` when the text is no cursor: that read holds nothing.
    func add(_ cursor: String) -> Int? {
        guard let held = HeldCursor(cursor: cursor) else {
            return nil
        }
        return state.withLock { state in
            let id = state.nextID
            state.nextID += 1
            state.byID[id] = held
            return id
        }
    }

    /// Removes a hold. A second call with the same id does nothing.
    ///
    /// - Parameter id: The id of the hold.
    func remove(_ id: Int) {
        state.withLock { state in state.byID[id] = nil }
    }
}

/// The hold of one read in flight on the change log of a feed (``ChangeFeed/holdRead(at:)``).
struct ReadHold: Sendable {
    /// The holds of the feed. The hold holds them strongly: a feed that ended leaves nothing behind.
    fileprivate let holds: ReadHolds

    /// The id of the hold, or `nil` for a read whose cursor is no cursor of a log.
    fileprivate let id: Int?

    /// Makes a hold.
    ///
    /// - Parameters:
    ///   - holds: The holds of the feed.
    ///   - id: The id of the hold in the feed.
    init(in holds: ReadHolds, id: Int?) {
        self.holds = holds
        self.id = id
    }

    /// Ends the hold: the log keeps no change for the read. The caller of a read releases its hold when the read ends.
    func release() {
        guard let id else {
            return
        }
        holds.remove(id)
    }
}

/// The holds of the reads in flight of one call: each read of a board that the call makes holds the cursor that it
/// gives, until the call ends (card ^w7qcgdy).
///
/// The call binds it as ``current``. A read of a board (``BoardEngine/readSession()``,
/// ``BoardEngine/readSessionHoldingGate()``) adds its cursor, in the task of the call and in the tasks that the call
/// starts.
final class ReadScope: Sendable {
    /// The scope of the call that runs, or `nil` outside a call.
    @TaskLocal static var current: ReadScope?

    /// The holds of the call, behind a lock.
    private let holds = Mutex<[ReadHold]>([])

    /// Holds a cursor in a feed until ``releaseAll()``. A read outside a call holds nothing.
    ///
    /// - Parameters:
    ///   - cursor: The cursor that the read gives, or `nil` for a read with no cursor.
    ///   - feed: The feed of the board that the read reads.
    static func hold(_ cursor: String?, in feed: ChangeFeed) {
        guard let cursor, let scope = current else {
            return
        }
        let hold = feed.holdRead(at: cursor)
        scope.holds.withLock { holds in holds.append(hold) }
    }

    /// Ends each hold of the call.
    func releaseAll() {
        let ended = holds.withLock { holds in
            defer { holds = [] }
            return holds
        }
        for hold in ended {
            hold.release()
        }
    }
}
