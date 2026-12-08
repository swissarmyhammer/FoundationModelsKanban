import FoundationModels
import FoundationModelsExtras
import Operations

/// The model tool `kanban` that a host mounts (catalog contract, the noun `task`): the operations of the noun `task`,
/// and `run kanban` for a GraphQL document.
///
/// Each operation makes one GraphQL document and runs it on the same ``KanbanGraph``, so the tool and the endpoint
/// give the same answer and obey the same rules (catalog contract, rule 1). `run kanban` runs the document of the
/// caller, for the work that the catalog operations do not have, for example `moveTask` or `undoChange`.
///
/// Each operation states the exposure `.graphQL` (the board is GraphQL only), so the model view of the tool is empty
/// and a host gives a model no `kanban` tool. ``perform(_:)`` runs each operation of the full list, for the resolver
/// of a field of the group `kanban`.
///
/// ``KanbanTool`` stays the library type that takes one GraphQL document.
public struct KanbanOperationTool: GraphQLEndpointTool, OperationDescribing {
    /// The arguments: one operation and its parameters.
    public typealias Arguments = GeneratedContent

    /// The answer: JSON text.
    public typealias Output = String

    /// The name of the tool.
    public static let toolName = "kanban"

    /// The description of the tool for the model.
    static let toolDescription = """
        Read and change the tasks of the kanban board of this repo. list tasks, show task, and search tasks read; \
        add task, edit task, trash task, restore task, tag task, and untag task change one task. trash task moves a \
        task to the Trash, and list tasks with the filter is:trashed shows the Trash, newest first; search tasks never \
        gives a task in the Trash. The op run runs one GraphQL \
        document for all other work, for example moveTask, completeTask, a column, a comment, undoChange, or \
        emptyTrash, which removes the tasks and the comments in the Trash for good and cannot be undone.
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

    /// The operations of the tool.
    static let operations: [AnyOperation<KanbanToolContext>] = [
        AnyOperation(ListTasks.self), AnyOperation(ShowTask.self), AnyOperation(SearchTasks.self),
        AnyOperation(AddTask.self), AnyOperation(EditTask.self), AnyOperation(TrashTask.self),
        AnyOperation(RestoreTask.self), AnyOperation(TagTask.self), AnyOperation(UntagTask.self),
        AnyOperation(RunKanban.self),
    ]

    /// The resolver of the tool, with the noun table of the noun `task`.
    static let resolver = OperationResolver(nouns: [KanbanNoun.task])

    /// The name of the tool.
    public var name: String { operationTool.name }

    /// The description of the tool.
    public var description: String { operationTool.description }

    /// The parameters of the tool.
    public var parameters: GenerationSchema { operationTool.parameters }

    /// The operations of the tool, for a registry that mounts it under a noun.
    ///
    /// `run kanban` has the parameters of the shared GraphQL arguments (``GraphQLArguments/parameterDescriptors``), so
    /// that its `variables` is an object or a JSON text, as for ``KanbanTool``. A script can then send
    /// `variables: { … }` with no `JSON.stringify`. The parameter of the `@Operation` type is a text, because a
    /// `@Generable` value cannot be a free JSON object, and ``call(arguments:)`` changes an object to its text.
    public var operationDescriptors: [OperationDescriptor] {
        Self.descriptors
    }

    /// The operations of the tool, as ``operationDescriptors`` gives them. The descriptors come from the operation
    /// types, so they need no graph: the field marks of a graph come from them in the init of the graph
    /// (``KanbanGraph/derivedFieldMarks()``).
    static var descriptors: [OperationDescriptor] {
        OperationDescriptor.descriptors(of: operations, resolver: resolver).map { descriptor in
            guard descriptor.opString == RunKanban.opString else {
                return descriptor
            }
            return OperationDescriptor(
                verb: descriptor.verb,
                noun: descriptor.noun,
                opString: descriptor.opString,
                description: descriptor.description,
                parameters: GraphQLArguments.parameterDescriptors,
                isReadOnly: descriptor.isReadOnly,
                facts: descriptor.declaredFacts,
                exposure: descriptor.exposure,
                statesExposure: descriptor.statesExposure
            )
        }
    }

    /// Runs one operation.
    ///
    /// - Parameter arguments: The operation and its parameters.
    /// - Returns: The JSON answer.
    /// - Throws: A ``KanbanToolError`` with the code of the endpoint, for example `NOT_FOUND`, or the error of the
    ///   operation tool for a call that names no operation.
    public func call(arguments: GeneratedContent) async throws -> String {
        do {
            return try await operationTool.call(arguments: RunKanban.normalized(arguments))
        } catch OperationError.executionFailed(let cause as KanbanToolError) {
            throw cause
        }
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
            return try await operationTool.perform(RunKanban.normalized(arguments))
        } catch OperationError.executionFailed(let cause as KanbanToolError) {
            throw cause
        }
    }

    /// The `kanban` endpoint of the tool.
    public var graphQLEndpoints: [any GraphQLEndpoint] { [graph] }
}
