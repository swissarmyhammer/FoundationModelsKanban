import GraphQL

/// The shape of a parsed document with each fragment spread written out: how deep its selection sets nest, how many
/// fields and values it has, and how many lists of the introspection it nests. The init refuses a document past a
/// ``DocumentCeiling``, and a document with a cycle of fragments.
///
/// The walk reads each fragment one time and keeps its measure, so its time grows with the length of the document,
/// also for fragments that spread each other many times. It stops at the depth ceiling, so it calls itself no deeper
/// than that.
///
/// It moves to Extras' definition at the pin of gate-defaults-app (`GraphQLDocumentShape`).
struct DocumentShape {
    /// What a selection set holds, with each fragment spread written out.
    private struct Measure {
        /// The selection sets one in the other: 1 for the set itself.
        var depth = 0

        /// The fields and values.
        var size = 0

        /// The most lists of the introspection on one path.
        var lists = 0
    }

    /// The fields of the introspection that start it.
    private static let introspectionRoots: Set<String> = ["__schema", "__type"]

    /// The fields of the introspection that give a list of types or of fields. Source: graphql-js,
    /// `MaxIntrospectionDepthRule`.
    private static let introspectionListFields: Set<String> = [
        "fields", "interfaces", "possibleTypes", "inputFields",
    ]

    /// The fragments of the document, by name. A document that is not valid can have two with one name.
    private let fragments: [String: [FragmentDefinition]]

    /// The most selection sets that the document can nest.
    private let levels: Int

    /// The size of a read of each variable. A variable with no size counts as one value.
    private let variableSizes: [String: Int]

    /// The ceiling of the size: ``DocumentCeiling/fields``, or ``DocumentCeiling/variableReads`` when the walk counts
    /// the variables.
    private let sizeCeiling: DocumentCeiling

    /// The most that the size can be.
    private let sizeLimit: Int

    /// The measure of each fragment that the walk read.
    private var measures: [String: Measure] = [:]

    /// The fragments that the walk is in.
    private var openFragments: Set<String> = []

    /// The number of selections that the walk read: each selection of the document one time.
    private(set) var selectionsRead = 0

    /// Reads the shape of a document.
    ///
    /// - Parameters:
    ///   - document: The parsed document.
    ///   - levels: The most selection sets that the document can nest.
    ///   - variableSizes: The size of a read of each variable (``VariableReadSizes``). With sizes, the walk adds the
    ///     size of a variable at each place that reads it.
    /// - Throws: ``KanbanError/documentTooLarge(_:)`` for a document that nests too deep, nests too many lists of the
    ///   introspection, or has too many fields or reads too many values with each spread written out, or
    ///   ``KanbanError/fragmentCycle(name:)``, or ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is
    ///   cancelled. Each fragment, operation, selection, argument, directive, and value is a cancellation point.
    init(
        reading document: Document,
        levels: Int = DocumentCeiling.selectionDepth.limit,
        variableSizes: [String: Int] = [:]
    ) throws {
        self.levels = levels
        self.variableSizes = variableSizes
        sizeCeiling = variableSizes.isEmpty ? .fields : .variableReads
        // The fields and values of the document count too, apart from the reads of the variables.
        sizeLimit =
            variableSizes.isEmpty
            ? DocumentCeiling.fields.limit : DocumentCeiling.variableReads.limit + DocumentCeiling.fields.limit
        let definitions = document.definitions.compactMap { definition in definition as? FragmentDefinition }
        fragments = Dictionary(grouping: definitions) { fragment in fragment.name.value }
        // Each fragment, also one that nothing spreads: `validate` walks each chain of fragments.
        for fragment in definitions {
            try CallCancellation.checkPoint()
            _ = try measure(fragmentNamed: fragment.name.value, at: 1)
        }
        var size = 0
        for case let operation as OperationDefinition in document.definitions {
            try CallCancellation.checkPoint()
            size = sum(size, try measure(operation.selectionSet, at: 1).size)
        }
        guard size <= sizeLimit else {
            throw KanbanError.documentTooLarge(sizeCeiling)
        }
    }

    /// Adds two sizes, and stops one past the ceiling, so that no sum overflows.
    private func sum(_ size: Int, _ other: Int) -> Int {
        min(size + other, sizeLimit + 1)
    }

    /// Adds a part that stands beside the other parts of a measure.
    private func add(_ part: Measure, to measure: inout Measure) {
        measure.depth = max(measure.depth, part.depth)
        measure.lists = max(measure.lists, part.lists)
        measure.size = sum(measure.size, part.size)
    }

    /// Refuses a level past the ceiling of the selection depth.
    private func require(level: Int) throws {
        guard level <= levels else {
            throw KanbanError.documentTooLarge(.selectionDepth)
        }
    }

    /// Measures a selection set at a level: 1 for the set of an operation.
    private mutating func measure(_ selectionSet: SelectionSet, at level: Int) throws -> Measure {
        try require(level: level)
        var parts = Measure()
        for selection in selectionSet.selections {
            try CallCancellation.checkPoint()
            selectionsRead += 1
            add(try measure(selection, at: level), to: &parts)
        }
        parts.depth += 1
        return parts
    }

    /// Measures one selection of the set at a level. A selection set below it is one level deeper, also the set of a
    /// fragment.
    private mutating func measure(_ selection: any Selection, at level: Int) throws -> Measure {
        switch selection {
        case let field as GraphQL.Field:
            return try measure(field, at: level)
        case let inline as InlineFragment:
            var result = try measure(inline.selectionSet, at: level + 1)
            result.size = sum(result.size, try size(of: inline.directives))
            return result
        case let spread as FragmentSpread:
            var result = try measure(fragmentNamed: spread.name.value, at: level + 1)
            result.size = sum(result.size, try size(of: spread.directives))
            return result
        default:
            return Measure()
        }
    }

    /// Measures a field of the set at a level: its arguments, its directives, and its selection set.
    private mutating func measure(_ field: GraphQL.Field, at level: Int) throws -> Measure {
        var result = try field.selectionSet.map { set in try measure(set, at: level + 1) } ?? Measure()
        let name = field.name.value
        if Self.introspectionRoots.contains(name), result.lists > DocumentCeiling.introspectionLists.limit {
            throw KanbanError.documentTooLarge(.introspectionLists)
        }
        if Self.introspectionListFields.contains(name) {
            result.lists += 1
        }
        let written = sum(try size(of: field.arguments), try size(of: field.directives))
        result.size = sum(result.size, sum(written, 1))
        return result
    }

    /// Measures a fragment where the document spreads it, with its selection set at a level. A fragment that the
    /// document does not have is empty.
    private mutating func measure(fragmentNamed name: String, at level: Int) throws -> Measure {
        if let known = measures[name] {
            try require(level: level + known.depth - 1)
            return known
        }
        guard openFragments.insert(name).inserted else {
            throw KanbanError.fragmentCycle(name: name)
        }
        var result = Measure()
        for definition in fragments[name] ?? [] {
            try CallCancellation.checkPoint()
            add(try measure(definition.selectionSet, at: level), to: &result)
        }
        openFragments.remove(name)
        measures[name] = result
        return result
    }

    /// Counts the values of some arguments. The text scan bounds their depth. Each argument is a cancellation point.
    private func size(of arguments: [Argument]) throws -> Int {
        var total = 0
        for argument in arguments {
            try CallCancellation.checkPoint()
            total = sum(total, try size(of: argument.value))
        }
        return total
    }

    /// Counts the values of the arguments of some directives. Each directive is a cancellation point.
    private func size(of directives: [Directive]) throws -> Int {
        var total = 0
        for directive in directives {
            try CallCancellation.checkPoint()
            total = sum(total, try size(of: directive.arguments))
        }
        return total
    }

    /// Counts a value: one for itself and each value in it, an object with its values
    /// ``VariableReadSizes/objectReads`` times, and a variable with the size of its read. Each value is a
    /// cancellation point.
    private func size(of value: any GraphQL.Value) throws -> Int {
        try CallCancellation.checkPoint()
        switch value {
        case let variable as Variable:
            return variableSizes[variable.name.value] ?? 1
        case let list as ListValue:
            var total = 1
            for item in list.values {
                total = sum(total, try size(of: item))
            }
            return total
        case let object as ObjectValue:
            var total = 1
            for field in object.fields {
                total = sum(total, try size(of: field.value))
            }
            return sum(0, total * VariableReadSizes.objectReads)
        default:
            return 1
        }
    }
}
