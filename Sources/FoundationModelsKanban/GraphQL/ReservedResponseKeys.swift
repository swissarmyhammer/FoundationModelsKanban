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
    /// - Parameter document: The document as the caller wrote it, within each ``DocumentCeiling``, which bounds how
    ///   deep the function calls itself.
    /// - Returns: The key, or `nil` when the rules have no root container, or when the document has no reserved key.
    func reservedResponseKey(in document: Document) -> String? {
        guard let prefix = rootContainer?.responseKeyPrefix else {
            return nil
        }
        return document.definitions.lazy
            .compactMap { definition in
                (definition as? OperationDefinition)?.selectionSet
                    ?? (definition as? FragmentDefinition)?.selectionSet
            }
            .flatMap(Self.responseKeys(of:))
            .first { key in key.hasPrefix(prefix) }
    }

    /// Gives each response key of a selection set, at all depths, also in its inline fragments. A fragment spread
    /// gives none: its keys are in its fragment definition.
    ///
    /// - Parameter selectionSet: The selection set.
    /// - Returns: The response keys, in the order of the document.
    private static func responseKeys(of selectionSet: SelectionSet) -> [String] {
        selectionSet.selections.flatMap { selection -> [String] in
            switch selection {
            case let field as Field:
                [field.alias?.value ?? field.name.value] + (field.selectionSet.map(responseKeys(of:)) ?? [])
            case let fragment as InlineFragment:
                responseKeys(of: fragment.selectionSet)
            default:
                []
            }
        }
    }
}
