import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the bound of the change log of a board (card ^w7qcgdy, divergence.md §60): the log keeps each change after
/// the oldest cursor that a live subscriber or a read in flight holds, and drops each change when none holds one. A
/// cursor of a dropped change gives `RESYNC_REQUIRED`.
///
/// Each test uses a feed in memory only. No test reads a file.
@Suite("Change log bound: the oldest cursor of a live subscriber or of a read in flight", .teardown)
struct ChangeLogBoundTests {
    /// The owner of the subscriber with the filter that keeps nothing.
    static let narrowOwner = ObjectIdentifier(Int.self)

    /// The owner of the other subscribers.
    static let readerOwner = ObjectIdentifier(String.self)

    /// The owner of the subscriber whose relay a test holds (``RelayHold``).
    static let heldOwner = ObjectIdentifier(Double.self)

    /// A filter that keeps no change of the fixture: the fixture changes the board node only. A subscriber with this
    /// filter gets no event, and the feed moves its cursor over each change (card ^wx6nhha).
    static let noBoardChange = "type:task"

    /// Makes a feed with an empty log.
    ///
    /// - Returns: The feed.
    static func makeFeed() -> ChangeFeed {
        ChangeFeed(keepingTasksIn: HostTasks())
    }

    /// Makes a feed whose relay of the subscribers of ``heldOwner`` waits at a gate, before it gives each change to its
    /// stream. The gate opens at the end of the test.
    ///
    /// - Returns: The feed and the hold of the relay.
    static func makeHeldFeed() -> (feed: ChangeFeed, hold: RelayHold) {
        let hold = RelayHold()
        TestTeardown.atEnd { hold.gate.release() }
        return (ChangeFeed(keepingTasksIn: HostTasks(), observingRelaysWith: hold), hold)
    }

    /// Adds a subscriber after a cursor.
    ///
    /// - Parameters:
    ///   - cursor: The cursor to resume after, or `nil` for the new changes only.
    ///   - feed: The feed.
    ///   - filter: The text of the filter, or `nil` for no filter.
    ///   - owner: The owner of the subscriber.
    /// - Returns: The events of the subscriber.
    /// - Throws: An error when the filter does not parse.
    static func read(
        after cursor: String?,
        of feed: ChangeFeed,
        filteredBy filter: String? = nil,
        ownedBy owner: ObjectIdentifier = readerOwner
    ) async throws -> AsyncThrowingStream<ChangeEvent, Error> {
        await feed.subscribe(after: cursor, filteredBy: try ChangeFilter(parsing: filter), ownedBy: owner)
    }

    /// Reads a stream to its end, and gives the code of its error.
    ///
    /// - Parameter stream: The stream.
    /// - Returns: The code of the error that ends the stream, or `nil` when it ends with no error.
    static func endCode(of stream: AsyncThrowingStream<ChangeEvent, Error>) async -> String? {
        do {
            _ = try await ChangeFeedTests.eventCount(of: stream)
            return nil
        } catch {
            return (error as? GraphQLToolkitError)?.code
        }
    }

    /// Makes the transactions of some new changes.
    ///
    /// - Parameter count: The number of transactions.
    /// - Returns: The transactions.
    static func newTransactions(_ count: Int) -> [NodeID] {
        (0..<count).map { _ in NodeID(text: ULID().ulidString) }
    }

    // MARK: - Live subscribers

    @Test("A live subscriber with a filter that keeps nothing lets the log drop each change: an earlier cursor resyncs")
    func subscriberWithNarrowFilterLetsTheLogDrop() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let narrow = try await Self.read(
            after: nil, of: feed, filteredBy: Self.noBoardChange, ownedBy: Self.narrowOwner)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(2), to: feed)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        withExtendedLifetime(narrow) {}
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("A live subscriber that got a change lets the log drop it: an earlier cursor gives RESYNC_REQUIRED")
    func subscriberThatGotAChangeLetsTheLogDropIt() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let reader = try await Self.read(after: nil, of: feed)
        let txns = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        _ = try await ChangeFeedTests.transactions(txns.count, of: reader)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("With no live subscriber, a change is dropped: its earlier cursor gives RESYNC_REQUIRED")
    func changeWithNoSubscriberIsDropped() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("With no live subscriber, the cursor of the newest change still resumes with each later change")
    func newestCursorResumesAfterDrop() async throws {
        let feed = Self.makeFeed()
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        let newest = await feed.cursor
        let stream = try await Self.read(after: newest, of: feed)
        let later = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: later, to: feed)
        let resumed = try await ChangeFeedTests.transactions(later.count, of: stream)
        feed.finish()
        #expect(resumed == later)
    }

    // MARK: - Subscribers that wait for an event

    @Test("A change that the filter keeps holds the log while the relay did not give it to the stream yet")
    func keptChangeHoldsLogUntilItsEvent() async throws {
        let (feed, relayHold) = Self.makeHeldFeed()
        let start = await feed.cursor
        let held = try await Self.read(after: nil, of: feed, ownedBy: Self.heldOwner)
        let txns = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        await relayHold.gate.waitForArrival()
        let stream = try await Self.read(after: start, of: feed)
        let resumed = try await ChangeFeedTests.transactions(txns.count, of: stream)
        feed.finish()
        withExtendedLifetime(held) {}
        #expect(resumed == txns)
    }

    @Test("A change that the filter keeps and that the replay of a resume gives holds the log until its event")
    func keptReplayChangeHoldsLogUntilItsEvent() async throws {
        let (feed, relayHold) = Self.makeHeldFeed()
        let start = await feed.cursor
        let read = feed.holdRead(at: start)
        let txns = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        let held = try await Self.read(after: start, of: feed, ownedBy: Self.heldOwner)
        await relayHold.gate.waitForArrival()
        read.release()
        await feed.dropReadChanges()
        let stream = try await Self.read(after: start, of: feed)
        let resumed = try await ChangeFeedTests.transactions(txns.count, of: stream)
        feed.finish()
        withExtendedLifetime(held) {}
        #expect(resumed == txns)
    }

    @Test("A subscriber that waits for an event and whose owner finishes releases its cursor: the log drops")
    func finishedSubscriberReleasesItsCursor() async throws {
        let (feed, relayHold) = Self.makeHeldFeed()
        let start = await feed.cursor
        let held = try await Self.read(after: nil, of: feed, ownedBy: Self.heldOwner)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        await relayHold.gate.waitForArrival()
        feed.finish(ownedBy: Self.heldOwner)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        withExtendedLifetime(held) {}
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("A subscriber that waits for an event and whose reader cancels releases its cursor: the log drops")
    func cancelledSubscriberReleasesItsCursor() async throws {
        let (feed, relayHold) = Self.makeHeldFeed()
        let start = await feed.cursor
        let held = try await Self.read(after: nil, of: feed, ownedBy: Self.heldOwner)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        await relayHold.gate.waitForArrival()
        let reader = TestTeardown.track(Task { try await ChangeFeedTests.eventCountWithoutLimit(of: held) })
        reader.cancel()
        _ = try await HostTasksTests.requireValue(
            of: reader, waitingFor: "the read of the held stream, after the cancel")
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        #expect(code == ChangeCursorTests.resyncCode)
    }

    // MARK: - Reads in flight

    @Test("A read in flight keeps the changes after its cursor, with no live subscriber")
    func readInFlightKeepsLaterChanges() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let hold = feed.holdRead(at: start)
        let txns = Self.newTransactions(2)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        let stream = try await Self.read(after: start, of: feed)
        let resumed = try await ChangeFeedTests.transactions(txns.count, of: stream)
        feed.finish()
        hold.release()
        #expect(resumed == txns)
    }

    @Test("A read that ended holds no change: its cursor gives RESYNC_REQUIRED when no subscriber is live")
    func endedReadHoldsNothing() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let hold = feed.holdRead(at: start)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        hold.release()
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("A read in flight of an older cursor keeps the changes that a newer live subscriber already read")
    func olderReadKeepsWhatANewerSubscriberRead() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let hold = feed.holdRead(at: start)
        let reader = try await Self.read(after: nil, of: feed)
        let txns = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        _ = try await ChangeFeedTests.transactions(txns.count, of: reader)
        let stream = try await Self.read(after: start, of: feed)
        let resumed = try await ChangeFeedTests.transactions(txns.count, of: stream)
        feed.finish()
        hold.release()
        #expect(resumed == txns)
    }

    @Test("A read in flight whose cursor is no cursor of the log holds nothing and does not stop the drop")
    func foreignReadHoldsNothing() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let hold = feed.holdRead(at: "not-a-cursor")
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        hold.release()
        #expect(code == ChangeCursorTests.resyncCode)
    }
}

/// Holds the relay of the subscribers of ``ChangeLogBoundTests/heldOwner``: it waits at a gate, with the change that it
/// read from the log, before it gives that change to its stream. The relays of the other owners go on.
final class RelayHold: RelayObserver {
    /// The gate that the held relay waits at. Each arrival is a change that a held relay read.
    let gate = TestGate(named: "the relay of the held subscriber")

    func relayWillDeliver(toSubscriberOf owner: ObjectIdentifier) async {
        guard owner == ChangeLogBoundTests.heldOwner else {
            return
        }
        gate.recordArrival()
        try? await gate.waitUntilReleased()
    }
}
