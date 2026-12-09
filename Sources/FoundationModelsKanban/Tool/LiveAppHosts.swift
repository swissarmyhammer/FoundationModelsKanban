import Logging
import Synchronization

/// The count of the live hosts of an app in the process: the hosts of ``KanbanHost/init(watchingWith:)``.
///
/// The process has one host (divergence.md §50, the decision of 2026-12-09): the host package of the process makes it,
/// one time, with the one `FolderWatcher` of the process. Each host loads its own copy of a board, with its own file
/// watchers. Thus more than one live host of an app is a defect of the process, and the new host logs a warning that
/// names the fix. The warning stops nothing. This is the pattern of FolderWatch for a second live `FolderWatcher` of
/// the system service.
///
/// Only two sites change the count: the `init` and the `deinit` of a host with a `warningTo:` logger. The logger
/// decides the count, not the configuration: ``KanbanHost/init(watchingWith:)`` gives ``Log/kanban``, and only the
/// tests of the count give a logger to the internal initializer. A host with no logger, for example each other host of
/// a test, is not in the count. After each change, each action of ``onChange(_:)`` runs, so that a test waits for the
/// count with no poll.
enum LiveAppHosts {
    /// The actions that run after each change, by their token, and the next token.
    private struct Actions {
        /// The actions, by their token.
        var actions: [Int: @Sendable () -> Void] = [:]

        /// The token of the next action.
        var nextToken = 0
    }

    /// The live hosts of an app.
    private static let liveHosts = Mutex(0)

    /// The actions of ``onChange(_:)``.
    private static let changeActions = Mutex(Actions())

    /// The live hosts of an app.
    static var count: Int {
        liveHosts.withLock { $0 }
    }

    /// Adds a host of an app. When a different host of an app is alive, it logs the warning of a second host.
    ///
    /// - Parameter logger: Gets the warning of a second host.
    static func add(warningTo logger: Logger) {
        let others = liveHosts.withLock { count in
            defer { count += 1 }
            return count
        }
        runChangeActions()
        if others > 0 {
            logger.warning(
                """
                A second KanbanHost of init(watchingWith:) was made while a different one is alive. Each host loads \
                its own copy of each board, with its own file watchers. Fix: the host package makes one host, one \
                time, with the one FolderWatcher of the process; give the one host of the process to each package.
                """,
                metadata: ["liveAppHosts": "\(others + 1)"]
            )
        }
    }

    /// Removes a host of an app. The `deinit` of the host calls it.
    static func remove() {
        liveHosts.withLock { $0 -= 1 }
        runChangeActions()
    }

    /// Adds an action that runs after each change of the count, on the thread of the change. Only for tests: a test
    /// then waits for the count with no poll.
    ///
    /// - Parameter action: The action. It must not change the count.
    /// - Returns: The token of the action, for ``removeChangeAction(_:)``.
    static func onChange(_ action: @escaping @Sendable () -> Void) -> Int {
        changeActions.withLock { state in
            defer { state.nextToken += 1 }
            state.actions[state.nextToken] = action
            return state.nextToken
        }
    }

    /// Removes an action of ``onChange(_:)``.
    ///
    /// - Parameter token: The token of the action.
    static func removeChangeAction(_ token: Int) {
        _ = changeActions.withLock { $0.actions.removeValue(forKey: token) }
    }

    /// Runs each action of ``onChange(_:)``, outside the locks.
    private static func runChangeActions() {
        let actions = changeActions.withLock { Array($0.actions.values) }
        for action in actions {
            action()
        }
    }
}

extension KanbanHost {
    /// The number of the hosts with a `warningTo:` logger that are alive in the process: the hosts of
    /// ``init(watchingWith:)``, and the hosts of the internal initializer that a test of the count gives a logger. In
    /// the steady state of a process, the value is 1. A host with no logger is not in the count.
    static var liveAppHostCount: Int {
        LiveAppHosts.count
    }

    /// Adds an action that runs after each change of ``liveAppHostCount``. Only for tests.
    ///
    /// - Parameter action: The action. It must not make or release a host of an app.
    /// - Returns: The token of the action, for ``removeAppHostCountAction(_:)``.
    static func onAppHostCountChange(_ action: @escaping @Sendable () -> Void) -> Int {
        LiveAppHosts.onChange(action)
    }

    /// Removes an action of ``onAppHostCountChange(_:)``.
    ///
    /// - Parameter token: The token of the action.
    static func removeAppHostCountAction(_ token: Int) {
        LiveAppHosts.removeChangeAction(token)
    }
}
