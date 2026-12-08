import Foundation

/// The in-memory graph of one board: a node table with stable slots (plan.md §3.3, §5.3 Join, §5.6).
///
/// Each node has a **slot**: an integer index into the node table. A local ref gets its slot one time, and keeps it
/// for the life of the graph, also after a remove. Each stored edge holds an ``EdgeTarget``: the slot of its target,
/// or the stored ref of a target that the graph does not have. Thus, a replace of one node changes only its slot, and
/// the edges of the other nodes stay correct.
///
/// The graph is a value type. Its storage is Swift arrays and dictionaries, so a copy is cheap (copy-on-write), and a
/// change to a copy does not change the original. A mutation works on such a copy (plan.md §5.4).
///
/// Two graphs are equal when they have the same slots, the same nodes, and the same unresolved edges that wait for a
/// node.
struct Graph: Equatable, Sendable {
    /// The node table. The index of a node is its slot. A slot whose node was removed holds `nil`.
    private var nodes: [Node?] = []

    /// The slot of each local ref that the graph has had.
    private var slots: [LocalRef: Int] = [:]

    /// For each local ref that the graph does not have now: the slots of the nodes that have an unresolved edge to
    /// it. An insert of the ref resolves the edges of these nodes, with no scan of the full table.
    private var waiting: [LocalRef: Set<Int>] = [:]

    /// For each tag key (``TagNode/key``): the slots of the tags with that key, in slot order. A tag with no key is
    /// not in it. The graph keeps it with each insert and each remove, so that a lookup of a tag by its key reads no
    /// other node.
    private var tagSlotsByKey: [String: [Int]] = [:]

    /// Gives the slot of a local ref.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The slot, or `nil` when the graph never had the ref. A ref keeps its slot after a remove.
    func slot(for ref: LocalRef) -> Int? {
        slots[ref]
    }

    /// Gives the slots of the tags whose key is a key, live or tombstoned.
    ///
    /// - Parameter key: The tag key, for example `bug-fix`.
    /// - Returns: The slots, in slot order. The result is empty when no tag has the key.
    func tagSlots(withKey key: String) -> [Int] {
        tagSlotsByKey[key] ?? []
    }

    /// Gives the node in a slot.
    ///
    /// - Parameter slot: A slot that this graph gave.
    /// - Returns: The node, or `nil` when the node was removed.
    func node(at slot: Int) -> Node? {
        nodes[slot]
    }

    /// Gives the node in a slot when the node has one node type, live or tombstoned.
    ///
    /// - Parameters:
    ///   - slot: A slot that this graph gave.
    ///   - type: The node type to find, for example `TaskNode.self`.
    /// - Returns: The state of the node, or `nil` when the slot holds no node or a node of a different type.
    func node<State: NodeState>(at slot: Int, as type: State.Type) -> State? {
        node(at: slot)?.state as? State
    }

    /// Tells if a slot holds a live node of one node type: a node of that type that is not a tombstone.
    ///
    /// This is the one tombstone rule for each liveness check, for example of a task, an actor, or a tag.
    ///
    /// - Parameters:
    ///   - type: The node type to check, for example `TaskNode.self`.
    ///   - slot: A slot that this graph gave.
    /// - Returns: `true` when the slot holds a node of the type that is not a tombstone.
    func isLive<State: NodeState>(_ type: State.Type, at slot: Int) -> Bool {
        node(at: slot, as: type)?.fields.isDeleted == false
    }

    /// Tells if the graph has a live node of one node type for a local ref.
    ///
    /// - Parameters:
    ///   - type: The node type to check, for example `ActorNode.self`.
    ///   - ref: The local ref of the node.
    /// - Returns: `true` when the slot of the ref holds a node of the type that is not a tombstone. `false` when the
    ///   graph never had the ref.
    func isLive<State: NodeState>(_ type: State.Type, for ref: LocalRef) -> Bool {
        slot(for: ref).map { slot in isLive(type, at: slot) } ?? false
    }

    /// Each slot that this graph gave, in slot order. A slot whose node was removed is also in the range.
    var allSlots: Range<Int> {
        nodes.indices
    }

    /// Inserts a node, or replaces the state of the node with the same local ref.
    ///
    /// The graph resolves each unresolved local edge of the node to the slot of its target, when the graph has the
    /// target. Then it resolves the edges of the other nodes that wait for this node. A replace keeps the slot, so
    /// the edges to the node stay correct.
    ///
    /// - Parameter node: The new state of the node.
    /// - Returns: The slot of the node.
    @discardableResult
    mutating func update(with node: Node) -> Int {
        let ref = node.ref
        let slot = slots[ref] ?? makeSlot(for: ref)
        var resolvedNode = node
        resolvedNode.updateEdges { edge in
            resolve(edge, heldBy: slot)
        }
        removeTagKey(ofNodeAt: slot)
        nodes[slot] = resolvedNode
        addTagKey(ofNodeAt: slot)
        resolveWaitingEdges(to: ref, at: slot)
        return slot
    }

    /// Removes the node of a local ref from its slot. The ref keeps its slot for a later insert.
    ///
    /// Each edge to the node becomes an unresolved edge with the local ref of the node (plan.md §3.3, rule 4). A later
    /// insert of the same ref resolves these edges again. A ref that the graph does not have changes nothing.
    ///
    /// - Parameter ref: The local ref of the node.
    mutating func remove(nodeAt ref: LocalRef) {
        guard let slot = slots[ref], nodes[slot] != nil else {
            return
        }
        removeTagKey(ofNodeAt: slot)
        nodes[slot] = nil
        let removedEdge = EdgeTarget.slot(slot)
        let unresolvedEdge = EdgeTarget.unresolved(.local(ref))
        let holders = nodes.indices.filter { holder in
            nodes[holder]?.edges.contains(removedEdge) == true
        }
        replaceEdges(removedEdge, with: unresolvedEdge, inNodesAt: holders)
        waiting[ref, default: []].formUnion(holders)
    }

    /// Lists the nodes that differ from an older graph of the same board: a new node, a changed node, and a removed
    /// node. A graph that shares its storage with the older graph gives the empty set at once.
    ///
    /// - Parameter older: The older graph.
    /// - Returns: The local refs of the nodes that differ, or `nil` when a ref of the older graph has a different
    ///   slot in this graph, for example after a full reload builds the graph again.
    func changedRefs(since older: Graph) -> Set<LocalRef>? {
        guard self != older else {
            return []
        }
        let differing = (0..<max(nodes.count, older.nodes.count)).filter { slot in
            older.storedNode(at: slot) != storedNode(at: slot)
        }
        let refs = Set(differing.flatMap { slot in [older.storedNode(at: slot)?.ref, storedNode(at: slot)?.ref] }
            .compactMap(\.self))
        let keepsSlots = refs.allSatisfy { ref in
            older.slots[ref].map { slot in slot == slots[ref] } ?? true
        }
        return keepsSlots ? refs : nil
    }

    /// Gives the node in a slot, also for a slot past the end of the node table.
    ///
    /// - Parameter slot: A slot.
    /// - Returns: The node, or `nil` when the slot holds no node or the graph has no such slot.
    private func storedNode(at slot: Int) -> Node? {
        nodes.indices.contains(slot) ? nodes[slot] : nil
    }
}

// MARK: - Join

extension Graph {
    /// Adds an empty slot at the end of the node table for a local ref.
    ///
    /// - Parameter ref: The local ref that gets the slot.
    /// - Returns: The new slot.
    private mutating func makeSlot(for ref: LocalRef) -> Int {
        let slot = nodes.endIndex
        nodes.append(nil)
        slots[ref] = slot
        return slot
    }

    /// Adds the slot of a tag to the index of the tag keys. A slot that holds no tag, or a tag with no key, changes
    /// nothing.
    ///
    /// - Parameter slot: The slot of the node.
    private mutating func addTagKey(ofNodeAt slot: Int) {
        guard let key = node(at: slot, as: TagNode.self)?.key else {
            return
        }
        var keySlots = tagSlotsByKey[key] ?? []
        keySlots.insert(slot, at: keySlots.firstIndex { other in other > slot } ?? keySlots.endIndex)
        tagSlotsByKey[key] = keySlots
    }

    /// Removes the slot of a tag from the index of the tag keys. A slot that holds no tag, or a tag with no key,
    /// changes nothing.
    ///
    /// - Parameter slot: The slot of the node.
    private mutating func removeTagKey(ofNodeAt slot: Int) {
        guard let key = node(at: slot, as: TagNode.self)?.key else {
            return
        }
        let keySlots = (tagSlotsByKey[key] ?? []).filter { other in other != slot }
        tagSlotsByKey[key] = keySlots.isEmpty ? nil : keySlots
    }

    /// Resolves one edge of a node that goes into the graph.
    ///
    /// An unresolved local edge becomes the slot of its target when the graph has the target. When the graph does not
    /// have the target, the edge stays unresolved, and the node waits for the target. A remote edge stays unresolved,
    /// because its target is in a different board.
    ///
    /// - Parameters:
    ///   - edge: The edge.
    ///   - holder: The slot of the node that has the edge.
    /// - Returns: The resolved edge, or the same edge when it cannot resolve.
    private mutating func resolve(_ edge: EdgeTarget, heldBy holder: Int) -> EdgeTarget {
        guard case .unresolved(.local(let ref)) = edge else {
            return edge
        }
        if let target = slots[ref], nodes[target] != nil {
            return .slot(target)
        }
        waiting[ref, default: []].insert(holder)
        return edge
    }

    /// Resolves the edges of the nodes that wait for a local ref that now has a node.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the new node.
    ///   - slot: The slot of the new node.
    private mutating func resolveWaitingEdges(to ref: LocalRef, at slot: Int) {
        guard let holders = waiting.removeValue(forKey: ref) else {
            return
        }
        replaceEdges(.unresolved(.local(ref)), with: .slot(slot), inNodesAt: holders)
    }

    /// Changes each edge with one target to a new target, in the nodes of some slots.
    ///
    /// - Parameters:
    ///   - oldEdge: The edge to change.
    ///   - newEdge: The edge that replaces it.
    ///   - holders: The slots of the nodes to change. A slot whose node was removed is skipped.
    private mutating func replaceEdges(
        _ oldEdge: EdgeTarget,
        with newEdge: EdgeTarget,
        inNodesAt holders: some Sequence<Int>
    ) {
        for holder in holders {
            nodes[holder]?.updateEdges { edge in
                edge == oldEdge ? newEdge : edge
            }
        }
    }
}
