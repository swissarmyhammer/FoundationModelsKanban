import Foundation
import GraphQL

/// The facts of the arguments that `GraphQLGate` reads: the arguments of each field of one operation, at all depths,
/// also in a fragment.
///
/// The gate reads the arguments of a field again at each place where the document spreads its fragment, which takes
/// an exponential time for fragments that spread each other many times, and it calls itself one time for each level.
/// The facts do not change with the place, so this walk reads each field of the document one time, and keeps the
/// selection sets to read in a list. Its time grows with the length of the document and the size of the variables.
///
/// The gate reads no introspection field, and no argument of a directive.
struct GateFieldReads {
    /// The start of the name of an introspection field, for example `__typename`.
    private static let introspectionPrefix = "__"

    /// The values of the variables.
    private let values: [String: Map]

    /// The variables whose value has no JSON form.
    private let valuesWithNoJSONForm: Set<String>

    /// The number of fields that the walk read.
    private(set) var fieldCount = 0

    /// The variables that an argument of a field reads, at all depths of the argument.
    private(set) var variables: Set<String> = []

    /// `true` when the JSON encoder can write the arguments of each field. The gate gives a check no arguments when
    /// it cannot: for a list with a variable that has no value.
    private(set) var argumentsHaveJSONForm = true

    /// Reads the fields of an operation.
    ///
    /// - Parameters:
    ///   - operation: The operation.
    ///   - document: The document of the operation, for its fragment definitions.
    ///   - values: The values of the variables.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled. Each variable, definition,
    ///   selection, argument, and value is a cancellation point.
    init(of operation: OperationDefinition, in document: Document, values: [String: Map]) throws {
        self.values = values
        var unencodable: Set<String> = []
        for (name, value) in values {
            try CallCancellation.checkPoint()
            if !value.isUndefined && (try? JSONEncoder().encode(value)) == nil {
                unencodable.insert(name)
            }
        }
        valuesWithNoJSONForm = unencodable
        var fragments: [String: FragmentDefinition] = [:]
        for definition in document.definitions {
            try CallCancellation.checkPoint()
            if let fragment = definition as? FragmentDefinition, fragments[fragment.name.value] == nil {
                fragments[fragment.name.value] = fragment
            }
        }
        var unread = [operation.selectionSet]
        var spreadNames: Set<String> = []
        while let selectionSet = unread.popLast() {
            for selection in selectionSet.selections {
                try CallCancellation.checkPoint()
                switch selection {
                case let field as GraphQL.Field where !field.name.value.hasPrefix(Self.introspectionPrefix):
                    try read(field)
                    if let below = field.selectionSet {
                        unread.append(below)
                    }
                case let inline as InlineFragment:
                    unread.append(inline.selectionSet)
                case let spread as FragmentSpread:
                    if spreadNames.insert(spread.name.value).inserted, let fragment = fragments[spread.name.value] {
                        unread.append(fragment.selectionSet)
                    }
                default:
                    continue
                }
            }
        }
    }

    /// Reads the arguments of one field.
    private mutating func read(_ field: GraphQL.Field) throws {
        fieldCount += 1
        for argument in field.arguments {
            try read(argument.value)
        }
    }

    /// Reads a value of an argument: a variable, each item of a list, and each field of an `input` object. The text
    /// scan of the document bounds the depth of a value.
    private mutating func read(_ value: any GraphQL.Value) throws {
        try CallCancellation.checkPoint()
        switch value {
        case let variable as Variable:
            let name = variable.name.value
            variables.insert(name)
            if valuesWithNoJSONForm.contains(name) {
                argumentsHaveJSONForm = false
            }
        case let list as ListValue:
            for item in list.values {
                if let variable = item as? Variable, values[variable.name.value]?.isUndefined ?? true {
                    argumentsHaveJSONForm = false
                }
                try read(item)
            }
        case let object as ObjectValue:
            for field in object.fields {
                try read(field.value)
            }
        default:
            return
        }
    }
}
