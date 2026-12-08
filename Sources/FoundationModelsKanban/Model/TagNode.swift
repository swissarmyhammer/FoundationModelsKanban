import Foundation
import FoundationModelsExtras

/// The state of a tag node (plan.md §3.1, §6.2).
struct TagNode: NodeState {
    /// The slug of the tag: its local id, for example `bug`.
    let slug: String

    /// The body and the time values of the tag.
    var fields: NodeFields

    /// The name of the tag. It is empty when no patch set it.
    var name = ""

    /// The color that a patch set, or `nil` when no patch set one. The projection then gives the auto color of the
    /// slug (``AutoColor``).
    var color: String?

    /// The `renamedTo` edge: the tag that a rename made this tag point to, or `nil` when the tag is not renamed.
    var renamedTo: EdgeTarget?

    /// The name that the tag compares by: the ``name``, or the ``slug`` when no patch set a name.
    var comparedName: String {
        name.isEmpty ? slug : name
    }

    /// The key of the tag: the key of ``comparedName`` by the one tag rule of FoundationModelsExtras
    /// (`TagKey.normalized(_:)`), or `nil` when the name has no key. Two tags with the same key are the same tag.
    var key: String? {
        TagKey.normalized(comparedName)
    }

    /// The local ref of the tag.
    var ref: LocalRef {
        .tag(slug: slug)
    }

    /// The tag, as a case of the ``Node`` enum.
    var node: Node {
        .tag(self)
    }

    /// Changes the `renamedTo` edge.
    ///
    /// - Parameter transform: Gives the new target of an edge from its current target.
    mutating func updateEdges(using transform: (EdgeTarget) -> EdgeTarget) {
        renamedTo = renamedTo.map(transform)
    }
}
