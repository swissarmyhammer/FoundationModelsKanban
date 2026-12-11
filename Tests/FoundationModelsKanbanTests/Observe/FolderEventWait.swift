import FolderWatchTestSupport
import Foundation

/// Each wait of a test for the effect of a file event: a batch of a file watcher, a change of a scan place or of a path
/// ref, or an event of the change feed that a watcher batch sends.
///
/// The wait gives the event of the changed path itself (``GivenFolderEvents/shared``), so no test waits for fseventsd.
/// A test that needs the event of a second path gives that event before the wait.
///
/// The wait has a time limit. When a defect loses the event, the test fails with a message that names the path and the
/// change that it waited for, and the run continues.
enum FolderEventWait {
    /// The number of seconds of ``timeLimit``.
    ///
    /// The event comes at once, so only a defect reaches the limit. The value is the limit of the earlier waits for
    /// fseventsd (task ^4p9q125).
    static let timeLimitSeconds = 60

    /// The longest time that a test waits for the effect of one file event.
    static let timeLimit = Duration.seconds(timeLimitSeconds)

    /// Gives the event of a changed path, runs a wait for its effect, and stops the wait when the time limit ends first.
    ///
    /// The wait runs in a child task. When the time limit ends first, the child task is cancelled, and a read of an
    /// `AsyncStream` or an `AsyncThrowingStream` ends at a cancel. When the wait ends first, no read of its stream is
    /// open, so the stream stays usable for a later wait.
    ///
    /// - Parameters:
    ///   - change: The change that the test waits for, for example "the batch of the title write".
    ///   - path: The path of the file or folder of the change.
    ///   - limit: The time limit. The default is ``timeLimit``. Only the tests of this type give a shorter limit.
    ///   - wait: Reads the stream, and gives the value that the test waits for.
    /// - Returns: The value of the wait.
    /// - Throws: ``FolderEventTimeout`` when the time limit ends first, or the error of the wait.
    static func value<Value: Sendable>(
        waitingFor change: String,
        at path: String,
        within limit: Duration = timeLimit,
        of wait: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        GivenFolderEvents.shared.give(changeAt: URL(filePath: path))
        return try await withinTimeLimit(waitingFor: change, at: path, within: limit, of: wait)
    }

    /// Runs a wait for an effect that a test caused, and stops the wait when the time limit ends first. It gives no
    /// file event: ``value(waitingFor:at:within:of:)`` gives the event of a changed path, and then calls it. A test
    /// whose wait reads no file event, for example a read of a stream of the change feed, calls it directly.
    ///
    /// The limit ends only a wait that a cancel ends, for example a read of a stream. The group waits for each child
    /// task, so a child that a cancel does not end, for example a call at a gate of the engine, keeps the group, and the
    /// limit does not fire. A test of such a wait runs it in a `Task`, and bounds the task with
    /// ``HostTasksTests/requireValue(of:waitingFor:)``.
    ///
    /// - Parameters:
    ///   - change: The effect that the test waits for. The failure message names it.
    ///   - path: The file, the folder, or the object of the effect. The failure message names it.
    ///   - limit: The time limit. The default is ``timeLimit``.
    ///   - wait: Gives the value that the test waits for.
    /// - Returns: The value of the wait.
    /// - Throws: ``FolderEventTimeout`` when the time limit ends first, or the error of the wait.
    static func withinTimeLimit<Value: Sendable>(
        waitingFor change: String,
        at path: String,
        within limit: Duration = timeLimit,
        of wait: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask {
                try await wait()
            }
            group.addTask {
                try await Task.sleep(for: limit)
                throw FolderEventTimeout(change: change, path: path, limit: limit)
            }
            defer { group.cancelAll() }
            return try await firstResult(of: &group, waitingFor: change, at: path)
        }
    }

    /// Gives the first result of the task group of a wait: the value of the wait, or the error of the wait or of the
    /// time limit.
    ///
    /// The group of ``withinTimeLimit(waitingFor:at:within:of:)`` has two child tasks, so it always gives a first result. A
    /// group that gives no result is a defect of the wait, not a lost file event, so the error is
    /// ``FolderEventWaitDefect`` and not ``FolderEventTimeout``.
    ///
    /// - Parameters:
    ///   - group: The task group of the wait.
    ///   - change: The change that the test waits for. The failure message names it.
    ///   - path: The path of the file or folder of the change. The failure message names it.
    /// - Returns: The first result.
    /// - Throws: The first error of the group, or ``FolderEventWaitDefect`` when the group gives no result.
    static func firstResult<Value: Sendable>(
        of group: inout ThrowingTaskGroup<Value, any Error>,
        waitingFor change: String,
        at path: String
    ) async throws -> Value {
        guard let first = try await group.next() else {
            throw FolderEventWaitDefect(change: change, path: path)
        }
        return first
    }

    /// Waits until a stream of changes gives a change after which the effect of the test action shows. After each
    /// change, the wait asks the condition, and it ends when the condition is `true`. The wait has the time limit
    /// ``timeLimit``. Each recorder of the tests that gives a stream of changes calls this wait.
    ///
    /// - Parameters:
    ///   - changes: The changes that the host saw, in order.
    ///   - change: The change that the test waits for. The failure message at the time limit names it.
    ///   - path: The file or folder that the test changed. The failure message at the time limit names it.
    ///   - isShown: Tells if the effect of the test action shows. The wait asks it after each change.
    /// - Returns: `true` when the effect shows, and `false` when the changes end first.
    /// - Throws: ``FolderEventTimeout`` when the effect does not show before the time limit, or an error that
    ///   `isShown` throws.
    static func change<Changes: AsyncSequence & Sendable>(
        in changes: Changes,
        waitingFor change: String,
        at path: URL,
        until isShown: @escaping @Sendable () async throws -> Bool
    ) async throws -> Bool {
        try await value(waitingFor: change, at: path.path) {
            try await changes.contains { _ in try await isShown() }
        }
    }
}

extension FolderWatchTestSupport.TestGate {
    /// Waits until a call arrived at a gate of FolderWatch, at most a time limit. The wait of that gate has no time
    /// limit of its own, and only a cancel ends it. Thus each test waits for an arrival with this call, so a call that
    /// never arrives fails the test and does not hang it. At the limit, the gate also records its issue of the missing
    /// arrival.
    ///
    /// - Parameters:
    ///   - call: The held call that the test waits for. The failure message names it.
    ///   - path: The file, the folder, or the object of the held call. The failure message names it.
    ///   - limit: The time limit. The default is ``FolderEventWait/timeLimit``. Only the tests of the wait give a
    ///     shorter limit.
    /// - Throws: ``FolderEventTimeout`` when no call arrives before the time limit.
    func requireArrival(
        of call: String,
        at path: String,
        within limit: Duration = FolderEventWait.timeLimit
    ) async throws {
        try await FolderEventWait.withinTimeLimit(waitingFor: call, at: path, within: limit) {
            await self.waitForArrival()
        }
    }
}

/// The error of a wait whose task group gave no result. The group of a wait has two child tasks, so this is a defect of
/// the wait, not a lost file event.
struct FolderEventWaitDefect: Error, CustomStringConvertible {
    /// The change that the test waited for.
    let change: String

    /// The path of the file or folder of the change.
    let path: String

    /// The message of the test failure.
    var description: String {
        "The wait group gave no result. The test waited for \(change) at \(path)."
    }
}

/// The error of a wait for a file event, or for another effect of a test, that did not end before its time limit.
struct FolderEventTimeout: Error, CustomStringConvertible {
    /// The change that the test waited for.
    let change: String

    /// The path of the file or folder of the change.
    let path: String

    /// The time limit of the wait.
    let limit: Duration

    /// The message of the test failure.
    var description: String {
        "The wait did not end before the time limit (\(limit)). The test waited for \(change) at \(path)."
    }
}
