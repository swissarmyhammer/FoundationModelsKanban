import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests that the dependency walks of the readiness of a board have a cancellation point for each task, and that a
/// cancel gives no wrong answer (divergence.md §58, card ^d6y9p5z).
///
/// A walk is quadratic on a chain of done tasks: each task starts a walk that reads each task before it. A measure on
/// a chain of 4 000 done tasks (debug build) took 5.3 s for the first readiness of the board. So the walks of the
/// readiness have a point for each task. A point of this code cannot throw, because the same derivation also runs in
/// code that has no error to give. A cancel stops the derivation, the readiness keeps the blockers that it has, and
/// the blockers of each other task walk when something asks for them. No test reads a clock: the probe counts the
/// points.
@Suite("Readiness: a cancel stops the dependency walks", .teardown, .timeLimit(.minutes(1)))
struct ReadinessCancelTests {
    /// The number of tasks of the chain of a test.
    static let chainLength = 6

    /// The number of the point of the cancel in the tests that stop the derivation.
    static let stopPoint = 3

    /// The number of the point of the cancel in the test of an update: the second task that the update computes.
    static let updatePoint = 2

    /// The place of the task that the update test of the chain changes: the middle of the chain, so that the change
    /// touches the tasks from it to the end, and not each task.
    static let changedPlace = 3

    /// The number of tasks that the change of the task at ``changedPlace`` touches: it, and each task after it.
    static let chainTouchedCount = chainLength - changedPlace

    /// The number of the first cancellation point.
    static let firstPoint = 1

    /// The number of tasks of ``blockedBoard()``.
    static let blockedBoardTaskCount = 6

    /// The number of tasks that the change of ``blockedBoard()`` touches: the two tasks of the cycle.
    static let cycleTouchedCount = 2

    /// The place of the first done task of the cycle in ``blockedBoard()``.
    static let cycleFirst = 3

    /// The place of the second done task of the cycle in ``blockedBoard()``.
    static let cycleSecond = 4

    /// The number of tasks of ``blockedBoard()`` that have a blocker: each task but the first.
    static let blockedTaskCount = 5

    /// The number of walks that ``blockedBoard()`` needs: one for each done task of the cycle, which has a done
    /// dependency.
    static let doneWalkCount = 2

    // MARK: - Helpers

    /// Makes a board where each task but the first has a real blocker: the first task is open, two open tasks and a
    /// done task depend on it, and two done tasks depend on each other in a cycle.
    ///
    /// - Returns: The board.
    /// - Throws: An error when a ULID text is not valid.
    static func blockedBoard() throws -> ReadinessFixture {
        var board = ReadinessFixture()
        let open = taskText(0)
        try board.addTask(withULID: open)
        try board.addTask(withULID: taskText(1), dependingOn: [open])
        try board.addTask(withULID: taskText(2), dependingOn: [open])
        try board.addTask(
            withULID: taskText(cycleFirst), inColumn: ReadinessFixture.done, dependingOn: [taskText(cycleSecond)])
        try board.addTask(
            withULID: taskText(cycleSecond), inColumn: ReadinessFixture.done, dependingOn: [taskText(cycleFirst)])
        try board.addTask(withULID: taskText(5), inColumn: ReadinessFixture.done, dependingOn: [open])
        return board
    }

    /// Makes a chain of done tasks: each task depends on the task before it.
    ///
    /// - Parameter count: The number of tasks.
    /// - Returns: The board.
    /// - Throws: An error when a ULID text is not valid.
    static func chain(of count: Int) throws -> ReadinessFixture {
        var board = ReadinessFixture()
        for index in 0..<count {
            let dependencies = index == .zero ? [] : [taskText(index - 1)]
            try board.addTask(
                withULID: taskText(index), inColumn: ReadinessFixture.done, dependingOn: dependencies)
        }
        return board
    }

    /// Gives the ULID text of a task of the chain.
    ///
    /// - Parameter index: The place of the task in the chain.
    /// - Returns: The text.
    static func taskText(_ index: Int) -> String {
        let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
        let base = alphabet.count
        let tail = String(alphabet[index / base]) + String(alphabet[index % base])
        return "01KT6R6HR3KJT6JVNDRAJV8V" + tail
    }

    /// Runs a derivation in a task of its own, which the probe cancels at one cancellation point of the derivation.
    ///
    /// - Parameters:
    ///   - point: The number of the cancellation point that cancels the task, from 1.
    ///   - probe: The observer that counts the points.
    ///   - derivation: The work.
    /// - Returns: The value of the work.
    /// - Throws: An error when the task did not end before the time limit of ``HostTasksTests/ends(_:)``.
    static func run<Value: Sendable>(
        cancellingAtPoint point: Int,
        observedBy probe: CancelAtPointProbe,
        _ derivation: @escaping @Sendable () -> Value
    ) async throws -> Value {
        let armed = TestGate(named: "the arm of the probe")
        let call = TestTeardown.track(
            Task {
                try? await armed.waitUntilReleased()
                return CallCancellation.$current.withValue(CallCancellation(reportingTo: probe), operation: derivation)
            })
        probe.arm(atDerivationPoint: point) { call.cancel() }
        armed.release()
        return try await HostTasksTests.requireValue(
            of: call, waitingFor: "the derivation that is cancelled at point \(point)")
    }

    /// Computes the readiness of a graph from nothing.
    ///
    /// - Parameter graph: The graph.
    /// - Returns: The state.
    static func computed(from graph: Graph) -> ReadinessState {
        ReadinessState(computing: graph, inBoard: DependencyMarkersTests.boardKey, reading: .unavailable)
    }

    // MARK: - Points

    @Test("The first readiness of a board has one cancellation point for each task")
    func eachTaskHasAPoint() async throws {
        let graph = try Self.chain(of: Self.chainLength).graph
        let probe = CancelAtPointProbe()
        let state = try await Self.run(cancellingAtPoint: .max, observedBy: probe) { Self.computed(from: graph) }

        #expect(probe.derivationPointCount == Self.chainLength)
        // Each task but the first has a done dependency, so it starts one walk.
        #expect(state.walkCount == Self.chainLength - 1)
    }

    @Test("A readiness that a change updates has one cancellation point for each task that the change touches")
    func eachTouchedTaskHasAPoint() async throws {
        let board = try Self.chain(of: Self.chainLength)
        let before = Self.computed(from: board.graph)
        var changed = board
        try changed.addTask(
            withULID: Self.taskText(Self.changedPlace), titled: "changed", inColumn: ReadinessFixture.done,
            dependingOn: [Self.taskText(Self.changedPlace - 1)])
        let graph = changed.graph
        let probe = CancelAtPointProbe()
        let state = try await Self.run(cancellingAtPoint: .max, observedBy: probe) {
            before.updated(to: graph, inBoard: DependencyMarkersTests.boardKey, reading: .unavailable)
        }

        // The change touches the changed task and each task that depends on it, also through other tasks. A full
        // computation would have a point for each task of the chain.
        #expect(probe.derivationPointCount == Self.chainTouchedCount)
        #expect(state?.walkCount == Self.chainTouchedCount)
    }

    // MARK: - A cancel

    @Test("A cancel stops the walks of the first readiness at its point")
    func cancelStopsTheWalks() async throws {
        let graph = try Self.chain(of: Self.chainLength).graph
        let probe = CancelAtPointProbe()
        let state = try await Self.run(cancellingAtPoint: Self.stopPoint, observedBy: probe) {
            Self.computed(from: graph)
        }

        // The tasks before the point of the cancel got their blockers. The point of the cancel and each task after it
        // got no blocker, and no later point came.
        #expect(probe.derivationPointCount == Self.stopPoint)
        #expect(state.blockers.count == Self.stopPoint - 1)
    }

    @Test("A cancel stops the update of a readiness at its point, and the update keeps the blockers of the other tasks")
    func cancelStopsTheUpdate() async throws {
        let board = try Self.blockedBoard()
        let before = Self.computed(from: board.graph)
        var changed = board
        try changed.addTask(
            withULID: Self.taskText(Self.cycleFirst), titled: "changed", inColumn: ReadinessFixture.done,
            dependingOn: [Self.taskText(Self.cycleSecond)])
        let graph = changed.graph
        let probe = CancelAtPointProbe()
        let state = try await Self.run(cancellingAtPoint: Self.firstPoint, observedBy: probe) {
            before.updated(to: graph, inBoard: DependencyMarkersTests.boardKey, reading: .unavailable)
        }

        // Only the update path keeps the blockers of the tasks that the change did not touch: a full computation that
        // the same cancel stops has no blocker at all.
        #expect(probe.derivationPointCount == Self.firstPoint)
        #expect(state?.blockers.count == Self.blockedBoardTaskCount - Self.cycleTouchedCount)
        #expect(state?.isComplete == false)
    }

    @Test("A cancelled readiness gives the same blockers as a full walk, and the cache keeps nothing of it")
    func cancelledReadinessIsStillRight() async throws {
        let board = try Self.blockedBoard()
        let graph = board.graph
        let cache = ReadinessCache()
        let probe = CancelAtPointProbe()
        let cancelled = try await Self.run(cancellingAtPoint: Self.stopPoint, observedBy: probe) {
            Readiness(of: graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        }
        let full = board.readiness

        // The board is such that a task that the cancel skipped has a real blocker: a walk that gives none is wrong.
        #expect(full.taskOrder.count { slot in !full.blockers(ofTaskAt: slot).isEmpty } == Self.blockedTaskCount)
        for slot in full.taskOrder {
            #expect(cancelled.blockers(ofTaskAt: slot) == full.blockers(ofTaskAt: slot), "task at slot \(slot)")
        }
        #expect(cache.walkCount == .zero)
        // The next read has no state to take, so it walks for each task.
        let next = Readiness(of: graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        #expect(cache.walkCount == Self.doneWalkCount)
        #expect(next.taskOrder.allSatisfy { slot in next.blockers(ofTaskAt: slot) == full.blockers(ofTaskAt: slot) })
    }

    @Test("A cancel in the read of a changed board leaves the old state in the cache, and the next read is right")
    func cancelledReadOfAChangeKeepsTheOldState() async throws {
        let board = try Self.blockedBoard()
        let cache = ReadinessCache()
        _ = Readiness(of: board.graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        var changed = board
        // The change touches the two tasks of the cycle, and no other task.
        try changed.addTask(
            withULID: Self.taskText(Self.cycleFirst), titled: "changed", inColumn: ReadinessFixture.done,
            dependingOn: [Self.taskText(Self.cycleSecond)])
        let graph = changed.graph
        let probe = CancelAtPointProbe()
        let cancelled = try await Self.run(cancellingAtPoint: Self.updatePoint, observedBy: probe) {
            Readiness(of: graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        }
        let full = changed.readiness

        #expect(probe.derivationPointCount == Self.updatePoint)
        for slot in full.taskOrder {
            #expect(cancelled.blockers(ofTaskAt: slot) == full.blockers(ofTaskAt: slot), "task at slot \(slot)")
        }
        // The cancelled update added no walk to the cache: the old state stays in it.
        #expect(cache.walkCount == Self.doneWalkCount)
        // A read of the old graph takes the old state and walks nothing.
        _ = Readiness(of: board.graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        #expect(cache.walkCount == Self.doneWalkCount)
        let next = Readiness(of: graph, inBoard: DependencyMarkersTests.boardKey, cachedIn: cache)
        #expect(cache.walkCount == Self.doneWalkCount * 2)
        #expect(next.taskOrder.allSatisfy { slot in next.blockers(ofTaskAt: slot) == full.blockers(ofTaskAt: slot) })
    }
}
