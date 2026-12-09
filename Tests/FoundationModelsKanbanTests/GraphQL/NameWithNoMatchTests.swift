import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// One old name in one document: a former name of a field, an argument, or an `input` field of this schema, or a
/// parameter of the Rust kanban MCP tool.
struct OldNameCase: Sendable, CustomTestStringConvertible {
    /// The document that writes the old name.
    let document: String

    /// The old name, as the document writes it.
    let name: String

    /// The name of the case in the test report.
    var testDescription: String {
        name
    }
}

/// Tests the error for a name with no match, and the error for an old name (divergence.md §48).
///
/// A name that matches nothing fails, and the error lists the canonical names of the position. An old name is a
/// former name of the schema or a parameter of the Rust kanban MCP tool: the name rewrite reads no such name, so the
/// document fails the schema validation, with no rewrite and no warning. Each test runs on the fixture board of
/// ``KanbanGraphTests`` in a temporary repo.
@Suite("The error for a name with no match and for an old name", .watcherBudget)
struct NameWithNoMatchTests {
    /// The text before the names in the error of an `input` field of `AddTaskInput` with no match.
    private static let addTaskInputLead = "The fields of AddTaskInput are: "

    /// The code of the error of a document that does not obey the schema.
    private static let validationCode = "GRAPHQL_VALIDATION_FAILED"

    /// The input of a mutation that names one node.
    private static let nodeInput = #"(input: { id: "x" }) { id }"#

    /// The input of a mutation that names a list of tasks.
    private static let taskListInput = #"(input: { ids: ["x"] }) { id }"#

    /// The former mutation names of the Trash (``KanbanFieldAliases``, the verbs of ``GraphQLNameRules/kanban``):
    /// `remove<Noun>`, `delete<Noun>`, and `undelete<Noun>` of each node of a board but a task, whose names the
    /// shared noun table of FoundationModelsExtras gives.
    private static let oldTrashMutations = ["Column", "Actor", "Comment", "Tag"].flatMap { noun in
        ["remove", "delete", "undelete"].map { verb in
            OldNameCase(document: "mutation { \(verb)\(noun)\(nodeInput) }", name: verb + noun)
        }
    }

    /// The former mutation names of the lists of tasks, of an undo, and of a redo. `deleteChecklistItem` and `id` in
    /// place of `ids` are not here: the general verb `delete` of FoundationModelsExtras gives `removeChecklistItem`,
    /// and its name matcher reads `id` as the singular of `ids`.
    private static let oldMutations = ["removeTasks", "deleteTasks", "undeleteTasks"].map { name in
        OldNameCase(document: "mutation { \(name)\(taskListInput) }", name: name)
    } + [
        OldNameCase(document: "mutation { undeleteTask\(nodeInput) }", name: "undeleteTask"),
        OldNameCase(document: "mutation { undo(input: {}) { txn } }", name: "undo"),
        OldNameCase(document: "mutation { redo(input: {}) { txn } }", name: "redo"),
    ]

    /// The parameters of the Rust kanban MCP tool that the schema does not have: each `input` field of a task, and
    /// each argument of a task list.
    private static let oldRustParameters = ["project", "due", "scheduled", "attachments"].map { name in
        OldNameCase(document: #"mutation { addTask(input: { title: "x", \#(name): "y" }) { id } }"#, name: name)
    } + ["exclude_done: true", "excludeDone: true", "page: 2", #"detail: "full""#, "include_counts: true"].map {
        argument in
        OldNameCase(
            document: "{ board { tasks(\(argument)) { nextCursor } } }",
            name: String(argument.prefix { character in character != ":" })
        )
    }

    /// Each old name of the schema and of the Rust kanban, in a document.
    static let oldNameCases = oldTrashMutations + oldMutations + oldRustParameters

    // MARK: - Helpers

    /// Runs a test body on the fixture board in a new temporary repo. The repo stays until the body ends.
    ///
    /// - Parameter body: The test body. It gets the engine.
    /// - Throws: An error when the fixture cannot be made, or the error of the body.
    private static func withFixture(_ body: (KanbanGraph) async throws -> Void) async throws {
        let directory = try TemporaryDirectory()
        let made = try ColumnActorTests.makeFixtureGraph(in: directory)
        try await body(made.graph)
        withExtendedLifetime(directory) {}
    }

    /// Gives the only error of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The error object.
    /// - Throws: An error when the response does not have exactly one error.
    private static func onlyError(of response: String) throws -> [String: Any] {
        let errors = try NameRewriteTests.errors(of: response)
        try #require(errors.count == 1, "\(response)")
        return errors[0]
    }

    /// Gives the canonical names of a position from introspection: the input fields of an `input` type, the fields
    /// of an object type, or the arguments of a field.
    ///
    /// - Parameters:
    ///   - type: The name of the type.
    ///   - field: The name of a field of the type for its arguments, or `nil` for the fields of the type.
    ///   - graph: The engine.
    /// - Returns: The names, in the order of introspection.
    private static func canonicalNames(
        of type: String,
        argumentsOf field: String? = nil,
        on graph: KanbanGraph
    ) async throws -> [String] {
        let query = #"{ __type(name: "\#(type)") { inputFields { name } fields { name args { name } } } }"#
        let response = try await KanbanGraphTests.execute(query, on: graph)
        let described = try KanbanGraphTests.object(named: "__type", in: response)
        guard let field else {
            let entries = (described["inputFields"] as? [[String: Any]]) ?? (described["fields"] as? [[String: Any]])
            return try #require(entries).compactMap { entry in entry["name"] as? String }
        }
        let fields = try #require(described["fields"] as? [[String: Any]])
        let found = try #require(fields.first { entry in entry["name"] as? String == field })
        return try #require(found["args"] as? [[String: Any]]).compactMap { entry in entry["name"] as? String }
    }

    /// Expects that a response has one validation error that names a written name and ends with the list of all the
    /// canonical names of the position. The list is in the order of the schema, and introspection can give a
    /// different order, so the test compares the names as a set.
    ///
    /// - Parameters:
    ///   - response: The response JSON text.
    ///   - written: The name with no match, as the document wrote it.
    ///   - lead: The text before the names in the list, for example "The fields of AddTaskInput are: ".
    ///   - names: The canonical names of the position.
    /// - Throws: An error when the response does not have exactly one error, or the message has no list.
    private static func expectNoMatchError(
        in response: String,
        naming written: String,
        listing lead: String,
        of names: [String]
    ) throws {
        let error = try onlyError(of: response)
        let message = try #require(error["message"] as? String)
        #expect(message.contains("\"\(written)\""), "\(response)")
        #expect(ErrorCoverageTests.code(of: error) == "GRAPHQL_VALIDATION_FAILED")
        let listStart = try #require(message.range(of: " " + lead), "\(response)").upperBound
        let list = message[listStart...]
        #expect(list.hasSuffix("."), "\(response)")
        let listed = list.dropLast().components(separatedBy: ", ")
        #expect(listed.count == names.count, "\(response)")
        #expect(Set(listed) == Set(names), "\(response)")
    }

    // MARK: - Old names

    @Test("An old name gives a GraphQL validation error, with no rewrite and no warning", arguments: oldNameCases)
    func oldNameGivesValidationError(old: OldNameCase) async throws {
        try await Self.withFixture { graph in
            let response = try await KanbanGraphTests.execute(old.document, on: graph)
            let error = try Self.onlyError(of: response)
            #expect(ErrorCoverageTests.code(of: error) == Self.validationCode, "\(response)")
            #expect((error["message"] as? String)?.contains("\"\(old.name)\"") == true, "\(response)")
            #expect(try KanbanGraphTests.object(of: response)["extensions"] == nil, "\(response)")
        }
    }

    // MARK: - No match

    @Test("An input field with no match fails, and the error lists all the fields of AddTaskInput")
    func inputFieldWithNoMatchListsTheFields() async throws {
        try await Self.withFixture { graph in
            let names = try await Self.canonicalNames(of: "AddTaskInput", on: graph)
            let document = #"mutation { addTask(input: { title: "x", zzz: 1 }) { id } }"#
            let response = try await KanbanGraphTests.execute(document, on: graph)
            try Self.expectNoMatchError(in: response, naming: "zzz", listing: Self.addTaskInputLead, of: names)
        }
    }

    @Test("An argument with no match fails, and the error lists all the arguments of the field")
    func argumentWithNoMatchListsTheArguments() async throws {
        try await Self.withFixture { graph in
            let names = try await Self.canonicalNames(of: "Board", argumentsOf: "tasks", on: graph)
            let response = try await KanbanGraphTests.execute("{ board { tasks(zzz: 1) { nextCursor } } }", on: graph)
            let lead = "The arguments of Board.tasks are: "
            try Self.expectNoMatchError(in: response, naming: "zzz", listing: lead, of: names)
        }
    }

    @Test("A selection field with no match fails, and the error lists all the fields of the type")
    func selectionFieldWithNoMatchListsTheFields() async throws {
        try await Self.withFixture { graph in
            let names = try await Self.canonicalNames(of: "Board", on: graph)
            let response = try await KanbanGraphTests.execute("{ board { zzz } }", on: graph)
            try Self.expectNoMatchError(in: response, naming: "zzz", listing: "The fields of Board are: ", of: names)
        }
    }

    @Test("A key with no match in the value of a variable fails, and the error lists all the fields of the type")
    func variableKeyWithNoMatchListsTheFields() async throws {
        try await Self.withFixture { graph in
            let names = try await Self.canonicalNames(of: "AddTaskInput", on: graph)
            let document = "mutation ($input: AddTaskInput!) { addTask(input: $input) { id } }"
            let input: Map = ["title": "x", "zzz": 1]
            let response = try await KanbanGraphTests.execute(document, variables: ["input": input], on: graph)
            try Self.expectNoMatchError(in: response, naming: "zzz", listing: Self.addTaskInputLead, of: names)
        }
    }
}
