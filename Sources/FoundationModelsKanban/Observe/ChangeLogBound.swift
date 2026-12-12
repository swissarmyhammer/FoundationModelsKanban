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

/// The cursor of one subscriber in the change log of its feed, behind a lock: the cursor of the change whose event its
/// stream got last, or the cursor of its start. The feed keeps each change after the oldest cursor of its live
/// subscribers (``ChangeFeed/dropReadChanges()``).
final class SubscriberPosition: Sendable {
    /// The held cursor, or `nil` when the subscriber needs no change of the log: it resumes after a text that is no
    /// cursor, and its stream ends with `RESYNC_REQUIRED`.
    private let held = Mutex<HeldCursor?>(nil)

    /// The held cursor, or `nil` when the subscriber needs no change.
    var current: HeldCursor? {
        held.withLock { held in held }
    }

    /// Sets the held cursor.
    ///
    /// - Parameter cursor: The held cursor, or `nil` when the subscriber needs no change.
    func set(_ cursor: HeldCursor?) {
        held.withLock { held in held = cursor }
    }

    /// Sets the held cursor to the cursor of the change whose event the stream gets now.
    ///
    /// - Parameter cursor: The cursor text of the change.
    func advance(to cursor: String) {
        set(HeldCursor(cursor: cursor))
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
