import FoundationModelsExtras
import GraphQL

extension GraphQLNameRules {
    /// Gives the first response key of a document that is reserved for these rules (divergence.md §49): a key that
    /// starts with the prefix of the keys that the root container of the rules makes
    /// (``GraphQLRootContainer/responseKeyPrefix``).
    ///
    /// The rewrite puts a root query field that only the container has into a container field under such a key. A
    /// document that uses such a key itself can then have one response key for two different fields, and the engine
    /// runs only one of them. Thus the endpoint refuses the document before it runs a field.
    ///
    /// The function reads the response key of each field of each operation and of each fragment definition, at all
    /// depths. A response key is the alias of a field, or its name when it has no alias. GraphQL response keys are
    /// case-sensitive, so the compare is case-sensitive too. It does not follow a spread, so it reads each field one
    /// time.
    ///
    /// - Parameter document: The document as the caller wrote it, which the name rewrite of Extras took through its
    ///   ceilings (``GraphQLDocumentRefusal``): they bound how deep the function calls itself.
    /// - Returns: The key, or `nil` when the rules have no root container, or when the document has no reserved key.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled. Each definition and each
    ///   selection is a cancellation point.
    func reservedResponseKey(in document: Document) throws -> String? {
        guard let prefix = rootContainer?.responseKeyPrefix else {
            return nil
        }
        for definition in document.definitions {
            try CallCancellation.checkPoint()
            guard
                let selectionSet = (definition as? OperationDefinition)?.selectionSet
                    ?? (definition as? FragmentDefinition)?.selectionSet
            else {
                continue
            }
            if let key = try Self.reservedKey(in: selectionSet, prefix: prefix) {
                return key
            }
        }
        return nil
    }

    /// Gives the first response key of a selection set that starts with a prefix, at all depths, also in its inline
    /// fragments. A fragment spread gives none: its keys are in its fragment definition.
    ///
    /// - Parameters:
    ///   - selectionSet: The selection set.
    ///   - prefix: The prefix of the reserved keys.
    /// - Returns: The key, in the order of the document, or `nil`.
    /// - Throws: ``KanbanError/cancelled(mutationFieldsRan:)`` when the task is cancelled.
    private static func reservedKey(in selectionSet: SelectionSet, prefix: String) throws -> String? {
        for selection in selectionSet.selections {
            try CallCancellation.checkPoint()
            switch selection {
            case let field as Field:
                let key = field.alias?.value ?? field.name.value
                if key.hasPrefix(prefix) {
                    return key
                }
                if let below = field.selectionSet, let found = try reservedKey(in: below, prefix: prefix) {
                    return found
                }
            case let fragment as InlineFragment:
                if let found = try reservedKey(in: fragment.selectionSet, prefix: prefix) {
                    return found
                }
            default:
                continue
            }
        }
        return nil
    }
}
