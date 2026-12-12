import Foundation
import FoundationModelsExtras
import Synchronization

// MARK: - Events

/// The board of one event of the change feed, as the resolvers of the event read it (plan.md §6.7, serial gate).
///
/// The engine reads the board through the serial gate when it logs the event. Thus, the resolvers of the event
/// never see a half-applied batch or a half-written commit.
struct EventBoard: Sendable {
    /// A working copy of the live graph of the board. The resolvers of a subscription only read it.
    let work: WorkingCopy

    /// The current key of the board.
    let key: String

    /// The directory, the search, and the events of the board.
    let source: BoardSource

    /// The related boards that the cross-board dependencies of the board read.
    let related: RelatedBoards

    /// Gives this board as the board after the change of one cursor of the change log (KANBAN-7), so that
    /// `Board.cursor` in the event gives that cursor.
    ///
    /// - Parameter cursor: The cursor of the change.
    /// - Returns: The board with the cursor.
    func reading(atCursor cursor: String) -> EventBoard {
        EventBoard(work: work, key: key, source: source.reading(atCursor: cursor), related: related)
    }
}

/// One event of the change feed: the change of one transaction, and the board that its resolvers read.
struct ChangeEvent: Sendable {
    /// The change, with the updates that the filters of the subscriber keep, and its cursor.
    let change: Change

    /// The board that the resolvers of the change read.
    let board: EventBoard

    /// Gives a stream of events that has ended: the stream of a subscriber that gets no event.
    ///
    /// - Returns: The stream.
    static func makeEndedStream() -> AsyncThrowingStream<ChangeEvent, Error> {
        AsyncThrowingStream { continuation in continuation.finish() }
    }
}

// MARK: - Log entries

/// The board after one round of changes of a change log (``ChangeRound``): the board that the resolvers of the
/// changes of the round read, and the read view whose nodes the filter of each subscriber tests.
struct RoundState: Sendable {
    /// The board that the resolvers of the changes read.
    let board: EventBoard

    /// The read view of the board after the round. The filter of each subscriber tests its nodes.
    let view: BoardView
}

/// The board after one round of a change log, until the feed releases it.
///
/// Each round holds a full copy of the graph and of the events of its board, so the feed keeps the board of the
/// newest rounds only (``ChangeFeed/heldRoundCount``). A change of a released round reads the board after the newest
/// round of the log.
final class RoundBoard: Sendable {
    /// The board after the round, or `nil` after ``release()``, behind a lock.
    private let held: Mutex<RoundState?>

    /// Holds the board after one round.
    ///
    /// - Parameter state: The board after the round.
    init(_ state: RoundState) {
        held = Mutex(state)
    }

    /// The board after the round, or `nil` when the feed released it.
    var state: RoundState? {
        held.withLock { state in state }
    }

    /// Lets go of the board after the round.
    func release() {
        held.withLock { state in state = nil }
    }
}

/// One change of the change log of a board: the change, and the board after its round.
struct LoggedChange: Sendable {
    /// The change, with each update of its round.
    let change: Change

    /// The board after the round of the change.
    let round: RoundBoard
}

// MARK: - Feed

/// Gets a call before the relay of a subscriber gives a change to its stream.
///
/// A test uses it to hold the relay of one subscriber at a change that it read from the log and did not give yet, so
/// that it can prove what the feed holds in the log while a subscriber waits for its event (card ^wx6nhha). The app
/// has no observer.
protocol RelayObserver: Sendable {
    /// Tells that the relay of a subscriber read a change and gives it to the stream next. The relay waits until this
    /// method returns.
    ///
    /// - Parameter owner: The owner of the subscriber.
    func relayWillDeliver(toSubscriberOf owner: ObjectIdentifier) async
}

/// The change log of one board, and the subscribers that read it (plan.md §6.7, KANBAN-7, divergence.md §16).
///
/// Each board engine has one feed, so each session view of the board reads the same log and the same cursors. Each
/// change of the board goes into the log one time (``append(_:readingNodesOf:resolvingIn:)``): a commit of a call, a
/// batch of the file watcher, and each transaction of a `git pull`. The log is the `ChangeLog` of the toolkit: it
/// gives each change an opaque cursor. It has no count bound (``unbounded``), so a subscriber that reads slowly never
/// falls behind. It keeps each change after the oldest cursor that a live subscriber or a read in flight holds, and
/// drops the older changes (``dropReadChanges()``, card ^w7qcgdy, divergence.md §60). The cursor of a subscriber moves
/// over each change that its filter leaves out (card ^wx6nhha), so a subscriber with a narrow filter holds no change
/// that it does not need. With no holder, the log drops each change. A cursor of a dropped change gives
/// `RESYNC_REQUIRED`: the client reads the board again.
///
/// `Subscription.changes` adds a subscriber with its filter and its owner: the session view that made it. The
/// subscriber gets the changes of the log after its cursor, then the new changes, in order, each change with the
/// updates that its filter keeps. A cursor that the log cannot resume ends the stream with `RESYNC_REQUIRED`.
/// ``moveSubscribers(ownedBy:to:)`` moves the subscribers of one owner to the feed of a new board at the same path.
/// ``finish(ownedBy:)`` ends the streams of one owner. ``finish()`` ends each stream, and a subscriber that comes later
/// gets a stream that has ended.
///
/// The engine and the resolvers of different calls use the feed, so its state is behind locks.
final class ChangeFeed: Sendable {
    /// The number of the newest rounds whose board the feed keeps for the resolvers of their changes.
    static let heldRoundCount = 16

    /// The reason of the `RESYNC_REQUIRED` of each subscriber when the feed starts a new log.
    static let restartReason = "The board changed, and the change log could not keep the changes."

    /// The capacity of the `ChangeLog` of the toolkit, which needs a number: the largest `Int`, which is no bound.
    ///
    /// The source is the coordinator's decision of 2026-12-10 (card ^q8k031q): the `changes` contract stays (one event
    /// for each transaction, a resume after each change, an undo by its `txn`), and the log gets no number. Its bound
    /// is the oldest cursor that a live subscriber or a read in flight holds (``dropReadChanges()``, card ^w7qcgdy),
    /// not a count. The board's own event list cannot be the log: it holds no change
    /// that a transaction of a related board gives this board, it orders the transactions by their ULIDs and not in the
    /// order that they came (a `git pull` brings older ULIDs later), and it gives no value before and after of a batch
    /// of the file watcher. A cursor that the log cannot resume (a cursor of a different board, of an earlier run of
    /// the engine, of a log that ``restart()`` replaced, or of a dropped change) gives `RESYNC_REQUIRED`: read the
    /// board again.
    static let unbounded = Int.max

    /// The change log of the board, behind a lock, because ``restart()`` puts a new log in its place.
    private let log: Mutex<ChangeLog<LoggedChange>>

    /// The reads in flight of the feed, each with the cursor that it gave to its caller.
    private let readHolds = ReadHolds()

    /// The boards after the newest rounds, oldest first, behind a lock.
    private let heldRounds = Mutex<[RoundBoard]>([])

    /// The subscribers of the feed, behind a lock.
    private let state = Mutex(FeedState.open(Subscribers()))

    /// The tasks of the host (card ^tz2k7k4): the relay task of each subscriber starts there, so that a close of the
    /// host waits for it.
    private let tasks: HostTasks

    /// Gets a call before each relay gives a change to its stream, or `nil` for no calls.
    private let relayObserver: (any RelayObserver)?

    /// Makes a feed with an empty change log.
    ///
    /// - Parameters:
    ///   - tasks: The tasks of the host, where the relay task of each subscriber starts.
    ///   - observer: Gets a call before each relay gives a change to its stream, or `nil` for no calls.
    init(keepingTasksIn tasks: HostTasks, observingRelaysWith observer: (any RelayObserver)? = nil) {
        self.tasks = tasks
        relayObserver = observer
        log = Mutex(ChangeLog(capacity: Self.unbounded))
    }

    /// The cursor of the newest change of the log: the cursor of the board now.
    var cursor: String {
        get async {
            await currentLog.cursor
        }
    }

    /// Tells if an owner has a subscriber in this feed.
    ///
    /// - Parameter owner: The owner.
    /// - Returns: `true` when the owner has a subscriber.
    func hasSubscribers(ownedBy owner: ObjectIdentifier) -> Bool {
        !subscribers(ownedBy: owner).isEmpty
    }

    /// Appends the changes of one round to the change log, in order. A change with no update is not appended,
    /// because each filter leaves it out.
    ///
    /// - Parameters:
    ///   - changes: The changes, each of one transaction, in the order of their transactions.
    ///   - view: The read view of the board after the round. The filter of each subscriber tests its nodes.
    ///   - board: The board that the resolvers of the changes read.
    func append(_ changes: [Change], readingNodesOf view: BoardView, resolvingIn board: EventBoard) async {
        let kept = changes.filter { change in !change.nodeUpdates.isEmpty }
        guard !kept.isEmpty else {
            return
        }
        let round = hold(RoundState(board: board, view: view))
        let log = currentLog
        for change in kept {
            let entry = await log.append(LoggedChange(change: change, round: round))
            for subscriber in liveSubscribers {
                subscriber.position.appended(through: entry.cursor)
            }
        }
        await dropReadChanges()
    }

    /// Puts a new, empty change log in the place of the log, with a new epoch, when the engine could not append the
    /// changes of a round. A cursor of the old log then gives `RESYNC_REQUIRED`, and each subscriber ends with
    /// `RESYNC_REQUIRED`, so that no client misses those changes with no word.
    func restart() {
        log.withLock { log in log = ChangeLog(capacity: Self.unbounded) }
        let released = heldRounds.withLock { rounds in
            defer { rounds = [] }
            return rounds
        }
        for round in released {
            round.release()
        }
        let ended = state.withLock { state in
            guard case .open(var subscribers) = state else {
                return [Subscriber]()
            }
            let ended = Array(subscribers.byID.values)
            subscribers.byID = [:]
            state = .open(subscribers)
            return ended
        }
        for subscriber in ended {
            subscriber.end(throwing: GraphQLToolkitError.resyncRequired(reason: Self.restartReason))
        }
    }

    /// Adds a subscriber.
    ///
    /// The subscriber reads the change log before the call returns, so it gets each change that the log takes after
    /// the call.
    ///
    /// - Parameters:
    ///   - cursor: The cursor to resume after, or `nil` for the new changes only.
    ///   - filter: The filters of the subscriber.
    ///   - owner: The session view that made the subscriber.
    /// - Returns: The events of the subscriber, in the order of the log. The stream ends with `RESYNC_REQUIRED` when
    ///   the log cannot give each change after the cursor. The stream has ended when the feed is finished.
    func subscribe(
        after cursor: String?,
        filteredBy filter: ChangeFilter,
        ownedBy owner: ObjectIdentifier
    ) async -> AsyncThrowingStream<ChangeEvent, Error> {
        let (events, continuation) = AsyncThrowingStream<ChangeEvent, Error>.makeStream(
            bufferingPolicy: .unbounded
        )
        let subscriber = Subscriber(
            owner: owner,
            filter: filter,
            continuation: continuation,
            route: SubscriberRoute(),
            relay: SubscriberRelay(keepingTasksIn: tasks),
            position: SubscriberPosition()
        )
        // The changes that a subscriber that left needed go before the new subscriber comes: a cursor of a dropped
        // change gives RESYNC_REQUIRED. The new subscriber holds its cursor before it is in the feed, so no drop that
        // runs after its insert goes past it.
        await dropReadChanges()
        subscriber.position.set(await startCursor(after: cursor))
        guard let id = insert(subscriber) else {
            continuation.finish()
            return events
        }
        subscriber.route.start(in: self, withID: id)
        continuation.onTermination = { _ in
            subscriber.route.end()
            subscriber.relay.stop()
        }
        await startRelay(of: subscriber, after: cursor)
        return events
    }

    /// Moves each subscriber of one owner to a different feed, for example when a new repo replaces the repo of a
    /// board at the same path, and the session view replaces the engine of that path (divergence.md §16). The streams
    /// of the subscribers continue with the new changes of the log of the new feed. A subscriber whose stream ends
    /// during the move goes away from the feed where it is. The new feed ends the stream of each moved subscriber when
    /// it is finished.
    ///
    /// - Parameters:
    ///   - owner: The owner of the subscribers to move.
    ///   - feed: The feed that gets the subscribers.
    func moveSubscribers(ownedBy owner: ObjectIdentifier, to feed: ChangeFeed) async {
        guard feed !== self else {
            return
        }
        for (id, subscriber) in subscribers(ownedBy: owner) {
            let outcome = subscriber.route.move(from: self, withID: id) { () -> SubscriberPlace? in
                self.removeSubscriber(withID: id)
                return feed.insert(subscriber).map { newID in SubscriberPlace(feed: feed, id: newID) }
            }
            switch outcome {
            case .moved:
                subscriber.position.set(await feed.startCursor(after: nil))
                await feed.startRelay(of: subscriber, after: nil)
            case .refused:
                subscriber.end(throwing: nil)
            case .ended:
                break
            }
        }
    }

    /// Ends the stream of each subscriber of one owner, for example when its session view closes. The other
    /// subscribers stay.
    ///
    /// - Parameter owner: The owner.
    func finish(ownedBy owner: ObjectIdentifier) {
        let ended = state.withLock { state in
            guard case .open(var subscribers) = state else {
                return [Subscriber]()
            }
            let ended = subscribers.remove(ownedBy: owner)
            state = .open(subscribers)
            return ended
        }
        for subscriber in ended {
            subscriber.end(throwing: nil)
        }
    }

    /// Ends the stream of each subscriber, and refuses each later subscriber (plan.md §7.2, `close()`). A second
    /// call does nothing.
    func finish() {
        let subscribers = state.withLock { state in
            guard case .open(let subscribers) = state else {
                return [Subscriber]()
            }
            state = .closed
            return Array(subscribers.byID.values)
        }
        for subscriber in subscribers {
            subscriber.end(throwing: nil)
        }
    }

    /// The change log of the board now.
    private var currentLog: ChangeLog<LoggedChange> {
        log.withLock { log in log }
    }

    /// Keeps the board after a new round, and releases the board of each round that is older than the newest
    /// ``heldRoundCount`` rounds.
    ///
    /// - Parameter state: The board after the new round.
    /// - Returns: The held board of the new round.
    private func hold(_ state: RoundState) -> RoundBoard {
        let round = RoundBoard(state)
        let released = heldRounds.withLock { rounds in
            rounds.append(round)
            let overflow = max(rounds.count - Self.heldRoundCount, .zero)
            let released = rounds.prefix(overflow)
            rounds.removeFirst(overflow)
            return Array(released)
        }
        for old in released {
            old.release()
        }
        return round
    }

    /// The board after the newest round that the feed keeps, or `nil` when the log took no change yet.
    private var newestRoundState: RoundState? {
        heldRounds.withLock { rounds in rounds.last?.state }
    }

    /// Gives the board that a change of the log reads: the board after its round, or the board after the newest
    /// round when the feed released the board of its round.
    ///
    /// - Parameter logged: The change.
    /// - Returns: The board, or `nil` when the feed keeps no board.
    private func roundState(of logged: LoggedChange) -> RoundState? {
        logged.round.state ?? newestRoundState
    }

    /// Gives the event of one change of the log for a subscriber: the change with the updates that the filter keeps,
    /// with the cursor of the change, and the board of the change at that cursor.
    ///
    /// The filter gives no error on the board now. A merge that gives a second task the short id of a `^id` value
    /// does not stop the stream: the filter then matches each task with that short id (divergence.md Q20).
    ///
    /// - Parameters:
    ///   - entry: The entry of the change log.
    ///   - filter: The filter of the subscriber.
    /// - Returns: The event, or `nil` when the filter keeps no update of the change.
    private func event(of entry: ChangeLogEntry<LoggedChange>, filteredBy filter: ChangeFilter) -> ChangeEvent? {
        guard
            let state = roundState(of: entry.event),
            let change = filter.applied(to: [entry.event.change], readingNodesOf: state.view).first
        else {
            return nil
        }
        return ChangeEvent(
            change: change.reading(atCursor: entry.cursor),
            board: state.board.reading(atCursor: entry.cursor)
        )
    }

    /// Starts the relay of a subscriber on the change log of this feed: the relay reads the changes of the log after a
    /// cursor, and gives the subscriber each change that its filter keeps.
    ///
    /// - Parameters:
    ///   - subscriber: The subscriber.
    ///   - cursor: The cursor to resume after, or `nil` for the new changes only.
    private func startRelay(of subscriber: Subscriber, after cursor: String?) async {
        let filter = subscriber.filter
        let run = subscriber.position.beginRun()
        let log = currentLog
        let entries = await log.changes(after: cursor) { [weak self] logged in
            guard let self, let state = roundState(of: logged),
                !filter.applied(to: [logged.change], readingNodesOf: state.view).isEmpty
            else {
                return false
            }
            run.keep()
            return true
        }
        run.arm(through: await log.cursor)
        subscriber.relay.start(
            reading: entries,
            into: subscriber.continuation,
            holding: run,
            beforeEachEvent: { [weak self, owner = subscriber.owner] in
                await self?.relayObserver?.relayWillDeliver(toSubscriberOf: owner)
            },
            mapping: { [weak self] entry in self?.event(of: entry, filteredBy: filter) },
            afterEachEvent: { [weak self] in await self?.dropReadChanges() }
        )
    }

    /// Adds a read in flight: until its hold is released, the log keeps each change after the cursor (card ^w7qcgdy).
    /// A query, a mutation, and the start of a subscription hold the cursor that they give to their caller until their
    /// call ends (``ReadScope``), because the caller can subscribe after that cursor.
    ///
    /// - Parameter cursor: The cursor that the read gives.
    /// - Returns: The hold. A text that is no cursor of a change log holds nothing.
    func holdRead(at cursor: String) -> ReadHold {
        ReadHold(in: readHolds, id: readHolds.add(cursor))
    }

    /// Drops each change of the log that no live subscriber and no read in flight needs: each change up to the oldest
    /// cursor that one of them holds, or each change when none holds a cursor (card ^w7qcgdy). A drop does not end a
    /// live stream: its relay holds the changes that it read. A cursor of another run of the log, or after the newest
    /// change, needs no change of this log.
    func dropReadChanges() async {
        let held = liveSubscriberCursors + readHolds.cursors
        let log = currentLog
        let newest = await log.cursor
        guard let newestPosition = ChangeLogPosition(cursor: newest) else {
            return
        }
        let target = HeldCursor.oldest(of: held, notAfter: newestPosition)?.cursor ?? newest
        do {
            try await log.dropEntries(through: target)
        } catch {
            // ``restart()`` put a new log in the place of the log of the cursor: that log holds no change of it.
        }
    }

    /// The cursors that the live subscribers hold.
    private var liveSubscriberCursors: [HeldCursor] {
        liveSubscribers.compactMap(\.position.current)
    }

    /// The live subscribers.
    private var liveSubscribers: [Subscriber] {
        Array(subscribers().values)
    }

    /// The cursor that a subscriber holds at its start: the cursor that it resumes after, or the cursor of the newest
    /// change of the log when it gets the new changes only.
    ///
    /// - Parameter cursor: The cursor to resume after, or `nil` for the new changes only.
    /// - Returns: The held cursor, or `nil` when the text is no cursor of a change log.
    private func startCursor(after cursor: String?) async -> HeldCursor? {
        if let cursor {
            return HeldCursor(cursor: cursor)
        }
        return await HeldCursor(cursor: self.cursor)
    }

    /// Gives the subscribers of one owner, or each subscriber.
    ///
    /// - Parameter owner: The owner, or `nil` for the subscribers of each owner.
    /// - Returns: The subscribers, by their ids. The table is empty when the feed is finished.
    private func subscribers(ownedBy owner: ObjectIdentifier? = nil) -> [Int: Subscriber] {
        state.withLock { state in
            guard case .open(let subscribers) = state else {
                return [:]
            }
            guard let owner else {
                return subscribers.byID
            }
            return subscribers.subscribers(ownedBy: owner)
        }
    }

    /// Adds a subscriber with a new id.
    ///
    /// - Parameter subscriber: The subscriber.
    /// - Returns: The id of the subscriber, or `nil` when the feed is finished.
    private func insert(_ subscriber: Subscriber) -> Int? {
        state.withLock { state in
            guard case .open(var subscribers) = state else {
                return nil
            }
            let id = subscribers.add(subscriber)
            state = .open(subscribers)
            return id
        }
    }

    /// Removes a subscriber: the subscriber of a stream that ended, or a subscriber that moves to a different feed.
    ///
    /// - Parameter id: The id of the subscriber.
    fileprivate func removeSubscriber(withID id: Int) {
        state.withLock { state in
            guard case .open(var subscribers) = state else {
                return
            }
            subscribers.byID[id] = nil
            state = .open(subscribers)
        }
    }
}

/// The state of a ``ChangeFeed``.
private enum FeedState {
    /// The feed gives the changes of its log to its subscribers.
    case open(Subscribers)

    /// ``ChangeFeed/finish()`` ended each stream. No subscriber comes again.
    case closed
}

/// The subscribers of an open ``ChangeFeed``, each by its id.
private struct Subscribers {
    /// The id of the next subscriber.
    private var nextID = 0

    /// The subscribers, by their ids.
    var byID: [Int: Subscriber] = [:]

    /// Adds a subscriber with a new id.
    ///
    /// - Parameter subscriber: The subscriber.
    /// - Returns: The id of the subscriber.
    mutating func add(_ subscriber: Subscriber) -> Int {
        let id = nextID
        nextID += 1
        byID[id] = subscriber
        return id
    }

    /// Gives the subscribers of one owner. This is the one place that tests the owner of a subscriber.
    ///
    /// - Parameter owner: The owner.
    /// - Returns: The subscribers of the owner, by their ids.
    func subscribers(ownedBy owner: ObjectIdentifier) -> [Int: Subscriber] {
        byID.filter { _, subscriber in subscriber.owner == owner }
    }

    /// Removes each subscriber of one owner.
    ///
    /// - Parameter owner: The owner.
    /// - Returns: The removed subscribers.
    mutating func remove(ownedBy owner: ObjectIdentifier) -> [Subscriber] {
        let removed = subscribers(ownedBy: owner)
        for id in removed.keys {
            byID[id] = nil
        }
        return Array(removed.values)
    }
}

/// One subscriber of a ``ChangeFeed``: its owner, its filters, the continuation of its events, the feed where it is
/// now, and the relay that reads the change log of that feed.
private struct Subscriber: Sendable {
    /// The session view that made the subscriber.
    let owner: ObjectIdentifier

    /// The filters of the subscriber.
    let filter: ChangeFilter

    /// The continuation of the events of the subscriber.
    let continuation: AsyncThrowingStream<ChangeEvent, Error>.Continuation

    /// The feed of the subscriber now, and its id there. The end of the stream removes the subscriber from that feed.
    let route: SubscriberRoute

    /// The task that gives the changes of the log of the feed of the subscriber to its stream.
    let relay: SubscriberRelay

    /// The cursor of the subscriber: the feed keeps each change after the oldest of these cursors. It stays before each
    /// change that the filter keeps and the stream did not get yet, and it moves over each change that the filter
    /// leaves out.
    let position: SubscriberPosition

    /// Stops the relay and ends the stream.
    ///
    /// - Parameter error: The error that ends the stream, or `nil` to end it with no error.
    func end(throwing error: (any Error)?) {
        relay.stop()
        continuation.finish(throwing: error)
    }
}

/// The feed where one subscriber is now, and the id of the subscriber in that feed. The feed holds it weakly, so that
/// the subscribers of a feed do not keep the feed alive.
private struct SubscriberPlace {
    /// The feed of the subscriber.
    weak var feed: ChangeFeed?

    /// The id of the subscriber in the feed.
    let id: Int
}

/// What a move of a subscriber to a new feed did.
private enum SubscriberMove {
    /// The subscriber is in the new feed now.
    case moved

    /// The new feed is finished and refused the subscriber: the caller ends its stream.
    case refused

    /// The stream of the subscriber ended before the move, so the subscriber did not move.
    case ended
}

/// The place of one subscriber, behind a lock (divergence.md §16).
///
/// The termination handler of the stream of a subscriber is set one time, and calls ``end()``. A move of the
/// subscriber to a different feed changes the place under the same lock. Thus a stream that ends during a move
/// removes the subscriber from the feed where it is: the old feed before the move, or the new feed after it.
private final class SubscriberRoute: Sendable {
    /// The place of the subscriber, or `nil` before the start and after the end.
    private let place = Mutex<SubscriberPlace?>(nil)

    /// Records the first place of the subscriber.
    ///
    /// - Parameters:
    ///   - feed: The feed of the subscriber.
    ///   - id: The id of the subscriber in the feed.
    func start(in feed: ChangeFeed, withID id: Int) {
        place.withLock { place in
            place = SubscriberPlace(feed: feed, id: id)
        }
    }

    /// Moves the subscriber from one place to a new place, when the subscriber is still at the old place.
    ///
    /// - Parameters:
    ///   - feed: The feed of the old place.
    ///   - id: The id of the subscriber in that feed.
    ///   - relocate: Removes the subscriber from the old place, and gives the new place, or `nil` when the new feed
    ///     refuses the subscriber.
    /// - Returns: What the move did.
    func move(
        from feed: ChangeFeed,
        withID id: Int,
        relocating relocate: () -> SubscriberPlace?
    ) -> SubscriberMove {
        place.withLock { place in
            guard let current = place, current.feed === feed, current.id == id else {
                return .ended
            }
            place = relocate()
            return place == nil ? .refused : .moved
        }
    }

    /// Removes the subscriber from the feed where it is, when its stream ends.
    func end() {
        place.withLock { place in
            if let current = place {
                current.feed?.removeSubscriber(withID: current.id)
            }
            place = nil
        }
    }
}

/// The task that gives the changes of a change log to the stream of one subscriber, behind a lock (KANBAN-7).
///
/// A `ChangeLog` stream cannot be ended from outside, and a subscriber that moves to a new feed reads a new log. So
/// the stream of the subscriber is its own stream, and this relay reads the stream of the log into it. A new start
/// cancels the task that runs, and a stop cancels it for good.
///
/// A cancel does not stop a task at once: the task can still hold a change of the old log. So each task has a run
/// number, and a task gives the stream an event or an end only while its run is the run of the relay. The check and
/// the yield are under the lock, so after ``start(reading:into:mapping:)`` or ``stop()`` returns, the old task gives
/// the stream nothing more.
private final class SubscriberRelay: Sendable {
    /// The state of a relay.
    private enum State {
        /// No task runs yet.
        case idle

        /// The task of one run runs.
        case running(Task<Void, Never>, run: Int)

        /// ``stop()`` ended the relay. No task starts again.
        case stopped

        /// Tells if the task of a run is the task that runs.
        ///
        /// - Parameter run: The run.
        /// - Returns: `true` when the state is ``running(_:run:)`` with the run.
        func isRunning(_ run: Int) -> Bool {
            guard case .running(_, let matchedRun) = self else {
                return false
            }
            return matchedRun == run
        }
    }

    /// The state of the relay, and the number of the last run, behind a lock.
    private let state = Mutex((relay: State.idle, lastRun: 0))

    /// The tasks of the host, where each task of the relay starts (card ^tz2k7k4).
    private let tasks: HostTasks

    /// Makes an idle relay.
    ///
    /// - Parameter tasks: The tasks of the host, where each task of the relay starts.
    init(keepingTasksIn tasks: HostTasks) {
        self.tasks = tasks
    }

    /// Starts a task that reads the changes of a log and yields the event of each one, and cancels the task that ran
    /// before. A stopped relay starts no task, and the stream of the log then ends.
    ///
    /// The task starts under the lock, so it yields nothing before the relay records its run.
    ///
    /// - Parameters:
    ///   - entries: The stream of the changes of the log.
    ///   - continuation: The continuation of the stream of the subscriber.
    ///   - position: The run of the subscriber on its cursor: the cursor moves to the cursor of each change that the
    ///     stream gets.
    ///   - beforeDelivery: Runs before the relay gives a change to the stream.
    ///   - event: Gives the event of one change, or `nil` when the subscriber gets no event for it.
    ///   - delivered: Runs after the relay passed a change.
    func start(
        reading entries: ChangeLog<LoggedChange>.Changes,
        into continuation: AsyncThrowingStream<ChangeEvent, Error>.Continuation,
        holding position: PositionRun,
        beforeEachEvent beforeDelivery: @escaping @Sendable () async -> Void,
        mapping event: @escaping @Sendable (ChangeLogEntry<LoggedChange>) -> ChangeEvent?,
        afterEachEvent delivered: @escaping @Sendable () async -> Void
    ) {
        let cancelled = state.withLock { state -> Task<Void, Never>? in
            let previous: Task<Void, Never>?
            switch state.relay {
            case .stopped:
                return nil
            case .idle:
                previous = nil
            case .running(let task, _):
                previous = task
            }
            state.lastRun += 1
            let run = state.lastRun
            let task = tasks.start(.subscriptionRelay) { [self] in
                await relay(
                    entries, into: continuation, holding: position, beforeEachEvent: beforeDelivery,
                    mapping: event, afterEachEvent: delivered, inRun: run)
            }
            state.relay = .running(task, run: run)
            return previous
        }
        cancelled?.cancel()
    }

    /// Cancels the task that runs, and starts no task again. A second call does nothing.
    func stop() {
        let task = state.withLock { state -> Task<Void, Never>? in
            defer { state.relay = .stopped }
            guard case .running(let task, _) = state.relay else {
                return nil
            }
            return task
        }
        task?.cancel()
    }

    /// Yields an event to the stream of the subscriber when a run is the run of the relay, under the lock, and moves
    /// the cursor of the subscriber to the cursor of the change, so that a run that is no longer the run of the relay
    /// moves nothing.
    ///
    /// - Parameters:
    ///   - next: The event, or `nil` when the subscriber gets no event for the change: the cursor still moves.
    ///   - cursor: The cursor of the change.
    ///   - continuation: The continuation of the stream of the subscriber.
    ///   - position: The cursor of the subscriber.
    ///   - run: The run of the task that yields.
    /// - Returns: `true` when the run is the run of the relay and the event went to the stream, or `false` when the
    ///   run is not the run of the relay and the task must stop.
    private func yield(
        _ next: ChangeEvent?,
        atCursor cursor: String,
        to continuation: AsyncThrowingStream<ChangeEvent, Error>.Continuation,
        holding position: PositionRun,
        inRun run: Int
    ) -> Bool {
        state.withLock { state in
            guard state.relay.isRunning(run) else {
                return false
            }
            position.delivered(at: cursor)
            if let next {
                continuation.yield(next)
            }
            return true
        }
    }

    /// Tells if a run is the run of the relay.
    ///
    /// - Parameter run: The run.
    /// - Returns: `true` when the task of the run is the task of the relay.
    private func isCurrent(run: Int) -> Bool {
        state.withLock { state in state.relay.isRunning(run) }
    }

    /// Reads the changes of a log, and yields the event of each one to the stream of the subscriber. A task whose
    /// run is no longer the run of the relay gives the stream nothing: the run that replaces it, or the stop, decides
    /// the end of the stream.
    ///
    /// - Parameters:
    ///   - entries: The stream of the changes of the log.
    ///   - continuation: The continuation of the stream of the subscriber.
    ///   - position: The run of the subscriber on its cursor.
    ///   - beforeDelivery: Runs before the relay gives a change to the stream.
    ///   - event: Gives the event of one change, or `nil` when the subscriber gets no event for it.
    ///   - delivered: Runs after the relay passed a change.
    ///   - run: The run of this task.
    private func relay(
        _ entries: ChangeLog<LoggedChange>.Changes,
        into continuation: AsyncThrowingStream<ChangeEvent, Error>.Continuation,
        holding position: PositionRun,
        beforeEachEvent beforeDelivery: @Sendable () async -> Void,
        mapping event: @Sendable (ChangeLogEntry<LoggedChange>) -> ChangeEvent?,
        afterEachEvent delivered: @Sendable () async -> Void,
        inRun run: Int
    ) async {
        do {
            for try await entry in entries {
                await beforeDelivery()
                guard
                    yield(event(entry), atCursor: entry.cursor, to: continuation, holding: position, inRun: run)
                else {
                    return
                }
                await delivered()
            }
        } catch {
            guard isCurrent(run: run) else {
                return
            }
            continuation.finish(throwing: error)
        }
    }
}
