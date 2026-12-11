import GraphQL

/// The values that the engine and the decoder of a `Map` read for one read of each variable (divergence.md §49). The
/// engine reads the whole value of a variable again for each field that takes it, so ``DocumentShape`` multiplies these
/// sizes by the places that read them.
///
/// It moves to Extras' definition at the pin of gate-defaults-app (`GraphQLVariableCeiling`).
enum VariableReadSizes {
    /// The times that the decoder of a `Map` reads an object, so an object value counts this many times. Source:
    /// GraphQL 4.4.0, `Map/Map.swift`, `Map.init(from:)`.
    static let objectReads = 2

    /// Gives the size of each variable, and refuses variables that hold more values than a call can read.
    ///
    /// - Parameter variables: The values of the variables, within the ceiling of the value depth, as the engine runs
    ///   them: after the name rewrite, which writes a JSON-array string out as a list.
    /// - Returns: The size of each variable, by name.
    /// - Throws: ``KanbanError/documentTooLarge(_:)``.
    static func sizes(of variables: [String: Map]) throws -> [String: Int] {
        let sizes = variables.mapValues { value in size(of: value, after: 0) }
        guard sizes.values.reduce(0, +) <= DocumentCeiling.variableReads.limit else {
            throw KanbanError.documentTooLarge(.variableReads)
        }
        return sizes
    }

    /// Adds the size of a value to a count. The sum stops one past the ceiling, so that it never overflows.
    private static func size(of value: Map, after count: Int) -> Int {
        let own: Int
        switch value {
        case .array(let items):
            own = items.reduce(1) { total, item in size(of: item, after: total) }
        case .dictionary(let fields):
            own = fields.values.reduce(1) { total, field in size(of: field, after: total) } * objectReads
        case .undefined, .null, .bool, .number, .string:
            own = 1
        }
        return min(count + own, DocumentCeiling.variableReads.limit + 1)
    }
}
