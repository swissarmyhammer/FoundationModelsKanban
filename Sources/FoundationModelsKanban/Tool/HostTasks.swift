import Synchronization

/// The tasks of one ``KanbanHost`` that run now: each task that the host, an engine of the host, or a change feed of
/// an engine starts (card ^tz2k7k4). The task of each watch, each step of the watches, each load, each start of the
/// watches of the scan places, each change stream of a folder, and each relay of a subscription starts through
/// ``start(_:)``.
///
/// A task removes itself when it ends, so the registry holds only the tasks that run. ``KanbanHost/close()`` waits
/// until the registry is empty (``waitUntilEmpty()``): it waits again for each task that a task started while the
/// close waited.
///
/// Each task runs with the task-local mark ``isHostWork``. A call of a session view sets the mark too
/// (``KanbanGraph``). A close of the host from inside host work never returns, because the close waits for that work:
/// ``KanbanHost/close()`` checks the mark and stops at once with a clear error.
final class HostTasks: Sendable {
    /// The registry, behind a lock, because tasks start and end on different threads.
    private struct State {
        /// The wait for the end of each task that runs, by the number of the task.
        var running: [UInt64: @Sendable () async -> Void] = [:]

        /// The number of the last task. Each task gets the next number.
        var lastNumber: UInt64 = 0
    }

    /// `true` while the task runs work of a host: a task of ``start(_:)``, or a call of a session view.
    @TaskLocal static var isHostWork = false

    /// The registry.
    private let state = Mutex(State())

    /// Makes an empty registry.
    init() {}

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
                let value = await Self.$isHostWork.withValue(true) {
                    await operation()
                }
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
                return try await Self.$isHostWork.withValue(true) {
                    try await operation()
                }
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
