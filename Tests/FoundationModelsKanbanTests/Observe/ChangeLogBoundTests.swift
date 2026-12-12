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
    /// The owner of the subscriber that holds the old cursor.
    static let holderOwner = ObjectIdentifier(Int.self)

    /// The owner of the other subscribers.
    static let readerOwner = ObjectIdentifier(String.self)

    /// A filter that keeps no change of the fixture: the fixture changes the board node only. A subscriber with this
    /// filter gets no event, so it holds the cursor of its start.
    static let noBoardChange = "type:task"

    /// Makes a feed with an empty log.
    ///
    /// - Returns: The feed.
    static func makeFeed() -> ChangeFeed {
        ChangeFeed(keepingTasksIn: HostTasks())
    }

    /// Adds a subscriber that holds the cursor of the log now, and gets no change of the fixture.
    ///
    /// - Parameter feed: The feed.
    /// - Returns: The events of the subscriber.
    /// - Throws: An error when the filter does not parse.
    static func holdCursor(of feed: ChangeFeed) async throws -> AsyncThrowingStream<ChangeEvent, Error> {
        await feed.subscribe(after: nil, filteredBy: try ChangeFilter(parsing: noBoardChange), ownedBy: holderOwner)
    }

    /// Adds a subscriber with no filter, after a cursor.
    ///
    /// - Parameters:
    ///   - cursor: The cursor to resume after, or `nil` for the new changes only.
    ///   - feed: The feed.
    /// - Returns: The events of the subscriber.
    /// - Throws: An error when the empty filter does not parse.
    static func read(after cursor: String?, of feed: ChangeFeed) async throws -> AsyncThrowingStream<ChangeEvent, Error>
    {
        await feed.subscribe(after: cursor, filteredBy: try ChangeFilter(parsing: nil), ownedBy: readerOwner)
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

    @Test("A live subscriber that holds an old cursor keeps the later changes, also after a different reader read them")
    func oldLiveCursorKeepsLaterChanges() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let holder = try await Self.holdCursor(of: feed)
        let reader = try await Self.read(after: nil, of: feed)
        let txns = Self.newTransactions(2)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        let read = try await Self.transactions(txns.count, of: reader)
        let resumed = try await Self.transactions(txns.count, of: try await Self.read(after: start, of: feed))
        feed.finish()
        withExtendedLifetime(holder) {}
        #expect(read == txns)
        #expect(resumed == txns)
    }

    @Test("A live subscriber that got a change lets the log drop it: an earlier cursor gives RESYNC_REQUIRED")
    func subscriberThatGotAChangeLetsTheLogDropIt() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let reader = try await Self.read(after: nil, of: feed)
        let txns = Self.newTransactions(1)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        _ = try await Self.transactions(txns.count, of: reader)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        #expect(code == ChangeCursorTests.resyncCode)
    }

    @Test("After the last live subscriber leaves, a cursor of an earlier change gives RESYNC_REQUIRED")
    func lastSubscriberLeavingDropsEachChange() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let holder = try await Self.holdCursor(of: feed)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: Self.newTransactions(1), to: feed)
        feed.finish(ownedBy: Self.holderOwner)
        let code = await Self.endCode(of: try await Self.read(after: start, of: feed))
        feed.finish()
        withExtendedLifetime(holder) {}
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
        let resumed = try await Self.transactions(later.count, of: stream)
        feed.finish()
        #expect(resumed == later)
    }

    // MARK: - Reads in flight

    @Test("A read in flight keeps the changes after its cursor, with no live subscriber")
    func readInFlightKeepsLaterChanges() async throws {
        let feed = Self.makeFeed()
        let start = await feed.cursor
        let hold = feed.holdRead(at: start)
        let txns = Self.newTransactions(2)
        try await ChangeFeedTests.appendBoardChanges(inTransactions: txns, to: feed)
        let resumed = try await Self.transactions(txns.count, of: try await Self.read(after: start, of: feed))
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
        _ = try await Self.transactions(txns.count, of: reader)
        let resumed = try await Self.transactions(txns.count, of: try await Self.read(after: start, of: feed))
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
