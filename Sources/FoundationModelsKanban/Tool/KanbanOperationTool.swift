import FoundationModels
import FoundationModelsExtras
import Operations

/// The tool `kanban` that a host mounts (catalog contract, the noun `task`): the endpoint `kanban`, the group `kanban`
/// of the one GraphQL endpoint of the host, and the operations of the noun `task`.
///
/// The board is GraphQL only. Each operation states the exposure `.graphQL`, so the model view of the tool is empty
/// (`operationTool.hasModelOperations` is `false`). The one mount of a host gives a model no `kanban` tool, and takes
/// only the group and the endpoint of the tool. A model reads and changes the board with the `graphql` tool of the
/// host, in the group `kanban`.
///
/// Each operation makes one GraphQL document and runs it on the same ``KanbanGraph``, so the operation and the endpoint
/// give the same answer and obey the same rules (catalog contract, rule 1). ``perform(_:)`` runs each operation of the
/// full list, as the resolver of a field of the group does. The operation marks of the root fields of the endpoint
/// name these operations (``KanbanGraph/fieldMarks``).
public struct KanbanOperationTool: GraphQLEndpointTool, OperationDescribing {
    /// The arguments: one operation and its parameters.
    public typealias Arguments = GeneratedContent

    /// The answer: JSON text.
    public typealias Output = String

    /// The name of the tool.
    public static let toolName = "kanban"

    /// The description of the tool. A host gives a model no `kanban` tool, so the description tells where the board
    /// is.
    static let toolDescription = """
        The tasks of the kanban board of this repo. The board is GraphQL only: use the graphql tool, group kanban.
        """

    /// The operation tool that resolves and runs each call.
    public let operationTool: OperationTool<KanbanToolContext>

    /// The `kanban` endpoint that each operation runs on.
    public let graph: KanbanGraph

    /// Makes the tool over the engine of a board.
    ///
    /// - Parameter graph: The engine. The host gives the same engine to its other clients.
    /// - Throws: The error of the schema of the operations.
    public init(graph: KanbanGraph) throws {
        self.graph = graph
        operationTool = try OperationTool(
            name: Self.toolName,
            description: Self.toolDescription,
            context: KanbanToolContext(graph: graph),
            operations: Self.operations,
            resolver: Self.resolver,
            // The group of the board is `kanban`, the name of the endpoint, not `tasks`, the plural of the noun. The
            // corrective of a model call names it.
            graphQLGroup: graph.name
        )
    }

    /// The operations of the tool: the operations of the noun `task`, each with the exposure `.graphQL`.
    static let operations: [AnyOperation<KanbanToolContext>] = [
        AnyOperation(ListTasks.self), AnyOperation(ShowTask.self), AnyOperation(SearchTasks.self),
        AnyOperation(AddTask.self), AnyOperation(EditTask.self), AnyOperation(TrashTask.self),
        AnyOperation(RestoreTask.self), AnyOperation(TagTask.self), AnyOperation(UntagTask.self),
    ]

    /// The resolver of the tool, with the noun table of the noun `task`.
    static let resolver = OperationResolver(nouns: [KanbanNoun.task])

    /// The name of the tool.
    public var name: String { operationTool.name }

    /// The description of the tool.
    public var description: String { operationTool.description }

    /// The parameters of the tool: an empty object, because the tool has no model operation.
    public var parameters: GenerationSchema { operationTool.parameters }

    /// The operations of the tool, for a registry that mounts it under a noun.
    public var operationDescriptors: [OperationDescriptor] {
        Self.descriptors
    }

    /// The operations of the tool, as ``operationDescriptors`` gives them. The descriptors come from the operation
    /// types, so they need no graph: the field marks of a graph come from them in the init of the graph
    /// (``KanbanGraph/derivedFieldMarks()``).
    static var descriptors: [OperationDescriptor] {
        OperationDescriptor.descriptors(of: operations, resolver: resolver)
    }

    /// Answers a model call. The tool has no model operation, so the answer is the corrective of the operation tool,
    /// which names the group `kanban` and the `graphql` tool.
    ///
    /// - Parameter arguments: The operation and its parameters.
    /// - Returns: The answer of the operation tool.
    /// - Throws: The error of the operation tool for a call that names no operation.
    public func call(arguments: GeneratedContent) async throws -> String {
        try await operationTool.call(arguments: arguments)
    }

    /// Runs the operation of one `op` payload of the full list of operations (``operationDescriptors``), also an
    /// operation with the exposure `.graphQL`, which ``call(arguments:)`` does not run.
    ///
    /// - Parameter arguments: The payload.
    /// - Returns: The JSON answer.
    /// - Throws: A ``KanbanToolError`` with the code of the endpoint, or the error of the operation tool for a payload
    ///   that names no operation.
    public func perform(_ arguments: GeneratedContent) async throws -> String {
        do {
            return try await operationTool.perform(arguments)
        } catch OperationError.executionFailed(let cause as KanbanToolError) {
            throw cause
        }
    }

    /// The `kanban` endpoint of the tool.
    public var graphQLEndpoints: [any GraphQLEndpoint] { [graph] }
}
