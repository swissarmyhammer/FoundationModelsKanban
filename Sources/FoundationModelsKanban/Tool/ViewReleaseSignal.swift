import Synchronization

/// The signal that ends the waits of the ``KanbanGraph/close()`` calls of a session view that wait for the same thing
/// (card ^jcjfgrf). A view has one signal for the closes from outside work of the host: it ends the signal when no
/// release of the view runs and none comes, because each release ran to its end, or a call kept the view open. It has a
/// second signal for the closes from inside work of the host: it ends that signal when no release of the view runs. A
/// cancel of a waiting task ends the wait of that task only.
final class ViewReleaseSignal: Sendable {
    /// The state of the signal.
    private enum State {
        /// The signal did not end. It holds the number of the last wait, and each wait, by its number.
        case pending(lastNumber: UInt64, waiters: [UInt64: CheckedContinuation<Void, Never>])

        /// The signal ended.
        case ended
    }

    /// The state, behind a lock, because the cancel of a waiting task runs on a different thread.
    private let state = Mutex(State.pending(lastNumber: 0, waiters: [:]))

    /// Ends the signal: each wait returns, and each later wait returns at once.
    func end() {
        let waiters = state.withLock { state in
            guard case .pending(_, let waiters) = state else {
                return [CheckedContinuation<Void, Never>]()
            }
            state = .ended
            return Array(waiters.values)
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    /// Waits until the signal ends, or until the waiting task is cancelled. It returns at once when the signal ended or
    /// the task is cancelled already.
    func wait() async {
        let number = state.withLock { state -> UInt64? in
            guard case .pending(let lastNumber, let waiters) = state else {
                return nil
            }
            state = .pending(lastNumber: lastNumber + 1, waiters: waiters)
            return lastNumber + 1
        }
        guard let number else {
            return
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
                let resumesNow = state.withLock { state in
                    guard case .pending(let lastNumber, var waiters) = state, !Task.isCancelled else {
                        return true
                    }
                    waiters[number] = waiter
                    state = .pending(lastNumber: lastNumber, waiters: waiters)
                    return false
                }
                if resumesNow {
                    waiter.resume()
                }
            }
        } onCancel: {
            removeWaiter(number)?.resume()
        }
    }

    /// Takes away the waiter of one wait.
    ///
    /// - Parameter number: The number of the wait.
    /// - Returns: The waiter, or `nil` when the signal ended or the wait has no waiter.
    private func removeWaiter(_ number: UInt64) -> CheckedContinuation<Void, Never>? {
        state.withLock { state in
            guard case .pending(let lastNumber, var waiters) = state else {
                return nil
            }
            let waiter = waiters.removeValue(forKey: number)
            state = .pending(lastNumber: lastNumber, waiters: waiters)
            return waiter
        }
    }
}
