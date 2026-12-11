import GraphQL

/// The shape of a parsed document with each fragment spread written out: how deep its selection sets nest, and how
/// many fields and values it has. The init refuses a document past a ``DocumentCeiling``, and a document with a cycle
/// of fragments.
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

        /// Adds a part that stands beside the other parts of this one.
        mutating func add(_ part: Measure) {
            depth = max(depth, part.depth)
            size = DocumentShape.sum(size, part.size)
        }
    }

    /// The times that the decoder of a `Map` reads an object, so an object value counts this many times. Source:
    /// GraphQL 4.4.0, `Map/Map.swift`, `Map.init(from:)`.
    private static let objectReads = 2

    /// The fragments of the document, by name. A document that is not valid can have two with one name.
    private let fragments: [String: [FragmentDefinition]]

    /// The measure of each fragment that the walk read.
    private var measures: [String: Measure] = [:]

    /// The fragments that the walk is in.
    private var openFragments: Set<String> = []

    /// The number of selections that the walk read: each selection of the document one time.
    private(set) var selectionsRead = 0

    /// Reads the shape of a document.
    ///
    /// - Parameter document: The parsed document.
    /// - Throws: ``KanbanError/documentTooLarge(_:)`` for a document that nests too deep or has too many fields with
    ///   each spread written out, or ``KanbanError/fragmentCycle(name:)``.
    init(reading document: Document) throws {
        let definitions = document.definitions.compactMap { definition in definition as? FragmentDefinition }
        fragments = Dictionary(grouping: definitions) { fragment in fragment.name.value }
        // Each fragment, also one that nothing spreads: `validate` walks each chain of fragments.
        for fragment in definitions {
            _ = try measure(fragmentNamed: fragment.name.value, at: 1)
        }
        var size = 0
        for case let operation as OperationDefinition in document.definitions {
            size = Self.sum(size, try measure(operation.selectionSet, at: 1).size)
        }
        guard size <= DocumentCeiling.fields.limit else {
            throw KanbanError.documentTooLarge(.fields)
        }
    }

    /// Adds two sizes, and stops one past the ceiling, so that no sum overflows.
    private static func sum(_ size: Int, _ other: Int) -> Int {
        min(size + other, DocumentCeiling.fields.limit + 1)
    }

    /// Refuses a level past the ceiling of the selection depth.
    private static func require(level: Int) throws {
        guard level <= DocumentCeiling.selectionDepth.limit else {
            throw KanbanError.documentTooLarge(.selectionDepth)
        }
    }

    /// Measures a selection set at a level: 1 for the set of an operation.
    private mutating func measure(_ selectionSet: SelectionSet, at level: Int) throws -> Measure {
        try Self.require(level: level)
        var parts = Measure()
        for selection in selectionSet.selections {
            selectionsRead += 1
            parts.add(try measure(selection, at: level))
        }
        parts.depth += 1
        return parts
    }

    /// Measures one selection of the set at a level. A selection set below it is one level deeper, also the set of a
    /// fragment.
    private mutating func measure(_ selection: any Selection, at level: Int) throws -> Measure {
        switch selection {
        case let field as GraphQL.Field:
            var result = try field.selectionSet.map { set in try measure(set, at: level + 1) } ?? Measure()
            let written = Self.sum(Self.size(of: field.arguments), Self.size(of: field.directives))
            result.size = Self.sum(result.size, Self.sum(written, 1))
            return result
        case let inline as InlineFragment:
            var result = try measure(inline.selectionSet, at: level + 1)
            result.size = Self.sum(result.size, Self.size(of: inline.directives))
            return result
        case let spread as FragmentSpread:
            var result = try measure(fragmentNamed: spread.name.value, at: level + 1)
            result.size = Self.sum(result.size, Self.size(of: spread.directives))
            return result
        default:
            return Measure()
        }
    }

    /// Measures a fragment where the document spreads it, with its selection set at a level. A fragment that the
    /// document does not have is empty.
    private mutating func measure(fragmentNamed name: String, at level: Int) throws -> Measure {
        if let known = measures[name] {
            try Self.require(level: level + known.depth - 1)
            return known
        }
        guard openFragments.insert(name).inserted else {
            throw KanbanError.fragmentCycle(name: name)
        }
        var result = Measure()
        for definition in fragments[name] ?? [] {
            result.add(try measure(definition.selectionSet, at: level))
        }
        openFragments.remove(name)
        measures[name] = result
        return result
    }

    /// Counts the values of some arguments. The text scan bounds their depth.
    private static func size(of arguments: [Argument]) -> Int {
        arguments.reduce(0) { total, argument in sum(total, size(of: argument.value)) }
    }

    /// Counts the values of the arguments of some directives.
    private static func size(of directives: [Directive]) -> Int {
        directives.reduce(0) { total, directive in sum(total, size(of: directive.arguments)) }
    }

    /// Counts a value: one for itself and each value in it, and an object with its values ``objectReads`` times.
    private static func size(of value: any GraphQL.Value) -> Int {
        switch value {
        case let list as ListValue:
            list.values.reduce(1) { total, item in sum(total, size(of: item)) }
        case let object as ObjectValue:
            sum(0, object.fields.reduce(1) { total, field in sum(total, size(of: field.value)) } * objectReads)
        default:
            1
        }
    }
}
