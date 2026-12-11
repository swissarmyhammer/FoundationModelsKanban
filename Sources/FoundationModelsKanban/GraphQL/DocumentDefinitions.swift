import GraphQL

/// The kinds and the names of the definitions of a caller's document (divergence.md §49). The endpoint reads them
/// before any `validate`, because `validate` of GraphQL 4.4.0 ends the process for some of them:
///
/// - A schema definition, or an extension of one, gets the kind of an operation in a part, and a rule of `validate`
///   then ends the process with a forced cast.
/// - Two operations that are equal end the process: `OperationDefinition` hashes by identity and compares by content,
///   and `ValidationContext` keys a dictionary with it. Two operations are equal only when their names are equal.
///
/// The two rules of the names are rules of the GraphQL specification ("Operation Name Uniqueness" and "Lone Anonymous
/// Operation"), so no valid document is refused.
///
/// It moves to Extras' definition at the pin of gate-defaults-app (`GraphQLCallerDocument`, which has the first rule).
enum DocumentDefinitions {
    /// Refuses a document with a definition that a call cannot run, or with operations whose names are not valid.
    ///
    /// - Parameter document: The parsed document.
    /// - Throws: ``KanbanError/definitionNotExecutable``, ``KanbanError/anonymousOperationNotAlone``, or
    ///   ``KanbanError/repeatedOperationName(name:)``.
    static func check(_ document: Document) throws {
        guard document.definitions.allSatisfy({ $0 is OperationDefinition || $0 is FragmentDefinition }) else {
            throw KanbanError.definitionNotExecutable
        }
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        guard operations.count > 1 else {
            return
        }
        var names: Set<String> = []
        for operation in operations {
            guard let name = operation.name?.value else {
                throw KanbanError.anonymousOperationNotAlone
            }
            guard names.insert(name).inserted else {
                throw KanbanError.repeatedOperationName(name: name)
            }
        }
    }
}
