import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the names of the Trash (decision of the user, 2026-12-07): `trash<Noun>` moves a node to the Trash,
/// `restore<Noun>` puts it back, and each other name of the two reaches the same write. The filter key `trashed` shows
/// the Trash, and the virtual tag `TRASHED` marks a task in the Trash.
///
/// Each test uses the fixture logs of ``KanbanGraphTests``: the board, the column `todo`, and one task in `todo`.
@Suite("Trash: the names of trash and restore, and the filter key trashed", .watcherBudget)
struct TrashTests {
    /// The selection of a field that gives the time when the node went to the Trash.
    private static let trashedSelection = "{ trashedAt }"

    /// The filter that shows the Trash.
    private static let trashFilter = "is:trashed"

    /// The selection of a field that gives the trash id and the version of a node.
    private static let trashIDSelection = "{ trashID version }"

    /// The page size of a list that must give each task of the fixture.
    private static let fullPageSize = 10

    /// Each name that moves one task to the Trash: the canonical name, its aliases, and the verbs that reach it.
    static let trashTaskNames = ["trashTask", "removeTask", "deleteTask", "rmTask", "delTask"]

    /// Each name that puts one task back from the Trash: the canonical name and the verbs that reach it.
    static let restoreTaskNames = [
        "restoreTask", "untrashTask", "putBackTask", "undeleteTask", "unarchiveTask", "recoverTask",
    ]

    /// Each name that moves a list of tasks to the Trash.
    static let trashTasksNames = ["trashTasks", "removeTasks", "deleteTasks", "rmTasks", "delTasks"]

    /// Each name that puts a list of tasks back from the Trash.
    static let restoreTasksNames = ["restoreTasks", "untrashTasks", "undeleteTasks", "unarchiveTasks", "recoverTasks"]

    /// The virtual tag of a task in the Trash.
    private static let trashedTag = "TRASHED"

    /// The slug of the actor that the test of the other nouns adds.
    private static let actorSlug = "alice"

    /// The slug of the empty column that the test of the other nouns adds.
    private static let emptyColumn = "qa"

    /// The slug of the tag that the test of the other nouns adds.
    private static let tagSlug = "bug"

    // MARK: - Helpers

    /// The JSON object of a node in the Trash that selects only `trashedAt`: the fixed time of the test call.
    static let trashedJSON = #"{"trashedAt":"\#(KanbanGraphTests.time.rfc3339)"}"#

    /// Makes the expected response of one trash mutation that selects only `trashedAt`.
    ///
    /// - Parameter mutation: The name of the mutation, for example `trashComment`.
    /// - Returns: The response JSON text, without the transaction.
    static func trashedResponse(of mutation: String) -> String {
        #"{"data":{"\#(mutation)":\#(trashedJSON)}}"#
    }

    /// Makes the JSON object of a live node that selects one text property and `trashedAt`.
    ///
    /// The response sorts the keys, so the property must sort before `trashedAt`, as `body`, `name` and `title` do.
    ///
    /// - Parameters:
    ///   - value: The value of the property.
    ///   - property: The name of the property. The default is `name`.
    /// - Returns: The JSON object, with `trashedAt` null.
    static func liveJSON(_ value: String, as property: String = "name") -> String {
        #"{"\#(property)":"\#(value)","trashedAt":null}"#
    }

    /// Makes the expected response of one mutation that gives a live node, for example a restore.
    ///
    /// - Parameters:
    ///   - mutation: The name of the mutation, for example `restoreColumn`.
    ///   - value: The value of the property that the mutation selects with `trashedAt`.
    ///   - property: The name of the property. The default is `name`.
    /// - Returns: The response JSON text, without the transaction.
    static func liveResponse(of mutation: String, _ value: String, as property: String = "name") -> String {
        #"{"data":{"\#(mutation)":\#(liveJSON(value, as: property))}}"#
    }

    /// Makes a field of a list mutation that names one task in its list field.
    ///
    /// - Parameters:
    ///   - name: The name of the mutation, for example `trashTasks`.
    ///   - task: The ULID of the task.
    ///   - key: The name of the list field as the call writes it. The default is the canonical `ids`.
    /// - Returns: The field.
    private static func listField(_ name: String, of task: ULID, key: String = "ids") -> String {
        #"\#(name)(input: { \#(key): ["\#(AddUpdateTaskTests.sigilRef(of: task))"] }) { id }"#
    }

    /// Makes a query of one page of the tasks of the board that a filter selects.
    ///
    /// - Parameters:
    ///   - filter: The filter.
    ///   - size: The page size.
    ///   - cursor: The cursor of the page, or `nil` for the first page.
    /// - Returns: The query.
    private static func pageQuery(filtering filter: String, size: Int, after cursor: String? = nil) -> String {
        let after = cursor.map { cursor in #", after: "\#(cursor)""# } ?? ""
        return #"{ board { tasks(filter: "\#(filter)", first: \#(size)\#(after)) { items { id } nextCursor } } }"#
    }

    /// Gives the `tasks` page of the board of a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The task ULIDs of the page, and its next cursor.
    private static func page(in response: String) throws -> (tasks: [ULID], nextCursor: String?) {
        let page = try #require(KanbanGraphTests.object(named: "board", in: response)["tasks"] as? [String: Any])
        return (try AddUpdateTaskTests.taskULIDs(in: response), page["nextCursor"] as? String)
    }

    /// Adds two tasks to the fixture board, and moves the three tasks of the board to the Trash, one call for each
    /// task in board order. So the last task of the board is the newest task in the Trash.
    ///
    /// - Parameter directory: The temporary repo directory.
    /// - Returns: The engine, and the tasks in board order.
    private static func trashedBoard(in directory: TemporaryDirectory) async throws -> (KanbanGraph, [ULID]) {
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = AddUpdateTaskTests.mutation(
            of: "b: " + AddUpdateTaskTests.addTask(with: ""), "c: " + AddUpdateTaskTests.addTask(with: ""))
        _ = try await KanbanGraphTests.execute(setup, on: fixture.graph)
        let tasks = try await TaskOperationTests.listedTasks(on: fixture.graph)
        for task in tasks {
            _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: task), on: fixture.graph)
        }
        return (fixture.graph, tasks)
    }

    // MARK: - One task

    @Test("Each name of the trash of one task writes delete true", arguments: trashTaskNames)
    func trashTaskNameWritesDelete(name: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField(name, of: fixture.task), on: fixture.graph)
        #expect(try ColumnActorTests.lastPatch(of: .task(fixture.task), isDelete: true, in: directory))
    }

    @Test("trashTask gives the task with the time when it went to the Trash")
    func trashTaskGivesTrashedTime() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let field = TaskOperationTests.taskField("trashTask", of: fixture.task, selecting: Self.trashedSelection)
        let response = try await CommentTests.run(field, on: fixture.graph)
        #expect(KanbanGraphTests.withoutTransaction(response) == Self.trashedResponse(of: "trashTask"))
    }

    @Test("Each name of the restore of one task writes delete false", arguments: restoreTaskNames)
    func restoreTaskNameWritesUndelete(name: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        _ = try await CommentTests.run(TaskOperationTests.taskField(name, of: fixture.task), on: fixture.graph)
        #expect(try ColumnActorTests.lastPatch(of: .task(fixture.task), isDelete: false, in: directory))
    }

    // MARK: - A list of tasks

    @Test("Each name of the trash of a list of tasks writes delete true", arguments: trashTasksNames)
    func trashTasksNameWritesDelete(name: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(Self.listField(name, of: fixture.task), on: fixture.graph)
        #expect(try ColumnActorTests.lastPatch(of: .task(fixture.task), isDelete: true, in: directory))
    }

    @Test("Each name of the restore of a list of tasks writes delete false", arguments: restoreTasksNames)
    func restoreTasksNameWritesUndelete(name: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(Self.listField("trashTasks", of: fixture.task), on: fixture.graph)
        _ = try await CommentTests.run(Self.listField(name, of: fixture.task), on: fixture.graph)
        #expect(try ColumnActorTests.lastPatch(of: .task(fixture.task), isDelete: false, in: directory))
    }

    @Test("id is an alias of ids in the input of the list forms", arguments: ["trashTasks", "restoreTasks"])
    func idReachesIds(name: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(Self.listField("trashTasks", of: fixture.task), on: fixture.graph)
        let field = Self.listField(name, of: fixture.task, key: "id")
        let response = try await KanbanGraphTests.execute(AddUpdateTaskTests.mutation(of: field), on: fixture.graph)
        let rewrite = #"{"from":"id","path":["\#(name)","input","id"],"to":"ids"}"#
        #expect(response.contains(rewrite), "\(response)")
    }

    /// Adds a node of each other noun to the fixture board: the empty column ``emptyColumn``, the tag ``tagSlug``, the
    /// actor ``actorSlug``, and a comment on the fixture task.
    ///
    /// - Parameter fixture: The engine and the fixture task.
    /// - Returns: The id of the comment.
    private static func addOtherNodes(to fixture: (graph: KanbanGraph, task: ULID)) async throws -> String {
        let setup = AddUpdateTaskTests.mutation(
            of: ColumnActorTests.addColumnField(named: emptyColumn),
            #"addTag(input: { name: "\#(tagSlug)" }) { id }"#,
            #"addActor(input: { name: "\#(actorSlug)" }) { id }"#,
            CommentTests.addComment(to: AddUpdateTaskTests.sigilRef(of: fixture.task))
        )
        let added = try KanbanGraphTests.data(of: await KanbanGraphTests.execute(setup, on: fixture.graph))
        return try #require((added["addComment"] as? [String: Any])?["id"] as? String)
    }

    // MARK: - The other nouns

    @Test(
        "rmTag, delComment, deleteColumn, and removeActor reach the trash of their noun",
        arguments: [
            ("rmTag", tagSlug), ("delComment", ""), ("deleteColumn", emptyColumn),
            ("removeActor", actorSlug),
        ]
    )
    func otherNounAliasReachesTrash(name: String, node: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let comment = try await Self.addOtherNodes(to: fixture)
        let field = CommentTests.nodeField(name, naming: node.isEmpty ? comment : node, selecting: Self.trashedSelection)
        let response = try await CommentTests.run(field, on: fixture.graph)
        #expect(try KanbanGraphTests.object(named: name, in: response)["trashedAt"] is String, "\(response)")
    }

    @Test(
        "untrashColumn, untrashComment, untrashTag, and untrashActor reach the restore of their noun",
        arguments: [
            ("untrashColumn", "trashColumn", emptyColumn), ("untrashComment", "trashComment", ""),
            ("untrashTag", "trashTag", tagSlug), ("untrashActor", "trashActor", actorSlug),
        ]
    )
    func otherNounUntrashReachesRestore(name: String, trash: String, node: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let comment = try await Self.addOtherNodes(to: fixture)
        let reference = node.isEmpty ? comment : node
        _ = try await CommentTests.run(CommentTests.nodeField(trash, naming: reference), on: fixture.graph)
        let field = CommentTests.nodeField(name, naming: reference, selecting: Self.trashedSelection)
        let response = try await CommentTests.run(field, on: fixture.graph)
        #expect(try KanbanGraphTests.object(named: name, in: response)["trashedAt"] is NSNull, "\(response)")
    }

    // MARK: - The filter key and the virtual tag

    /// The task lists that the Trash test pages through: the list of the board, and the list of the column `todo`.
    static let trashLists = [
        (path: ["tasks"], field: "tasks"),
        (path: ["column", "tasks"], field: #"column(id: "todo") { tasks"#),
    ]

    @Test(
        "is:trashed lists the Trash newest first, in pages of one task, and the cursor keeps the order",
        arguments: trashLists
    )
    func trashFilterGivesPagesNewestFirst(path: [String], field: String) async throws {
        let directory = try TemporaryDirectory()
        let (graph, tasks) = try await Self.trashedBoard(in: directory)
        var listed: [String] = []
        var cursor: String?
        repeat {
            let after = cursor.map { cursor in #", after: "\#(cursor)""# } ?? ""
            let close = field.contains("{") ? " }" : ""
            let page = try await TaskPageTests.page(
                at: path, of: #"\#(field)(filter: "\#(Self.trashFilter)", first: 1\#(after)) PAGE\#(close)"#,
                on: graph)
            listed += page.ids
            cursor = page.nextCursor
        } while cursor != nil && listed.count <= tasks.count
        #expect(listed == tasks.reversed().map { task in ColumnActorTests.id(of: .task(task)) })
    }

    @Test("A list that can show the Trash gives the Trash first, the newest first, and then the live tasks")
    func trashOrderPutsLiveTasksLast() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let add = AddUpdateTaskTests.mutation(of: AddUpdateTaskTests.addTask(with: ""))
        let added = try AddUpdateTaskTests.firstTask(in: await KanbanGraphTests.execute(add, on: fixture.graph))
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: added), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(
            Self.pageQuery(filtering: "is:trashed || not:trashed", size: Self.fullPageSize), on: fixture.graph)
        #expect(try Self.page(in: response).tasks == [added, fixture.task], "\(response)")
    }

    @Test("A task in the Trash gives its trashID: the id of the event that moved it to the Trash, which is its version")
    func trashedTaskGivesTrashID() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let field = TaskOperationTests.taskField("trashTask", of: fixture.task, selecting: Self.trashIDSelection)
        let task = try KanbanGraphTests.object(named: "trashTask", in: await CommentTests.run(field, on: fixture.graph))
        #expect(task["trashID"] as? String != nil)
        #expect(task["trashID"] as? String == task["version"] as? String)
    }

    @Test("A live task gives a null trashID, also after a restore")
    func restoredTaskGivesNullTrashID() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        let field = TaskOperationTests.taskField("restoreTask", of: fixture.task, selecting: Self.trashIDSelection)
        let response = try await CommentTests.run(field, on: fixture.graph)
        #expect(try KanbanGraphTests.object(named: "restoreTask", in: response)["trashID"] is NSNull, "\(response)")
    }

    @Test(
        "A list and a search that do not name trashed never show a task in the Trash",
        arguments: [
            "{ board { tasks { items { id } } } }",
            #"{ board { tasks(filter: "column:todo") { items { id } } } }"#,
            #"{ board { searchTasks(query: "parser") { items { task { id } } } } }"#,
            #"{ board { searchTasks(query: "parser", filter: "column:todo") { items { task { id } } } } }"#,
        ]
    )
    func plainListHidesTrash(query: String) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(query, on: fixture.graph)
        #expect(try AddUpdateTaskTests.taskULIDs(in: response).isEmpty, "\(response)")
    }

    @Test("The old key deleted is an unknown key, so is:deleted lists no task and names the key in unknownKeys")
    func deletedIsUnknownKey() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        _ = try await CommentTests.run(TaskOperationTests.taskField("trashTask", of: fixture.task), on: fixture.graph)
        let response = try await KanbanGraphTests.execute(
            #"{ board { tasks(filter: "is:deleted") { items { id } unknownKeys } } }"#, on: fixture.graph)
        let page = try #require(KanbanGraphTests.object(named: "board", in: response)["tasks"] as? [String: Any])
        #expect(page["unknownKeys"] as? [String] == ["deleted"], "\(response)")
    }

    @Test("A task in the Trash has the virtual tag TRASHED")
    func trashedTaskHasVirtualTag() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let field = TaskOperationTests.taskField("trashTask", of: fixture.task, selecting: "{ virtualTags }")
        let response = try await CommentTests.run(field, on: fixture.graph)
        let tags = try #require(KanbanGraphTests.object(named: "trashTask", in: response)["virtualTags"] as? [String])
        #expect(tags.contains(Self.trashedTag), "\(response)")
    }

    @Test("trashTask of an unknown id gives null for its field, and a second field that writes keeps its answer")
    func failedTrashKeepsOtherAnswer() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let document = AddUpdateTaskTests.mutation(
            of: CommentTests.nodeField("trashTask", naming: "^zzzzzzz"), ColumnActorTests.addColumnField(named: Self.emptyColumn))
        let response = try await KanbanGraphTests.execute(document, on: fixture.graph)
        let data = try KanbanGraphTests.data(of: response)
        #expect(data["trashTask"] is NSNull, "\(response)")
        #expect(data[Self.emptyColumn] as? [String: String] == ["id": ColumnActorTests.id(of: .column(slug: Self.emptyColumn))])
    }
}
