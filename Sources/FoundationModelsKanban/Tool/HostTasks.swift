import Synchronization

/// The tasks of one ``KanbanHost`` that run now: each task that the host, an engine of the host, or a change feed of
/// an engine starts (card ^tz2k7k4). The task of each watch, each step of the watches of a board or of the scan places,
/// the start of each watch that the host keeps after a call, each load, each change stream of a folder, each relay of a
/// subscription, each release of a session view, and each stop of the close of the host starts through
/// ``start(_:_:)``. Each call of the embedder of a search of the host runs through ``runUnlessRefused(_:_:)``, and the
/// release of the boards of a session view that goes away with no close through ``startUnlessRefused(_:_:)``. Each task
/// has the name of its work (``HostWork``), so that a wait that ends early can tell which work still runs.
///
/// A task removes itself when it ends, so the registry holds only the tasks that run. ``KanbanHost/close()`` waits
/// until the registry is empty (``waitUntilEmpty()``), also for each task that a task started while the close waited.
/// The wait also ends at a cancel of the waiting task (card ^xgnsy06): a task of the host that never ends must not
/// stop the close for ever.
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
        /// The work of each task that runs, by the number of the task.
        var running: [UInt64: HostWork] = [:]

        /// The number of the last task, or of the last wait. Each task and each wait gets the next number.
        var lastNumber: UInt64 = 0

        /// Each wait of ``waitUntilEmpty()`` that the registry resumes when no task runs any more, by its number.
        var emptyWaiters: [UInt64: CheckedContinuation<Void, Never>] = [:]

        /// `true` after ``refuseGuardedWork()``: ``runUnlessRefused(_:_:)`` and ``startUnlessRefused(_:_:)`` start no
        /// new work.
        var refusesGuardedWork = false

        /// Gives the next number, for a new task or a new wait.
        ///
        /// - Returns: The number.
        mutating func nextNumber() -> UInt64 {
            lastNumber += 1
            return lastNumber
        }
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

    /// `true` while the task runs work of the host of this registry: a task of ``start(_:_:)``, a call of a session
    /// view, the board load of a new session, or a task that one of these started with `Task` (not `Task.detached`).
    var isInsideWork: Bool {
        Self.workingRegistries.contains { registry in registry === self }
    }

    /// The work of each task of the registry that runs now, in the order of the names. A close that ends early
    /// records it with swift-log, and a test reads it to prove that no task runs after a close.
    var runningWork: [HostWork] {
        state.withLock { state in Self.sorted(state.running.values) }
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
    /// - Parameters:
    ///   - work: The name of the work.
    ///   - operation: The operation.
    /// - Returns: The value of the operation, or `nil` when the registry refused the work.
    /// - Throws: The error of the operation.
    func runUnlessRefused<Success: Sendable>(
        _ work: HostWork,
        _ operation: @escaping @Sendable () async throws -> Success
    ) async throws -> Success? {
        let task: Task<Success, any Error>? = state.withLock { state in
            guard !state.refusesGuardedWork else {
                return nil
            }
            return startTask(in: &state, doing: work, running: operation)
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

    /// Starts a task of the registry that runs an operation, unless the registry refuses new guarded work
    /// (``refuseGuardedWork()``). A session view that goes away with no ``KanbanGraph/close()`` lets go of its boards
    /// this way, from its `deinit` (card ^xgnsy06): after the start of the close of the host, the close lets go of
    /// each board itself.
    ///
    /// - Parameters:
    ///   - work: The name of the work.
    ///   - operation: The work of the task.
    func startUnlessRefused(_ work: HostWork, _ operation: @escaping @Sendable () async -> Void) {
        state.withLock { state in
            guard !state.refusesGuardedWork else {
                return
            }
            _ = startTask(in: &state, doing: work, running: operation)
        }
    }

    /// Makes ``runUnlessRefused(_:_:)`` and ``startUnlessRefused(_:_:)`` refuse each later operation. The close of
    /// the host calls it at its start. Each operation that runs already goes on, and ``waitUntilEmpty()`` waits for it.
    func refuseGuardedWork() {
        state.withLock { state in state.refusesGuardedWork = true }
    }

    /// Starts a task that runs an operation as host work, and keeps it in the registry until it ends.
    ///
    /// The task goes into the registry before it can run, and it removes itself after the operation, so the registry
    /// never misses a task that runs.
    ///
    /// - Parameters:
    ///   - work: The name of the work.
    ///   - operation: The work of the task.
    /// - Returns: The task.
    @discardableResult
    func start<Success: Sendable>(
        _ work: HostWork,
        _ operation: @escaping @Sendable () async -> Success
    ) -> Task<Success, Never> {
        state.withLock { state in
            let number = state.nextNumber()
            state.running[number] = work
            return Task {
                let value = await self.runAsWork { await operation() }
                self.remove(number)
                return value
            }
        }
    }

    /// Starts a task that runs an operation that can throw as host work, and keeps it in the registry until it ends.
    ///
    /// - Parameters:
    ///   - work: The name of the work.
    ///   - operation: The work of the task.
    /// - Returns: The task.
    func start<Success: Sendable>(
        _ work: HostWork,
        throwing operation: @escaping @Sendable () async throws -> Success
    ) -> Task<Success, any Error> {
        state.withLock { state in
            startTask(in: &state, doing: work, running: operation)
        }
    }

    /// Starts a task that runs an operation that can throw as host work, and puts it into the registry. The caller
    /// holds the lock of the registry.
    ///
    /// - Parameters:
    ///   - state: The registry.
    ///   - work: The name of the work.
    ///   - operation: The work of the task.
    /// - Returns: The task.
    private func startTask<Success: Sendable>(
        in state: inout State,
        doing work: HostWork,
        running operation: @escaping @Sendable () async throws -> Success
    ) -> Task<Success, any Error> {
        let number = state.nextNumber()
        state.running[number] = work
        return Task {
            defer { self.remove(number) }
            return try await self.runAsWork { try await operation() }
        }
    }

    /// Waits until no task of the registry runs, also for each task that a task starts during the wait. The wait also
    /// ends at a cancel of the waiting task (card ^xgnsy06), and then it gives the work of each task that still runs.
    ///
    /// A task can start after the registry became empty and before the waiting task goes on. Thus the wait reads the
    /// registry again each time that it goes on, and waits again while a task runs.
    ///
    /// - Returns: The work of each task that still runs when the wait ends, in the order of the names. It is empty
    ///   when no task runs. It is not empty only after a cancel.
    func waitUntilEmpty() async -> [HostWork] {
        while true {
            let running = runningWork
            guard !running.isEmpty, !Task.isCancelled else {
                return running
            }
            await waitForEmptyRegistry()
        }
    }

    /// Waits until the registry becomes empty one time, or until the waiting task is cancelled. It returns at once when
    /// the registry is empty or the task is cancelled already.
    private func waitForEmptyRegistry() async {
        let number = state.withLock { state in state.nextNumber() }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let resumesNow = state.withLock { state in
                    guard !state.running.isEmpty, !Task.isCancelled else {
                        return true
                    }
                    state.emptyWaiters[number] = waiter
                    return false
                }
                if resumesNow {
                    waiter.resume()
                }
            }
        } onCancel: {
            state.withLock { state in state.emptyWaiters.removeValue(forKey: number) }?.resume()
        }
    }

    /// Removes a task that ended. When no task runs any more, each wait of ``waitUntilEmpty()`` goes on.
    ///
    /// - Parameter number: The number of the task.
    private func remove(_ number: UInt64) {
        let waiters = state.withLock { state in
            state.running[number] = nil
            guard state.running.isEmpty else {
                return [CheckedContinuation<Void, Never>]()
            }
            defer { state.emptyWaiters = [:] }
            return Array(state.emptyWaiters.values)
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Gives some work in the order of the names.
    ///
    /// - Parameter work: The work.
    /// - Returns: The work, sorted.
    private static func sorted(_ work: some Sequence<HostWork>) -> [HostWork] {
        work.sorted { lhs, rhs in lhs.name < rhs.name }
    }
}

/// The name of the work of a task of the host (``HostTasks``): a close that ends early names the work that still runs.
struct HostWork: Hashable, Sendable, CustomStringConvertible {
    /// The name of the work.
    let name: String

    /// The name.
    var description: String {
        name
    }

    /// The task of a file watch: it gives each batch of a watcher to its receiver.
    static let fileWatch = HostWork(name: "the task of a file watch")

    /// A step of the chain of the file watches of a board.
    static let watchStep = HostWork(name: "a step of the file watches of a board")

    /// The start of a file watch that a call asked for and that the host keeps: of a board that could not load, of a
    /// folder that a path ref named, or of the folder of a board outside git.
    static let hostWatchStart = HostWork(name: "the start of a file watch of the host")

    /// The load of a board.
    static let boardLoad = HostWork(name: "the load of a board")

    /// A step of the chain of the file watches of some scan places.
    static let placeWatchStep = HostWork(name: "a step of the file watches of scan places")

    /// A stop of a part of the host at its close: of a watch, of an engine, or of a change stream of a folder.
    static let closeStop = HostWork(name: "a stop of the close of the host")

    /// The change stream of the board of a folder (``KanbanHost/boardChanges(inFolder:)``).
    static let folderChangeStream = HostWork(name: "the change stream of a board folder")

    /// The relay of the changes of a board to a subscriber.
    static let subscriptionRelay = HostWork(name: "the relay of a subscription")

    /// A call of the embedder of the search of a board.
    static let embed = HostWork(name: "a call of the embedder of a search")

    /// The release of the boards and the folders of a session view at its close, or after its last operation.
    static let viewRelease = HostWork(name: "the release of a session view")

    /// The release of the boards and the folders of a session view that went away with no close.
    static let droppedViewRelease = HostWork(name: "the release of a session view that went away")
}
