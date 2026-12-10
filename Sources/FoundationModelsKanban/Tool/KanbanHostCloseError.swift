import Foundation

/// The error of a close of a ``KanbanHost`` that cannot run (card ^tz2k7k4).
enum KanbanHostCloseError: Error, Equatable, CustomStringConvertible {
    /// The close came from inside work of the host: a call of a session view, a serial gate, a load, a step of the
    /// board watches, a batch, or a call of an observer (``HostTasks/isHostWork``). The close waits for that work, so
    /// it would never return.
    case insideHostWork

    /// Tells what happened and what to do.
    var description: String {
        switch self {
        case .insideHostWork:
            "KanbanHost.close() was called from inside work of the host (a call, a serial gate, a load, a step of the "
                + "board watches, a batch, or an observer). The close waits for that work, so it would never return. "
                + "Call close() from outside the work of the host."
        }
    }
}
