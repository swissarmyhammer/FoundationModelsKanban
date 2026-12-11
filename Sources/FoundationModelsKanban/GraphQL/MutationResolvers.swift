import FoundationModelsExtras
import Graphiti
import GraphQL
import OrderedCollections
import ULID

// MARK: - Names

/// The names of the public mutations (plan.md §4.2). Each name is also the operation name in the `ops` of the events
/// of the mutation. The names of the other mutations are in the file of their node type, for example
/// `CommentMutations.swift`.
enum MutationName {
    /// The mutation that makes the board, or changes the given fields of a board that exists.
    static let initBoard = "initBoard"

    /// The mutation that changes the name, the model, and the body of the board.
    static let updateBoard = "updateBoard"
}

// MARK: - Update input

/// One field of the `input` object of a mutation that changes a node (plan.md §6, "Missing and `null` input").
///
/// A field that the input does not have does not change. A field with the value `null` is cleared. A field with a
/// value gets the value. A `Decodable` type that holds this type reads the three forms with
/// ``Swift/KeyedDecodingContainer/decode(_:forKey:)``. A required text field does not clear on `null`: its mutation
/// writes ``ignoringNull`` (``IgnoredNull``).
enum FieldUpdate<Value> {
    /// The input does not have the field, so the field does not change.
    case unchanged

    /// The input gives `null`, so the field is cleared.
    case cleared

    /// The input gives a new value.
    case changed(Value)

    /// The new value, or `nil` when the input does not give a value. The schema reads the type of this property, so
    /// that the GraphQL `input` field gets the nullable type of the value.
    var value: Value? {
        switch self {
        case .unchanged, .cleared: nil
        case .changed(let value): value
        }
    }

    /// Changes the new value, and keeps a missing or a cleared field as it is.
    ///
    /// - Parameter transform: Gives the changed value from the new value.
    /// - Returns: The field with the changed value.
    func map<Changed>(_ transform: (Value) throws -> Changed) rethrows -> FieldUpdate<Changed> {
        switch self {
        case .unchanged: .unchanged
        case .cleared: .cleared
        case .changed(let value): .changed(try transform(value))
        }
    }

    /// Gives the value after the update for a field whose clear gives an empty value, for example a body or a list.
    ///
    /// - Parameter empty: The value of a cleared field, for example `""` or `[]`.
    /// - Returns: The new value, `empty` for a cleared field, or `nil` when the field does not change.
    func value(clearingTo empty: Value) -> Value? {
        switch self {
        case .unchanged: nil
        case .cleared: empty
        case .changed(let value): value
        }
    }
}

extension FieldUpdate: Sendable where Value: Sendable {}

extension FieldUpdate: Decodable where Value: Decodable {
    /// Reads a field that the input has: `null` clears the field, and a value changes it.
    ///
    /// - Parameter decoder: The decoder that holds the value of the field.
    /// - Throws: A `DecodingError` when the value is not `null` and not a `Value`.
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self = container.decodeNil() ? .cleared : .changed(try container.decode(Value.self))
    }
}

extension KeyedDecodingContainer {
    /// Reads one field of an update input. A missing key gives ``FieldUpdate/unchanged``. The synthesized
    /// `Decodable` conformance of an input type calls this method for each ``FieldUpdate`` property, because a key
    /// that the input does not have is not an error.
    ///
    /// - Parameters:
    ///   - type: The type of the field.
    ///   - key: The key of the field.
    /// - Returns: The field.
    /// - Throws: A `DecodingError` when the value is not `null` and not a `Value`.
    // The synthesized `Decodable` code of each update input calls this method; periphery does not see that call.
    // periphery:ignore
    func decode<Value: Decodable>(_ type: FieldUpdate<Value>.Type, forKey key: Key) throws -> FieldUpdate<Value> {
        guard contains(key) else {
            return .unchanged
        }
        return try type.init(from: superDecoder(forKey: key))
    }
}

extension FieldUpdate where Value == String {
    /// The new Markdown body of a node: the full text, `""` for a cleared body, or `nil` when the body does not
    /// change (plan.md §5.5: `body: null` writes a diff to the empty text).
    var newBody: String? {
        value(clearingTo: "")
    }
}

// MARK: - Shared input fields

/// An `input` object with a `board` field that names the board to change: the input of `addColumn`, `addActor`,
/// `addTask`, `addTag`, `updateTag`, `addChecklistItem`, `updateChecklistItem`, `removeChecklistItem`, `initBoard`,
/// and `updateBoard`. ``SchemaBuilder/makeTargetBoardField()`` gives
/// the schema of the field.
protocol TargetBoardInput: Decodable, Sendable {
    /// The board to change: a board key, a repo directory name, or a path, or `nil` for the current board (plan.md
    /// §6.6).
    var board: String? { get }
}

/// An `input` object with the `body` field of a node that the mutation makes. ``SchemaBuilder/makeNewBodyField()``
/// gives the schema of the field.
protocol NewNodeBodyInput: Decodable, Sendable {
    /// The Markdown body of the new node: the full text, or `nil` for no body.
    var body: String? { get }
}

/// An `input` object with the `body` field of a node that the mutation changes.
/// ``SchemaBuilder/makeChangedBodyField()`` gives the schema of the field.
protocol ChangedBodyInput: Decodable, Sendable {
    /// The new Markdown body: the full text. `null` clears the body.
    var body: FieldUpdate<String> { get }
}

/// An `input` object with the `name` field of a column or an actor that the mutation changes.
/// ``SchemaBuilder/makeChangedNameField()`` gives the schema of the field.
protocol ChangedNameInput: Decodable, Sendable {
    /// The new name. `null` gives no change and a warning (``IgnoredNull``).
    var name: FieldUpdate<String> { get }
}

/// An `input` object with the `color` field of an actor or a tag that the mutation changes.
/// ``SchemaBuilder/makeChangedColorField()`` gives the schema of the field.
protocol ChangedColorInput: Decodable, Sendable {
    /// The new color. `null` clears the stored color: an actor then has no color, and a tag shows the auto color of
    /// its slug.
    var color: FieldUpdate<String> { get }
}

// MARK: - Arguments

/// The `input` object of `initBoard` or `updateBoard` (plan.md §4.2). A name, a model, or a body that is not set does
/// not change, and `null` clears it. No `board`, or `null`, gives the current board. Each mutation has its own `input`
/// type, `InitBoardInput` or `UpdateBoardInput` (``SharedInputMutation``), that
/// ``SchemaBuilder/makeBoardInput(of:)`` gives.
private struct BoardInput<Mutation: SharedInputMutation>: TargetBoardInput, ChangedBodyInput {
    /// The GraphQL name of this `input` type: the `input` type name of its mutation (EXTRAS-9 rule 7).
    static var inputTypeName: String { Mutation.inputTypeName }

    /// The new name of the board.
    let name: FieldUpdate<String>

    /// The new model of the board, for example the chat model `haiku` (divergence.md Q19).
    let model: FieldUpdate<String>

    /// The new Markdown body of the board: the full text. The mutation writes the diff from the current body
    /// (plan.md §5.5).
    let body: FieldUpdate<String>

    /// The board to change: a board key, a repo directory name, or a path, or `nil` for the current board (plan.md
    /// §6.6). A related repo with no board gets its board.
    let board: String?
}

/// The `initBoard` mutation, for its `input` type `InitBoardInput`.
private enum InitBoardMutation: SharedInputMutation {
    /// The name of the mutation.
    static let name = MutationName.initBoard
}

/// The `updateBoard` mutation, for its `input` type `UpdateBoardInput`.
private enum UpdateBoardMutation: SharedInputMutation {
    /// The name of the mutation.
    static let name = MutationName.updateBoard
}

// MARK: - Board of a field

/// The board that one mutation field writes to, as the input names it (plan.md §4.2, §6.6).
enum MutationBoard: Sendable {
    /// The board that the `board` field of the input names, or the current board when the input has no `board`
    /// field: the board of a mutation that makes a node.
    case named(String?)

    /// The board of an existing node: the board of the key of a full URI. A short form names a node of the board
    /// that the `board` field names, or of the current board when the input has no `board` field.
    case holding(NodeID, orNamed: String? = nil)

    /// The board ref of the board, or `nil` for the current board.
    var reference: String? {
        switch self {
        case .named(let reference):
            reference
        case .holding(let id, let reference):
            (try? NodeURI(parsing: id.text.trimmingCharacters(in: .whitespacesAndNewlines)))?.boardKey ?? reference
        }
    }
}

// MARK: - Default columns

/// A column that a new board gets (plan.md §6, "Default columns"). `undo` keeps the default columns of an auto-init,
/// the same as the board and the session actor (plan.md §6.5).
struct DefaultColumn: Sendable {
    /// The columns of a new board, in board order. The `order` of each column is its index in this list.
    static let all = [
        DefaultColumn(slug: "todo", name: "To Do"),
        DefaultColumn(slug: "doing", name: "Doing"),
        DefaultColumn(slug: "review", name: "Review"),
        DefaultColumn(slug: "done", name: "Done"),
    ]

    /// The slug of the column, for example `todo`.
    let slug: String

    /// The name of the column, for example `To Do`.
    let name: String
}

// MARK: - Resolvers

extension KanbanResolver {
    /// Resolves `Mutation.initBoard`: makes the board, or changes the given fields of a board that exists.
    ///
    /// The auto-init of ``BoardStore/runMutation(named:on:at:_:)`` makes a new board. On a board that exists, the
    /// mutation writes only the given fields that differ, and adds no column (plan.md §4.2).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The changes to the board. ``BoardInput`` has no required field, so `input: {}` changes no
    ///     field (plan.md §4.2): it makes a new board, and changes nothing on a board that exists.
    /// - Returns: The board after the change. The GraphQL field is nullable, so that an error gives `null` for this
    ///   field only, and the other fields of the call keep their data.
    /// - Throws: An ``EventError`` when a patch breaks a rule of the log.
    fileprivate func initBoard(
        context: KanbanContext,
        arguments: InputArguments<BoardInput<InitBoardMutation>>
    ) async throws -> BoardObject? {
        try await changeBoard(context: context, arguments: arguments)
    }

    /// Resolves `Mutation.updateBoard`: changes the name, the model, and the body of the board.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The changes to the board.
    /// - Returns: The board after the change. The GraphQL field is nullable, so that an error gives `null` for this
    ///   field only, and the other fields of the call keep their data.
    /// - Throws: An ``EventError`` when a patch breaks a rule of the log.
    fileprivate func updateBoard(
        context: KanbanContext,
        arguments: InputArguments<BoardInput<UpdateBoardMutation>>
    ) async throws -> BoardObject? {
        try await changeBoard(context: context, arguments: arguments)
    }

    /// Changes the board with the input of a board mutation. The mutation of the `input` type is the public mutation
    /// of the call.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The changes to the board.
    /// - Returns: The board after the change, or `nil` in a run that the engine runs again after it loads the board.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the `board`
    ///   field. An ``EventError`` when a patch breaks a rule of the log.
    private func changeBoard<Mutation: SharedInputMutation>(
        context: KanbanContext,
        arguments: InputArguments<BoardInput<Mutation>>
    ) async throws -> BoardObject? {
        let view = try await context.store.changeBoard(with: arguments.input, at: context.clock())
        return try view.map(BoardObject.init(in:))
    }
}

// MARK: - Store

extension BoardStore {
    /// Runs one public mutation field on the working copy of the board that the field names: the current board or
    /// a related board (plan.md §6.6). The field obeys the rules of each public mutation in that board
    /// (``WorkingCopy/applyMutationRules(actingAs:inBoard:at:_:)``), and its refs resolve in that board.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field.
    ///   - board: The board of the field.
    ///   - time: The time of the change.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules. It gets the working copy of
    ///     the board, and a resolver of the forgiving refs of the working graph of the board.
    /// - Returns: The value of the body and the read view of the board after the field, or `nil` when the engine did
    ///   not load the board yet. The store then records the request, and the call runs again after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref. The
    ///   error of the body, or an ``EventError`` when a patch breaks a rule of the log. Then the field keeps none of
    ///   its patches.
    func runMutation<Value: Sendable>(
        named operation: String,
        on board: MutationBoard,
        at time: DateTime,
        _ body: (inout WorkingCopy, RefResolver) throws -> Value
    ) throws -> (value: Value, view: BoardView)? {
        guard let target = try target(of: board) else {
            return nil
        }
        let actor = sessionActor
        return try runField(as: operation, in: target) { work, key in
            try work.applyMutationRules(actingAs: actor, inBoard: key, at: time) { work in
                try body(&work, RefResolver(graph: work.graph, boardKey: key))
            }
        }
    }

    /// Changes a board with one patch: `set` or `unset` of the name and of the model, and an `edit` diff of the body
    /// (plan.md §4.2, §5.5). The patch keeps only the parts that change the board, so a field that changes nothing
    /// writes nothing.
    ///
    /// - Parameters:
    ///   - input: The changes and the board. A name, a model, or a body that is not set does not change, and `null`
    ///     clears it. No `board` gives the current board. The mutation of the `input` type is the public mutation of
    ///     the field.
    ///   - time: The time of the change.
    /// - Returns: The read view of the board after the change, or `nil` when the engine did not load the board yet.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the `board`
    ///   field. An ``EventError`` when a patch breaks a rule of the log.
    fileprivate func changeBoard<Mutation: SharedInputMutation>(
        with input: BoardInput<Mutation>,
        at time: DateTime
    ) throws -> BoardView? {
        let changed = try runMutation(named: Mutation.name, on: .named(input.board), at: time) { work, _ in
            let patch = try PatchInput(
                changing: .board,
                updating: [
                    PropertyName.name: input.name.map(PatchValue.string),
                    PropertyName.model: input.model.map(PatchValue.string),
                ],
                body: input.body,
                from: work.graph.body(of: .board)
            )
            try work.apply(patch, at: time)
        }
        return changed?.view
    }
}

// MARK: - Rules

extension WorkingCopy {
    /// Runs the body of one public mutation field with the rules that each public mutation obeys in its board
    /// (plan.md §6, §6.6):
    ///
    /// - Auto-init: when the log has no board, the field writes the default columns before the body, and the board
    ///   `set name` with the name of the repo directory after the body, when the body set no name. Thus a field that
    ///   sets the name writes one board patch.
    /// - Board names: when the field kept a patch, the field also writes one board patch when the board has no board
    ///   ID or when the git key of the board changed (``recordBoardNames(currentKey:at:)``, divergence.md M9). Thus a
    ///   new board gets its ID event, and a board with no ID gets one on its next write. A load never writes.
    /// - Session actor: when the field kept a patch and the board has no node of the session actor, the field also
    ///   writes an actor `set name` patch. A field that keeps no patch writes no actor patch.
    ///
    /// - Parameters:
    ///   - actor: The session actor.
    ///   - key: The current key of the board: its git key.
    ///   - time: The time of the change.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules.
    /// - Returns: The value of the body.
    /// - Throws: The error of the body, or an ``EventError`` when a patch breaks a rule of the log.
    mutating func applyMutationRules<Value>(
        actingAs actor: SessionActor,
        inBoard key: String,
        at time: DateTime,
        _ body: (inout WorkingCopy) throws -> Value
    ) throws -> Value {
        let keptCount = kept.count
        let isNewBoard = !hasEvents(of: .board)
        let directoryName = graph.boardNode?.name
        if isNewBoard {
            try addDefaultColumns(at: time)
        }
        let value = try body(&self)
        if isNewBoard, let directoryName {
            try nameNewBoard(directoryName, at: time)
        }
        if kept.count > keptCount {
            try recordBoardNames(currentKey: key, at: time)
            try addActor(actor, at: time)
        }
        return value
    }
}

// MARK: - Patches

extension WorkingCopy {
    /// Writes the default columns of a new board (plan.md §6). A column that the log already has does not change.
    ///
    /// - Parameter time: The time of the change.
    /// - Throws: An ``EventError`` when a patch breaks a rule of the log.
    fileprivate mutating func addDefaultColumns(at time: DateTime) throws(EventError) {
        for (order, column) in DefaultColumn.all.enumerated() where !hasEvents(of: .column(slug: column.slug)) {
            let patch = try PatchInput(
                node: .column(slug: column.slug),
                set: [
                    PropertyName.name: .json(.string(column.name)),
                    PropertyName.order: .json(.number(Number(order))),
                ]
            )
            try apply(patch, at: time)
        }
    }

    /// Writes the default name of a new board (plan.md §6, "Auto-init"). A name that a kept patch already wrote does
    /// not change.
    ///
    /// - Parameters:
    ///   - name: The default name: the name of the repo directory.
    ///   - time: The time of the change.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    fileprivate mutating func nameNewBoard(_ name: String, at time: DateTime) throws(EventError) {
        let hasStoredName = hasEvents(of: .board) && graph.boardNode?.name.isEmpty == false
        guard !hasStoredName else {
            return
        }
        try apply(PatchInput(node: .board, set: [PropertyName.name: .json(.string(name))]), at: time)
    }

    /// Makes sure that the write actor exists in the board (plan.md §6, "Session actor", divergence.md §26).
    ///
    /// When the graph has no node of the actor, the call writes an actor `set` patch with the name, and for a person
    /// also with the ids (``ActorNode/aliases``). For a person whose node exists, the patch sets only the name and the
    /// ids that changed, and the call writes no patch when nothing changed. The node of the session actor of a view
    /// does not change, so that a name that `updateActor` wrote stays.
    ///
    /// - Parameters:
    ///   - actor: The write actor of the call.
    ///   - time: The time of the change.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    fileprivate mutating func addActor(_ actor: SessionActor, at time: DateTime) throws(EventError) {
        let node = graph.actor(for: actor.ref)
        guard node == nil || actor.isPerson else {
            return
        }
        var values: [String: PatchValue] = [:]
        if node?.name != actor.name {
            values[PropertyName.name] = .json(.string(actor.name))
        }
        let aliases = actor.aliases(merging: node)
        if actor.isPerson, node?.aliases != aliases {
            values[PropertyName.aliases] = .json(.array(aliases.map(Map.string)))
        }
        guard !values.isEmpty else {
            return
        }
        try apply(PatchInput(node: actor.ref, set: values), at: time)
    }

    /// Records the names of the board in one board patch (divergence.md M9). The patch adds a new board ID when the
    /// board has none. When the git key that the last write recorded is not the current key (a new remote, or a
    /// `git init` above the folder), the patch adds that old key as an old name. The patch sets the current key as
    /// the recorded git key. A board that has an ID and the current key gets no patch.
    ///
    /// A board outside git has its board ID as its key (``BoardKey/init(boardID:)``). The patch then adds that key as
    /// a board ID when the log does not have it, so that each stored ref with the key names the board. It records no
    /// git key.
    ///
    /// The keys that the board had in this process before its current key (``formerKeys``) are names too: a former
    /// board ID is a board ID, and a former git key is an old name. Thus a `git init` in the folder of a board outside
    /// git keeps the board ID that the board had as its key, also when no write recorded it before the `git init`.
    /// The log already has each name that the patch adds again, so such a name writes nothing.
    ///
    /// - Parameters:
    ///   - key: The current key of the board: its git key, or its board ID outside git.
    ///   - time: The time of the change.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    fileprivate mutating func recordBoardNames(currentKey key: String, at time: DateTime) throws(EventError) {
        let board = graph.boardNode
        let keyID = ULID(boardKeyText: key)
        let pastKeys = OrderedSet(([board?.gitKey].compactMap(\.self) + formerKeys).filter { past in past != key })
        let pastIDs = pastKeys.compactMap(ULID.init(boardKeyText:))
        let oldKeys = pastKeys.filter { past in ULID(boardKeyText: past) == nil }.map(StoredRef.board(named:))
        let patch = try PatchInput(
            node: .board,
            set: keyID == nil ? [PropertyName.gitKey: .json(.string(key))] : [:],
            add: [
                PropertyName.boardIDs: newBoardIDs(of: board, keys: [keyID].compactMap(\.self) + pastIDs),
                PropertyName.oldNames: oldKeys,
            ]
            .filter { _, refs in !refs.isEmpty }
        )
        try apply(patch, at: time)
    }

    /// Gives the board IDs that the next write of a board adds (divergence.md M9).
    ///
    /// - Parameters:
    ///   - board: The board node, or `nil` when the board has no board node yet.
    ///   - keyIDs: The keys of the board that are board IDs: its current key outside git, and each former key that
    ///     was a board ID.
    /// - Returns: Each key that the log does not have; else a new ID when the board has no ID and no such key.
    private mutating func newBoardIDs(of board: BoardNode?, keys keyIDs: [ULID]) -> [StoredRef] {
        let ids = board?.ids ?? []
        guard ids.isEmpty, keyIDs.isEmpty else {
            return keyIDs.filter { id in !ids.contains(id) }.map { id in StoredRef.board(named: id.ulidString) }
        }
        return [StoredRef.board(named: mintULID().ulidString)]
    }
}

extension PatchInput {
    /// Makes the patch of a mutation that makes one node: a `set` of the given values, and an `edit` diff from the
    /// current body when the input has a body (plan.md §4.2, §5.5). The working copy keeps only the parts that change
    /// the node, so an equal value or an equal body writes nothing.
    ///
    /// - Parameters:
    ///   - node: The local ref of the node.
    ///   - values: The properties to write.
    ///   - newBody: The new body: the full text, or `nil` for no change of the body.
    ///   - body: The current body of the node.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    init(
        changing node: LocalRef,
        setting values: [String: PatchValue],
        body newBody: String?,
        from body: String
    ) throws(EventError) {
        try self.init(
            changing: node,
            updating: values.mapValues(FieldUpdate.changed),
            body: newBody.map(FieldUpdate.changed) ?? .unchanged,
            from: body
        )
    }

    /// Makes the patch of a mutation that changes one node: a `set` of each new value, an `unset` of each cleared
    /// property, the `add` and `remove` parts of the set-valued properties, and an `edit` diff from the current body
    /// when the input changes the body (plan.md §4.2, §5.5, §6). A cleared body gets the diff to the empty text. The
    /// working copy keeps only the parts that change the node, so an equal value or an equal body writes nothing.
    ///
    /// - Parameters:
    ///   - node: The local ref of the node.
    ///   - values: The update of each property. A property that does not change can be left out.
    ///   - add: The refs to add to set-valued properties.
    ///   - remove: The refs to remove from set-valued properties.
    ///   - newBody: The update of the body.
    ///   - body: The current body of the node.
    /// - Throws: An ``EventError`` when the patch breaks a rule of the log.
    init(
        changing node: LocalRef,
        updating values: [String: FieldUpdate<PatchValue>],
        adding add: [String: [StoredRef]] = [:],
        removing remove: [String: [StoredRef]] = [:],
        body newBody: FieldUpdate<String>,
        from body: String
    ) throws(EventError) {
        try self.init(
            node: node,
            set: values.compactMapValues(\.value),
            unset: values.filter { _, update in update.isCleared }.keys.sorted(),
            add: add,
            remove: remove,
            edit: newBody.newBody.map { newBody in PatchEdit(body: UnifiedDiff(from: body, to: newBody).text) }
        )
    }
}

extension FieldUpdate {
    /// The case of an update without its new value. Each case test compares this value, so that one `switch` reads
    /// the case for all the tests.
    private enum Kind {
        /// The case ``FieldUpdate/unchanged``.
        case unchanged

        /// The case ``FieldUpdate/cleared``.
        case cleared

        /// The case ``FieldUpdate/changed(_:)``.
        case changed
    }

    /// The case of this update without its new value.
    private var kind: Kind {
        switch self {
        case .unchanged: .unchanged
        case .cleared: .cleared
        case .changed: .changed
        }
    }

    /// `true` when the input gives `null`, so that the field is cleared.
    var isCleared: Bool { kind == .cleared }

    /// `true` when the input does not have the field, so that the field does not change.
    var isUnchanged: Bool { kind == .unchanged }
}

extension Graph {
    /// Gives the node of a ref, live or tombstoned.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The node, or `nil` when no slot of the graph holds the node.
    func node(for ref: LocalRef) -> Node? {
        slot(for: ref).flatMap(node(at:))
    }

    /// Tells if the graph has the node of a ref, live or tombstoned.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: `true` when a slot of the graph holds the node.
    func hasNode(_ ref: LocalRef) -> Bool {
        node(for: ref) != nil
    }

    /// Gives the body of the node of a ref.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The Markdown body, or `""` when the graph does not have the node.
    func body(of ref: LocalRef) -> String {
        node(for: ref)?.state.fields.body ?? ""
    }
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Gives a public mutation field with the form `verbNoun(input: VerbNounInput!)`: its one argument `input` is
    /// required (plan.md §4.2, EXTRAS-9 rule 7). The field and the argument have a description, because the agent
    /// learns the schema with introspection (EXTRAS-9 rule 11).
    ///
    /// The field is a mutation field of a document that a cancel can stop (``cancellableMutation(_:)``).
    ///
    /// - Parameters:
    ///   - name: The name of the mutation, from ``MutationName``.
    ///   - resolver: The resolver of the mutation.
    ///   - description: The description of the mutation.
    /// - Returns: The field.
    static func mutationField<Input: Decodable & Sendable, Value: Sendable>(
        _ name: String,
        at resolver: @escaping AsyncResolve<KanbanResolver, KanbanContext, InputArguments<Input>, Value>,
        description: String
    ) -> FieldComponent<KanbanResolver, KanbanContext> {
        Field(name, at: cancellableMutation(resolver)) {
            Argument("input", at: \InputArguments<Input>.input).description(SchemaDescription.mutationInput)
        }
        .description(description)
    }

    /// Makes the resolver of a mutation field stop at a cancel of its call (divergence.md §58): the start of the field
    /// is a cancellation point, and a field that comes to its end counts as a field that ran
    /// (``CallCancellation/mutationFieldsRan``). A field that a cancel stops, at its start or in a loop, keeps none
    /// of its patches and does not count.
    ///
    /// - Parameter resolver: The resolver of the mutation.
    /// - Returns: The resolver with the cancellation point and the count.
    private static func cancellableMutation<Arguments: Decodable & Sendable, Value: Sendable>(
        _ resolver: @escaping AsyncResolve<KanbanResolver, KanbanContext, Arguments, Value>
    ) -> AsyncResolve<KanbanResolver, KanbanContext, Arguments, Value> {
        let cancellable = cancellableField(resolver)
        return { root in
            { context, arguments in
                do {
                    let value = try await cancellable(root)(context, arguments)
                    CallCancellation.current?.recordMutationField()
                    return value
                } catch let error as KanbanError where error.isCancel {
                    throw error
                } catch {
                    CallCancellation.current?.recordMutationField()
                    throw error
                }
            }
        }
    }

    /// Makes the start of the resolver of a field a cancellation point (``CallCancellation/checkPoint()``). The error
    /// of a cancel of the work of the resolver (``CallCancellation/isCancel(_:)``), for example of the embedder of a
    /// search, gives `CANCELLED` too.
    ///
    /// - Parameter resolver: The resolver of the field.
    /// - Returns: The resolver with the cancellation point.
    static func cancellableField<Object, Arguments: Decodable & Sendable, Value: Sendable>(
        _ resolver: @escaping AsyncResolve<Object, KanbanContext, Arguments, Value>
    ) -> AsyncResolve<Object, KanbanContext, Arguments, Value> {
        { object in
            let resolve = resolver(object)
            return { context, arguments in
                try CallCancellation.checkPoint()
                do {
                    return try await resolve(context, arguments)
                } catch where CallCancellation.isCancel(error) {
                    throw CallCancellation.cancelError
                }
            }
        }
    }

    /// Gives the `board` input field of an `input` type that names the board to change, so that the field has one
    /// definition.
    ///
    /// - Returns: The field `board`, with the description of a board to change.
    static func makeTargetBoardField<Holder: TargetBoardInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("board", at: \Holder.board).description(SchemaDescription.boardToChange)
    }

    /// Gives the `body` input field of an `input` type that makes a node, so that the field has one definition.
    ///
    /// - Returns: The field `body`, with the description of the body of a new node.
    static func makeNewBodyField<Holder: NewNodeBodyInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("body", at: \Holder.body).description(SchemaDescription.newNodeBody)
    }

    /// Gives the `body` input field of an `input` type that changes a node, so that the field has one definition.
    ///
    /// - Returns: The field `body`, with the description of a changed body.
    static func makeChangedBodyField<Holder: ChangedBodyInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("body", at: \Holder.body.value).description(SchemaDescription.changedBody)
    }

    /// Gives the `name` input field of an `input` type that changes a column or an actor, so that the field has one
    /// definition.
    ///
    /// - Returns: The field `name`, with the description of a changed name.
    static func makeChangedNameField<Holder: ChangedNameInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("name", at: \Holder.name.value).description(SchemaDescription.changedName)
    }

    /// Gives the `color` input field of an `input` type that changes an actor or a tag, so that the field has one
    /// definition.
    ///
    /// - Returns: The field `color`, with the description of a changed color.
    static func makeChangedColorField<Holder: ChangedColorInput>() -> InputFieldComponent<Holder, KanbanContext> {
        InputField("color", at: \Holder.color.value).description(SchemaDescription.changedColor)
    }

    /// Gives the `input` type of a board mutation (``BoardInput``), with the name of the mutation (EXTRAS-9 rule 7),
    /// so that the fields have one definition.
    ///
    /// - Parameter mutation: The mutation of the `input` type: `initBoard` or `updateBoard`.
    /// - Returns: The `input` type `<Mutation>Input`, with its fields `name`, `model`, `body`, and `board`.
    fileprivate static func makeBoardInput<Mutation: SharedInputMutation>(
        of mutation: Mutation.Type
    ) -> Input<KanbanResolver, KanbanContext, BoardInput<Mutation>> {
        Input(BoardInput<Mutation>.self, as: BoardInput<Mutation>.inputTypeName) {
            InputField("name", at: \.name.value).description(SchemaDescription.boardName)
            InputField("model", at: \.model.value).description(SchemaDescription.boardModel)
            Self.makeChangedBodyField()
            Self.makeTargetBoardField()
        }
        .description(SchemaDescription.boardInput(of: mutation.name))
    }

    /// Adds the board mutations, `initBoard` and `updateBoard`, and their `input` types.
    ///
    /// - Returns: This builder, for method chaining.
    func addBoardMutations() -> Self {
        add {
            Self.makeBoardInput(of: InitBoardMutation.self)
            Self.makeBoardInput(of: UpdateBoardMutation.self)
        }
        .addMutation {
            Self.mutationField(
                MutationName.initBoard,
                at: KanbanResolver.initBoard,
                description: SchemaDescription.initBoard
            )
            Self.mutationField(
                MutationName.updateBoard,
                at: KanbanResolver.updateBoard,
                description: SchemaDescription.updateBoard
            )
        }
    }
}
