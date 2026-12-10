import Synchronization

/// The order of the changes that the change log of a ``ChangeFeed`` holds, so that the feed can drop the changes that
/// no live subscriber needs (card ^w7qcgdy, divergence.md §54).
///
/// The cursor of the toolkit `ChangeLog` is opaque: two cursors do not compare. So the feed gives each change an
/// ordinal (1 for the first change of the log, then 1 more for each change), and this type keeps the cursor of each
/// change that the log holds, oldest first. ``drop(through:)`` gives the cursor of an ordinal, for
/// `ChangeLog.dropEntries(through:)`, and forgets each cursor up to it.
///
/// The writes of the log run one at a time (`BoardEngine.writeLog`), so the ordinals of the appends are in order.
final class ChangeLogBound: Sendable {
    /// The ordinals and the cursors of the held changes.
    private struct State {
        /// The ordinal of the newest dropped change, or 0 when the log dropped no change.
        var dropped = 0

        /// The cursor of each held change, oldest first: the change with the ordinal `dropped + 1` is first.
        var held: [String] = []

        /// The ordinal of the newest change, or 0 when the log has no change.
        var newest: Int {
            dropped + held.count
        }
    }

    /// The state, behind a lock, because the relays of the subscribers drop changes while the engine appends.
    private let state = Mutex(State())

    /// The ordinal of the newest change, or 0 when the log has no change: the position of a subscriber that starts
    /// with the new changes only.
    var newestOrdinal: Int {
        state.withLock { state in state.newest }
    }

    /// The ordinal that the next change of the log gets.
    var nextOrdinal: Int {
        newestOrdinal + 1
    }

    /// Records the cursor of the change that the log took last. Its ordinal is ``nextOrdinal`` before the call.
    ///
    /// - Parameter cursor: The cursor of the change.
    func record(_ cursor: String) {
        state.withLock { state in state.held.append(cursor) }
    }

    /// Gives the ordinal of the cursor of a held change, for a subscriber that resumes after it.
    ///
    /// - Parameter cursor: The cursor.
    /// - Returns: The ordinal, or `nil` when the cursor is not the cursor of a held change: a cursor of the empty log, of
    ///   a dropped change, of a different log, or a text that is not a cursor.
    func ordinal(of cursor: String) -> Int? {
        state.withLock { state in
            state.held.lastIndex(of: cursor).map { index in state.dropped + index + 1 }
        }
    }

    /// Forgets each held change up to and including an ordinal, and gives the cursor to drop through.
    ///
    /// - Parameter ordinal: The ordinal of the newest change to drop.
    /// - Returns: The cursor of the change of the ordinal, or `nil` when the log dropped that change already.
    func drop(through ordinal: Int) -> String? {
        state.withLock { state in
            guard ordinal > state.dropped, ordinal <= state.newest else {
                return nil
            }
            let count = ordinal - state.dropped
            let cursor = state.held[count - 1]
            state.held.removeFirst(count)
            state.dropped = ordinal
            return cursor
        }
    }

    /// Forgets each change, for a new, empty log (``ChangeFeed/restart()``).
    func reset() {
        state.withLock { state in state = State() }
    }
}

/// The position of one subscriber in the change log of its feed: the ordinal of the newest change whose cursor its
/// client holds (``ChangeLogBound``). The feed keeps each change after the oldest position of its live subscribers.
final class SubscriberPosition: Sendable {
    /// The ordinal, or `nil` when the feed does not know it yet: the subscriber resumes after a cursor that is not the
    /// cursor of a held change, and its relay gave no change yet.
    private let ordinal = Mutex<Int?>(nil)

    /// The ordinal, or `nil` when it is not known.
    var current: Int? {
        ordinal.withLock { ordinal in ordinal }
    }

    /// Sets the ordinal.
    ///
    /// - Parameter value: The ordinal, or `nil` when it is not known.
    func set(_ value: Int?) {
        ordinal.withLock { ordinal in ordinal = value }
    }
}
