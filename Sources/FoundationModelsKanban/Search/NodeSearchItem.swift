import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import ULID

/// One node of a board as an item of the general search of FoundationModelsMetadataRegistry.
///
/// The item only gives the metadata and the cross references of the node. The syntax of a query, and the test of a
/// query against an item, are in the registry (`QUERY.md`). The search catalog of a board has one item for each task.
/// A filter of the change feed also tests an item of each other node type.
///
/// The metadata of each node:
///
/// - `id`: the full URI, which is the id of the item, the local ref, the local id, and the other ids of the node: the
///   short id of a ULID, the slug of a task title, the name and its slug of a column or an actor, and the name and
///   its key of a tag (`TagKey.normalized(_:)` of FoundationModelsExtras).
/// - `type`: the node type, for example `task`.
/// - `name` (the display name), `description` (the body), `created`, and `updated`.
///
/// A task also has `tags` (its real tags and its virtual tags), `trashed`, `started`, and `completed`. Only a task has
/// `trashed`: the registry hides an item with `trashed` true by default, and only a task list shows the Trash. A task
/// also has the keys of a reference to another noun (`SearchMetadata.noun(_:id:name:)` of the registry) for its
/// column, its assignees, and its tags: `column`, `column.id`, and `column.name`, and the same for `actor` and `tag`.
/// The id is the full URI of the node, and the name is its display name.
struct NodeSearchItem: SearchableMetadata, Hashable {
    /// The metadata keys that the board adds to the general keys of the registry.
    enum Key {
        /// The node type, for example `task`.
        static let type = "type"

        /// `true` for a task in the Trash, and `false` for a live task: the one key of the Trash of each noun.
        static let trashed = Trash.metadataKey

        /// The time when a task left the first column.
        static let started = "started"

        /// The time when a task became done.
        static let completed = "completed"
    }

    /// The roles of the cross references. The noun of a reference is the node type of its target.
    enum Role {
        /// An actor that a task is assigned to.
        static let assignee = "assignee"

        /// A task that a task depends on.
        static let dependency = "dependsOn"

        /// The actor that wrote a comment.
        static let author = "author"
    }

    /// The text between two parts of the rendered block.
    private static let partSeparator = "\n"

    /// The text between two paragraphs of the long text.
    private static let paragraphSeparator = "\n\n"

    /// The full URI of the node: the join key of the catalog.
    let id: String

    /// The display name of the node.
    private let name: String

    /// The metadata and the cross references of the node.
    let searchMetadata: SearchMetadata

    /// The long text of the node: its body, and the body of each live comment of a task. `nil` for no text.
    private let longText: String?

    /// Makes the item of a node.
    ///
    /// - Parameters:
    ///   - node: The node, live or tombstoned.
    ///   - slot: The slot of the node in the graph of the view.
    ///   - view: The read view of the board.
    init(of node: Node, at slot: Int, in view: BoardView) {
        id = view.id(of: node.ref).text
        let names = NodeNames(of: node)
        let fields = node.state.fields
        var values: [String: MetadataValue] = [
            SearchMetadata.Key.id: .list(([node.ref.description] + names.ids).map(MetadataValue.text)),
            SearchMetadata.Key.name: .text(names.name),
            SearchMetadata.Key.description: .text(fields.body),
            SearchMetadata.Key.created: .date(fields.created.date),
            SearchMetadata.Key.updated: .date(fields.updated.date),
            Key.type: .text(node.ref.nodeType.pathSegment),
        ]
        var references: [MetadataReference] = []
        var paragraphs = [fields.body]
        switch node {
        case .task(let state):
            let task = TaskObject(view: view, slot: slot, state: state)
            values.merge(Self.values(of: task)) { _, new in new }
            values.merge(Self.nounValues(of: task)) { _, new in new }
            references = Self.references(of: task)
            paragraphs += view.graph.comments(ofTaskAt: slot).compactMap { comment in
                view.graph.node(at: comment)?.state.fields.body
            }
        case .comment(let state):
            references = Self.references(of: CommentObject(view: view, slot: slot, state: state))
        case .board, .column, .actor, .tag:
            break
        }
        searchMetadata = SearchMetadata(values, references: references)
        let text = paragraphs.filter { paragraph in !paragraph.isEmpty }.joined(separator: Self.paragraphSeparator)
        longText = text.isEmpty ? nil : text
        name = names.name
    }

    /// Makes the item of a node that `emptyTrash` removed for good (divergence.md §39). The graph does not have the
    /// node, so the item gives only the ids of the node (its full URI and its local ref) and its `type`. A text that is
    /// not a node URI gives an item with only that id.
    ///
    /// - Parameter purged: The full id of the node.
    init(purged: NodeID) {
        id = purged.text
        let ref = try? NodeURI(parsing: purged.text).ref
        var values: [String: MetadataValue] = [
            SearchMetadata.Key.id: .list(([purged.text] + [ref?.description].compactMap(\.self)).map(MetadataValue.text))
        ]
        values[Key.type] = ref.map { ref in .text(ref.nodeType.pathSegment) }
        searchMetadata = SearchMetadata(values, references: [])
        longText = nil
        name = ""
    }

    /// Makes the catalog item of a task.
    ///
    /// - Parameter task: A task of a board, live or tombstoned.
    init(of task: TaskObject) {
        self.init(of: .task(task.state), at: task.slot, in: task.view)
    }

    /// Renders the node to one text: the name and the long text.
    ///
    /// - Returns: The rendered block.
    func renderBlock() -> String {
        [name, longText ?? ""].joined(separator: Self.partSeparator)
    }

    /// Gives the long text of the node, which BM25 and the embedding read: its body, and the body of each live comment
    /// of a task. The short texts of ``searchMetadata`` hold the name and the tags.
    ///
    /// - Parameter block: The rendered block. The long text does not come from it.
    /// - Returns: The long text, or `nil` for a node with no body and no comment.
    func renderBody(from block: String) -> String? {
        longText
    }
}

// MARK: - Task and comment

extension NodeSearchItem {
    /// Gives the metadata that only a task has.
    ///
    /// `tags` holds the name of each real tag (``TagNode/comparedName``), and the registry compares a tag by the one tag
    /// rule of FoundationModelsExtras, so `#bug-fix` finds `Bug Fix`. The id of a tag is not in `tags`: the old tag
    /// `C#` with the id `c` is not a match of `#c`. A real tag of an old log that has the name of a virtual tag is not
    /// in `tags`, so that `#READY` gives only the tasks that are ready (plan.md §6). A task that has the old name of a
    /// renamed tag, as an edge or a marker, has the new name and the old name (plan.md §6.2).
    ///
    /// - Parameter task: The task.
    /// - Returns: The values by key.
    private static func values(of task: TaskObject) -> [String: MetadataValue] {
        let graph = task.view.graph
        let tagSlots = graph.tagSlots(of: task.state)
        let writtenSlots = task.state.tags.compactMap(\.resolvedSlot)
            + TagMarkers.keys(in: task.state.fields.body).compactMap(graph.tagSlot(forKey:))
        let renamedSlots = writtenSlots.filter { slot in
            !tagSlots.contains(slot) && graph.renameTarget(ofTagAt: slot).map(tagSlots.contains) ?? false
        }
        let realTags = (tagSlots + renamedSlots)
            .compactMap { slot in graph.node(at: slot, as: TagNode.self)?.comparedName }
            .filter { name in VirtualTag(named: name) == nil }
        return [
            SearchMetadata.Key.tags: .list((realTags + task.virtualTags).map(MetadataValue.text)),
            Key.trashed: .bool(task.state.fields.isDeleted),
            Key.started: task.started.map { time in .date(time.date) } ?? .null,
            Key.completed: task.completed.map { time in .date(time.date) } ?? .null,
        ]
    }

    /// Gives the cross references of a task: its column, its assignees, its tags, the tasks that it depends on, and
    /// its comments.
    ///
    /// - Parameter task: The task.
    /// - Returns: The references.
    private static func references(of task: TaskObject) -> [MetadataReference] {
        let view = task.view
        let column = view.readiness.column(ofTaskAt: task.slot).map(EdgeTarget.slot)
        let tags = view.graph.tagSlots(of: task.state).map(EdgeTarget.slot)
        let comments = view.graph.comments(ofTaskAt: task.slot).map(EdgeTarget.slot)
        return [column].compactMap(\.self).flatMap { target in references(to: target, in: view) }
            + task.state.assignees.flatMap { target in references(to: target, as: Role.assignee, in: view) }
            + tags.flatMap { target in references(to: target, in: view) }
            + view.readiness.dependencies(ofTaskAt: task.slot).flatMap { target in
                references(to: target, as: Role.dependency, in: view)
            }
            + comments.flatMap { target in references(to: target, in: view) }
    }

    /// Gives the cross references of a comment: its task, which is its parent, and its author.
    ///
    /// - Parameter comment: The comment.
    /// - Returns: The references.
    private static func references(of comment: CommentObject) -> [MetadataReference] {
        let task = comment.state.task.map { target in
            references(to: target, as: MetadataReference.Role.parent, in: comment.view)
        }
        let author = comment.authorSlot.map { slot in
            references(to: .slot(slot), as: Role.author, in: comment.view)
        }
        return (task ?? []) + (author ?? [])
    }

    /// Gives the keys of a reference to another noun for the column, the assignees, and the tags of a task: for each
    /// node, `<noun>`, `<noun>.id`, and `<noun>.name` of `SearchMetadata.noun(_:id:name:)`, with the node type as the
    /// noun, the full URI as the id, and the display name as the name. Two nodes of one noun give a list of values.
    ///
    /// - Parameter task: The task.
    /// - Returns: The values by key.
    private static func nounValues(of task: TaskObject) -> [String: MetadataValue] {
        let view = task.view
        let column = view.readiness.column(ofTaskAt: task.slot).map(EdgeTarget.slot)
        let tags = view.graph.tagSlots(of: task.state).map(EdgeTarget.slot)
        let targets = [column].compactMap(\.self) + task.state.assignees + tags
        let keys = targets.compactMap { target in resolved(target, in: view) }.map { found in
            SearchMetadata.noun(
                found.uri.ref.nodeType.pathSegment,
                id: found.uri.description,
                name: found.node.map { node in NodeNames(of: node).name }
            )
        }
        return keys.reduce(into: [String: [MetadataValue]]()) { all, values in
            for (key, value) in values {
                all[key, default: []].append(value)
            }
        }.mapValues(MetadataValue.list)
    }

    /// Gives the cross references to the target of one edge: one reference for each name of the target, because a
    /// reference of the registry has one moniker.
    ///
    /// - Parameters:
    ///   - target: The target: a node of this board, or the ref of a node that this graph does not have.
    ///   - role: What the target is for the item, or `nil` when the node type says it.
    ///   - view: The read view of the board.
    /// - Returns: The references. A deleted column, actor, or tag gives none. A target that no loaded board has gives
    ///   the names that its URI has.
    private static func references(
        to target: EdgeTarget,
        as role: String? = nil,
        in view: BoardView
    ) -> [MetadataReference] {
        guard let (uri, node) = resolved(target, in: view) else {
            return []
        }
        let monikers = node.map { node in NodeNames(of: node).ids } ?? NodeNames.ids(of: uri.ref)
        return monikers.map { moniker in
            MetadataReference(
                noun: uri.ref.nodeType.pathSegment,
                id: uri.description,
                moniker: moniker,
                role: role
            )
        }
    }

    /// Finds the URI and the node of the target of one edge.
    ///
    /// - Parameters:
    ///   - target: The target: a node of this board, or the ref of a node that this graph does not have.
    ///   - view: The read view of the board.
    /// - Returns: The full URI of the target, and its node when a loaded board has it. `nil` for a slot with no node,
    ///   and for a column, an actor, or a tag in the Trash.
    private static func resolved(_ target: EdgeTarget, in view: BoardView) -> (uri: NodeURI, node: Node?)? {
        let uri: NodeURI
        let node: Node?
        switch target {
        case .slot(let slot):
            guard let found = view.graph.node(at: slot) else {
                return nil
            }
            uri = NodeURI(boardKey: view.boardKey, ref: found.ref)
            node = found
        case .unresolved(let ref):
            uri = ref.uri(inBoard: view.boardKey)
            node = relatedNode(for: ref, ofType: uri.ref.nodeType, in: view)
        }
        if let node, node.state.fields.isDeleted, node.state is any SlugNamedState {
            return nil
        }
        return (uri, node)
    }

    /// Finds an actor or a task of a related board: the two node types that an edge to a different board can have.
    ///
    /// - Parameters:
    ///   - ref: The stored ref of the node.
    ///   - type: The node type of the ref.
    ///   - view: The read view of the board.
    /// - Returns: The node, or `nil` when no loaded board has it.
    private static func relatedNode(for ref: StoredRef, ofType type: PatchNodeType, in view: BoardView) -> Node? {
        switch type {
        case .actor: view.related.node(for: ref, as: ActorNode.self)?.state.node
        case .task: view.related.node(for: ref, as: TaskNode.self)?.state.node
        case .board, .column, .tag, .comment: nil
        }
    }
}

// MARK: - Names

/// The state of a node that has a slug and a name: a tag, an actor, or a column.
protocol SlugNamedState: NodeState {
    /// The slug of the node: its local id.
    var slug: String { get }

    /// The name of the node.
    var name: String { get }
}

extension TagNode: SlugNamedState {}

extension ActorNode: SlugNamedState {}

extension ColumnNode: SlugNamedState {}

/// The names that a person writes for a node.
private struct NodeNames {
    /// The display name: the title of a task, or the name of a board, a column, or an actor. The name of a tag is the
    /// name that it compares by (``TagNode/comparedName``): its slug when no patch set a name. A comment has none.
    let name: String

    /// The short ids and the names of the node, with no URI, each one time.
    let ids: [String]

    /// Gives the names of a node.
    ///
    /// - Parameter node: The node.
    init(of node: Node) {
        let ids = Self.ids(of: node.ref)
        switch node {
        case .board(let board):
            name = board.name
            self.ids = ids
        case .task(let task):
            name = task.title
            self.ids = Self.unique(ids + [Slug.normalizedText(of: task.title)])
        case .column(let named as any SlugNamedState), .actor(let named as any SlugNamedState):
            name = named.name
            self.ids = Self.unique(ids + [named.name, Slug.normalizedText(of: named.name)])
        case .tag(let tag):
            name = tag.comparedName
            self.ids = Self.unique(ids + [tag.name, tag.key ?? ""])
        case .comment:
            name = ""
            self.ids = ids
        }
    }

    /// Gives the names that the local ref of a node has: the ULID and its short id, or the slug.
    ///
    /// - Parameter ref: The local ref.
    /// - Returns: The names.
    static func ids(of ref: LocalRef) -> [String] {
        switch ref {
        case .task(let ulid), .comment(let ulid): [ulid.ulidString, ShortID(of: ulid).value]
        default: ref.localID.map { slug in [slug] } ?? []
        }
    }

    /// Removes the empty names and the repeated names.
    ///
    /// - Parameter names: The names.
    /// - Returns: Each other name one time, in order.
    private static func unique(_ names: [String]) -> [String] {
        var seen: Set<String> = [""]
        return names.filter { name in seen.insert(name).inserted }
    }
}
