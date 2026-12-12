import FoundationModelsExtras

/// The person that a test states as the viewer of a call of ``KanbanGraph``. A call with a viewer writes as that
/// person.
enum TestCaller {
    /// The id of the client of ``person``.
    static let personClientID = "test-client"

    /// The person of ``person``.
    static let personActor = GraphQLActor(id: "local/tester", name: "Tester")

    /// A client of a person: a viewer with a person. A call with this viewer writes as the person.
    static let person = GraphQLViewer(clientId: personClientID, actor: personActor)
}
