import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the cursor that a subscriber holds in the change log of its feed (card ^wx6nhha, divergence.md §60): it moves
/// over each change that the filter of the subscriber leaves out, and stays before each change that the filter keeps
/// until the stream of the subscriber got that change.
///
/// Each test makes the cursors with a real `ChangeLog`, and moves the position by the same calls that the feed makes.
/// No test waits.
@Suite("Subscriber position: the cursor that a subscriber holds in the change log")
struct SubscriberPositionTests {
    /// The cursors of a log that took some changes.
    struct Cursors {
        /// The cursor of the empty log: the start of a subscriber.
        let start: String

        /// The cursor of each change, in order.
        let changes: [String]
    }

    /// Makes the cursors of a log with some changes.
    ///
    /// - Parameter count: The number of changes.
    /// - Returns: The cursor of the start, and the cursor of each change.
    static func makeCursors(changes count: Int) async -> Cursors {
        let log = ChangeLog<Int>(capacity: count + 1)
        let start = await log.cursor
        var changes: [String] = []
        for number in 0..<count {
            changes.append(await log.append(number).cursor)
        }
        return Cursors(start: start, changes: changes)
    }

    /// Makes a position that holds the start of a log and has an armed run: its stream reads the log.
    ///
    /// - Parameter cursors: The cursors of the log.
    /// - Returns: The position, and its run.
    static func makeArmedPosition(at cursors: Cursors) -> (position: SubscriberPosition, run: PositionRun) {
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        let run = position.beginRun()
        run.arm(through: cursors.start)
        return (position, run)
    }

    @Test("A change that the filter leaves out moves the cursor over it")
    func leftOutChangeMovesCursor() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let (position, _) = Self.makeArmedPosition(at: cursors)
        position.appended(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[0])
    }

    @Test("A change that the filter keeps holds the cursor before it until its event is delivered")
    func keptChangeHoldsCursor() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let (position, run) = Self.makeArmedPosition(at: cursors)
        run.keep()
        position.appended(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("The delivery of the change that the filter keeps moves the cursor to that change")
    func deliveryMovesCursorToChange() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let (position, run) = Self.makeArmedPosition(at: cursors)
        run.keep()
        position.appended(through: cursors.changes[0])
        run.delivered(at: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[0])
    }

    @Test("A change that the filter leaves out after a kept change that is not delivered yet does not move the cursor")
    func leftOutChangeAfterPendingKeptChangeHoldsCursor() async throws {
        let cursors = await Self.makeCursors(changes: 2)
        let (position, run) = Self.makeArmedPosition(at: cursors)
        run.keep()
        position.appended(through: cursors.changes[0])
        position.appended(through: cursors.changes[1])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("After the last kept change is delivered, the cursor moves over the left out changes that follow it")
    func deliveryMovesCursorOverLeftOutChangesThatFollow() async throws {
        let cursors = await Self.makeCursors(changes: 2)
        let (position, run) = Self.makeArmedPosition(at: cursors)
        run.keep()
        position.appended(through: cursors.changes[0])
        position.appended(through: cursors.changes[1])
        run.delivered(at: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[1])
    }

    @Test("With two kept changes, the delivery of the first leaves the cursor at the first")
    func deliveryOfFirstOfTwoKeptChangesStopsAtFirst() async throws {
        let cursors = await Self.makeCursors(changes: 3)
        let (position, run) = Self.makeArmedPosition(at: cursors)
        run.keep()
        position.appended(through: cursors.changes[0])
        position.appended(through: cursors.changes[1])
        run.keep()
        position.appended(through: cursors.changes[2])
        run.delivered(at: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[0])
    }

    @Test("A run that is not armed yet does not move the cursor over a change that the log took")
    func unarmedRunHoldsCursor() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        _ = position.beginRun()
        position.appended(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("Arming a run moves the cursor over the changes that the log took, when none of them is kept")
    func armingMovesCursorOverLeftOutChanges() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        let run = position.beginRun()
        position.appended(through: cursors.changes[0])
        run.arm(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[0])
    }

    @Test("A kept change of the replay holds the cursor, also when the run arms after it")
    func keptReplayChangeHoldsCursorAtArming() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        let run = position.beginRun()
        run.keep()
        run.arm(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("A run that a new run replaced neither holds nor delivers: its change moves nothing")
    func replacedRunMovesNothing() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        let replaced = position.beginRun()
        let run = position.beginRun()
        run.arm(through: cursors.start)
        replaced.keep()
        position.appended(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.changes[0])
    }

    @Test("A run that a set of the cursor replaced does not deliver: its change moves nothing")
    func runReplacedBySetDoesNotDeliver() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let (position, replaced) = Self.makeArmedPosition(at: cursors)
        position.set(HeldCursor(cursor: cursors.start))
        replaced.delivered(at: cursors.changes[0])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("A run that a set of the cursor replaced does not arm: the position stays unarmed")
    func runReplacedBySetDoesNotArm() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: cursors.start))
        let replaced = position.beginRun()
        position.set(HeldCursor(cursor: cursors.start))
        replaced.arm(through: cursors.changes[0])
        #expect(position.current?.cursor == cursors.start)
    }

    @Test("A position with no cursor (a resume after a text that is no cursor) stays with no cursor")
    func positionWithNoCursorStaysEmpty() async throws {
        let cursors = await Self.makeCursors(changes: 1)
        let position = SubscriberPosition()
        position.set(HeldCursor(cursor: "not-a-cursor"))
        position.beginRun().arm(through: cursors.start)
        position.appended(through: cursors.changes[0])
        #expect(position.current == nil)
    }
}
