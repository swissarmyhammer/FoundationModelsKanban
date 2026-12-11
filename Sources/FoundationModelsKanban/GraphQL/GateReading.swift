import Foundation
import FoundationModelsExtras
import GraphQL
import OrderedCollections

/// The test that the endpoint makes of a document before it runs it (divergence.md §49): `GraphQLGate` of a host must
/// read each field of the document, and give a check the arguments of the field as the engine runs them.
///
/// The gate fails open: for a document that it cannot read, it gives no denial. And the literal check of the engine
/// stops after some literals, so a later bad literal runs as `null`. Thus the endpoint refuses each such document.
/// It reads the whole document itself, and it does not depend on a check of the engine that can stop early.
///
/// A document that the engine refuses by itself (it does not parse, two names of it are one name, it does not
/// validate, or the call names no operation of it) runs no field, so this test gives it no fault.
struct GateReading {
    /// The schema that the engine runs.
    let engineSchema: GraphQLSchema

    /// The schema as the gate builds it, from the SDL of the endpoint.
    let gateSchema: GraphQLSchema

    /// The rules of the name rewrite of the endpoint.
    let rules: GraphQLNameRules

    /// Tells why the endpoint must not run a document.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller wrote it.
    ///   - variables: The values of the variables.
    ///   - operationName: The operation to run, or `nil` when the document has one operation.
    /// - Returns: One sentence or more that tell what is wrong and what the caller can do, or `nil` when the document
    ///   can run, or when the engine refuses it by itself.
    /// - Throws: An error from the schema when a type gives no fields.
    func fault(in query: String, variables: [String: Map], operationName: String?) throws -> String? {
        let rewritten: RewrittenDocument
        let document: Document
        do {
            rewritten = try DocumentRewriter(for: engineSchema, rules: rules).rewrittenDocument(
                from: query, variables: variables, operationName: operationName)
            document = try parse(source: rewritten.text)
        } catch is GraphQLError {
            return nil
        }
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let selected =
            operationName.map { name in operations.first { operation in operation.name?.value == name } }
            ?? (operations.count == 1 ? operations.first : nil)
        // The gate reads a document before the validation, and its walk has no end for some fragment cycles. So the
        // read of the gate below gets only a document that validates.
        guard let operation = selected, rewritten.ties.isEmpty,
            validate(schema: engineSchema, ast: document).isEmpty
        else {
            return nil
        }
        return validate(schema: engineSchema, ast: document, rules: [Self.wholeDocumentRule]).first?.message
            ?? variables.sorted { lhs, rhs in lhs.key < rhs.key }.lazy
                .compactMap { _, value in Self.numberFault(in: value) }
                .first
            ?? faultOfGateRead(of: query, variables: variables, operation: operation, named: operationName)
    }

    // MARK: - Names and literals of the document

    /// A rule of validation that reports each name and each literal of a document that the gate cannot read as the
    /// engine runs it. It never stops early, so it reads the whole document.
    ///
    /// - Parameter context: The context of the validation, which gives the type at each place of the document.
    /// - Returns: The visitor of the rule.
    @Sendable
    private static func wholeDocumentRule(context: ValidationContext) -> Visitor {
        Visitor(enter: { node, _, _, _, _ in
            if let fault = fault(of: node, in: context) {
                context.report(error: GraphQLError(message: fault))
            }
            return .continue
        })
    }

    /// Tells what is wrong with one node of a document: an argument or an `input` field that the schema does not have,
    /// or a bad literal.
    ///
    /// - Parameters:
    ///   - node: The node.
    ///   - context: The context of the validation at the node.
    /// - Returns: The fault, or `nil`.
    private static func fault(of node: any GraphQL.Node, in context: ValidationContext) -> String? {
        switch node {
        case let argument as Argument where context.argument == nil:
            "The schema has no argument \"\(argument.name.value)\" at this place. Remove it."
        case let field as ObjectField where context.inputType == nil:
            (getNamedType(type: context.parentInputType) as? GraphQLInputObjectType).map { type in
                "\(type.name) has no field \"\(field.name.value)\". Remove it."
            }
        // The walk of the types is already inside the list, so the type of the list is the parent type.
        case let list as ListValue:
            literalFault(of: list, at: context.parentInputType)
        case let value as any GraphQL.Value:
            literalFault(of: value, at: context.inputType)
        default:
            nil
        }
    }

    /// Tells what is wrong with a literal value at a place.
    ///
    /// A number must be one that the gate can hold, at each place. At a place of a known type, the literal must have
    /// that type. A list or an object is not a value of a scalar: the gate would give a check the list, and the scalar
    /// would run its text.
    ///
    /// - Parameters:
    ///   - value: The literal, or a variable.
    ///   - type: The type of the place, or `nil` when the schema gives the place no type.
    /// - Returns: The fault, or `nil`.
    private static func literalFault(of value: any GraphQL.Value, at type: (any GraphQLInputType)?) -> String? {
        if let fault = numberFault(of: value) {
            return fault
        }
        guard let type, !(value is Variable) else {
            return nil
        }
        let wrongType = "The value \(print(ast: value)) is not a value of the type \(type). Give a value of that type."
        if value is NullValue {
            return type is GraphQLNonNull ? wrongType : nil
        }
        let nullable: any GraphQLType = (type as? GraphQLNonNull)?.ofType ?? type
        if let list = nullable as? GraphQLList {
            // The walk reads each item of a list literal. One value at a list place is a list of that one value.
            return value is ListValue ? nil : literalFault(of: value, at: list.ofType as? any GraphQLInputType)
        }
        let named = getNamedType(type: nullable)
        if let inputObject = named as? GraphQLInputObjectType {
            guard let literal = value as? ObjectValue, let fields = try? inputObject.fields() else {
                return wrongType
            }
            let written = Set(literal.fields.map(\.name.value))
            let missing = fields.first { name, field in
                field.type is GraphQLNonNull && field.defaultValue == nil && !written.contains(name)
            }
            return missing.map { name, _ in "\(inputObject.name) needs the field \"\(name)\". Give it a value." }
        }
        guard !(value is ListValue), !(value is ObjectValue), let leaf = named as? any GraphQLLeafType,
            let parsed = try? leaf.parseLiteral(valueAST: value), parsed != .undefined
        else {
            return wrongType
        }
        return nil
    }

    // MARK: - Numbers

    /// Tells what is wrong with a number literal.
    ///
    /// - Parameter value: A literal.
    /// - Returns: The fault of an integer or a float that the gate cannot hold, or `nil`.
    private static func numberFault(of value: any GraphQL.Value) -> String? {
        switch value {
        case let integer as IntValue where !isExact(integer.value):
            unreadableNumber(integer.value)
        case let float as FloatValue where Double(float.value)?.isFinite != true:
            unreadableNumber(float.value)
        default:
            nil
        }
    }

    /// Tells what is wrong with the numbers of a value of a variable, at all depths.
    ///
    /// - Parameter value: The value.
    /// - Returns: The fault of the first number that the gate cannot hold, or `nil`.
    private static func numberFault(in value: Map) -> String? {
        switch value {
        case .number(let number):
            let text = number.stringValue
            // A number with no integer text is a float, but not when the caller made it as an integer.
            let isHeld = Int(text) == nil ? number.storageType != .int : isExact(text)
            return number.doubleValue.isFinite && isHeld ? nil : unreadableNumber(text)
        case .array(let items):
            return items.lazy.compactMap(numberFault(in:)).first
        case .dictionary(let fields):
            return fields.values.lazy.compactMap(numberFault(in:)).first
        case .undefined, .null, .bool, .string:
            return nil
        }
    }

    /// Tells if the gate can hold an integer: it reads the text as an `Int`, and gives a check the number as a
    /// `Double`.
    ///
    /// - Parameter text: The text of the integer.
    /// - Returns: `true` when the text fits in `Int` and a `Double` holds that value exactly.
    private static func isExact(_ text: String) -> Bool {
        Int(text).flatMap { integer in Double(exactly: integer) } != nil
    }

    /// Gives the fault of a number that the gate cannot hold.
    ///
    /// - Parameter text: The text of the number.
    /// - Returns: The fault.
    private static func unreadableNumber(_ text: String) -> String {
        "The rule checks cannot hold the number \(text) exactly. Give a smaller number, or give it as a string."
    }

    // MARK: - The read of the gate

    /// Reads a document as the gate does, and tells why the checks would not see what runs.
    ///
    /// The read must not fail. The gate does not read the default of a variable, so a variable with a default and no
    /// value must not give an argument that the gate reads. And the arguments of each field must have a JSON form,
    /// because the gate gives a check no arguments when they have none.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller wrote it.
    ///   - variables: The values of the variables.
    ///   - operation: The operation that runs.
    ///   - operationName: The name of the operation in the call, or `nil`.
    /// - Returns: The fault, or `nil`.
    private func faultOfGateRead(
        of query: String,
        variables: [String: Map],
        operation: OperationDefinition,
        named operationName: String?
    ) -> String? {
        let read = { (values: [String: Map]) in
            try GraphQLRootFields.select(
                query: query, variables: values, operationName: operationName, schema: gateSchema, rules: rules)
        }
        do {
            let fields = try read(variables)
            // A null in place of no value changes the read only when the gate reads the variable.
            let defaulted = try operation.variableDefinitions
                .filter { definition in definition.defaultValue != nil }
                .map(\.variable.name.value)
                .filter { name in (variables[name] ?? .undefined) == .undefined }
                .first { name in try read(variables.merging([name: .null]) { _, null in null }) != fields }
            if let defaulted {
                return "The rule checks do not read the default value of the variable $\(defaulted). Give its value "
                    + "in variables."
            }
            let arguments = fields.flatMap { field in [field.parameters()] + field.nestedFields.map(\.arguments) }
            return arguments.allSatisfy(Self.hasJSONForm)
                ? nil
                : "The rule checks cannot read the arguments of a field. Give each variable a value in variables."
        } catch {
            return "The rule checks cannot read the document: \(error)"
        }
    }

    /// Tells if the arguments of a field have a JSON form: a list with a variable that has no value has none.
    ///
    /// - Parameter arguments: The arguments, by name.
    /// - Returns: `true` when the JSON encoder can write them.
    private static func hasJSONForm(_ arguments: [String: Map]) -> Bool {
        let object = Map.dictionary(OrderedDictionary(uniqueKeysWithValues: arguments.map { ($0.key, $0.value) }))
        return (try? JSONEncoder().encode(object)) != nil
    }
}
