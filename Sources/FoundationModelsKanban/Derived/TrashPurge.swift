// MARK: - The nodes that emptyTrash removes

extension Graph {
    /// The node types that `emptyTrash` never removes (divergence.md §39). A column and a tag stay in the Trash, and
    /// their restore mutations can put them back. An actor is the author of its events.
    static let unpurgeableTypes: Set<PatchNodeType> = [.column, .tag, .actor]

    /// Gives the nodes that `emptyTrash` removes for good (divergence.md §39): only tasks and comments.
    ///
    /// With no list, the nodes are each task in the Trash with each of its comments, and each comment in the Trash.
    /// With a list, the nodes are the listed tasks with each of their comments.
    ///
    /// - Parameter tasks: The local refs of the tasks to remove, or `nil` for each task and comment in the Trash.
    /// - Returns: The local refs of the nodes, sorted by text.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func purgeRefs(naming tasks: [LocalRef]?) throws(KanbanError) -> [LocalRef] {
        let chosen = Set(tasks ?? trashedRefs(ofType: .task))
        var comments: [LocalRef] = []
        for task in chosen {
            try CallCancellation.checkPoint()
            let slots = slot(for: task).map(allComments(ofTaskAt:)) ?? []
            comments += slots.compactMap { slot in node(at: slot)?.ref }
        }
        let purged = chosen.union(comments)
        guard tasks == nil else {
            return purged.sorted()
        }
        return purged.union(trashedRefs(ofType: .comment)).sorted()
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
}
