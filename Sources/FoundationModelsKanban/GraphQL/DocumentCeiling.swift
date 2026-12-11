import FoundationModelsExtras
import GraphQL

// The ceilings of a caller's document, its text scan (`DocumentTextScan`), and its depth walk (`DocumentShape`) are
// copies of `GraphQLDocumentCeiling`, `GraphQLDocumentText`, and `GraphQLDocumentShape` of FoundationModelsExtras, so
// that each GraphQL door of the family has one table. Each of them moves to Extras' definition at the pin of
// gate-defaults-app.

/// A ceiling of a caller's document (divergence.md §49). The endpoint refuses a document past one before the engine,
/// the name rewrite, or a walk of the endpoint reads it deeper than the ceiling.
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

    /// The largest value of the ceiling that a document can have.
    var limit: Int {
        switch self {
        case .bytes: Self.maximumBytes
        case .tokens: Self.maximumTokens
        case .selectionDepth: Self.maximumSelectionDepth
        case .valueDepth: Self.maximumValueDepth
        case .fields: Self.maximumFields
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
        }
    }

    /// Reads a caller's document, and refuses one that is past a ceiling.
    ///
    /// The checks go from the cheapest one to the next one that it protects: the text scan does not call itself, so no
    /// text can end the process in it; then the parser calls itself no deeper than the text nests; then the depth walk
    /// reads each fragment one time.
    ///
    /// - Parameters:
    ///   - query: The document, as the caller wrote it.
    ///   - variables: The values of the variables.
    ///   - schema: The schema of the document.
    /// - Returns: The parsed document, or `nil` when it does not parse: then no field of it can run, and the engine
    ///   gives the parse error.
    /// - Throws: ``KanbanError/documentTooLarge(_:)`` or ``KanbanError/fragmentCycle(name:)``, or an error from the
    ///   schema when a type gives no fields.
    static func admittedDocument(
        from query: String,
        variables: [String: Map],
        schema: GraphQLSchema
    ) throws -> Document? {
        try DocumentTextScan.check(query)
        guard variables.values.allSatisfy({ value in nests(value, atMost: valueDepth.limit) }) else {
            throw KanbanError.documentTooLarge(.valueDepth)
        }
        let document: Document
        do {
            // The standard rules keep each selection and each response key of the caller. Their rewrite also repairs
            // the text the same way as the rewrite of the engine does before the parse.
            let written = try DocumentRewriter(for: schema, rules: .standard).rewrittenDocument(from: query)
            document = try parse(source: written.text)
        } catch is GraphQLError {
            return nil
        }
        _ = try DocumentShape(reading: document)
        return document
    }

    /// Tells if a value of a variable nests at most some levels of lists and objects. It calls itself no deeper than
    /// that.
    ///
    /// - Parameters:
    ///   - value: The value.
    ///   - levels: The levels.
    /// - Returns: `true` when the value is within the levels.
    private static func nests(_ value: Map, atMost levels: Int) -> Bool {
        let held: [Map]
        switch value {
        case .array(let items): held = items
        case .dictionary(let fields): held = Array(fields.values)
        case .undefined, .null, .bool, .number, .string: return true
        }
        return levels > 0 && held.allSatisfy { item in nests(item, atMost: levels - 1) }
    }
}
