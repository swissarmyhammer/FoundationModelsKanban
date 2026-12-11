import Foundation
import Testing

/// Tests the shared ``TestGate`` of the test target: the arrival signal, the release, the two waits for the release,
/// and the time limit of each async wait.
@Suite("Test gate: one gate that holds a call until the test releases it", .teardown)
struct TestGateTests {
    /// The time limit of the gates of the two tests of the limit. No call arrives at these gates and no test releases
    /// them, so the limit only decides how long those tests run; a short limit keeps them fast.
    static let shortLimit = Duration.milliseconds(50)

    /// The number of arrivals of the tests of a wait for a second arrival.
    static let twoArrivals = 2

    /// The name of the gates of the tests of the limit, which the issue of the limit names.
    static let limitedGateName = "the gate of the limit test"

    @Test("A wait for an arrival that reaches the time limit records an issue that names the gate, and returns")
    func arrivalWaitEndsAtLimit() async {
        let gate = TestGate(named: Self.limitedGateName, limit: Self.shortLimit)
        await withKnownIssue {
            await gate.waitForArrival()
        } matching: { issue in
            issue.comments.contains { comment in comment.rawValue.contains(Self.limitedGateName) }
        }
    }

    @Test("A wait for the release that reaches the time limit records an issue that names the gate, and returns")
    func releaseWaitEndsAtLimit() async throws {
        let gate = TestGate(named: Self.limitedGateName, limit: Self.shortLimit)
        try await withKnownIssue {
            try await gate.waitUntilReleased()
        } matching: { issue in
            issue.comments.contains { comment in comment.rawValue.contains(Self.limitedGateName) }
        }
    }

    @Test("A thread that blocks at the gate waits until the release")
    func blockedThreadWaitsForRelease() async throws {
        let gate = TestGate()
        let passed = TestGate()
        Thread.detachNewThread {
            gate.blockUntilReleased()
            passed.recordArrival()
        }
        try await Task.sleep(for: EventLogTests.retryPause)
        #expect(passed.arrivalCount == 0)
        gate.release()
        await passed.waitForArrival()
        #expect(passed.arrivalCount == 1)
    }

    @Test("After two releases, each thread that blocks at the gate goes at once")
    func repeatedReleaseLetsEachLaterBlockGo() async {
        let gate = TestGate()
        let passed = TestGate()
        gate.release()
        gate.release()
        Thread.detachNewThread {
            gate.blockUntilReleased()
            gate.blockUntilReleased()
            passed.recordArrival()
        }
        await passed.waitForArrival()
        #expect(gate.isReleased)
    }

    @Test("A wait for an arrival returns after an arrival that came first, also when the test waits two times")
    func waitForArrivalReturnsAfterEarlierArrival() async {
        let gate = TestGate()
        gate.recordArrival()
        await gate.waitForArrival()
        await gate.waitForArrival()
        #expect(gate.arrivalCount == 1)
    }

    @Test("A wait for two arrivals does not end at the first arrival")
    func waitForSecondArrivalNeedsTwo() async {
        let gate = TestGate(named: Self.limitedGateName, limit: Self.shortLimit)
        gate.recordArrival()
        await withKnownIssue {
            await gate.waitForArrival(count: Self.twoArrivals)
        } matching: { issue in
            issue.comments.contains { comment in comment.rawValue.contains(Self.limitedGateName) }
        }
    }

    @Test("A wait for two arrivals ends at the second arrival")
    func waitForSecondArrivalEnds() async throws {
        let gate = TestGate()
        let waiting = TestTeardown.track(Task { await gate.waitForArrival(count: Self.twoArrivals) })
        gate.recordArrival()
        gate.recordArrival()
        try await HostTasksTests.requireEnd(of: waiting, waitingFor: "the wait for two arrivals")
        #expect(gate.arrivalCount == Self.twoArrivals)
    }

    @Test("A task that waits for the release goes on after the release")
    func asyncWaitEndsAtRelease() async throws {
        let gate = TestGate()
        let waiter = TestTeardown.track(Task { try await gate.waitUntilReleased() })
        gate.release()
        try await HostTasksTests.requireValue(of: waiter, waitingFor: "the wait for the release of the gate")
        #expect(gate.isReleased)
    }

    @Test("A task that waits for the release throws CancellationError when the task is cancelled")
    func asyncWaitEndsAtCancel() async {
        let gate = TestGate()
        let waiter = TestTeardown.track(Task { try await gate.waitUntilReleased() })
        waiter.cancel()
        await #expect(throws: CancellationError.self) {
            try await HostTasksTests.requireValue(of: waiter, waitingFor: "the cancelled wait for the release")
        }
        #expect(!gate.isReleased)
    }
}
