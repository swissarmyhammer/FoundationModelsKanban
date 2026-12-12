import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the move of the subscribers of one owner from one ``ChangeFeed`` to a different feed (divergence.md §16): a
/// session view moves its subscribers when a new repo replaces the repo of a related board at the same path.
///
/// Each test uses feeds in memory only. No test reads a file.
@Suite("Change feed: move the subscribers of one owner to a different feed", .teardown)
struct ChangeFeedTests {
    /// The owner of the subscribers that a test moves.
    static let movedOwner = ObjectIdentifier(Int.self)

    /// The owner of the subscribers that stay in the old feed.
    static let otherOwner = ObjectIdentifier(String.self)

    /// Makes two feeds: the old feed and the new feed of a move.
    ///
    /// - Returns: The old feed and the new feed.
    static func makeFeeds() -> (old: ChangeFeed, new: ChangeFeed) {
        let tasks = HostTasks()
        return (ChangeFeed(keepingTasksIn: tasks), ChangeFeed(keepingTasksIn: tasks))
    }

    /// Adds a subscriber with no filter to a feed, for the new changes only.
    ///
    /// - Parameters:
    ///   - feed: The feed.
    ///   - owner: The owner of the subscriber.
    /// - Returns: The events of the subscriber.
    /// - Throws: An error when the empty filter does not parse.
    static func subscribe(
        to feed: ChangeFeed,
        ownedBy owner: ObjectIdentifier
    ) async throws -> AsyncThrowingStream<ChangeEvent, Error> {
        await feed.subscribe(after: nil, filteredBy: try ChangeFilter(parsing: nil), ownedBy: owner)
    }

    /// Reads a stream until it ends, and counts its events. The read has the time limit
    /// ``FolderEventWait/timeLimit``, so a stream that never ends fails the test and does not hang it. A test that
    /// cancels the reader uses ``eventCountWithoutLimit(of:)``, because a limit inside the read gives a
    /// `CancellationError` when the cancel comes first.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The number of events.
    /// - Throws: ``FolderEventTimeout`` when the stream does not end before the limit, or the error that ends the
    ///   stream.
    static func eventCount(of stream: AsyncThrowingStream<ChangeEvent, Error>) async throws -> Int {
        try await FolderEventWait.withinTimeLimit(waitingFor: "the end of a change feed stream", at: feedName) {
            try await eventCountWithoutLimit(of: stream)
        }
    }

    /// Reads a stream until it ends, and counts its events. The read has no limit of its own: the test that calls it
    /// in a task that it cancels bounds the task with ``HostTasksTests/requireValue(of:waitingFor:)``.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The number of events.
    /// - Throws: The error that ends the stream.
    static func eventCountWithoutLimit(of stream: AsyncThrowingStream<ChangeEvent, Error>) async throws -> Int {
        try await stream.reduce(0) { count, _ in count + 1 }
    }

    /// Reads the first event of a stream, and gives its transaction. The read has the time limit
    /// ``FolderEventWait/timeLimit``, so a stream that gives no event fails the test and does not hang it.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The transaction of the first event, or `nil` when the stream ends with no event.
    /// - Throws: ``FolderEventTimeout`` when the stream gives no event before the limit, or the error that ends the
    ///   stream.
    static func firstTransaction(of stream: AsyncThrowingStream<ChangeEvent, Error>) async throws -> NodeID? {
        try await FolderEventWait.withinTimeLimit(waitingFor: "the first event of a change feed stream", at: feedName) {
            try await stream.first { _ in true }?.change.txn
        }
    }

    /// Reads the transactions of the next events of a stream, with the time limit of a wait of a test.
    ///
    /// - Parameters:
    ///   - count: The number of events.
    ///   - stream: The stream.
    /// - Returns: The transactions, in order.
    /// - Throws: ``FolderEventTimeout`` when the events do not come before the time limit, or the error of the stream.
    static func transactions(
        _ count: Int,
        of stream: AsyncThrowingStream<ChangeEvent, Error>
    ) async throws -> [NodeID] {
        try await FolderEventWait.withinTimeLimit(waitingFor: "\(count) changes", at: "the change feed of the test") {
            try await stream.prefix(count).reduce(into: [NodeID]()) { got, event in got.append(event.change.txn) }
        }
    }

    /// The object of the waits for a stream of a change feed. The failure message at the time limit names it.
    private static let feedName = "the change feed"

    /// Appends one change of the board node to the change log of a feed. The change has no field change, and the
    /// empty filter keeps it, because the fixture graph has a board node that is not a tombstone.
    ///
    /// - Parameters:
    ///   - txn: The transaction of the change.
    ///   - feed: The feed.
    /// - Throws: An error when a ULID text of the fixture graph is not valid.
    static func appendBoardChange(inTransaction txn: NodeID, to feed: ChangeFeed) async throws {
        try await appendBoardChanges(inTransactions: [txn], to: feed)
    }

    /// Appends one change of the board node for each transaction to the change log of a feed, in one round, as
    /// ``appendBoardChange(inTransaction:to:)`` makes each one.
    ///
    /// - Parameters:
    ///   - txns: The transactions of the changes, in order.
    ///   - feed: The feed.
    /// - Throws: An error when a ULID text of the fixture graph is not valid.
    static func appendBoardChanges(inTransactions txns: [NodeID], to feed: ChangeFeed) async throws {
        let graph = try QueryFixture().graph
        let key = DependencyMarkersTests.boardKey
        let view = BoardView(of: graph, inBoard: key)
        let update = NodeUpdate(
            ref: .board,
            id: view.id(of: .board),
            type: .board,
            kind: .updated,
            fields: [],
            boardKey: key
        )
        let changes = txns.map { txn in
            Change(
                txn: txn,
                at: DependencyMarkersTests.time,
                actorRef: ReplayTests.actor,
                ops: [MutationName.updateBoard],
                boards: [key],
                undone: false,
                undoes: nil,
                nodeUpdates: [update],
                logCursor: nil,
                purged: []
            )
        }
        let stamp = EventStamp(
            actingAs: ReplayTests.actor,
            mintingFrom: FixedULIDSource(at: ReplayTests.date(atStep: .zero)),
            after: nil
        )
        let board = EventBoard(
            work: WorkingCopy(graph: graph, events: [], stamp: stamp, after: nil),
            key: key,
            source: BoardSource(
                directory: FileManager.default.temporaryDirectory,
                search: TaskSearch(embeddingWith: nil),
                events: [],
                logs: NodeLogs(of: []),
                readiness: ReadinessCache(),
                cursor: nil
            ),
            related: .unavailable
        )
        await feed.append(changes, readingNodesOf: view, resolvingIn: board)
    }

    /// The number of changes of the resume test: one more than the 1024 changes that the bounded change log of a
    /// board kept before (`HostConfiguration.defaultChangeLogCapacity`, removed 2026-12-10), so that a log with that
    /// bound fails the test.
    static let manyChanges = 1025

    @Test("A cursor many changes old that a live subscriber holds resumes with each change after it, in order")
    func oldCursorResumesEachLaterChange() async throws {
        let feed = ChangeFeed(keepingTasksIn: HostTasks())
        let cursor = await feed.cursor
        // The log keeps the changes after the oldest cursor of a live subscriber (card ^w7qcgdy): this subscriber holds
        // the cursor, and gets no change of the fixture.
        let holder = try await ChangeLogBoundTests.holdCursor(of: feed)
        let txns = (0..<Self.manyChanges).map { _ in NodeID(text: ULID().ulidString) }
        try await Self.appendBoardChanges(inTransactions: txns, to: feed)
        let stream = await feed.subscribe(
            after: cursor, filteredBy: try ChangeFilter(parsing: nil), ownedBy: Self.movedOwner)
        let resumed = try await Self.transactions(Self.manyChanges, of: stream)
        feed.finish()
        withExtendedLifetime(holder) {}
        #expect(resumed == txns)
    }

    @Test("A cursor of a log that restart replaced gives RESYNC_REQUIRED with the steps to read the board again")
    func cursorOfReplacedLogNeedsResync() async throws {
        let feed = ChangeFeed(keepingTasksIn: HostTasks())
        let cursor = await feed.cursor
        try await Self.appendBoardChange(inTransaction: NodeID(text: ULID().ulidString), to: feed)
        feed.restart()
        let stream = await feed.subscribe(
            after: cursor, filteredBy: try ChangeFilter(parsing: nil), ownedBy: Self.movedOwner)
        let error = await #expect(throws: GraphQLToolkitError.self) {
            _ = try await Self.eventCount(of: stream)
        }
        feed.finish()
        #expect(error?.code == ChangeCursorTests.resyncCode)
        #expect(error?.message.contains(ChangeCursorTests.readAgainText) == true)
        #expect(error?.message.contains(GraphQLChangeFeedText.order) == true)
    }

    @Test("A restart ends the stream of a live subscriber with RESYNC_REQUIRED and the reason of the restart")
    func restartEndsLiveSubscriber() async throws {
        let feed = ChangeFeed(keepingTasksIn: HostTasks())
        let stream = try await Self.subscribe(to: feed, ownedBy: Self.movedOwner)
        feed.restart()
        let error = await #expect(throws: GraphQLToolkitError.self) {
            _ = try await Self.eventCount(of: stream)
        }
        feed.finish()
        #expect(error?.code == ChangeCursorTests.resyncCode)
        #expect(error?.message.hasPrefix(ChangeFeed.restartReason) == true)
    }

    @Test("The moved subscribers of one owner leave the old feed, and the subscribers of other owners stay")
    func moveTakesOnlySubscribersOfOwner() async throws {
        let (old, new) = Self.makeFeeds()
        let moved = try await Self.subscribe(to: old, ownedBy: Self.movedOwner)
        let stays = try await Self.subscribe(to: old, ownedBy: Self.otherOwner)
        await old.moveSubscribers(ownedBy: Self.movedOwner, to: new)
        #expect(!old.hasSubscribers(ownedBy: Self.movedOwner))
        #expect(new.hasSubscribers(ownedBy: Self.movedOwner))
        #expect(old.hasSubscribers(ownedBy: Self.otherOwner))
        #expect(!new.hasSubscribers(ownedBy: Self.otherOwner))
        withExtendedLifetime((moved, stays)) {}
    }

    @Test("A moved subscriber gets only the changes of the new feed; other owners keep the old feed")
    func movedSubscriberGetsEventsOfNewFeed() async throws {
        let (old, new) = Self.makeFeeds()
        let (oldTxn, newTxn) = (NodeID(text: ReadinessFixture.first), NodeID(text: ReadinessFixture.second))
        let moved = try await Self.subscribe(to: old, ownedBy: Self.movedOwner)
        let stays = try await Self.subscribe(to: old, ownedBy: Self.otherOwner)
        await old.moveSubscribers(ownedBy: Self.movedOwner, to: new)
        try await Self.appendBoardChange(inTransaction: oldTxn, to: old)
        try await Self.appendBoardChange(inTransaction: newTxn, to: new)
        #expect(try await Self.firstTransaction(of: moved) == newTxn)
        #expect(try await Self.firstTransaction(of: stays) == oldTxn)
        old.finish()
        new.finish()
    }

    @Test("A moved subscriber whose stream ends goes away from the new feed")
    func endOfMovedStreamRemovesSubscriberFromNewFeed() async throws {
        let (old, new) = Self.makeFeeds()
        let stream = try await Self.subscribe(to: old, ownedBy: Self.movedOwner)
        await old.moveSubscribers(ownedBy: Self.movedOwner, to: new)
        let reader = TestTeardown.track(Task { try await Self.eventCountWithoutLimit(of: stream) })
        reader.cancel()
        _ = try await HostTasksTests.requireValue(
            of: reader, waitingFor: "the read of the moved stream, after the cancel")
        #expect(!new.hasSubscribers(ownedBy: Self.movedOwner))
    }

    @Test("A move to a finished feed ends the stream of each moved subscriber")
    func moveToFinishedFeedEndsStream() async throws {
        let (old, new) = Self.makeFeeds()
        let stream = try await Self.subscribe(to: old, ownedBy: Self.movedOwner)
        new.finish()
        await old.moveSubscribers(ownedBy: Self.movedOwner, to: new)
        #expect(try await Self.eventCount(of: stream) == 0)
        #expect(!old.hasSubscribers(ownedBy: Self.movedOwner))
    }
}
