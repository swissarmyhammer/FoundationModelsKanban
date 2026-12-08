import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the rule of the virtual tag names (plan.md §6, §6.1): no mutation makes a tag whose slug is the name of a
/// virtual tag, because the filter `#<slug>` matches only the virtual tag.
@Suite("Tag slugs that are the names of virtual tags", .watcherBudget)
struct VirtualTagSlugTests {
    /// The slug of a column or an actor that has the name of ``VirtualTag/done``.
    static let doneSlug = VirtualTag.done.rawValue.lowercased()

    // MARK: - Check

    @Test("A tag slug that is the name of a virtual tag gives INVALID_TAG_NAME", arguments: VirtualTag.allCases)
    func tagSlugOfVirtualTagIsRefused(tag: VirtualTag) {
        #expect(throws: KanbanError.virtualTagName(tag: tag)) {
            try LocalRef.tag(slug: tag.rawValue.lowercased()).checkSlugIsNotReserved()
        }
    }

    @Test("A column or an actor can have the slug of a virtual tag name", arguments: [PatchNodeType.column, .actor])
    func columnOrActorSlugOfVirtualTagIsAccepted(type: PatchNodeType) throws {
        let ref = type == .column ? LocalRef.column(slug: Self.doneSlug) : .actor(slug: Self.doneSlug)
        try ref.checkSlugIsNotReserved()
    }
}
