import Synchronization

/// The cancellation points of one run of a document, and the number of its mutation fields that ran (divergence.md
/// §50, card ^d6y9p5z).
///
/// The GraphQL engine does not read the cancel of a task. So the package reads it: at the start of each mutation field,
/// of each root query field, of each page field, and of each single-item field of the board, at each item of a loop
/// over a list of the call, at each board of a loop over boards, and at each item of a loop over a board or its history
/// whose work for one item reads a file, the whole board, or a body. Each such place calls ``checkPoint()``. A point
/// whose task is cancelled throws ``KanbanError/cancelled(mutationFieldsRan:)``, so the field stops, and a mutation
/// field keeps none of its patches.
///
/// A field can have points after its first patch: the loops of `merge`, `addCollected`, `rewrite`, `move`, `untag`,
/// and `addMarkerTags` go on after earlier patches of the same field. The cancel there is right, because the engine
/// discards the working copy of a field that throws (`runField`), and of a document that writes to many boards
/// (`runAtomically`). So a field keeps all of its patches or none. No point follows the last patch of a field, because
/// an error there would answer `CANCELLED` for patches that the commit writes. No point is in the commit.
///
/// The readiness of the board (``ReadinessState``) has points that cannot throw (``derivationIsCancelled()``), because
/// the derivation also runs where no error can be given. A cancel there stops the derivation, and the result stays
/// right. These points report to ``KanbanCallObserver/reachedDerivationPoint()``, not to the observer of the points
/// of the loops, so that the number of the points of a loop does not depend on what a call derived before.
///
/// The run binds one value to ``current``. A task local reaches each resolver and each loop with no parameter, also a
/// child task of the engine.
final class CallCancellation: Sendable {
    /// The part of a call whose points a ``CallCancellation`` reports to the observer.
    enum Phase: Sendable {
        /// The run of the fields of the document, inside the board gate.
        case run

        /// The checks of the document before the run (``KanbanGraph``): the steps around the reads of Extras, and the
        /// read of the response keys. No board is read, and no field runs.
        case refusal
    }

    /// The cancellation points of the run of the current task, or `nil` outside a run, for example in a resolver of an
    /// event of a subscription.
    @TaskLocal static var current: CallCancellation?

    /// Gets each point of the run, or `nil` for none. A test uses it to cancel a call at one point.
    private let observer: (any KanbanCallObserver)?

    /// The number of mutation fields of the run that ran.
    private let ran = Mutex(0)

    /// The part of the call that these points are in.
    private let phase: Phase

    /// Makes the points of a part of a call in which no mutation field ran yet.
    ///
    /// - Parameters:
    ///   - observer: Gets each point, or `nil` for none.
    ///   - phase: The part of the call. The default is the run of the fields.
    init(reportingTo observer: (any KanbanCallObserver)?, in phase: Phase = .run) {
        self.observer = observer
        self.phase = phase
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

    /// A cancellation point of a derivation, which cannot throw: reports the point, and tells if the task is
    /// cancelled. The code that calls it stops its work, and gives a result that is still right. It is for the
    /// derivation of the readiness, which also runs where no error can be given.
    ///
    /// - Returns: `true` when the task is cancelled.
    static func derivationIsCancelled() -> Bool {
        current?.observer?.reachedDerivationPoint()
        return Task.isCancelled
    }

    /// A cancellation point of a walk that cannot throw, for example a rule of the validation of a document: reports
    /// the point as ``checkPoint(in:)`` does, and tells if the task is cancelled. The code that calls it stops its walk,
    /// and the next ``checkPoint(in:)`` after the walk throws.
    ///
    /// - Parameter function: The function that has the point. The caller never gives it.
    /// - Returns: `true` when the task is cancelled.
    static func walkIsCancelled(in function: String = #function) -> Bool {
        current?.report(in: function)
        return Task.isCancelled
    }

    /// A cancellation point: stops the work here when the task is cancelled.
    ///
    /// - Parameter function: The function that has the point. The observer of a test gets it, so that a test counts
    ///   the points of one loop. The caller never gives it.
    /// - Throws: ``cancelError``.
    static func checkPoint(in function: String = #function) throws(KanbanError) {
        current?.report(in: function)
        guard !Task.isCancelled else {
            throw cancelError
        }
    }

    /// Gives a point to the observer of its phase.
    ///
    /// - Parameter function: The function that has the point.
    private func report(in function: String) {
        switch phase {
        case .run: observer?.reachedCancellationPoint(in: function)
        case .refusal: observer?.reachedRefusalPoint(in: function)
        }
    }
}
