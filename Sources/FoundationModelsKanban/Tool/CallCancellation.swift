import Synchronization

/// The cancel of one run of a document, and the number of its mutation fields that ran (divergence.md §58, card
/// ^d6y9p5z).
///
/// The GraphQL engine does not read the cancel of a task. So the package reads it at two places only: at the start of
/// each mutation field (``checkFieldStart()``), and once before the one commit of a document (`CommitSession.run`). A
/// mutation field whose task is cancelled at its start throws ``KanbanError/cancelled(mutationFieldsRan:)``, so the
/// field does not run. A cancel that comes later is seen by the check before the commit. A cancelled document commits
/// nothing, so the fields that ran before the cancel are not written, and the answer is the one error `CANCELLED` with
/// their count. No check is in the commit, and none is in a loop: a field that runs is not cut in the middle.
///
/// The run binds one value to ``current``. A task local reaches each resolver with no parameter, also a child task of
/// the engine.
final class CallCancellation: Sendable {
    /// The cancel of the run of the current task, or `nil` outside a run, for example in a resolver of an event of a
    /// subscription.
    @TaskLocal static var current: CallCancellation?

    /// Gets the start of each mutation field of the run, or `nil` for none. A test uses it to cancel a call at one
    /// field.
    private let observer: (any KanbanCallObserver)?

    /// The number of mutation fields of the run that ran.
    private let ran = Mutex(0)

    /// Makes the cancel of a run in which no mutation field ran yet.
    ///
    /// - Parameter observer: Gets the start of each mutation field, or `nil` for none.
    init(reportingTo observer: (any KanbanCallObserver)?) {
        self.observer = observer
    }

    /// The number of mutation fields of the run that ran: the fields that came to their end, with a value or with an
    /// error of their own. A field that a cancel stopped is not in the count.
    var mutationFieldsRan: Int {
        ran.withLock { count in count }
    }

    /// Records that one mutation field of the run ran.
    func recordMutationField() {
        ran.withLock { count in count += 1 }
    }

    /// The error of a cancel at this place: ``KanbanError/cancelled(mutationFieldsRan:)`` with the count of
    /// ``current``, or with 0 outside a run.
    static var cancelError: KanbanError {
        .cancelled(mutationFieldsRan: current?.mutationFieldsRan ?? 0)
    }

    /// Tells whether an error is the error of a cancel of a task: of Swift (`CancellationError`), or of a read of git
    /// or of a scan for boards (``BoardKeyError/cancelled``).
    ///
    /// - Parameter error: The error.
    /// - Returns: `true` for the error of a cancel.
    static func isCancel(_ error: any Error) -> Bool {
        switch error {
        case is CancellationError, BoardKeyError.cancelled: true
        default: false
        }
    }

    /// The check at the start of a mutation field: stops the field when the task is cancelled.
    ///
    /// - Throws: ``cancelError`` when the task is cancelled.
    static func checkFieldStart() throws(KanbanError) {
        current?.observer?.reachedFieldStart()
        guard !Task.isCancelled else {
            throw cancelError
        }
    }
}
