import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests the waits of the tasks and of the close of a host (card ^xgnsy06): each wait ends when the work is done, and
/// at a cancel of the waiting task, also when a task, a call, a load, or an embed of the host never ends. A cancel of
/// one close ends no other close. A wait that a cancel does not end would stop a close of the host for ever; each test
/// waits with a time limit, so it fails and does not hang.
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
        #expect(
            try await Self.requireValue(of: waiting, waitingFor: "the wait for an empty registry, after its cancel")
                == [Self.heldWork])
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
        try await Self.requireEnd(of: closing, waitingFor: "the close of the host, after its cancel")
        #expect(host.tasks.runningWork == [Self.heldWork])
    }

    @Test(
        "A wait until no task runs reads the registry again when a task started before the wait went on"
    )
    func waitUntilEmptyChecksAgainAfterWake() async throws {
        let tasks = HostTasks()
        let first = TestGate(named: "the first task of the host")
        let second = TestGate(named: "the second task of the host")
        defer {
            first.release()
            second.release()
        }
        tasks.start(Self.heldWork) {
            try? await first.waitUntilReleased()
        }
        let executor = HeldJobExecutor()
        let waiting = Task(executorPreference: executor) {
            await tasks.waitUntilEmpty()
        }
        // The wait runs until it stops at the held task.
        await executor.runNextJobs()
        // The end of the task wakes the wait, and the executor holds the wait before it goes on.
        first.release()
        await executor.waitForJob()
        tasks.start(Self.heldWork) {
            try? await second.waitUntilReleased()
        }
        await executor.runNextJobs()
        second.release()
        await executor.runNextJobs()
        #expect(
            try await Self.requireValue(of: waiting, waitingFor: "the wait for an empty registry, at the end")
                == [])
    }

    @Test("A cancel of one caller of close does not end the close of a different caller")
    func cancelOfOneCloseKeepsOtherClose() async throws {
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        let gate = TestGate(named: "a task of the host that does not end")
        defer { gate.release() }
        host.tasks.start(Self.heldWork) {
            try? await gate.waitUntilReleased()
        }
        let first = Task {
            await host.close()
        }
        await probe.closeStart.waitForArrival()
        let second = Task {
            await host.close()
            return host.tasks.runningWork
        }
        await probe.secondClose.waitForArrival()
        first.cancel()
        try await Self.requireEnd(of: first, waitingFor: "the cancelled first close of the host")
        gate.release()
        #expect(
            try await Self.requireValue(of: second, waitingFor: "the second close of the host, after the first cancel")
                == [])
    }

    @Test("A close of the host ends at a cancel, while a call of a session view still runs")
    func closeEndsAtCancelDuringCall() async throws {
        let directory = try TemporaryDirectory()
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let calls = HeldCallProbe(recordingIn: EventOrder())
        defer { calls.start.release() }
        let view = try await UnheldBoardTests.makeProbedView(
            at: directory.url, on: host, reportingTo: calls)
        let calling = Task { try await CrossRepoFixture.addTask(with: "", on: view) }
        await calls.start.waitForArrival()
        let closing = Task {
            await host.close()
        }
        await probe.closeStart.waitForArrival()
        closing.cancel()
        try await Self.requireEnd(of: closing, waitingFor: "the close of the host, after its cancel, during a call")
        calls.start.release()
        try await Self.requireEnd(of: calling, waitingFor: "the call that the close did not wait for")
    }

    @Test("A close of the host ends at a cancel, while the load of a board still runs")
    func closeEndsAtCancelDuringLoad() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let probe = RecordingLoadProbe(holding: .load, recordingIn: EventOrder())
        defer { probe.held.release() }
        let host = HostFixture.makeHost(observingLoadsWith: probe)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            probe.held.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        let root = directory.url
        let opening = Task { try await host.session(workingDirectory: root, actor: HostCloseTests.actor) }
        await probe.held.waitForArrival()
        let closing = Task {
            await host.close()
        }
        await probe.closeStart.waitForArrival()
        closing.cancel()
        try await Self.requireEnd(of: closing, waitingFor: "the close of the host, after its cancel, during a load")
        probe.held.release()
        try await Self.requireEnd(of: opening, waitingFor: "the session open that the close did not wait for")
    }

    @Test("A close of the host ends at a cancel, while an embed of a search still runs")
    func closeEndsAtCancelDuringEmbed() async throws {
        let directory = try TemporaryDirectory()
        _ = try TaskSearchTests.writeFixture(inRepoAt: directory.url)
        let embedder = GatedEmbedder()
        defer { embedder.release() }
        let probe = CloseStartProbe()
        let host = HostFixture.makeHost(observingLoadsWith: probe, embeddingWith: embedder)
        // Each path of the test ends the host, also a `TaskEndTimeout`, and keeps its resources until then.
        defer {
            embedder.release()
            await HostTasksTests.closeAtEnd(of: host)
            withExtendedLifetime(directory) {}
        }
        _ = try await host.session(workingDirectory: directory.url, actor: HostCloseTests.actor)
        await embedder.waitForStart()
        let closing = Task {
            await host.close()
        }
        await probe.closeStart.waitForArrival()
        closing.cancel()
        try await Self.requireEnd(of: closing, waitingFor: "the close of the host, after its cancel, during an embed")
        embedder.release()
    }

    /// Tells whether a task ends before the time limit of a file event (``FolderEventWait/timeLimit``). The call does
    /// not wait for the task after the limit, so a task that never ends makes the test fail, not hang.
    ///
    /// - Parameter task: The task.
    /// - Returns: `true` when the task ended before the limit.
    static func ends<Value: Sendable, Failure: Error>(_ task: Task<Value, Failure>) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            let first = Mutex<CheckedContinuation<Bool, Never>?>(continuation)
            Task {
                _ = await task.result
                first.withLock { first in first.take() }?.resume(returning: true)
            }
            Task {
                try? await Task.sleep(for: FolderEventWait.timeLimit)
                first.withLock { first in first.take() }?.resume(returning: false)
            }
        }
    }

    /// Requires that a task ends before the time limit of ``ends(_:)``, so that a task that never ends makes the test
    /// fail, not hang.
    ///
    /// - Parameters:
    ///   - task: The task.
    ///   - wait: What the test waits for, for example "the close of the host". The failure message names it.
    /// - Throws: ``TaskEndTimeout`` when the task did not end before the limit.
    static func requireEnd<Value: Sendable, Failure: Error>(
        of task: Task<Value, Failure>,
        waitingFor wait: String
    ) async throws {
        guard await ends(task) else {
            throw TaskEndTimeout(wait: wait)
        }
    }

    /// Gives the value of a task that ends before the time limit of ``ends(_:)``.
    ///
    /// - Parameters:
    ///   - task: The task.
    ///   - wait: What the test waits for, for example "the call of the first reader". The failure message names it.
    /// - Returns: The value of the task.
    /// - Throws: The error of the task, or ``TaskEndTimeout`` when the task did not end before the limit.
    static func requireValue<Value: Sendable, Failure: Error>(
        of task: Task<Value, Failure>,
        waitingFor wait: String
    ) async throws -> Value {
        try await requireEnd(of: task, waitingFor: wait)
        return try await task.value
    }

    /// Closes a session view, and requires that the close ends before the time limit of ``ends(_:)``.
    ///
    /// - Parameters:
    ///   - view: The view.
    ///   - wait: What the test waits for, for example "the close of the view of the first board". The failure message
    ///     names it.
    /// - Throws: ``TaskEndTimeout`` when the close did not end before the limit.
    static func requireClose(of view: KanbanGraph, waitingFor wait: String) async throws {
        try await requireEnd(of: Task { await view.close() }, waitingFor: wait)
    }

    /// Closes a host, and requires that the close ends before the time limit of ``ends(_:)``.
    ///
    /// - Parameters:
    ///   - host: The host.
    ///   - wait: What the test waits for, for example "the close of the host". The failure message names it.
    /// - Throws: ``TaskEndTimeout`` when the close did not end before the limit.
    static func requireClose(of host: KanbanHost, waitingFor wait: String) async throws {
        try await requireEnd(of: Task { await host.close() }, waitingFor: wait)
    }

    /// Closes a host in the `defer` of a test, so that each path of the test ends the host, also the path of a
    /// ``TaskEndTimeout``. The close runs in a `Task`, and the call waits for that task at most the time limit of
    /// ``ends(_:)``, so a host that cannot close does not hang the test. A host that is closed already returns at once.
    ///
    /// - Parameter host: The host.
    static func closeAtEnd(of host: KanbanHost) async {
        _ = await ends(Task { await host.close() })
    }
}

/// The error of a task that did not end before the time limit ``FolderEventWait/timeLimit``.
struct TaskEndTimeout: Error, CustomStringConvertible {
    /// What the test waited for.
    let wait: String

    /// The message of the test failure.
    var description: String {
        "The task did not end before the time limit (\(FolderEventWait.timeLimit)). The test waited for \(wait)."
    }
}

/// A task executor that holds each job of its tasks until the test runs it, so that the test chooses when a woken task
/// goes on.
final class HeldJobExecutor: TaskExecutor {
    /// The jobs that the executor holds, and the gate where the next job records its arrival.
    private struct State {
        /// The jobs that did not run yet, in their order.
        var jobs: [UnownedJob] = []

        /// The gate of the next job. Each run of the jobs makes a new gate.
        var arrival = HeldJobExecutor.makeArrivalGate()
    }

    /// The state, behind a lock, because the jobs come from different threads.
    private let state = Mutex(State())

    /// Makes the gate where the next job records its arrival.
    ///
    /// - Returns: The gate.
    private static func makeArrivalGate() -> TestGate {
        TestGate(named: "a job of the held executor")
    }

    /// Holds a job.
    ///
    /// - Parameter job: The job.
    func enqueue(_ job: consuming ExecutorJob) {
        let held = UnownedJob(job)
        let arrival = state.withLock { state in
            state.jobs.append(held)
            return state.arrival
        }
        arrival.recordArrival()
    }

    /// Waits until the executor holds a job, at most the time limit of the gate (``TestGate/limit``).
    func waitForJob() async {
        await state.withLock { state in state.arrival }.waitForArrival()
    }

    /// Waits until the executor holds a job, and then runs each job that it holds, also each job that a run adds.
    func runNextJobs() async {
        await waitForJob()
        while let job = nextJob() {
            job.runSynchronously(on: asUnownedTaskExecutor())
        }
    }

    /// Takes the first job that the executor holds. When it holds no job any more, the next job gets a new gate.
    ///
    /// - Returns: The job, or `nil`.
    private func nextJob() -> UnownedJob? {
        state.withLock { state in
            guard !state.jobs.isEmpty else {
                state.arrival = Self.makeArrivalGate()
                return nil
            }
            return state.jobs.removeFirst()
        }
    }
}
