import Synchronization

/// The cancellation points of one run of a document, and the number of its mutation fields that ran (divergence.md
/// §58, card ^d6y9p5z).
///
/// The GraphQL engine does not read the cancel of a task. So the package reads it: at the start of each mutation field,
/// of each root query field, of each page field, and of each single-item field of the board, at each item of a loop
/// over a list of the call, at each board of a loop over boards, and at each item of a loop over a board or its history
/// whose work for one item reads a file, the whole board, or a body. Each such place calls ``checkPoint()``. A point
/// whose task is cancelled throws ``KanbanError/cancelled(mutationFieldsRan:)``, so the field stops, and a mutation
/// field keeps none of its patches. No point comes after a field wrote its patches, and no point is in the commit.
///
/// The run binds one value to ``current``. A task local reaches each resolver and each loop with no parameter, also a
/// child task of the engine.
final class CallCancellation: Sendable {
    /// The cancellation points of the run of the current task, or `nil` outside a run, for example in a resolver of an
    /// event of a subscription.
    @TaskLocal static var current: CallCancellation?

    /// Gets each point of the run, or `nil` for none. A test uses it to cancel a call at one point.
    private let observer: (any KanbanCallObserver)?

    /// The number of mutation fields of the run that ran.
    private let ran = Mutex(0)

    /// Makes the points of a run in which no mutation field ran yet.
    ///
    /// - Parameter observer: Gets each point, or `nil` for none.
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

    /// A cancellation point: stops the work here when the task is cancelled.
    ///
    /// - Throws: ``cancelError``.
    static func checkPoint() throws(KanbanError) {
        current?.observer?.reachedCancellationPoint()
        guard !Task.isCancelled else {
            throw cancelError
        }
    }
}
