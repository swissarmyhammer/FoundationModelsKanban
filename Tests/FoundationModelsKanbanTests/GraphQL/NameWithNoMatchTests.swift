import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// What the "Did you mean" sentence of the correction of a wrong name asks for.
enum NearNames: Sendable {
    /// No sentence: no real name is near the wrong name.
    case none

    /// One sentence, with the names that are near in spelling.
    case some

    /// One sentence that asks for this real name.
    case name(String)
}

/// One old name in one document: a former name of a field, an argument, or an `input` field of this schema, or a
/// parameter of the Rust kanban MCP tool.
struct OldNameCase: Sendable, CustomTestStringConvertible {
    /// The document that writes the old name.
    let document: String

    /// The old name, as the document writes it.
    let name: String

    /// What the "Did you mean" sentence of the correction asks for. The default is no sentence.
    var near: NearNames = .none

    /// The name of the case in the test report.
    var testDescription: String {
        name
    }
}

/// One wrong name in one document: a name that the schema does not have, and the real name of the same field.
struct WrongNameCase: Sendable, CustomTestStringConvertible {
    /// The document that writes the wrong name.
    let document: String

    /// The wrong name, as the document writes it.
    let name: String

    /// The real name of the field that the wrong name tries to reach.
    let real: String

    /// The text before the names in the error, for example "The fields of Task are: ".
    let lead: String

    /// What the "Did you mean" sentence of the correction asks for. The default is no sentence.
    var near: NearNames = .none

    /// The name of the case in the test report.
    var testDescription: String {
        "\(name) for \(real)"
    }
}

/// Tests the error for a name with no match, and the error for an old name (divergence.md §48, §49).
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

    /// The former mutation names of the Trash: `remove<Noun>`, `delete<Noun>`, and `undelete<Noun>` of each node of a
    /// board but a task, whose names the shared noun table of FoundationModelsExtras gives.
    private static let oldTrashMutations = ["Column", "Actor", "Comment", "Tag"].flatMap { noun in
        ["remove", "delete", "undelete"].map { verb in
            OldNameCase(document: "mutation { \(verb)\(noun)\(nodeInput) }", name: verb + noun, near: .some)
        }
    }

    /// The other former names of the schema: the mutations of the trash of a task and of the lists of tasks, of an
    /// undo, of a redo, of the remove of a checklist item, and of the rename of a tag; a field of the update of a task;
    /// a field of a task; a field of a task list; a root query; and `id` in place of `ids` in the lists of tasks.
    /// ``oldInputTypeGivesValidationError()`` has the former `input` type.
    private static let oldMutations = ["removeTasks", "deleteTasks", "undeleteTasks"].map { name in
        OldNameCase(document: "mutation { \(name)\(taskListInput) }", name: name, near: .some)
    } + ["removeTask", "deleteTask"].map { name in
        OldNameCase(document: "mutation { \(name)\(nodeInput) }", name: name, near: .some)
    } + ["trashTasks", "restoreTasks"].map { name in
        OldNameCase(
            document: #"mutation { \#(name)(input: { ids: ["x"], id: ["x"] }) { id } }"#, name: "id", near: .name("ids")
        )
    } + [
        OldNameCase(document: "mutation { undeleteTask\(nodeInput) }", name: "undeleteTask", near: .some),
        OldNameCase(document: "mutation { undo(input: {}) { txn } }", name: "undo", near: .name("undoChange")),
        OldNameCase(document: "mutation { redo(input: {}) { txn } }", name: "redo", near: .name("redoChange")),
        OldNameCase(
            document: #"mutation { deleteChecklistItem(input: { id: "x", item: 0 }) { id } }"#,
            name: "deleteChecklistItem",
            near: .name("removeChecklistItem")
        ),
        OldNameCase(
            document: #"mutation { renameTag(input: { from: "x", to: "y" }) { id } }"#,
            name: "renameTag",
            near: .name("updateTag")
        ),
        OldNameCase(
            document: #"mutation { updateTask(input: { id: "x", tags: ["y"] }) { id } }"#, name: "tags",
            near: .name("addTags")
        ),
        OldNameCase(document: "{ board { tasks { items { deleted } } } }", name: "deleted"),
        OldNameCase(document: "{ board { tasks { totalCount } } }", name: "totalCount", near: .name("total")),
        OldNameCase(document: #"{ translateFilter(text: "x") { filter } }"#, name: "translateFilter"),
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

    /// The text before the names in the error of a field of `Task` with no match.
    private static let taskLead = "The fields of Task are: "

    /// The text before the names in the error of a top-level mutation with no match.
    private static let mutationLead = "The fields of Mutation are: "

    /// The wrong verbs of a mutation of a task: each one, the real verb (the user's ruling of 2026-12-09), and what the
    /// "Did you mean" sentence of the correction asks for.
    private static let wrongTaskVerbs: [(String, String, NearNames)] = [
        ("create", "add", .some), ("edit", "update", .name("updateTask")), ("done", "complete", .some),
        ("label", "tag", .name("tagTask")),
    ]

    /// Names that a model can write and that the schema does not have (the user's ruling of 2026-12-09): fields of a
    /// task, an `input` field of `addTask`, an argument of a list, top-level mutations, and a root query.
    static let wrongNameCases = wrongTaskVerbs.map { wrong, real, near in
        WrongNameCase(
            document: "mutation { \(wrong)Task\(nodeInput) }", name: wrong + "Task", real: real + "Task",
            lead: mutationLead, near: near
        )
    } + [
        WrongNameCase(
            document: "{ board { tasks(limit: 1) { nextCursor } } }", name: "limit", real: "first",
            lead: "The arguments of Board.tasks are: "
        ),
        WrongNameCase(
            document: #"{ getTask(id: "x") { id } }"#, name: "getTask", real: "task", lead: "The fields of Query are: ",
            near: .name("task")
        ),
        WrongNameCase(
            document: "{ board { tasks { items { description } } } }", name: "description", real: "body", lead: taskLead
        ),
        WrongNameCase(
            document: "{ board { tasks { items { status } } } }", name: "status", real: "column", lead: taskLead
        ),
        WrongNameCase(
            document: #"mutation { addTask(input: { title: "x", labels: ["y"] }) { id } }"#,
            name: "labels", real: "tags", lead: addTaskInputLead
        ),
        WrongNameCase(
            document: "mutation { createBoard(input: {}) { name } }", name: "createBoard", real: "initBoard",
            lead: mutationLead, near: .name("initBoard")
        ),
    ]

    // MARK: - Helpers

    /// Runs a test body on the fixture board in a new temporary repo. The repo stays until the body ends.
    ///
    /// - Parameter body: The test body. It gets the engine.
    /// - Returns: The value of the body.
    /// - Throws: An error when the fixture cannot be made, or the error of the body.
    private static func withFixture<Value>(_ body: (KanbanGraph) async throws -> Value) async throws -> Value {
        let directory = try TemporaryDirectory()
        let made = try ColumnActorTests.makeFixtureGraph(in: directory)
        let value = try await body(made.graph)
        withExtendedLifetime(directory) {}
        return value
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

    /// Runs a document with a name that the schema does not have on the fixture board, and expects one validation error
    /// with a correction that names the name and has the "Did you mean" sentence of `near`, and a response with no
    /// `extensions`: no warning.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - name: The name that the schema does not have, as the document writes it.
    ///   - near: What the "Did you mean" sentence of the correction asks for.
    /// - Returns: The `extensions.correction` of the error.
    /// - Throws: An error when the fixture cannot be made, or the response does not have exactly one error with a
    ///   correction.
    private static func validationCorrection(
        of document: String,
        naming name: String,
        near: NearNames
    ) async throws -> String {
        try await withFixture { graph in
            let response = try await KanbanGraphTests.execute(document, on: graph)
            let correction = try NameRewriteTests.onlyCorrection(of: response)
            #expect(correction.contains("\"\(name)\""), "\(response)")
            expectQuestion(of: near, in: correction)
            #expect(try KanbanGraphTests.object(of: response)["extensions"] == nil, "\(response)")
            return correction
        }
    }

    /// Expects the "Did you mean" sentence of a correction: none, or exactly one, which names the real name when
    /// `near` gives one.
    ///
    /// - Parameters:
    ///   - near: What the sentence asks for.
    ///   - correction: The correction.
    private static func expectQuestion(of near: NearNames, in correction: String) {
        let count = NameRewriteTests.questionCount(in: correction)
        switch near {
        case .none:
            #expect(count == 0, "\(correction)")
        case .some:
            #expect(count == 1, "\(correction)")
        case .name(let real):
            #expect(count == 1, "\(correction)")
            let question = correction.firstRange(of: "Did you mean ").map { start in
                correction[start.upperBound...].prefix { character in character != "?" }
            }
            #expect(question?.contains("\"\(real)\"") == true, "\(correction)")
        }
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
        let correction = try NameRewriteTests.onlyCorrection(of: response)
        #expect(correction.contains("\"\(written)\""), "\(response)")
        expectQuestion(of: .none, in: correction)
        let listed = try listedNames(in: correction, after: lead)
        #expect(listed.count == names.count, "\(response)")
        #expect(Set(listed) == Set(names), "\(response)")
    }

    /// Gives the names that the error of a name with no match lists at its end, after a lead such as
    /// "The fields of Task are: ". The list ends with a period.
    ///
    /// - Parameters:
    ///   - message: The message of the error.
    ///   - lead: The text before the names.
    /// - Returns: The names, in the order of the message.
    /// - Throws: An error when the message has no lead or the list has no period at its end.
    private static func listedNames(in message: String, after lead: String) throws -> [String] {
        let listStart = try #require(message.range(of: " " + lead), "\(message)").upperBound
        let list = message[listStart...]
        try #require(list.hasSuffix("."), "\(message)")
        return list.dropLast().components(separatedBy: ", ")
    }

    // MARK: - Old names

    @Test("An old name gives a GraphQL validation error, with no rewrite and no warning", arguments: oldNameCases)
    func oldNameGivesValidationError(old: OldNameCase) async throws {
        _ = try await Self.validationCorrection(of: old.document, naming: old.name, near: old.near)
    }

    /// A type name is not a field, an argument, or an `input` field, so the gate of the door gives the error of the
    /// GraphQL engine as the correction: it names the type and the near types (divergence.md §51).
    @Test("The former input type UndoInput gives a GraphQL validation error that names it")
    func oldInputTypeGivesValidationError() async throws {
        try await Self.withFixture { graph in
            let document = "mutation ($i: UndoInput!) { undoChange(input: $i) { txn } }"
            let error = try Self.onlyError(of: try await KanbanGraphTests.execute(document, on: graph))
            #expect(ErrorCoverageTests.code(of: error) == Self.validationCode)
            let extensions = try #require(error["extensions"] as? [String: Any], "\(error)")
            #expect((extensions["correction"] as? String)?.contains(#""UndoInput""#) == true, "\(error)")
        }
    }

    // MARK: - Wrong names

    @Test(
        "A wrong name fails the validation, with no rewrite, and the error names the real name",
        arguments: wrongNameCases
    )
    func wrongNameGivesValidationErrorWithRealName(wrong: WrongNameCase) async throws {
        let correction = try await Self.validationCorrection(of: wrong.document, naming: wrong.name, near: wrong.near)
        #expect(try Self.listedNames(in: correction, after: wrong.lead).contains(wrong.real), "\(correction)")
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

    @Test("A key with no match in the value of a variable is refused by the gate, and the correction names the key")
    func variableKeyWithNoMatchIsRefused() async throws {
        try await Self.withFixture { graph in
            let document = "mutation ($input: AddTaskInput!) { addTask(input: $input) { id } }"
            let input: Map = ["title": "x", "zzz": 1]
            let response = try await KanbanGraphTests.execute(document, variables: ["input": input], on: graph)
            let errors = try NameRewriteTests.errors(of: response)
            let extensions = try #require(errors.first?["extensions"] as? [String: Any], "\(response)")
            #expect(extensions["code"] as? String == GraphQLFieldDenial.cannotCheckCode, "\(response)")
            #expect((extensions["correction"] as? String)?.contains("\"zzz\"") == true, "\(response)")
        }
    }
}
