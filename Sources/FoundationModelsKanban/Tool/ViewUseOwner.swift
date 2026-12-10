import Synchronization

/// The identity of one session view as a user of the folders of its host (card ^xgnsy06): of the folders that a path
/// ref of the view named, and of the boards that could not load for a call of the view. The host counts the users of
/// each folder, and stops the watch of a folder that no session view uses any more
/// (``KanbanHost/releaseUses(of:)``).
///
/// Each value has a new number of the process, so a new view never takes the identity of a view that is gone.
struct ViewUseOwner: Hashable, Sendable {
    /// The number of the last identity that the process gave.
    private static let lastNumber = Atomic<UInt64>(0)

    /// The number of the identity.
    private let number: UInt64

    /// Makes a new identity, with the next number of the process.
    init() {
        number = Self.lastNumber.add(1, ordering: .relaxed).newValue
    }
}
