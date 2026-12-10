import Synchronization

/// The identity of a session view as a user of the folders of its host, for one period of holds (card ^xgnsy06): of
/// the folders that a path ref or a key ref of the view named, and of the boards that could not load for a call of the
/// view. The host counts the users of each folder, and stops the watch of a folder that no user has any more
/// (``KanbanHost/releaseUses(of:)``).
///
/// A view gets a new identity each time that it lets go of its holds. Thus the release of the old period removes no use
/// of a call that started during the release. Each value has a new number of the process, so a new identity is never
/// equal to an earlier one.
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
