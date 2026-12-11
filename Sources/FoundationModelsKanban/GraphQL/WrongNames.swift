import GraphQL

/// The names of a call that the schema does not have (divergence.md §49). For each one, the engine and the name rewrite
/// compare it with the real names to suggest one, and the answer holds an error for it. So the endpoint bounds their
/// number and their bytes before `validate`.
///
/// This schema takes no enum input, so no text of a call is a wrong value of an enum.
///
/// It moves to Extras' definition at the pin of gate-defaults-app (`GraphQLLiteralCeiling` and
/// `GraphQLVariableCeiling`).
enum WrongNames {
    /// Refuses a call with more names, or longer names, that the schema does not have than a ceiling takes.
    ///
    /// - Parameters:
    ///   - document: The document as the engine runs it, within each ceiling of its shape, and with definitions that
    ///     ``DocumentDefinitions`` accepts.
    ///   - variables: The values of the variables, as the engine runs them.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - schema: The schema that the engine runs.
    /// - Throws: ``KanbanError/documentTooLarge(_:)``, ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is
    ///   cancelled, or an error from the schema when a type gives no fields. Each variable definition, each value of a
    ///   variable, and each node of the walk of the rule is a cancellation point.
    static func check(
        _ document: Document,
        variables: [String: Map],
        operationName: String?,
        schema: GraphQLSchema
    ) throws {
        // The rule of this type is the only rule, so each error holds one wrong name.
        var names = validate(schema: schema, ast: document, rules: [rule]).map(\.message)
        try CallCancellation.checkPoint()
        let operation = try GateReading.operation(of: document, named: operationName)
        for definition in operation?.variableDefinitions ?? [] {
            try CallCancellation.checkPoint()
            if let value = variables[definition.variable.name.value],
                let type = namedType(of: definition.type, in: schema)
            {
                names += try unknownKeys(in: value, of: type)
            }
        }
        guard names.count <= DocumentCeiling.wrongNames.limit else {
            throw KanbanError.documentTooLarge(.wrongNames)
        }
        guard names.reduce(0, { total, name in total + name.utf8.count }) <= DocumentCeiling.wrongNameBytes.limit
        else {
            throw KanbanError.documentTooLarge(.wrongNameBytes)
        }
    }

    /// A rule of validation that reports each name of a document that the schema does not have, with the name as the
    /// message. It makes no suggestion.
    ///
    /// - Parameter context: The context of the validation, which gives the type at each place of the document.
    /// - Returns: The visitor of the rule.
    @Sendable
    private static func rule(context: ValidationContext) -> Visitor {
        Visitor(enter: { node, _, _, _, _ in
            // A cancel ends the walk of this one rule. The check after `validate` then throws.
            if CallCancellation.walkIsCancelled() {
                return .break
            }
            if let name = wrongName(of: node, in: context) {
                context.report(error: GraphQLError(message: name))
            }
            return .continue
        })
    }

    /// Gives the name that a node writes and the schema does not have.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - context: The context of the validation at the node.
    /// - Returns: The name, or `nil` for a node with a real name or no name.
    private static func wrongName(of node: any GraphQL.Node, in context: ValidationContext) -> String? {
        switch node {
        case let field as GraphQL.Field:
            context.parentType != nil && context.fieldDef == nil ? field.name.value : nil
        case let argument as Argument:
            context.argument == nil && (context.directive != nil || context.fieldDef != nil)
                ? argument.name.value : nil
        case let directive as Directive:
            context.directive == nil ? directive.name.value : nil
        case let named as NamedType:
            context.schema.getType(name: named.name.value) == nil ? named.name.value : nil
        case let field as ObjectField:
            context.inputType == nil && getNamedType(type: context.parentInputType) is GraphQLInputObjectType
                ? field.name.value : nil
        default:
            nil
        }
    }

    /// Gives the named type of the schema in a type of a variable definition, for example `AddTaskInput` for
    /// `[AddTaskInput!]!`, or `nil` when the schema does not have it.
    private static func namedType(of type: any GraphQL.`Type`, in schema: GraphQLSchema) -> (any GraphQLNamedType)? {
        switch type {
        case let named as NamedType:
            schema.getType(name: named.name.value)
        case let list as ListType:
            namedType(of: list.type, in: schema)
        case let nonNull as NonNullType:
            namedType(of: nonNull.type, in: schema)
        default:
            nil
        }
    }

    /// Gives each key of each `input` object in a value that its type does not have. The value is within the ceiling of
    /// the value depth, which bounds how deep the function calls itself.
    ///
    /// - Parameters:
    ///   - value: The value of a variable, or a value in it.
    ///   - type: The named type of the value.
    /// - Returns: The keys.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled, or an error from the schema
    ///   when an `input` type gives no fields. Each value is a cancellation point.
    private static func unknownKeys(in value: Map, of type: any GraphQLNamedType) throws -> [String] {
        try CallCancellation.checkPoint()
        switch value {
        case .array(let items):
            var unknown: [String] = []
            for item in items {
                unknown += try unknownKeys(in: item, of: type)
            }
            return unknown
        case .dictionary(let given):
            guard let input = type as? GraphQLInputObjectType else {
                return []
            }
            let fields = try input.fields()
            var unknown: [String] = []
            for (key, item) in given {
                guard let field = fields[key], let named = getNamedType(type: field.type) else {
                    unknown.append(key)
                    continue
                }
                unknown += try unknownKeys(in: item, of: named)
            }
            return unknown
        case .undefined, .null, .bool, .number, .string:
            return []
        }
    }
}
