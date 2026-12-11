import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// One mutation of a task that leaves out an optional input of a custom scalar.
struct LeftOutInput: Sendable, CustomTestStringConvertible {
    /// The name of the case.
    let testDescription: String

    /// The document.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]
}

/// Tests that the group `kanban` gives a gate the schema that runs the documents (`GraphQLEndpoint.executableSchema`,
/// divergence.md §51, card ^7xcvjv4).
///
/// The SDL of the schema cannot say that an input has no default. So a gate that is made from the SDL alone refuses a
/// call that leaves out an optional input of a custom scalar. The inputs of that kind are `priority` of
/// `AddTaskInput` and of `UpdateTaskInput`.
@Suite("The group kanban gives a gate the schema that runs the documents", .watcherBudget)
struct GateExecutableSchemaTests {
    /// Each optional input field of a custom scalar of the schema.
    static let optionalCustomScalarInputs = ["AddTaskInput.priority", "UpdateTaskInput.priority"]

    /// The names of the scalars of the GraphQL specification.
    static let specScalarNames = Set(
        [GraphQLString, GraphQLInt, GraphQLFloat, GraphQLBoolean, GraphQLID].map(\.name))

    /// `addTask` and `updateTask` with `priority` left out, as a literal input and as a variable.
    static let calls = [
        LeftOutInput(testDescription: "addTask", document: "mutation { addTask(input: { title: \"t\" }) { id } }"),
        LeftOutInput(testDescription: "updateTask", document: "mutation { updateTask(input: { id: \"1\" }) { id } }"),
        LeftOutInput(
            testDescription: "addTask with a variable",
            document: "mutation($input: AddTaskInput!) { addTask(input: $input) { id } }",
            variables: ["input": .dictionary(["title": .string("t")])]),
        LeftOutInput(
            testDescription: "updateTask with a variable",
            document: "mutation($input: UpdateTaskInput!) { updateTask(input: $input) { id } }",
            variables: ["input": .dictionary(["id": .string("1")])]),
    ]

    @Test("The tests of a left-out input have each optional input of a custom scalar")
    func casesHaveEachOptionalCustomScalarInput() throws {
        let types = try PublicSchema().schema.schema.typeMap.values
        let inputs = try types.compactMap { type in type as? GraphQLInputObjectType }.flatMap { object in
            try object.fields().compactMap { name, field -> String? in
                guard !(field.type is GraphQLNonNull),
                    let scalar = getNamedType(type: field.type) as? GraphQLScalarType,
                    !Self.specScalarNames.contains(scalar.name)
                else {
                    return nil
                }
                return "\(object.name).\(name)"
            }
        }
        #expect(inputs.sorted() == Self.optionalCustomScalarInputs)
    }

    @Test("The gate of the group of a view lets a call with a left-out input run", arguments: calls)
    func liveGroupLetsCallRun(call: LeftOutInput) async throws {
        let directory = try TemporaryDirectory()
        let graph = try KanbanGraphTests.makeGraph(at: try KanbanGraphTests.makeEmptyRepo(in: directory))
        let denial = await Self.denial(of: call, on: graph.catalogGroup.endpoint(nil))
        await graph.close()
        #expect(denial == nil, "\(String(describing: denial))")
    }

    @Test("The gate of the schema-only group lets a call with a left-out input run", arguments: calls)
    func schemaOnlyGroupLetsCallRun(call: LeftOutInput) async throws {
        let denial = await Self.denial(of: call, on: try KanbanGraph.schemaOnlyGroup().endpoint(nil))
        #expect(denial == nil, "\(String(describing: denial))")
    }

    @Test("A gate that is made from the SDL of the group alone refuses a left-out input", arguments: calls)
    func gateFromSDLAloneRefuses(call: LeftOutInput) async throws {
        let group = try KanbanGraph.schemaOnlyGroup()
        let denial = await Self.denial(
            of: call, on: group.endpoint(nil), checkedAgainst: GraphQLGateSchema(schema: try buildSchema(source: group.sdl)))
        #expect(denial?.code == GraphQLFieldDenial.cannotCheckCode, "\(String(describing: denial))")
    }

    /// Runs the gate of a host on a call of a person.
    ///
    /// - Parameters:
    ///   - call: The call.
    ///   - endpoint: The endpoint of the group.
    ///   - schema: The schema of the gate, or `nil` for the schema that the gate takes from the endpoint, as
    ///     FoundationModelsACPAgent makes its gate.
    /// - Returns: The denial, or `nil` when the call can run.
    private static func denial(
        of call: LeftOutInput, on endpoint: any GraphQLEndpoint, checkedAgainst schema: GraphQLGateSchema? = nil
    ) async -> GraphQLFieldDenial? {
        await GraphQLGate.check(
            query: call.document, variables: call.variables, operationName: nil, endpoint: endpoint,
            schema: schema ?? GraphQLGateSchema(endpoint: endpoint), viewer: TestCaller.person, checks: [],
            isChildRun: false, refusesUnknownCaller: true, nameHints: endpoint.nameHints)
    }
}
