import FoundationModelsExtras
import GraphQL

/// A caller's document as the engine runs it: after the name rewrite with the rules of the endpoint (divergence.md
/// §49). The rewrite can write a JSON-array string out as a list, and it gives each name its canonical form, so the
/// ceilings of the values and of the wrong names read this document, not the text of the caller.
///
/// The document has no locations, so that `validate` reads the text for no error.
struct EngineDocument {
    /// The most errors of a document that does not validate that a response gives. Source: graphql-js, `validate`,
    /// `maxErrors` (100), as FoundationModelsExtras has it (`maximumReportedErrors`).
    private static let maximumReportedErrors = 100

    /// The selection sets that the name rewrite adds to a path: it puts a root query field that only `Board` has into
    /// one `board { … }` field.
    private static let rootContainerLevels = 1

    /// The result of the name rewrite.
    private let rewritten: RewrittenDocument

    /// The parsed document, with no locations.
    private let document: Document

    /// Rewrites a document as the engine does.
    ///
    /// - Parameters:
    ///   - query: The document, within each ceiling of its text and of its shape.
    ///   - variables: The values of the variables, within the ceiling of the value depth.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - schema: The schema that the engine runs.
    ///   - rules: The rules of the name rewrite of the endpoint.
    /// - Returns: `nil` when the document does not parse: then no field of it can run, and the engine gives the parse
    ///   error.
    /// - Throws: An error from the schema when a type gives no fields.
    init?(
        of query: String,
        variables: [String: Map],
        operationName: String?,
        schema: GraphQLSchema,
        rules: GraphQLNameRules
    ) throws {
        do {
            rewritten = try DocumentRewriter(for: schema, rules: rules).rewrittenDocument(
                from: query, variables: variables, operationName: operationName)
            document = try parse(source: rewritten.text, noLocation: true)
        } catch is GraphQLError {
            return nil
        }
    }

    /// Refuses a document past a ceiling that counts what the engine reads: the fields and values, the values of the
    /// variables times the places that read them, and the names that the schema does not have.
    ///
    /// - Parameters:
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - schema: The schema that the engine runs.
    /// - Throws: ``KanbanError/documentTooLarge(_:)``, ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is
    ///   cancelled, or an error from the schema when a type gives no fields.
    func requireWithinCeilings(operationName: String?, schema: GraphQLSchema) throws {
        let levels = DocumentCeiling.selectionDepth.limit + Self.rootContainerLevels
        _ = try DocumentShape(reading: document, levels: levels)
        let sizes = try VariableReadSizes.sizes(of: rewritten.variables)
        if !sizes.isEmpty {
            _ = try DocumentShape(reading: document, levels: levels, variableSizes: sizes)
        }
        try WrongNames.check(
            document, variables: rewritten.variables, operationName: operationName, schema: schema)
    }

    /// Gives the response of a document that does not validate with more errors than a response gives: the first
    /// errors, with no locations. The engine reads the whole text one time for the location of EACH error.
    ///
    /// - Parameter schema: The schema that the engine runs.
    /// - Returns: The response as JSON text, or `nil` when the engine can answer the document itself.
    /// - Throws: An error from the JSON encoder.
    func responseWithFirstErrors(schema: GraphQLSchema) throws -> String? {
        // The engine does not validate a document with a tie of names: it gives the ties.
        guard rewritten.ties.isEmpty else {
            return nil
        }
        let errors = validate(schema: schema, ast: document)
        guard errors.count > Self.maximumReportedErrors else {
            return nil
        }
        let result = GraphQLResult(errors: Array(errors.prefix(Self.maximumReportedErrors)))
        return try GraphQLResponse(
            result: rewritten.codedCallerResult(from: result),
            rewrites: rewritten.rewrites,
            warnings: rewritten.warnings
        ).json(formattedWith: .sortedKeys)
    }
}
