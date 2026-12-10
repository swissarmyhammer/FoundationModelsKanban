import Synchronization

/// The tasks of one ``KanbanHost`` that run now: each task that the host, an engine of the host, or a change feed of
/// an engine starts (card ^tz2k7k4). The task of each watch, each step of the watches, each load, each start of the
/// watches of the scan places, each change stream of a folder, and each relay of a subscription starts through
/// ``start(_:)``. Each call of the embedder of a search of the host runs through ``runUnlessRefused(_:)``.
///
/// A task removes itself when it ends, so the registry holds only the tasks that run. ``KanbanHost/close()`` waits
/// until the registry is empty (``waitUntilEmpty()``): it waits again for each task that a task started while the
/// close waited.
///
/// Each task runs as the work of its host (``runAsWork(_:)``): it has the task-local mark of the registry of
/// its host (``isInsideWork``). A call of a session view and the board load of a new session run as work of the host
/// too (``KanbanGraph``, ``KanbanHost/session(workingDirectory:actor:)``). A close of a host from inside the work of
/// the same host never returns, because the close waits for that work: ``KanbanHost/close()`` checks the mark and
/// stops at once with a clear error. The mark names its host, so a close of a different host from inside this work
/// runs as usual.
///
/// Swift copies the task-local values into each unstructured `Task` that starts inside the work, so such a task is
/// work of the same host too. The host cannot know whether the work awaits that task. Thus a close of the same host
/// from such a task is refused too: this is the safe side, because a close that the work awaits would never return.
/// A task that must close the host from inside its work starts with `Task.detached`, which copies no task-local value,
/// and the work does not await it.
final class HostTasks: Sendable {
    /// The registry, behind a lock, because tasks start and end on different threads.
    private struct State {
        /// The wait for the end of each task that runs, by the number of the task.
        var running: [UInt64: @Sendable () async -> Void] = [:]

        /// The number of the last task. Each task gets the next number.
        var lastNumber: UInt64 = 0

        /// `true` after ``refuseGuardedWork()``: ``runUnlessRefused(_:)`` starts no new work.
        var refusesGuardedWork = false
    }

    /// The registries of the hosts whose work the task runs now (``runAsWork(_:)``). Work of one host can run inside
    /// work of a different host, so the mark holds each of them. The mark holds each registry itself, not its address:
    /// while a task has the mark, its registry stays alive, so a new registry at a reused address never counts as a
    /// registry of the mark.
    @TaskLocal private static var workingRegistries: [HostTasks] = []

    /// The registry.
    private let state = Mutex(State())

    /// Makes an empty registry.
    init() {}

    /// `true` while the task runs work of the host of this registry: a task of ``start(_:)``, a call of a session view,
    /// the board load of a new session, or a task that one of these started with `Task` (not `Task.detached`).
    var isInsideWork: Bool {
        Self.workingRegistries.contains { registry in registry === self }
    }

    /// The number of the tasks of the registry that run now. A test reads it to prove that no task runs after a close.
    var runningCount: Int {
        state.withLock { state in state.running.count }
    }

    /// Runs an operation as work of the host of this registry: during the operation, ``isInsideWork`` is `true`. The
    /// operation runs in the isolation of the caller.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The value of the operation.
    /// - Throws: The error of the operation.
    nonisolated(nonsending) func runAsWork<Value>(
        _ operation: nonisolated(nonsending) () async throws -> Value
    ) async rethrows -> Value {
        let marks = Self.workingRegistries.contains { registry in registry === self }
            ? Self.workingRegistries
            : Self.workingRegistries + [self]
        return try await Self.$workingRegistries.withValue(marks, operation: operation)
    }

    /// Runs an operation in a task of the registry, so that ``waitUntilEmpty()`` waits for it, unless the registry
    /// refuses new guarded work (``refuseGuardedWork()``). A cancel of the caller cancels the task.
    ///
    /// The host runs each call of the embedder of a search this way (``BoardEmbedder``): the close waits for each
    /// embed that runs, and refuses each later embed, so that no embed runs after the close returns.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The value of the operation, or `nil` when the registry refused the work.
    /// - Throws: The error of the operation.
    func runUnlessRefused<Success: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Success
    ) async throws -> Success? {
        let task: Task<Success, any Error>? = state.withLock { state in
            guard !state.refusesGuardedWork else {
                return nil
            }
            return startTask(in: &state, running: operation)
        }
        guard let task else {
            return nil
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Makes ``runUnlessRefused(_:)`` refuse each later operation. The close of the host calls it at its start. Each
    /// operation that runs already goes on, and ``waitUntilEmpty()`` waits for it.
    func refuseGuardedWork() {
        state.withLock { state in state.refusesGuardedWork = true }
    }

    /// Starts a task that runs an operation as host work, and keeps it in the registry until it ends.
    ///
    /// The task goes into the registry before it can run, and it removes itself after the operation, so the registry
    /// never misses a task that runs.
    ///
    /// - Parameter operation: The work of the task.
    /// - Returns: The task.
    @discardableResult
    func start<Success: Sendable>(
        _ operation: @escaping @Sendable () async -> Success
    ) -> Task<Success, Never> {
        state.withLock { state in
            state.lastNumber += 1
            let number = state.lastNumber
            let task = Task {
                let value = await self.runAsWork { await operation() }
                self.remove(number)
                return value
            }
            state.running[number] = { _ = await task.value }
            return task
        }
    }

    /// Starts a task that runs an operation that can throw as host work, and keeps it in the registry until it ends.
    ///
    /// - Parameter operation: The work of the task.
    /// - Returns: The task.
    func start<Success: Sendable>(
        throwing operation: @escaping @Sendable () async throws -> Success
    ) -> Task<Success, any Error> {
        state.withLock { state in
            startTask(in: &state, running: operation)
        }
    }

    /// Starts a task that runs an operation that can throw as host work, and puts it into the registry. The caller
    /// holds the lock of the registry.
    ///
    /// - Parameters:
    ///   - state: The registry.
    ///   - operation: The work of the task.
    /// - Returns: The task.
    private func startTask<Success: Sendable>(
        in state: inout State,
        running operation: @escaping @Sendable () async throws -> Success
    ) -> Task<Success, any Error> {
        state.lastNumber += 1
        let number = state.lastNumber
        let task = Task {
            defer { self.remove(number) }
            return try await self.runAsWork { try await operation() }
        }
        state.running[number] = { _ = await task.result }
        return task
    }

    /// Waits until no task of the registry runs. A task that a task starts during the wait is waited for too.
    func waitUntilEmpty() async {
        while let waits = state.withLock({ state in state.running.isEmpty ? nil : Array(state.running.values) }) {
            for wait in waits {
                await wait()
            }
        }
    }

    /// Removes a task that ended.
    ///
    /// - Parameter number: The number of the task.
    private func remove(_ number: UInt64) {
        state.withLock { state in
            state.running[number] = nil
        }
    }
}
