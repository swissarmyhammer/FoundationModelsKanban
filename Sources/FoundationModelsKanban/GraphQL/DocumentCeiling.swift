import FoundationModelsExtras
import GraphQL

// The ceilings of a caller's document, its text scan (`DocumentTextScan`), its shape walk (`DocumentShape`), its
// definitions (`DocumentDefinitions`), its variables (`VariableReadSizes`), and its wrong names (`WrongNames`) are
// copies of a part of `GraphQLDocumentCeiling`, `GraphQLDocumentText`, `GraphQLDocumentShape`,
// `GraphQLCallerDocument`, `GraphQLVariableCeiling`, and `GraphQLLiteralCeiling` of FoundationModelsExtras, so that
// each GraphQL door of the family has one table. Each of them moves to Extras' definition at the pin of
// gate-defaults-app.

/// A ceiling of a caller's document (divergence.md §49). The endpoint refuses a document past one before the engine
/// reads it.
///
/// Each number has a source: the table of FoundationModelsExtras (`GraphQLDocumentCeiling`).
enum DocumentCeiling: Sendable, CaseIterable {
    /// The bytes of the text.
    case bytes

    /// The tokens of the text. A comment is a token, and so is each line of a block string.
    case tokens

    /// The selection sets that the document nests one in the other, with each fragment where the document spreads it.
    case selectionDepth

    /// The lists and objects that a value of the document or of a variable nests one in the other. The brackets of a
    /// list type count too.
    case valueDepth

    /// The fields and values of the document with each fragment spread written out, added over its operations.
    case fields

    /// The lists of the introspection (`fields`, `interfaces`, `possibleTypes`, `inputFields`) that one path of the
    /// document nests below `__schema` or `__type`.
    case introspectionLists

    /// The values of the variables, and the values of each variable times the fields that read it. An object counts
    /// twice.
    case variableReads

    /// The names of the document and of the variables that the schema does not have.
    case wrongNames

    /// The bytes of those names, added.
    case wrongNameBytes

    /// The bytes of one KiB. Source: IEC 80000-13, the binary prefix "kibi" (2 to the power 10).
    private static let bytesPerKibibyte = 1024

    /// 1 MiB. Source: graphql-java, `ParserOptions.MAX_QUERY_CHARACTERS` (1 MB).
    private static let maximumBytes = bytesPerKibibyte * bytesPerKibibyte

    /// Source: graphql-java, `ParserOptions.MAX_QUERY_TOKENS` (15,000).
    private static let maximumTokens = 15_000

    /// Source: measured by FoundationModelsExtras and Multitool on GraphQL 4.4.0 in a debug build (2026-12-10).
    /// `validate` ends the process at 50 selection sets on a thread of Swift concurrency, so 30 leaves a margin of
    /// 39 % of the stack. The deepest document that the family sends, the introspection query of graphql-js, has 18.
    private static let maximumSelectionDepth = 30

    /// Source: the limit of FoundationModelsExtras, Multitool, and ACPAgent. In the same measurement, a debug build
    /// ends the process at 117 object values one in the other. The time of the printer of the engine doubles with
    /// each level.
    private static let maximumValueDepth = 10

    /// Source: graphql-java, `ExecutableNormalizedOperationFactory.DEFAULT_MAX_FIELDS_COUNT` (100,000). This bounds
    /// the fields that the engine runs for one list item.
    private static let maximumFields = 100_000

    /// Source: graphql-js, `MaxIntrospectionDepthRule`, which refuses the third list (`MAX_LISTS_DEPTH = 3`). Each
    /// level multiplies the answer by the size of the schema.
    private static let maximumIntrospectionLists = 2

    /// Source: FoundationModelsExtras, `maximumVariableReads`: the number of ``maximumBytes``, so at most one read for
    /// each byte of the largest document.
    private static let maximumVariableReads = maximumBytes

    /// Source: graphql-js, `validate`, `maxErrors` (100). The engine compares each wrong name with the real names.
    private static let maximumWrongNames = 100

    /// 1 KiB. Source: FoundationModelsExtras, `maximumWrongNameBytes`, measured: the time of a suggestion grows with
    /// the length of the name, and no name of a schema of the family has more than 100 bytes.
    private static let maximumWrongNameBytes = bytesPerKibibyte

    /// The largest value of the ceiling that a document can have.
    var limit: Int {
        switch self {
        case .bytes: Self.maximumBytes
        case .tokens: Self.maximumTokens
        case .selectionDepth: Self.maximumSelectionDepth
        case .valueDepth: Self.maximumValueDepth
        case .fields: Self.maximumFields
        case .introspectionLists: Self.maximumIntrospectionLists
        case .variableReads: Self.maximumVariableReads
        case .wrongNames: Self.maximumWrongNames
        case .wrongNameBytes: Self.maximumWrongNameBytes
        }
    }

    /// What is past the ceiling, and what the caller can do.
    var reason: String {
        switch self {
        case .bytes:
            "The document has more than \(limit) bytes. Send a smaller document, and give large values as variables."
        case .tokens:
            "The document has more than \(limit) tokens (a comment counts). Send fewer fields in one call, and give "
                + "large values as variables."
        case .selectionDepth:
            "The document nests more than \(limit) selection sets (a fragment spread counts as one). Select less "
                + "deep, and read the next level with another call."
        case .valueDepth:
            "A value of the document or of a variable nests more than \(limit) lists and objects. Send a flatter value."
        case .fields:
            "With each fragment spread written out, the document has more than \(limit) fields and values. Spread "
                + "each fragment fewer times, or send more than one call."
        case .introspectionLists:
            "The document nests more than \(limit) of the lists fields, interfaces, possibleTypes, and inputFields. "
                + "Read one type with __type(name:) in each call."
        case .variableReads:
            "The variables hold more than \(limit) values, or many fields read a large one. Send smaller or flatter "
                + "values, or fewer fields in each call."
        case .wrongNames:
            "The call has more than \(limit) names that the schema does not have. Read the schema, and send only its "
                + "names."
        case .wrongNameBytes:
            "The names of the call that the schema does not have are longer than \(limit) bytes together. Read the "
                + "schema, and send only its names."
        }
    }

    /// Reads a caller's document, and refuses one that is past a ceiling.
    ///
    /// The checks go from the cheapest one to the next one that it protects: the text scan does not call itself, so no
    /// text can end the process in it; then the parser calls itself no deeper than the text nests; then the kinds and
    /// names of the definitions (``DocumentDefinitions``); then the shape walk, which reads each fragment one time.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller wrote it.
    ///   - variables: The values of the variables.
    ///   - schema: The schema of the document.
    /// - Returns: The parsed document, or `nil` when it does not parse: then no field of it can run, and the engine
    ///   gives the parse error.
    /// - Throws: A ``KanbanError`` of a refusal, also ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is
    ///   cancelled, or an error from the schema when a type gives no fields.
    static func admittedDocument(
        from query: String,
        variables: [String: Map],
        schema: GraphQLSchema
    ) throws -> Document? {
        try DocumentTextScan.check(query)
        for value in variables.values {
            guard try nests(value, atMost: valueDepth.limit) else {
                throw KanbanError.documentTooLarge(.valueDepth)
            }
        }
        guard let document = try writtenDocument(of: query, schema: schema) else {
            return nil
        }
        try DocumentDefinitions.check(document)
        _ = try DocumentShape(reading: document)
        return document
    }

    /// Parses a caller's document as it is written.
    ///
    /// A text with a raw line break in a quoted string does not parse as it is. For such a text, the name rewrite with
    /// the standard rules repairs it first, as the rewrite of the engine does; the standard rules keep each selection
    /// and each response key of the caller. A text that parses gets no rewrite here, so the shape walk reads it before
    /// any rewrite does.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller wrote it, within each ceiling of its text.
    ///   - schema: The schema of the document.
    /// - Returns: The parsed document, or `nil` when it does not parse.
    /// - Throws: An error from the schema when a type gives no fields.
    private static func writtenDocument(of query: String, schema: GraphQLSchema) throws -> Document? {
        do {
            return try parse(source: query, noLocation: true)
        } catch is GraphQLError {
            // The repair of the rewrite can make the text one that parses.
        }
        do {
            let repaired = try DocumentRewriter(for: schema, rules: .standard).rewrittenDocument(from: query)
            return try parse(source: repaired.text, noLocation: true)
        } catch is GraphQLError {
            return nil
        }
    }

    /// Tells if a value of a variable nests at most some levels of lists and objects. It calls itself no deeper than
    /// that. Each value is a cancellation point.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - levels: The levels.
    /// - Returns: `true` when the value is within the levels.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled.
    private static func nests(_ value: Map, atMost levels: Int) throws -> Bool {
        try CallCancellation.checkPoint()
        let held: [Map]
        switch value {
        case .array(let items): held = items
        case .dictionary(let fields): held = Array(fields.values)
        case .undefined, .null, .bool, .number, .string: return true
        }
        guard levels > 0 else {
            return false
        }
        for item in held {
            guard try nests(item, atMost: levels - 1) else {
                return false
            }
        }
        return true
    }
}
