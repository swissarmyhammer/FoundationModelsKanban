// MARK: - The nodes that emptyTrash removes

extension Graph {
    /// The node types of the nodes in the Trash that `emptyTrash` removes only when no node that stays references them
    /// (divergence.md §39).
    private static let referencedTypes: Set<PatchNodeType> = [.column, .tag]

    /// Gives the nodes that `emptyTrash` removes for good (divergence.md §39).
    ///
    /// With no list, the nodes are each task in the Trash with each of its comments, each comment in the Trash, and each
    /// column and tag in the Trash that no node that stays references. An actor is never removed: it is the author of
    /// its events. With a list, the nodes are the listed tasks with each of their comments.
    ///
    /// - Parameter tasks: The local refs of the tasks to remove, or `nil` for each node in the Trash.
    /// - Returns: The local refs of the nodes, sorted by text.
    func purgeRefs(naming tasks: [LocalRef]?) -> [LocalRef] {
        let chosen = Set(tasks ?? trashedRefs(ofType: .task))
        let comments = chosen.compactMap(slot(for:)).flatMap(allComments(ofTaskAt:)).compactMap { slot in
            node(at: slot)?.ref
        }
        let purged = chosen.union(comments)
        guard tasks == nil else {
            return purged.sorted()
        }
        let withComments = purged.union(trashedRefs(ofType: .comment))
        return withComments.union(unreferencedTrashedRefs(besides: withComments)).sorted()
    }

    /// Gives the local ref of each node of one type in the Trash.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The local refs, in slot order.
    private func trashedRefs(ofType type: PatchNodeType) -> [LocalRef] {
        allSlots.compactMap { slot in
            node(at: slot).flatMap { node in
                node.ref.nodeType == type && node.state.fields.isDeleted ? node.ref : nil
            }
        }
    }

    /// Gives each column and tag in the Trash that no node that stays references.
    ///
    /// A node that stays is each node of the graph that the purge does not remove. A column or a tag in the Trash that a
    /// node that stays references stays too, so it can reference a different one: the search runs again until the set
    /// of the columns and tags that stay does not grow.
    ///
    /// - Parameters:
    ///   - purged: The other nodes that the purge removes.
    ///   - kept: The columns and tags in the Trash that the search found so far to stay. The first search has none.
    /// - Returns: The local refs of the columns and the tags that no node that stays references.
    private func unreferencedTrashedRefs(
        besides purged: Set<LocalRef>,
        keeping kept: Set<LocalRef> = []
    ) -> Set<LocalRef> {
        let candidates = Set(Self.referencedTypes.flatMap(trashedRefs(ofType:)))
        let leaving = purged.union(candidates.subtracting(kept))
        let found = candidates.intersection(refsReferenced(byNodesBesides: leaving))
        guard found != kept else {
            return candidates.subtracting(kept)
        }
        return unreferencedTrashedRefs(besides: purged, keeping: found)
    }

    /// Gives each node that a node of the graph references, besides the nodes of a set: the target of each edge, also
    /// a past column of a task, and the tag of each tag marker of the body of a task.
    ///
    /// - Parameter leaving: The nodes whose references do not count.
    /// - Returns: The local refs of the referenced nodes.
    private func refsReferenced(byNodesBesides leaving: Set<LocalRef>) -> Set<LocalRef> {
        Set(
            allSlots.compactMap(node(at:)).filter { node in !leaving.contains(node.ref) }.flatMap { node in
                node.edges.compactMap { edge in edge.resolvedSlot.flatMap(self.node(at:))?.ref }
                    + markedTags(of: node)
            }
        )
    }

    /// Gives the tag of each tag marker of the body of a task.
    ///
    /// - Parameter node: The node.
    /// - Returns: The local refs of the tags, or none for a node that is not a task.
    private func markedTags(of node: Node) -> [LocalRef] {
        guard case .task(let task) = node else {
            return []
        }
        return TagMarkers.keys(in: task.fields.body).compactMap(tagSlot(forKey:)).compactMap { slot in
            self.node(at: slot)?.ref
        }
    }
}
