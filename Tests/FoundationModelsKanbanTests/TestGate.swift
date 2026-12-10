import Foundation
import Synchronization
import Testing

/// A gate of a test: a call that the test holds records its arrival at the gate, and then waits until the test
/// releases the gate.
///
/// The test waits for the arrival with ``waitForArrival(count:)``, so it knows that the held call is at the gate.
/// Then it does its checks, and lets the call go with ``release()``. The release is permanent: each later wait at the
/// gate returns at once. A second release does nothing more, so a test can release the gate in a `defer` and also
/// release it earlier in its body.
///
/// A held async call waits with ``waitUntilReleased()``, and a cancel of its task ends that wait. A held synchronous
/// call, for example a fake FSEvents call on a thread of its own, waits with ``blockUntilReleased()``. That wait blocks
/// its thread and no cancel can end it.
///
/// The waits do not poll. Each has a second end: the time limit of the gate (``limit``). When the limit ends first,
/// the wait records an issue that names the gate, and it returns, so that the test or the held call goes on and the
/// test fails with that issue instead of a wait with no end.
final class TestGate: Sendable {
    /// The arrivals, the release, and the waits of the gate.
    private struct State {
        /// The number of calls that arrived at the gate.
        var arrivalCount = 0

        /// `true` after the first ``TestGate/release()``.
        var isReleased = false

        /// The number of the last async wait. Each wait gets the next number, so that a cancel removes only its own
        /// waiter.
        var lastWaitNumber = 0

        /// The tasks that wait for an arrival, by the number of their wait.
        var arrivalWaiters: [Int: ArrivalWaiter] = [:]

        /// The tasks that wait for the release, by the number of their wait.
        var releaseWaiters: [Int: CheckedContinuation<Void, any Error>] = [:]
    }

    /// A task that waits for an arrival.
    private struct ArrivalWaiter {
        /// The number of arrivals that ends the wait.
        let count: Int

        /// The task.
        let continuation: CheckedContinuation<Void, Never>
    }

    /// The name of the gate in the issue of a wait that reached the time limit.
    let name: String

    /// The time limit of each async wait at the gate.
    let limit: Duration

    /// The state, behind a lock, because the held calls and the test run on different threads.
    private let state = Mutex(State())

    /// Lets a blocked thread go. The first release signals it one time. Each thread that it lets go signals it again
    /// for the next blocked thread, so the release stays permanent.
    private let releaseSignal = DispatchSemaphore(value: 0)

    /// Makes a gate with no arrival and no release.
    ///
    /// - Parameters:
    ///   - name: The name of the gate in the issue of a wait that reached the time limit, for example "the stop of
    ///     the watches". The default names the place in the test that made the gate.
    ///   - limit: The time limit of each async wait. The default is the limit of each wait for an event of the tests
    ///     (``FolderEventWait/timeLimit``). Only the tests of the gate give a shorter limit.
    ///   - sourceLocation: The place in the test that made the gate.
    init(
        named name: String? = nil,
        limit: Duration = FolderEventWait.timeLimit,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        self.name = name ?? "the gate at \(sourceLocation)"
        self.limit = limit
    }

    /// The number of calls that arrived at the gate.
    var arrivalCount: Int {
        state.withLock { state in state.arrivalCount }
    }

    /// `true` after the first ``release()``.
    var isReleased: Bool {
        state.withLock { state in state.isReleased }
    }

    /// Records that a held call arrived at the gate, and lets each wait go that has its number of arrivals now.
    func recordArrival() {
        let waiters = state.withLock { state in
            state.arrivalCount += 1
            let reached = state.arrivalWaiters.filter { _, waiter in waiter.count <= state.arrivalCount }
            for number in reached.keys {
                state.arrivalWaiters[number] = nil
            }
            return reached.values.map(\.continuation)
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Waits until a number of calls arrived at the gate. When they arrived before, the wait returns at once, so the
    /// test can wait more than one time. A cancel of the task ends the wait. When they do not arrive before the time
    /// limit, the wait records an issue that names the gate, and returns.
    ///
    /// - Parameter count: The number of arrivals. The default is the first arrival.
    func waitForArrival(count: Int = 1) async {
        let reachedLimit = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                await self.arrival(count: count)
                return false
            }
            group.addTask {
                try? await Task.sleep(for: self.limit)
                return true
            }
            defer { group.cancelAll() }
            return await group.next() ?? false
        }
        if reachedLimit, !Task.isCancelled {
            Issue.record("Arrival number \(count) did not come at \(name) in \(limit)")
        }
    }

    /// Releases the gate: each held call goes on, and each later wait returns at once. A second release does nothing.
    func release() {
        let (isFirstRelease, waiters) = state.withLock { state in
            defer {
                state.isReleased = true
                state.releaseWaiters = [:]
            }
            return (!state.isReleased, Array(state.releaseWaiters.values))
        }
        for waiter in waiters {
            waiter.resume()
        }
        if isFirstRelease {
            releaseSignal.signal()
        }
    }

    /// Waits until the release of the gate. It does not record an arrival. When the test does not release the gate
    /// before the time limit, the wait records an issue that names the gate, and returns, so that the held call goes
    /// on.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the release.
    func waitUntilReleased() async throws {
        let reachedLimit = try await withThrowingTaskGroup(of: Bool.self) { group in
            group.addTask {
                try await self.releaseOfGate()
                return false
            }
            group.addTask {
                try await Task.sleep(for: self.limit)
                return true
            }
            defer { group.cancelAll() }
            return try await group.next() ?? false
        }
        if reachedLimit {
            recordNotReleased()
        }
    }

    /// Blocks the thread until the release of the gate, at most the time limit of the gate. It does not record an
    /// arrival. No cancel ends the wait. A block on a thread of the Swift cooperative pool holds that thread, so a
    /// different thread or task must release the gate. When the limit ends first, the wait records an issue that names
    /// the gate, and returns.
    func blockUntilReleased() {
        guard releaseSignal.wait(timeout: .now() + Self.dispatchInterval(of: limit)) == .success else {
            recordNotReleased()
            return
        }
        releaseSignal.signal()
    }

    /// Records the issue of a wait for the release whose time limit ended first. It names the gate and the limit.
    private func recordNotReleased() {
        Issue.record("The test did not release \(name) in \(limit)")
    }

    /// Gives a duration as a time interval of Dispatch.
    ///
    /// - Parameter duration: The duration.
    /// - Returns: The interval, in whole nanoseconds.
    private static func dispatchInterval(of duration: Duration) -> DispatchTimeInterval {
        let (seconds, attoseconds) = duration.components
        return .nanoseconds(Int(seconds) * nanosecondsPerSecond + Int(attoseconds / attosecondsPerNanosecond))
    }

    /// The number of nanoseconds in one second.
    private static let nanosecondsPerSecond = 1_000_000_000

    /// The number of attoseconds in one nanosecond.
    private static let attosecondsPerNanosecond: Int64 = 1_000_000_000

    /// Gives the number of the next async wait.
    ///
    /// - Returns: The number.
    private func nextWaitNumber() -> Int {
        state.withLock { state in
            state.lastWaitNumber += 1
            return state.lastWaitNumber
        }
    }

    /// Waits with no limit until a number of calls arrived at the gate, or until the task is cancelled.
    ///
    /// - Parameter count: The number of arrivals.
    private func arrival(count: Int) async {
        let number = nextWaitNumber()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let resumesNow = state.withLock { state in
                    guard state.arrivalCount < count, !Task.isCancelled else {
                        return true
                    }
                    state.arrivalWaiters[number] = ArrivalWaiter(count: count, continuation: waiter)
                    return false
                }
                if resumesNow {
                    waiter.resume()
                }
            }
        } onCancel: {
            state.withLock { state in state.arrivalWaiters.removeValue(forKey: number) }?.continuation.resume()
        }
    }

    /// Waits with no limit until the release of the gate.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before the release.
    private func releaseOfGate() async throws {
        let number = nextWaitNumber()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> Result<Bool, CancellationError> in
                    if state.isReleased {
                        return .success(true)
                    }
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    state.releaseWaiters[number] = waiter
                    return .success(false)
                }
                switch outcome {
                case .success(true):
                    waiter.resume()
                case .success(false):
                    break
                case .failure(let error):
                    waiter.resume(throwing: error)
                }
            }
        } onCancel: {
            state.withLock { state in state.releaseWaiters.removeValue(forKey: number) }?
                .resume(throwing: CancellationError())
        }
    }
}
