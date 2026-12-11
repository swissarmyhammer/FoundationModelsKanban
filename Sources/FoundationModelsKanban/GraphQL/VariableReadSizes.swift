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
    /// - Throws: ``KanbanError/documentTooLarge(_:)``, or ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is
    ///   cancelled. Each value is a cancellation point.
    static func sizes(of variables: [String: Map]) throws -> [String: Int] {
        var sizes: [String: Int] = [:]
        for (name, value) in variables {
            sizes[name] = try size(of: value, after: 0)
        }
        guard sizes.values.reduce(0, +) <= DocumentCeiling.variableReads.limit else {
            throw KanbanError.documentTooLarge(.variableReads)
        }
        return sizes
    }

    /// Adds the size of a value to a count. The sum stops one past the ceiling, so that it never overflows. Each value
    /// is a cancellation point.
    ///
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled.
    private static func size(of value: Map, after count: Int) throws -> Int {
        try CallCancellation.checkPoint()
        let own: Int
        switch value {
        case .array(let items):
            var total = 1
            for item in items {
                total = try size(of: item, after: total)
            }
            own = total
        case .dictionary(let fields):
            var total = 1
            for field in fields.values {
                total = try size(of: field, after: total)
            }
            own = total * objectReads
        case .undefined, .null, .bool, .number, .string:
            own = 1
        }
        return min(count + own, DocumentCeiling.variableReads.limit + 1)
    }
}
