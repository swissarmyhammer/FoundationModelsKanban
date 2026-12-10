import Foundation

/// The error of a call to a ``KanbanHost`` after ``KanbanHost/close()`` (card ^tz2k7k4): a new session, and each call
/// and each subscription of a session view of the host. A closed host does no board work, so that a process can end
/// with no board work after the other libraries of the process have stopped.
///
/// The caller cannot correct the call: the host stays closed. Make a new host, or end the process.
public struct KanbanHostClosedError: Error, CustomStringConvertible {
    /// Makes the error.
    public init() {}

    /// Tells what happened and what to do.
    public var description: String {
        "The kanban host is closed, so it does no board work. Make a new host, or end the process."
    }
}
