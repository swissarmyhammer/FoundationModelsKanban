import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - Names

extension MutationName {
    /// The mutation that makes a tag. It is idempotent on the key of the name, and on the id.
    static let addTag = "addTag"

    /// The mutation that changes the name, the color, or the body of a tag. A name of a new key renames the tag with
    /// a redirect from the old tag (divergence.md C4, plan.md §6.2). It is the one rename of a tag: the audit of the
    /// operations (answer K1, 2026-12-07) removed `renameTag`, and `updateTag` took its `board` field.
    static let updateTag = "updateTag"

    /// The mutation that moves a tag to the Trash.
    static let trashTag = "trashTag"

    /// The mutation that puts a tag back from the Trash.
    static let restoreTag = "restoreTag"
}

// MARK: - Arguments

/// The `input` object of `addTag` (plan.md §4.2). The input gives the id, the name, or the two.
private struct AddTagInput: NewNodeBodyInput, TargetBoardInput {
    /// The id of the tag, or `nil` for the tag of the key of ``name``. The `<id>` part of the stored form `tag/<id>`,
    /// or the local id of a full tag URI of the board (plan.md §3.2), is an id: a tag with that id is the tag, else
    /// the tag of the key of the decoded id (``Graph/tagID(forID:)``). Each other text is a name: the tag of the key
    /// of the decoded text, never a tag by its id. The id of a tag is the key of its name, so an id whose decoded key
    /// is not the key of ``name`` gives `INVALID_SLUG`.
    let id: NodeID?

    /// The tag name, or `nil` for the text of ``id`` (``RefResolver/newNodeKey(for:ofType:)``, ``TagID/name(ofID:)``):
    /// a short form as the caller wrote it, the local id of a full URI, or the `<id>` part of the stored form
    /// `tag/<id>`. The tag name rule applies (``TagName/init(normalizing:)``, plan.md §6).
    let name: String?

    /// The color of the tag, or `nil` for the auto color of the id.
    let color: String?

    /// The Markdown body of the tag: the full text, or `nil` for no body.
    let body: String?

    /// The board of the tag: a board key, a repo directory name, or a path, or `nil` for the current board
    /// (plan.md §6.6).
    let board: String?
}

/// The `input` object of `updateTag` (plan.md §4.2). A field that is not set does not change, and `null` clears the
/// field. The `name` is required, so `null` does not change it (``IgnoredNull``).
private struct UpdateTagInput: ChangedColorInput, ChangedBodyInput, TargetBoardInput {
    /// The tag: a full URI, the stored form `tag/<id>`, or a tag name (plan.md §3.2). A renamed tag names the rename
    /// target.
    let id: NodeID

    /// The new name of the tag. The tag name rule applies. A name of the same key changes only the display name, and
    /// a name of a new key renames the tag (divergence.md C4). `null` gives no change and a warning (``IgnoredNull``).
    let name: FieldUpdate<String>

    /// The new color of the tag.
    let color: FieldUpdate<String>

    /// The new Markdown body of the tag: the full text. The mutation writes the diff from the current body.
    let body: FieldUpdate<String>

    /// The board of the tag when `id` is not a full URI: a board key, a repo directory name, or a path, or `nil` for
    /// the current board (plan.md §6.6). A full URI names the tag in its own board. A rename of a tag of a related
    /// board by its short name uses it, as `renameTag` did before the audit removed it (answer K1).
    let board: String?
}

/// The `trashTag` mutation, for its `input` type `TrashTagInput`.
private enum TrashTagMutation: SharedInputMutation {
    /// The name of the mutation.
    static let name = MutationName.trashTag
}

/// The `restoreTag` mutation, for its `input` type `RestoreTagInput`.
private enum RestoreTagMutation: SharedInputMutation {
    /// The name of the mutation.
    static let name = MutationName.restoreTag
}

// MARK: - Resolvers

extension KanbanResolver {
    /// Resolves `Mutation.addTag`: makes a tag with a `set` of the name and the color, and an `edit` of the body, in
    /// one patch (plan.md §4.2). The color is the auto color of the id when the input gives no color.
    ///
    /// The mutation is idempotent: when the board has the tag of the id ref (``Graph/tagID(forID:)``), or the tag of
    /// the key of the id text or, with no id, of the name (``TagID/id(forKey:)``), the mutation follows the rename
    /// redirect, and returns the tag at the end of the chain with no change. A tombstone at the end of the chain gets
    /// a `delete: false` patch. A new tag gets the id of the key of its name (``TagID/id(forKey:)``).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The new tag. ``AddTagInput`` has no required field (plan.md §4.2), so `input: {}` gives no id
    ///     and no name.
    /// - Returns: The tag. The GraphQL field is nullable, so that an error gives `null` for this field only.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when the id is a URI that does not name a tag of the
    ///   board. ``KanbanError/tagIDNotNameKey(expectedID:)`` when the input gives an id and a name of different
    ///   keys. ``KanbanError/invalidTagName(name:)`` when the id or the name has no key, or when the input gives no id
    ///   and no name. ``KanbanError/reservedTagName`` when a new tag would get the id ``Slug/reservedForBoard``.
    ///   ``KanbanError/virtualTagName(tag:)`` when the name of the tag is the name of a virtual tag.
    fileprivate func addTag(
        context: KanbanContext,
        arguments: InputArguments<AddTagInput>
    ) async throws -> TagObject? {
        let input = arguments.input
        let board = MutationBoard.named(input.board)
        return try await context.changeNode(named: MutationName.addTag, on: board) { work, resolver, time in
            let text = try resolver.newNodeKey(for: input.id, named: input.name ?? "", ofType: .tag)
            let givenName = try input.name.map(TagName.init(normalizing:))
            let idName: TagName? = input.id == nil ? nil : try TagName(normalizing: TagID.name(ofID: text))
            let name = try givenName ?? idName ?? TagName(normalizing: text)
            try TagName.checkIsNotVirtual(name.name)
            if let givenName, let idName, givenName.key != idName.key {
                throw KanbanError.tagIDNotNameKey(expectedID: TagID.id(forKey: givenName.key))
            }
            let id: String
            if let given = input.id, !RefResolver.isShortForm(given.text) {
                id = try work.graph.tagID(forID: text)
            } else {
                id = TagID.id(forKey: name.key)
            }
            let values = [
                PropertyName.name: PatchValue.string(name.name),
                PropertyName.color: .string(input.color ?? AutoColor.color(forText: id)),
            ]
            return try work.ensureLiveTag(.tag(slug: id), setting: values, body: input.body, at: time)
        }
    }

    /// Resolves `Mutation.updateTag`: changes the given fields of a tag. A renamed tag names the rename target
    /// (plan.md §6.2).
    ///
    /// A name whose key is the key of the tag changes only the display name. A name whose key is different renames
    /// the tag (divergence.md C4, E1): a redirect from the old tag, or a merge into a tag that has the new key. The
    /// color and the body then go to the tag at the end of the rename.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The tag and the changes.
    /// - Returns: The tag after the change: the tag at the end of the rename chain when the name renames the tag.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no live tag has the id.
    ///   ``KanbanError/invalidTagName(name:)`` when the new name has no key.
    ///   ``KanbanError/reservedTagName`` when the new name renames the tag to the id ``Slug/reservedForBoard``.
    ///   ``KanbanError/virtualTagName(tag:)`` when the new name is the name of a virtual tag.
    ///   ``KanbanError/tagRenameCycle(path:)`` when the rename makes a rename cycle.
    fileprivate func updateTag(
        context: KanbanContext,
        arguments: InputArguments<UpdateTagInput>
    ) async throws -> TagObject? {
        let input = arguments.input
        let board = MutationBoard.holding(input.id, orNamed: input.board)
        let tag: TagObject? = try await context.changeNode(
            named: MutationName.updateTag,
            on: board
        ) { work, resolver, time in
            let ref = try resolver.nodeRef(for: input.id, ofType: .tag)
            let name = try input.name.ignoringNull.map(TagName.init(normalizing:))
            if case .changed(let newName) = name {
                try TagName.checkIsNotVirtual(newName.name)
            }
            return try work.updateTag(ref, naming: name, color: input.color, body: input.body, at: time)
        }
        await context.warnIfNull(input.name, forField: PropertyName.name, of: MutationName.updateTag)
        return tag
    }

    /// Resolves `Mutation.trashTag`: moves the tag to the Trash, as a tombstone (plan.md §3.3). A renamed tag names
    /// the rename target, so the target goes to the Trash (plan.md §6.2).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The tag.
    /// - Returns: The tombstone, with `trashedAt` set.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no live tag has the id.
    fileprivate func trashTag(
        context: KanbanContext,
        arguments: InputArguments<NodeReferenceInput<TrashTagMutation>>
    ) async throws -> TagObject? {
        try await changeDeleted(to: true, ofType: .tag, context: context, arguments)
    }

    /// Resolves `Mutation.restoreTag`: puts the tag back from the Trash. A live tag does not change.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The tag.
    /// - Returns: The live tag.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when no tag has the id.
    fileprivate func restoreTag(
        context: KanbanContext,
        arguments: InputArguments<NodeReferenceInput<RestoreTagMutation>>
    ) async throws -> TagObject? {
        try await changeDeleted(to: false, ofType: .tag, context: context, arguments)
    }
}

// MARK: - Patches

extension WorkingCopy {
    /// Makes a tag live, and gives the tag that a ref to it names (plan.md §6.1, §6.2).
    ///
    /// - An unknown tag gets one patch: a `set` of the values and an `edit` of the body.
    /// - A tag that the graph has gets no `set` and no `edit`. The ref follows the rename redirect, and a tombstone at
    ///   the end of the chain gets a `delete: false` patch. A live tag gets no patch.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the tag.
    ///   - values: The properties of an unknown tag.
    ///   - body: The body of an unknown tag, or `nil` for no body.
    ///   - time: The time of the change.
    /// - Returns: The local ref of the tag at the end of the rename chain.
    /// - Throws: ``KanbanError/reservedTagName`` when an unknown tag has the id ``Slug/reservedForBoard``.
    ///   ``KanbanError/virtualTagName(tag:)`` when an unknown tag has the name of a virtual tag as its id. An
    ///   ``EventError`` when a patch breaks a rule of the log.
    mutating func ensureLiveTag(
        _ ref: LocalRef,
        setting values: [String: PatchValue],
        body: String? = nil,
        at time: DateTime
    ) throws -> LocalRef {
        guard graph.hasNode(ref) else {
            try addNode(ref, setting: values, body: body, at: time)
            return ref
        }
        return try restoreTag(redirectedFrom: ref, at: time)
    }

    /// Follows the rename redirect from a tag that the graph has, and makes the tag at the end of the chain live
    /// (plan.md §6.2).
    ///
    /// Only a tombstone at the end of the chain gets a `delete: false` patch. A live tag at the end of the chain gets
    /// no patch. This check is explicit, so the contract does not depend on the commit path, which also drops a patch
    /// that changes nothing.
    ///
    /// - Parameters:
    ///   - ref: The local ref of a tag that the graph has.
    ///   - time: The time of the change.
    /// - Returns: The local ref of the tag at the end of the rename chain.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    private mutating func restoreTag(redirectedFrom ref: LocalRef, at time: DateTime) throws(EventError) -> LocalRef {
        let target = graph.tagRef(redirectedFrom: ref)
        if graph.node(for: target)?.state.fields.isDeleted == true {
            try apply(PatchInput(node: target, delete: false), at: time)
        }
        return target
    }

    /// Renames a tag with a redirect (plan.md §6.2). The rename writes up to two patches:
    ///
    /// 1. When the graph has no tag with the new key: the new tag gets the id of the key (``TagID/id(forKey:)``), a
    ///    `set` of the new name and of the color of the old tag, and an `edit` with the body of the old tag.
    /// 2. The old tag gets a `set` of `renamedTo`.
    ///
    /// A rename to a key that a tag of the graph has is a merge: patch 1 is not written. The merge writes a patch on
    /// the target only when the end of the rename chain of that tag is a tombstone: that tag gets a `delete: false`
    /// patch before patch 2, from ``restoreTag(redirectedFrom:at:)``. A merge into a live tag writes no patch on the
    /// target. A rename to the tag itself writes nothing.
    ///
    /// - Parameters:
    ///   - source: The local ref of the tag to rename.
    ///   - name: The new tag name.
    ///   - time: The time of the change.
    /// - Returns: The local ref of the tag at the end of the rename chain of the renamed tag.
    /// - Throws: ``KanbanError/tagRenameCycle(path:)`` when the redirect makes a rename cycle. An ``EventError`` when
    ///   a patch breaks a rule of the log.
    fileprivate mutating func renameTag(_ source: LocalRef, to name: TagName, at time: DateTime) throws -> LocalRef {
        let target = LocalRef.tag(forKey: name.key)
        guard target != source else {
            return source
        }
        if graph.hasNode(target) {
            _ = try restoreTag(redirectedFrom: target, at: time)
        } else {
            let color = (graph.node(for: source)?.state as? TagNode)?.resolvedColor
            let values = [String: PatchValue](
                givenValues: [PropertyName.name: .string(name.name), PropertyName.color: color.map(PatchValue.string)]
            )
            try addNode(target, setting: values, body: graph.body(of: source), at: time)
        }
        try apply(PatchInput(node: source, set: [PropertyName.renamedTo: .ref(.local(target))]), at: time)
        let start = graph.slot(for: source)
        try checkNoRenameCycle(fromTagAt: start)
        return start.flatMap(graph.renameTarget(ofTagAt:)).flatMap(graph.node(at:))?.ref ?? target
    }

    /// Changes the given fields of a tag (divergence.md C4, E1).
    ///
    /// A name whose key is different from the key of the tag renames the tag with ``renameTag(_:to:at:)``, and the
    /// color and the body go to the tag at the end of the rename. That tag keeps its own name: the new tag of a rename
    /// gets the new name, and the target of a merge keeps its name. A name of the same key is the new display name.
    ///
    /// - Parameters:
    ///   - ref: The local ref of the tag.
    ///   - name: The new name of the tag.
    ///   - color: The new color of the tag.
    ///   - body: The new body of the tag: the full text.
    ///   - time: The time of the change.
    /// - Returns: The local ref of the changed tag: the tag at the end of the rename chain when the name renames the
    ///   tag.
    /// - Throws: The errors of ``renameTag(_:to:at:)`` and of the new tag of the rename. An ``EventError`` when a patch
    ///   breaks a rule of the log.
    fileprivate mutating func updateTag(
        _ ref: LocalRef,
        naming name: FieldUpdate<TagName>,
        color: FieldUpdate<String>,
        body: FieldUpdate<String>,
        at time: DateTime
    ) throws -> LocalRef {
        let newKeyName = renamingName(in: name, of: ref)
        let target = try newKeyName.map { newName in try renameTag(ref, to: newName, at: time) } ?? ref
        let displayName = newKeyName == nil ? name.map { newName in PatchValue.string(newName.name) } : .unchanged
        let values = [PropertyName.name: displayName, PropertyName.color: color.map(PatchValue.string)]
        try updateNode(target, updating: values, body: body, at: time)
        return target
    }

    /// Gives the new name of a tag when the name renames the tag: when its key is different from the key of the tag
    /// (``TagNode/key``, divergence.md C4).
    ///
    /// - Parameters:
    ///   - name: The new name of the tag.
    ///   - ref: The local ref of the tag.
    /// - Returns: The new name, or `nil` when the input gives no name or a name of the same key.
    private func renamingName(in name: FieldUpdate<TagName>, of ref: LocalRef) -> TagName? {
        guard case .changed(let newName) = name, (graph.node(for: ref)?.state as? TagNode)?.key != newName.key else {
            return nil
        }
        return newName
    }

    /// Checks that the rename chain from a tag has no cycle (plan.md §6.2).
    ///
    /// - Parameter start: The slot of the first tag, or `nil` when the graph does not have the tag.
    /// - Throws: ``KanbanError/tagRenameCycle(path:)`` with the id of each tag on the walk, from the first tag to
    ///   the first id that repeats.
    func checkNoRenameCycle(fromTagAt start: Int?) throws(KanbanError) {
        guard let cycle = start.flatMap(graph.renameCycle(fromTagAt:)) else {
            return
        }
        throw .tagRenameCycle(path: cycle.compactMap { slot in graph.node(at: slot, as: TagNode.self)?.slug })
    }
}

extension Graph {
    /// Walks the `renamedTo` edges from a tag, and finds a cycle.
    ///
    /// - Parameter start: The slot of the first tag.
    /// - Returns: The slots of the walk, from the first tag to the first slot that repeats, with that slot at the two
    ///   ends of the cycle part. `nil` when the walk ends at a tag with no resolved `renamedTo` edge.
    fileprivate func renameCycle(fromTagAt start: Int) -> [Int]? {
        var walk: [Int] = []
        var visited: Set<Int> = []
        var current: Int? = start
        while let slot = current, visited.insert(slot).inserted {
            walk.append(slot)
            current = node(at: slot, as: TagNode.self)?.renamedTo?.resolvedSlot
        }
        return current.map { repeated in walk + [repeated] }
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Adds the tag mutations and their `input` types (plan.md §4.2). The trash and the restore mutations use the
    /// `input` types of ``NodeReferenceInput``, `TrashTagInput` and `RestoreTagInput` (EXTRAS-9 rule 7).
    ///
    /// - Returns: This builder, for method chaining.
    func addTagMutations() -> Self {
        add {
            Input(AddTagInput.self) {
                InputField("id", at: \.id).description(SchemaDescription.newTagID)
                InputField("name", at: \.name).description(SchemaDescription.newTagName)
                InputField("color", at: \.color).description(SchemaDescription.newTagColor)
                Self.makeNewBodyField()
                Self.makeTargetBoardField()
            }
            .description(SchemaDescription.addTagInput)
            Input(UpdateTagInput.self) {
                InputField("id", at: \.id).description(SchemaDescription.tagReference)
                InputField("name", at: \.name.value).description(SchemaDescription.changedTagName)
                Self.makeChangedColorField()
                Self.makeChangedBodyField()
                Self.makeTargetBoardField()
            }
            .description(SchemaDescription.updateTagInput)
            Self.makeNodeReferenceInput(of: TrashTagMutation.self)
            Self.makeNodeReferenceInput(of: RestoreTagMutation.self)
        }
        .addMutation {
            Self.mutationField(MutationName.addTag, at: KanbanResolver.addTag, description: SchemaDescription.addTag)
            Self.mutationField(
                MutationName.updateTag,
                at: KanbanResolver.updateTag,
                description: SchemaDescription.updateTag
            )
            Self.mutationField(
                MutationName.trashTag,
                at: KanbanResolver.trashTag,
                description: SchemaDescription.trashTag
            )
            Self.mutationField(
                MutationName.restoreTag,
                at: KanbanResolver.restoreTag,
                description: SchemaDescription.restoreTag
            )
        }
    }
}
