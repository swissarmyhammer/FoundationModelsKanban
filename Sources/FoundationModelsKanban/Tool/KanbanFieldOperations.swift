import FoundationModels
import FoundationModelsExtras

/// The operations of the tool `kanban` that the field marks of the endpoint name (divergence.md §45): each operation
/// of ``KanbanOperationTool``, and the declared GraphQL-only operation of each root field that has no tool operation.
///
/// A model does not see an operation of this list: each one has the exposure `.graphQL`. A declared operation is not
/// an operation of ``KanbanOperationTool``. It is only a declaration, so that the mark of its field has an op string
/// and the facts of the work of the field. A call runs the operations of ``KanbanOperationTool`` only.
struct KanbanFieldOperations: OperationDescribing {
    /// The arguments: one operation and its parameters.
    typealias Arguments = GeneratedContent

    /// The answer: JSON text.
    typealias Output = String

    /// One declared GraphQL-only operation: its verb, its noun, what it does, and its facts.
    struct Declaration {
        /// The verb, for example `move`.
        let verb: String

        /// The noun, for example `task`.
        let noun: String

        /// What the operation does.
        let description: String

        /// The facts of the work: `[.read]` for a read, `[.change]` for an edit that undoChange can reverse, and
        /// `.delete` for work that removes data for good.
        let facts: [OperationFact]

        /// The op string, for example `move task`.
        var opString: String {
            "\(verb) \(noun)"
        }

        /// The descriptor of the operation: GraphQL only, and read-only when its one fact is `read`.
        var descriptor: OperationDescriptor {
            OperationDescriptor(
                verb: verb, noun: noun, opString: opString, description: description, parameters: [],
                isReadOnly: facts == KanbanFieldOperations.read, facts: facts, exposure: .graphQL, statesExposure: true)
        }
    }

    /// The facts of a read.
    static let read: [OperationFact] = [.read]

    /// The facts of an edit: the board is local files, and undoChange reverses the edit.
    static let change: [OperationFact] = [.change]

    /// The facts of `empty trash`, from the catalog contract: it removes the items in the Trash for good.
    static let delete: [OperationFact] = [.delete]

    /// The facts of an edit that also removes data for good, so that undoChange cannot reverse it.
    static let changeAndDelete: [OperationFact] = [.change, .delete]

    /// The declared GraphQL-only operations, one for each root field that has no operation of
    /// ``KanbanOperationTool``. A declared extra field with a verb and a noun gets the operation `<verb> <noun>`; each
    /// other field names its operation in ``fieldOperations``.
    static let declarations: [Declaration] = [
        .init(verb: "show", noun: "board", description: "Reads a board.", facts: read),
        .init(verb: "list", noun: "boards", description: "Reads a page of the boards.", facts: read),
        .init(verb: "show", noun: "node", description: "Reads a node by its URI.", facts: read),
        .init(verb: "show", noun: "nodes", description: "Reads the nodes of a list of URIs.", facts: read),
        .init(verb: "check", noun: "links", description: "Reads the broken links of boards.", facts: read),
        .init(verb: "show", noun: "cursor", description: "Reads the cursor of the changes of a board.", facts: read),
        .init(verb: "show", noun: "viewer", description: "Reads the caller of the call.", facts: read),
        .init(verb: "watch", noun: "changes", description: "Sends each new change of a board.", facts: read),
        .init(verb: "init", noun: "board", description: "Makes the board.", facts: change),
        .init(verb: "update", noun: "board", description: "Changes the board.", facts: change),
        .init(verb: "add", noun: "column", description: "Makes a column.", facts: change),
        .init(verb: "update", noun: "column", description: "Changes a column.", facts: change),
        .init(verb: "trash", noun: "column", description: "Moves a column to the Trash.", facts: change),
        .init(verb: "restore", noun: "column", description: "Puts a column back from the Trash.", facts: change),
        .init(verb: "move", noun: "column", description: "Moves a column.", facts: change),
        .init(verb: "add", noun: "actor", description: "Makes an actor.", facts: change),
        .init(verb: "update", noun: "actor", description: "Changes an actor.", facts: change),
        .init(verb: "trash", noun: "actor", description: "Moves an actor to the Trash.", facts: change),
        .init(verb: "restore", noun: "actor", description: "Puts an actor back from the Trash.", facts: change),
        .init(verb: "move", noun: "task", description: "Moves a task, also to another board.", facts: change),
        .init(verb: "complete", noun: "task", description: "Moves a task to the terminal column.", facts: change),
        .init(verb: "assign", noun: "task", description: "Adds assignees to a task.", facts: change),
        .init(verb: "unassign", noun: "task", description: "Removes assignees from a task.", facts: change),
        .init(verb: "copy", noun: "task", description: "Copies a task, also to another board.", facts: change),
        .init(verb: "reject", noun: "task", description: "Sends a task back with a comment.", facts: change),
        .init(verb: "move", noun: "tasks", description: "Moves each task of a list.", facts: change),
        .init(verb: "trash", noun: "tasks", description: "Moves each task of a list to the Trash.", facts: change),
        .init(verb: "restore", noun: "tasks", description: "Puts each task of a list back.", facts: change),
        .init(verb: "empty", noun: "trash", description: "Removes the Trash for good.", facts: delete),
        .init(verb: "update", noun: "checklist item", description: "Changes one subtask.", facts: change),
        .init(verb: "add", noun: "checklist item", description: "Adds one subtask.", facts: change),
        .init(verb: "remove", noun: "checklist item", description: "Removes one subtask.", facts: change),
        .init(verb: "add", noun: "comment", description: "Adds a comment to a task.", facts: change),
        .init(verb: "update", noun: "comment", description: "Changes a comment.", facts: change),
        .init(verb: "trash", noun: "comment", description: "Moves a comment to the Trash.", facts: change),
        .init(verb: "restore", noun: "comment", description: "Puts a comment back from the Trash.", facts: change),
        .init(verb: "add", noun: "tag", description: "Makes a tag.", facts: change),
        .init(verb: "update", noun: "tag", description: "Changes or renames a tag.", facts: change),
        .init(verb: "trash", noun: "tag", description: "Moves a tag to the Trash.", facts: change),
        .init(verb: "restore", noun: "tag", description: "Puts a tag back from the Trash.", facts: change),
        .init(verb: "undo", noun: "change", description: "Reverses a transaction.", facts: change),
        .init(verb: "redo", noun: "change", description: "Reverses an undo.", facts: change),
        .init(verb: "repair", noun: "links", description: "Rewrites the broken links of boards.", facts: change),
        .init(
            verb: "collect", noun: "boards", description: "Combines boards and removes each source folder.",
            facts: changeAndDelete),
    ]

    /// The operation of the feed of the group, which sends each new change of a board.
    static let feedOperation = "watch changes"

    /// The operations of each field of the group whose operation is not the derived `<verb> <noun>`, by the name of
    /// the field in the group (`GraphQLCatalogGroup.derivedFieldMarks(tool:operations:)`): the fields that state no
    /// verb and no noun, and the standard `cursor`, which is not an operation of the catalog contract. The feed gets
    /// ``feedOperation`` (``operations(feeds:)``).
    static let fieldOperations: [String: [String]] = [
        "board": ["show board"],
        "boards": ["list boards"],
        "node": ["show node"],
        "nodes": ["show nodes"],
        "viewer": ["show viewer"],
        "cursor": ["show cursor"],
        "moveTasks": ["move tasks"],
        "trashTasks": ["trash tasks"],
        "restoreTasks": ["restore tasks"],
    ]

    /// Gives the operations of each field whose operation is not the derived one: ``fieldOperations``, and
    /// ``feedOperation`` for each feed.
    ///
    /// - Parameter feeds: The names of the feeds of the group, for example `kanbanChanged`.
    /// - Returns: The op strings, by the name of the field in the group.
    static func operations(feeds: some Sequence<String>) -> [String: [String]] {
        fieldOperations.merging(feeds.map { feed in (feed, [feedOperation]) }) { field, _ in field }
    }

    /// The tool `kanban`, which runs each call.
    let tool: KanbanOperationTool

    /// The name of the tool: `kanban`.
    var name: String { tool.name }

    /// The description of the tool.
    var description: String { tool.description }

    /// The parameters of the tool.
    var parameters: GenerationSchema { tool.parameters }

    /// The operations of ``KanbanOperationTool``, then the declared GraphQL-only operations: ``descriptors``.
    var operationDescriptors: [OperationDescriptor] {
        Self.descriptors
    }

    /// The operations of ``KanbanOperationTool``, then the declared GraphQL-only operations. They come from the
    /// operation types and the declarations, so they need no graph and no tool.
    static var descriptors: [OperationDescriptor] {
        KanbanOperationTool.descriptors + declarations.map(\.descriptor)
    }

    /// Answers a model call, as ``KanbanOperationTool/call(arguments:)`` does: the tool has no model operation.
    ///
    /// - Parameter arguments: The operation and its parameters.
    /// - Returns: The answer of the tool.
    /// - Throws: The error of ``KanbanOperationTool/call(arguments:)``.
    func call(arguments: GeneratedContent) async throws -> String {
        try await tool.call(arguments: arguments)
    }

    /// Runs one operation of ``KanbanOperationTool``, as ``KanbanOperationTool/perform(_:)`` does.
    ///
    /// - Parameter arguments: The payload.
    /// - Returns: The JSON answer.
    /// - Throws: The error of ``KanbanOperationTool/perform(_:)``, also for a declared operation, which the tool does
    ///   not have.
    func perform(_ arguments: GeneratedContent) async throws -> String {
        try await tool.perform(arguments)
    }
}
