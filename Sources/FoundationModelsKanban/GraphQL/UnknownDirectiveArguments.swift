import GraphQL

/// The check of the arguments of the directives of a document (divergence.md §49).
///
/// GraphQL for Swift does not report an argument that a directive does not have, when the directive is on a fragment
/// spread or on an inline fragment (`KnownArgumentNamesRule`), and the literal check of its validation
/// (`ValuesOfCorrectTypeRule`) stops for the rest of the document after an object literal at such an argument. Each
/// later bad literal then reaches the run: the engine stops the whole operation with an error and no `data`, after the
/// mutation fields before it committed. Extras does not close this (its card ^hjdtbtm), so the endpoint refuses an
/// argument that its directive does not have, before any field runs.
enum UnknownDirectiveArguments {
    /// Gives the first argument of a directive that the directive does not have.
    ///
    /// The rule never stops early, so it reads the whole document. A directive that the schema does not have is no
    /// concern of this check: the validation of the engine reports it.
    ///
    /// - Parameters:
    ///   - document: The document as the engine runs it, within each ceiling of Extras.
    ///   - schema: The schema that the engine runs.
    /// - Returns: The text that tells what is wrong, or `nil` when each directive has each of its arguments.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled. Each node is a cancellation
    ///   point: a cancel ends the walk of the rule, and the point after the walk throws.
    static func first(in document: Document, schema: GraphQLSchema) throws -> String? {
        let errors = validate(schema: schema, ast: document, rules: [rule])
        try CallCancellation.checkPoint()
        return errors.first?.message
    }

    /// A rule of validation that reports each argument that its directive does not have.
    ///
    /// - Parameter context: The context of the validation.
    /// - Returns: The visitor of the rule.
    @Sendable
    private static func rule(context: ValidationContext) -> Visitor {
        Visitor(enter: { node, _, _, _, _ in
            if CallCancellation.walkIsCancelled() {
                return .break
            }
            guard let directive = node as? Directive,
                let definition = context.schema.getDirective(name: directive.name.value)
            else {
                return .continue
            }
            let known = Set(definition.args.map(\.name))
            for argument in directive.arguments where !known.contains(argument.name.value) {
                context.report(
                    error: GraphQLError(
                        message: "The directive \"@\(directive.name.value)\" has no argument "
                            + "\"\(argument.name.value)\". Remove it.",
                        nodes: [argument]))
            }
            return .continue
        })
    }
}
