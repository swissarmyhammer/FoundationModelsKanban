import Foundation

/// The error of a close of a ``KanbanHost`` that cannot run (card ^tz2k7k4).
enum KanbanHostCloseError: Error, Equatable, CustomStringConvertible {
    /// The close came from inside work of the same host: a call of a session view, the board load of a new session, a
    /// serial gate, a load, a step of the board watches, a batch, a call of an observer, or a `Task` that such work
    /// started (``HostTasks/isInsideWork``). The close waits for that work, so it would never return.
    case insideHostWork

    /// Tells what happened and what to do.
    var description: String {
        switch self {
        case .insideHostWork:
            "KanbanHost.close() was called from inside work of the same host (a call, a session load, a serial gate, "
                + "a load, a step of the board watches, a batch, an observer, or a Task that such work started). The "
                + "close waits for that work, so it would never return. Call close() from outside the work of the "
                + "host, or from a Task.detached that the work does not await."
        }
    }
}
