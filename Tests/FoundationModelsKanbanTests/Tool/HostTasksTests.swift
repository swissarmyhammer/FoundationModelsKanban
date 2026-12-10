import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the waits of the tasks of a host (card ^xgnsy06): each wait ends when the work is done, and at a cancel of
/// the waiting task, also when a task of the host never ends. A wait that a cancel does not end would stop a close of
/// the host for ever, and a test of it would hang and not fail.
@Suite("HostTasks: each wait ends at a cancel")
struct HostTasksTests {
    /// The work of the task of each test that does not end until the test releases its gate.
    static let heldWork = HostWork(name: "a task of the test that does not end")
    @Test("A wait until no task of the host runs ends at a cancel, while a task still runs")
    func waitUntilEmptyEndsAtCancel() async throws {
        let tasks = HostTasks()
        let gate = TestGate(named: "a task of the host that does not end")
        defer { gate.release() }
        tasks.start(Self.heldWork) {
            try? await gate.waitUntilReleased()
        }
        let waiting = Task {
            await tasks.waitUntilEmpty()
        }
        waiting.cancel()
        #expect(await Self.ends(waiting))
        #expect(await waiting.value == [Self.heldWork])
    }

    @Test("A close of the host ends at a cancel, while a task of the host still runs")
    func closeEndsAtCancel() async throws {
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let gate = TestGate(named: "a task of the host that does not end")
        defer { gate.release() }
        host.tasks.start(Self.heldWork) {
            try? await gate.waitUntilReleased()
        }
        let closing = Task {
            await host.close()
        }
        await probe.closeStart.waitForArrival()
        closing.cancel()
        #expect(await Self.ends(closing))
        #expect(host.tasks.runningWork == [Self.heldWork])
    }

    /// Tells whether a task ends before the time limit of a file event (``FolderEventWait/timeLimit``). The call does
    /// not wait for the task after the limit, so a task that never ends makes the test fail, not hang.
    ///
    /// - Parameter task: The task.
    /// - Returns: `true` when the task ended before the limit.
    static func ends<Value: Sendable>(_ task: Task<Value, Never>) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let first = Mutex<CheckedContinuation<Bool, Never>?>(continuation)
            Task {
                _ = await task.value
                first.withLock { first in first.take() }?.resume(returning: true)
            }
            Task {
                try? await Task.sleep(for: FolderEventWait.timeLimit)
                first.withLock { first in first.take() }?.resume(returning: false)
            }
        }
    }
}
