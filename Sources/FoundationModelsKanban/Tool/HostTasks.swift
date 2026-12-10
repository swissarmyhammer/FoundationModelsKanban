import Synchronization

/// The tasks of one ``KanbanHost`` that run now: each task that the host, an engine of the host, or a change feed of
/// an engine starts (card ^tz2k7k4). The task of each watch, each step of the watches, each load, each start of the
/// watches of the scan places, each change stream of a folder, each relay of a subscription, and the wait for the
/// embeddings of each retired engine starts through ``start(_:)``.
///
/// A task removes itself when it ends, so the registry holds only the tasks that run. ``KanbanHost/close()`` waits
/// until the registry is empty (``waitUntilEmpty()``): it waits again for each task that a task started while the
/// close waited.
///
/// Each task runs as the work of its host (``runAsWork(_:isolation:)``): it has the task-local mark of the registry of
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
    }

    /// The registries of the hosts whose work the task runs now (``runAsWork(_:isolation:)``), by their identity.
    /// Work of one host can run inside work of a different host, so the mark holds each of them.
    @TaskLocal private static var workingRegistries: Set<ObjectIdentifier> = []

    /// The registry.
    private let state = Mutex(State())

    /// Makes an empty registry.
    init() {}

    /// `true` while the task runs work of the host of this registry: a task of ``start(_:)``, a call of a session view,
    /// the board load of a new session, or a task that one of these started with `Task` (not `Task.detached`).
    var isInsideWork: Bool {
        Self.workingRegistries.contains(ObjectIdentifier(self))
    }

    /// The number of the tasks of the registry that run now. A test reads it to prove that no task runs after a close.
    var runningCount: Int {
        state.withLock { state in state.running.count }
    }

    /// Runs an operation as work of the host of this registry: during the operation, ``isInsideWork`` is `true`.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - isolation: The isolation of the caller. The operation runs there.
    /// - Returns: The value of the operation.
    /// - Throws: The error of the operation.
    func runAsWork<Value>(
        _ operation: () async throws -> Value,
        isolation: isolated (any Actor)? = #isolation
    ) async rethrows -> Value {
        let marks = Self.workingRegistries.union([ObjectIdentifier(self)])
        return try await Self.$workingRegistries.withValue(marks, operation: operation, isolation: isolation)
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
                let value = await self.runAsWork(operation)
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
            state.lastNumber += 1
            let number = state.lastNumber
            let task = Task {
                defer { self.remove(number) }
                return try await self.runAsWork(operation)
            }
            state.running[number] = { _ = await task.result }
            return task
        }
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
