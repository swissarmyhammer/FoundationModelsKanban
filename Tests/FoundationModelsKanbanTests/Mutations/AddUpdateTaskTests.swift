import Foundation
import GraphQL
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests `addTask` and `updateTask` (plan.md §4.2, §5.5, §6, §6.1, §3.3 rule 6).
///
/// These tests are the GraphQL form of the Rust add and update tests (`task/add.rs`, `task/update.rs`, and the task,
/// tag, collection, and short id dispatch tests): field clear and no change, assignees, tags, dependencies, and no
/// partial write. Each test uses the fixture logs of ``KanbanGraphTests``: the board, the column `todo` with order 0,
/// and one task in `todo`. The `todo` column is the terminal column, so a test that needs a task that is not done
/// first adds the column ``doneColumn``.
///
/// The Rust tests of the scalar-or-array list input and of the `project` field are not ported: GraphQL types replace
/// the list forms, and tags replace projects (plan.md §11, §12 item 1).
@Suite("addTask and updateTask", .watcherBudget)
struct AddUpdateTaskTests {
    /// The title of a task that a test adds.
    static let title = "Write the guide"

    /// The new title of the fixture task in an update test.
    private static let newTitle = "Port the lexer"

    /// The body that a test gives to a task.
    private static let body = "- [ ] draft the guide\n"

    /// The variables that give ``body`` to the variable `$body`.
    private static let bodyVariables: [String: Map] = ["body": .string(body)]

    /// The name of a column with a lower order than `todo`.
    private static let backlogName = "Backlog"

    /// The order of ``backlogName``: less than the order 0 of `todo`.
    private static let backlogOrder = -1

    /// The slug of ``backlogName``.
    private static let backlogSlug = "backlog"

    /// The name of a column that a test adds after `todo`.
    private static let doingName = "Doing"

    /// The slug of ``doingName``.
    private static let doingSlug = "doing"

    /// The slug of the column that ``doneColumn`` adds.
    private static let doneSlug = "done"

    /// The mutation field that adds a terminal column after `todo`, so that a task in `todo` is not done.
    static let doneColumn = #"addColumn(input: { name: "Done" }) { id }"#

    /// The slug of the first actor that a test adds.
    static let alice = "alice"

    /// The slug of the second actor that a test adds.
    static let bob = "bob"

    /// The mutation fields that add the actors ``alice`` and ``bob``.
    static let addActors = #"a: addActor(input: { name: "\#(alice)" }) { id } "#
        + #"b: addActor(input: { name: "\#(bob)" }) { id }"#

    /// The two fields that ``addActors`` gives in the `data` object of a response, with no braces around them.
    static let addedActorsJSON = #""a":\#(actorIDJSON(alice)),"b":\#(actorIDJSON(bob))"#

    /// A ref that names no actor.
    static let unknownActor = "nobody"

    /// A tag name with a space and capitals.
    private static let tagName = "Bug Fix"

    /// The stored name of ``tagName``: the tag name rule changes the space to `_`.
    private static let storedTagName = "Bug_Fix"

    /// The slug of ``tagName``.
    private static let tagSlug = "bug-fix"

    /// The slug of a tag that only a body marker names.
    static let markerSlug = "ui"

    /// The slug of a body marker tag that sorts before ``zetaSlug``.
    static let alphaSlug = "alpha"

    /// The slug of an edge tag that sorts after ``alphaSlug``.
    static let zetaSlug = "zeta"

    /// The slug of a tombstoned tag of the fixture.
    private static let oldSlug = "old"

    /// The tag names that the first update of the tag change test adds.
    private static let firstTags = ["red", "green"]

    /// The tag name that the second update of the tag change test adds. The board has no tag with this name.
    private static let addedTag = "blue"

    /// The tag name of ``firstTags`` that the second update of the tag change test removes.
    private static let removedTag = "red"

    /// The tag name of ``firstTags`` that the tag change test keeps.
    private static let keptTag = "green"

    /// The selection of a task field that gives the name of each tag.
    private static let tagsSelection = "{ tags { name } }"

    /// The selection of a task field that gives the body and the name of each tag.
    private static let bodyTagsSelection = "{ body tags { name } }"

    /// Each pair of tag names of the tag conflict test: the name in `addTags` and the name in `removeTags`. The two
    /// names of a pair name one tag.
    static let conflictingTagNames: [(added: String, removed: String)] = [
        ("bug", "bug"),
        ("Bug", "bug"),
        ("Bug", "tag/bug"),
        ("tag/bug", "BUG"),
        ("Bug", ColumnActorTests.id(of: TagMutationTests.bugTag)),
    ]

    /// The tag name that the tag name with a `/` test removes.
    private static let backendTag = "backend"

    /// A tag name with a `/`. It is a name, not a ref, so its id is ``areaBackendID``, not ``backendTag``. The tag
    /// rule keeps the `/`, and the id percent-encodes it; the old slug rule gave `area-backend`.
    private static let areaBackendName = "area/backend"

    /// The id of ``areaBackendName``.
    private static let areaBackendID = "area%2Fbackend"

    /// A name that gives an empty slug.
    private static let emptySlugName = "---"

    /// A text that is not a valid ordinal.
    static let invalidOrdinal = "zz"

    /// The full URI of a task of a different board.
    private static let remoteTask = "kanban://github.com/o/other/task/01K6X2ABCDEFGHJKMNPQRSTVWX"

    /// A board key from a remote, with its host in mixed case. The key of the board is the same text with the host
    /// in lowercase.
    private static let mixedCaseKey = "GitHub.com/acme/kanban"

    /// A ref that names no task.
    static let unknownTask = "^zzzzzzz"

    /// The selection of a mutation field that gives only the id.
    static let idSelection = "{ id }"

    /// The number of extra ULIDs that the scripted source of the mint test gives for the event ids.
    private static let spareULIDCount = 8

    /// The ordinal of a task that a test adds to `todo`: after the first ordinal of the fixture task.
    private static let nextOrdinal = Ordinal(after: .first)

    /// The `set` part of the patch of a task that a test adds to `todo` with no other field.
    private static let addedValues: [String: PatchValue] = [
        PropertyName.title: .string(title),
        PropertyName.column: .ref(.local(KanbanGraphTests.todoColumn)),
        PropertyName.ordinal: .string(nextOrdinal.value),
    ]

    /// A form of a ref to a task of this board that is not a short form.
    enum LocalTaskRefForm: CaseIterable, Sendable {
        /// The full URI of the task, with the key of this board.
        case uri

        /// The stored local form `task/<ULID>`, as the log stores it (divergence.md R18).
        case storedLocalRef

        /// Gives the ref of a task in this form.
        ///
        /// - Parameter task: The ULID of the task.
        /// - Returns: The ref text.
        func reference(to task: ULID) -> String {
            switch self {
            case .uri: AddUpdateTaskTests.id(of: task)
            case .storedLocalRef: LocalRef.task(task).description
            }
        }
    }

    // MARK: - Helpers

    /// Makes a mutation document from its fields.
    ///
    /// - Parameter fields: The mutation fields, each with its selection.
    /// - Returns: The document.
    static func mutation(of fields: String...) -> String {
        mutation(of: fields)
    }

    /// Makes a mutation document from a list of fields.
    ///
    /// - Parameter fields: The mutation fields, each with its selection.
    /// - Returns: The document.
    static func mutation(of fields: [String]) -> String {
        "mutation { \(fields.joined(separator: " ")) }"
    }

    /// Makes a mutation document with the variable `$body` from its fields.
    ///
    /// - Parameter fields: The mutation fields, each with its selection.
    /// - Returns: The document.
    static func bodyMutation(of fields: String...) -> String {
        "mutation($body: String) { \(fields.joined(separator: " ")) }"
    }

    /// Makes an `addTask` field with the title ``title``.
    ///
    /// - Parameters:
    ///   - input: The other fields of the `input` object, or `""` for none.
    ///   - selection: The selection of the field.
    /// - Returns: The field.
    static func addTask(with input: String, selecting selection: String = idSelection) -> String {
        #"addTask(input: { title: "\#(title)", \#(input) }) \#(selection)"#
    }

    /// Makes an `updateTask` field.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task. The field names it by `^` and the short id.
    ///   - input: The other fields of the `input` object, or `""` for none.
    ///   - selection: The selection of the field.
    /// - Returns: The field.
    static func updateTask(
        _ task: ULID,
        with input: String,
        selecting selection: String = idSelection
    ) -> String {
        #"updateTask(input: { id: "\#(sigilRef(of: task))", \#(input) }) \#(selection)"#
    }

    /// Makes the `dependsOn` part of an `input` object with one task.
    ///
    /// - Parameter task: The ULID of the task. The input names it by `^` and the short id.
    /// - Returns: The `input` field.
    static func dependsOn(_ task: ULID) -> String {
        #"dependsOn: ["\#(sigilRef(of: task))"]"#
    }

    /// Gives the `^` short id ref of a task or a comment.
    ///
    /// - Parameter task: The ULID of the task or the comment.
    /// - Returns: The ref, for example `^ajv8v4t`.
    static func sigilRef(of task: ULID) -> String {
        QueryFixture.sigilRef(of: task.ulidString)
    }

    /// Gives the full URI of a task of the fixture board.
    ///
    /// - Parameter task: The ULID of the task.
    /// - Returns: The URI text.
    private static func id(of task: ULID) -> String {
        ColumnActorTests.id(of: .task(task))
    }

    /// Gives the JSON object that the selection ``idSelection`` gives in a response for a node of the fixture board.
    ///
    /// - Parameter ref: The local ref of the node.
    /// - Returns: The JSON object text, for example `{"id":"kanban://…/task/…"}`.
    static func idJSON(of ref: LocalRef) -> String {
        #"{"id":"\#(ColumnActorTests.id(of: ref))"}"#
    }

    /// Gives the JSON object that the selection ``idSelection`` gives in a response for an actor of the fixture board.
    ///
    /// - Parameter slug: The slug of the actor, for example ``alice``.
    /// - Returns: The JSON object text, for example `{"id":"kanban://…/actor/alice"}`.
    static func actorIDJSON(_ slug: String) -> String {
        idJSON(of: .actor(slug: slug))
    }

    /// Gives the full URI of a task of the fixture board of ``makeRemoteKeyFixture(in:)``, with the host of the key
    /// in mixed case.
    ///
    /// - Parameter task: The ULID of the task.
    /// - Returns: The URI text.
    private static func mixedCaseID(of task: ULID) -> String {
        NodeURI(boardKey: mixedCaseKey, ref: .task(task)).description
    }

    /// Gives the board key of ``mixedCaseKey`` from its remote: the host is in lowercase.
    ///
    /// - Parameter root: The root directory of the repo. The key does not use it.
    /// - Returns: The key.
    /// - Throws: ``BoardKeyError/invalidRemoteURL(url:)`` when the remote is not valid.
    @Sendable
    private static func remoteKey(ofRepoAt root: URL) throws(BoardKeyError) -> BoardKey {
        try BoardKey(remoteURL: "https://\(mixedCaseKey)")
    }

    /// Writes the fixture logs to a temporary repo, and makes an engine whose board key comes from the remote of
    /// ``mixedCaseKey``.
    ///
    /// - Parameter directory: The temporary repo directory.
    /// - Returns: The engine, and the ULID of the fixture task.
    private static func makeRemoteKeyFixture(
        in directory: TemporaryDirectory
    ) throws -> (graph: KanbanGraph, task: ULID) {
        try ColumnActorTests.makeFixtureGraph(in: directory, readingKeyWith: remoteKey(ofRepoAt:))
    }

    /// Gives the ULID of each task URI in a response, in the order of the response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The ULIDs.
    static func taskULIDs(in response: String) throws -> [ULID] {
        try response.matches(of: #/task\/([0-9A-Z]{26})/#).map { match in
            try #require(ULID(ulidString: String(match.output.1)))
        }
    }

    /// Gives the ULID of the first task URI in a response.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The ULID.
    static func firstTask(in response: String) throws -> ULID {
        try #require(try taskULIDs(in: response).first)
    }

    /// Gives the `^` short id ref of the first task URI in a response.
    ///
    /// - Parameter response: The response JSON text, or the full URI of a task.
    /// - Returns: The ref, for example `^ajv8v4t`.
    /// - Throws: An error when the text holds no task URI.
    static func firstTaskRef(in response: String) throws -> String {
        sigilRef(of: try firstTask(in: response))
    }

    /// Gives the ULID of the fixture task. The fixture logs are deterministic, so a write to a new directory gives
    /// the same ULID as the fixture of each test.
    ///
    /// - Returns: The ULID.
    static func fixtureTask() throws -> ULID {
        try fixtureTask(in: TestFolderRoot.folder(of: .temporaryDirectories))
    }

    /// Gives the ULID of the fixture task, and writes the fixture in a new temporary directory in a parent folder.
    ///
    /// The directory stays alive until the write ends, and is removed at the return. A temporary value with no
    /// binding ends just after its `url` is read: its `deinit` removes the empty directory, the fixture write makes
    /// the directory again, and nothing removes it.
    ///
    /// - Parameter parent: The folder that holds the temporary directory of the fixture.
    /// - Returns: The ULID.
    /// - Throws: An error when the directory or the fixture cannot be made.
    static func fixtureTask(in parent: URL) throws -> ULID {
        let directory = try TemporaryDirectory(in: parent)
        defer { withExtendedLifetime(directory) {} }
        return try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
    }

    /// Gives the last patch of the log of a task.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - directory: The temporary repo directory.
    /// - Returns: The patch, or `nil` when the task has no log.
    static func lastPatch(of task: ULID, in directory: TemporaryDirectory) throws -> PatchInput? {
        try ColumnActorTests.patches(of: .task(task), in: directory).last
    }

    /// Gives the stored refs of actors.
    ///
    /// - Parameter slugs: The slugs of the actors.
    /// - Returns: The local refs.
    static func actorRefs(_ slugs: String...) -> [StoredRef] {
        slugs.map { slug in .local(.actor(slug: slug)) }
    }

    /// Gives the stored refs of tags.
    ///
    /// - Parameter slugs: The slugs of the tags.
    /// - Returns: The local refs.
    static func tagRefs(_ slugs: String...) -> [StoredRef] {
        slugs.map { slug in .local(.tag(slug: slug)) }
    }

    /// A list field of the tags of an `updateTask` input.
    enum TagListField: String {
        /// The tags that the update adds.
        case addTags

        /// The tags that the update removes.
        case removeTags
    }

    /// Makes the `addTags` or the `removeTags` part of an `updateTask` input.
    ///
    /// - Parameters:
    ///   - field: The list field.
    ///   - tags: The tag names.
    /// - Returns: The `input` field.
    static func tagListInput(_ field: TagListField, _ tags: [String]) -> String {
        "\(field.rawValue): \(list(of: tags))"
    }

    /// Makes the `addTags` and the `removeTags` parts of an `updateTask` input.
    ///
    /// - Parameters:
    ///   - added: The tag names of `addTags`.
    ///   - removed: The tag names of `removeTags`.
    /// - Returns: The `input` fields.
    static func tagChangeInput(adding added: [String], removing removed: [String]) -> String {
        "\(tagListInput(.addTags, added)), \(tagListInput(.removeTags, removed))"
    }

    /// Gives the response JSON of one `updateTask` field.
    ///
    /// - Parameter fields: The fields of the task object, with no braces around them.
    /// - Returns: The JSON text.
    private static func updateTaskData(_ fields: String) -> String {
        #"{"data":{"updateTask":{\#(fields)}}}"#
    }

    /// Gives the `tags` field of a task object as ``tagsSelection`` selects it.
    ///
    /// - Parameter names: The tag names, in the order of the response.
    /// - Returns: The JSON field, with no braces around it.
    private static func tagsJSON(_ names: [String]) -> String {
        let tags = names.map { name in #"{"name":"\#(name)"}"# }
        return #""tags":[\#(tags.joined(separator: ","))]"#
    }

    /// Runs a first document, then one `updateTask` field, on a new engine of the fixture repo.
    ///
    /// - Parameters:
    ///   - first: The document that runs first.
    ///   - variables: The values of the variables of the first document. The default is no variables.
    ///   - task: The task that the `updateTask` field changes.
    ///   - change: The fields of the `input` object of the `updateTask` field.
    ///   - selection: The selection of the `updateTask` field. The default is ``tagsSelection``.
    ///   - directory: The temporary repo directory.
    /// - Returns: The response JSON text of the `updateTask` field, with no `transaction` extension.
    private static func updatedTaskJSON(
        after first: String,
        with variables: [String: Map] = [:],
        updating task: ULID,
        by change: String,
        selecting selection: String = tagsSelection,
        in directory: TemporaryDirectory
    ) async throws -> String {
        let response = try await respond(
            after: first,
            with: variables,
            to: mutation(of: updateTask(task, with: change, selecting: selection)),
            in: directory
        )
        return KanbanGraphTests.withoutTransaction(response)
    }

    /// Adds tags to the fixture task, then runs one `updateTask` field with one tag in `addTags` and one tag in
    /// `removeTags`.
    ///
    /// - Parameters:
    ///   - task: The fixture task.
    ///   - first: The tag names that the first update adds.
    ///   - added: The tag name of `addTags` of the second update.
    ///   - removed: The tag name of `removeTags` of the second update.
    ///   - directory: The temporary repo directory.
    /// - Returns: The patches of the task that the second update wrote.
    private static func changeTags(
        of task: ULID,
        after first: [String],
        adding added: String,
        removing removed: String,
        in directory: TemporaryDirectory
    ) async throws -> [PatchInput] {
        _ = try await respond(
            after: mutation(of: updateTask(task, with: tagListInput(.addTags, first))),
            to: mutation(of: updateTask(task, with: tagChangeInput(adding: [added], removing: [removed]))),
            in: directory
        )
        return try lastTransactionPatches(of: task, in: directory)
    }

    /// Gives the patches of a task of an update that adds one tag and removes one tag.
    ///
    /// - Parameters:
    ///   - task: The task.
    ///   - added: The slug of the tag that the update adds.
    ///   - removed: The slug of the tag that the update removes.
    /// - Returns: The add patch, then the remove patch.
    private static func tagChangePatches(
        of task: ULID,
        adding added: String,
        removing removed: String
    ) throws -> [PatchInput] {
        try [
            PatchInput(node: .task(task), add: [PropertyName.tags: tagRefs(added)]),
            PatchInput(node: .task(task), remove: [PropertyName.tags: tagRefs(removed)]),
        ]
    }

    /// Gives the fixture task the body ``TaskOperationTests/markedBody`` and tags, then runs `updateTask` with
    /// `removeTags`. Expects that the update removes the marker ``markerSlug`` from the body, removes the tag edge,
    /// and keeps the other tags.
    ///
    /// - Parameters:
    ///   - removed: The tag names of `removeTags`.
    ///   - added: The tag names that the first update adds.
    ///   - edge: The slug of the tag edge that the update removes.
    ///   - kept: The tag names that the task keeps.
    private static func expectRemoveTags(
        _ removed: [String],
        afterAdding added: [String],
        removingEdgeOf edge: String,
        keeping kept: [String]
    ) async throws {
        let directory = try TemporaryDirectory()
        let task = try fixtureTask()
        let first = updateTask(task, with: "body: $body, \(tagListInput(.addTags, added))")
        let response = try await updatedTaskJSON(
            after: bodyMutation(of: first),
            with: TaskOperationTests.markedBodyVariables,
            updating: task,
            by: tagListInput(.removeTags, removed),
            selecting: bodyTagsSelection,
            in: directory
        )
        let body = TaskOperationTests.jsonText(of: TaskOperationTests.unmarkedBody)
        #expect(response == updateTaskData(#""body":"\#(body)","# + tagsJSON(kept)))
        let expected = try PatchInput(
            node: .task(task),
            remove: [PropertyName.tags: tagRefs(edge)],
            edit: markerRemoveEdit
        )
        #expect(try lastTransactionPatches(of: task, in: directory) == [expected])
    }

    /// Runs `updateTask` with a tag name in `addTags` and a name of the same tag in `removeTags`, and expects
    /// `INVALID_TASK` that names the tag of `addTags`. The `addTags` list also has ``addedTag``, which is not in
    /// `removeTags`. The helper expects that the update writes nothing.
    ///
    /// - Parameters:
    ///   - task: The fixture task.
    ///   - added: The tag name in `addTags`.
    ///   - removed: The tag name in `removeTags`.
    ///   - setup: The document that runs before the update.
    private static func expectConflictingTagChange(
        of task: ULID,
        adding added: String,
        removing removed: String,
        after setup: String
    ) async throws {
        let change = tagChangeInput(adding: [added, addedTag], removing: [removed])
        let error = try await ColumnActorTests.failure(
            of: mutation(of: updateTask(task, with: change)),
            after: setup,
            in: try TemporaryDirectory()
        )
        #expect(error == .conflictingTagChange(tags: [added]))
        #expect(error.code == "INVALID_TASK")
    }

    /// Runs two documents, one after the other, on a new engine of the fixture repo. Each document is one
    /// transaction.
    ///
    /// - Parameters:
    ///   - first: The document that runs first.
    ///   - variables: The values of the variables of the first document. The default is no variables.
    ///   - second: The document that runs second.
    ///   - directory: The temporary repo directory.
    /// - Returns: The response JSON text of the second document.
    private static func respond(
        after first: String,
        with variables: [String: Map] = [:],
        to second: String,
        in directory: TemporaryDirectory
    ) async throws -> String {
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        _ = try await KanbanGraphTests.execute(first, variables: variables, on: graph)
        return try await KanbanGraphTests.execute(second, on: graph)
    }

    /// The body edit that removes the marker of ``TaskOperationTests/markedBody``.
    private static var markerRemoveEdit: PatchEdit {
        PatchEdit(body: ReplayTests.diff(from: TaskOperationTests.markedBody, to: TaskOperationTests.unmarkedBody))
    }

    /// Gives the patches of a task that the last transaction of its log wrote.
    ///
    /// - Parameters:
    ///   - task: The ULID of the task.
    ///   - directory: The temporary repo directory.
    /// - Returns: The patches, in the order of their events.
    static func lastTransactionPatches(of task: ULID, in directory: TemporaryDirectory) throws -> [PatchInput] {
        let events = try BoardMutationTests.events(of: .task(task), inRepoAt: directory.url)
        let last = try #require(events.last).txn
        return events.filter { event in event.txn == last }.map(\.patch)
    }

    /// Gives a GraphQL list of string values.
    ///
    /// - Parameter values: The values.
    /// - Returns: The list text, for example `["a", "b"]`.
    static func list(of values: [String]) -> String {
        "[" + values.map { value in #""\#(value)""# }.joined(separator: ", ") + "]"
    }

    /// Runs a setup document that adds tasks on an engine, and gives the ULIDs of the added tasks.
    ///
    /// - Parameters:
    ///   - setup: The setup document.
    ///   - graph: The engine.
    /// - Returns: The ULID of each task URI of the response, in the order of the response.
    static func addedTasks(by setup: String, on graph: KanbanGraph) async throws -> [ULID] {
        try taskULIDs(in: await KanbanGraphTests.execute(setup, on: graph))
    }

    /// Runs a dependency cycle test: the setup adds a task that depends on the fixture task, and the mutation that
    /// the closure makes from the added task closes the cycle.
    ///
    /// - Parameters:
    ///   - directory: The temporary repo directory.
    ///   - closeCycle: Gives the `updateTask` input of the fixture task from the added task.
    /// - Returns: The error of the mutation, and the path that the error must give.
    private static func cycleFailure(
        in directory: TemporaryDirectory,
        closingWith closeCycle: @escaping (ULID) -> String
    ) async throws -> (error: KanbanError, expected: KanbanError) {
        let task = try fixtureTask()
        let setup = mutation(of: addTask(with: dependsOn(task)))
        var dependent: ULID?
        let error = try await ColumnActorTests.failure(after: setup, in: directory) { setupResponse in
            let added = try firstTask(in: setupResponse)
            dependent = added
            return mutation(of: updateTask(task, with: closeCycle(added)))
        }
        let other = try #require(dependent)
        let path = [sigilRef(of: task), sigilRef(of: other), sigilRef(of: task)]
        return (error, .dependencyCycle(path: path))
    }

    @Test("fixtureTask removes the temporary directory that it writes the fixture in")
    func fixtureTaskLeavesNoDirectory() throws {
        let parent = try TemporaryDirectory()
        _ = try Self.fixtureTask(in: parent.url)
        #expect(try FileManager.default.contentsOfDirectory(atPath: parent.url.path).isEmpty)
    }

    // MARK: - addTask

    @Test("addTask returns the new task with id, shortId, ready, and blockedBy, and writes one task patch")
    func addTaskReturnsNewTask() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let selection = "{ id shortId title ordinal ready blockedBy { id } column { name } }"
        let response = try await KanbanGraphTests.execute(
            Self.mutation(of: Self.addTask(with: "", selecting: selection)),
            on: fixture.graph
        )
        let task = try Self.firstTask(in: response)
        #expect(ShortID(of: task) != ShortID(of: fixture.task))
        let json = #"{"blockedBy":[],"column":{"name":"\#(KanbanGraphTests.todoName)"},"#
            + #""id":"\#(Self.id(of: task))","ordinal":"\#(Self.nextOrdinal.value)","ready":true,"#
            + #""shortId":"\#(ShortID(of: task).value)","title":"\#(Self.title)"}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":\#(json)}}"#)
        let expected = try PatchInput(node: .task(task), set: Self.addedValues)
        #expect(try ColumnActorTests.patches(of: .task(task), in: directory) == [expected])
    }

    @Test("addTask with no column puts the task in the column with the minimum order")
    func addTaskUsesFirstColumn() async throws {
        let directory = try TemporaryDirectory()
        let backlog = #"addColumn(input: { name: "\#(Self.backlogName)", order: \#(Self.backlogOrder) }) "#
            + Self.idSelection
        let mutation = Self.mutation(of: backlog, Self.addTask(with: "", selecting: "{ column { name } }"))
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let column = Self.idJSON(of: .column(slug: Self.backlogSlug))
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"addColumn":\#(column),"addTask":{"column":{"name":"\#(Self.backlogName)"}}}}"#
        )
    }

    @Test("addTask with a column puts the task in that column")
    func addTaskUsesGivenColumn() async throws {
        let directory = try TemporaryDirectory()
        let doing = #"addColumn(input: { name: "\#(Self.doingName)" }) { id }"#
        let add = Self.addTask(with: #"column: "\#(Self.doingSlug)""#, selecting: "{ column { name } }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: doing, add), onFixtureIn: directory)
        let column = Self.idJSON(of: .column(slug: Self.doingSlug))
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"addColumn":\#(column),"addTask":{"column":{"name":"\#(Self.doingName)"}}}}"#
        )
    }

    @Test("addTask with a column that does not exist gives NOT_FOUND and writes nothing")
    func addTaskUnknownColumn() async throws {
        let directory = try TemporaryDirectory()
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.addTask(with: #"column: "qa""#)),
            in: directory
        )
        #expect(error == .notFound(type: .column, reference: "qa"))
    }

    @Test("addTask on a board with no live column gives NOT_FOUND and writes no task")
    func addTaskOnBoardWithNoColumn() async throws {
        let directory = try TemporaryDirectory()
        let log = EventLog(repositoryAt: directory.url)
        var ids = FixedULIDSource(at: ReplayTests.date(atStep: .zero))
        let board = try PatchInput(node: .board, set: [PropertyName.name: .string(KanbanGraphTests.boardName)])
        try KanbanGraphTests.append(board, mintingFrom: &ids, to: log)
        var session = try await CommitTests.makeSession(of: log)
        let add = Self.mutation(of: Self.addTask(with: ""))
        let result = try await ColumnActorTests.result(of: add, in: &session)
        #expect(result.errors.first?.originalError as? KanbanError == .notFound(type: .column, reference: ""))
        #expect(try BoardMutationTests.storedRefs(inRepoAt: directory.url) == [.board])
    }

    @Test("Two tasks added in one call get increasing ordinals at the end of the column")
    func addTasksAppendInOrder() async throws {
        let directory = try TemporaryDirectory()
        let mutation = Self.mutation(
            of: "first: " + Self.addTask(with: "", selecting: "{ ordinal }"),
            "second: " + Self.addTask(with: "", selecting: "{ ordinal }")
        )
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let second = Ordinal(after: Self.nextOrdinal)
        let json = #"{"first":{"ordinal":"\#(Self.nextOrdinal.value)"},"#
            + #""second":{"ordinal":"\#(second.value)"}}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":\#(json)}"#)
    }

    @Test("addTask with an ordinal stores that ordinal")
    func addTaskWithOrdinal() async throws {
        let directory = try TemporaryDirectory()
        let ordinal = Ordinal(before: .first).value
        let add = Self.addTask(with: #"ordinal: "\#(ordinal)""#, selecting: "{ ordinal }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":{"ordinal":"\#(ordinal)"}}}"#)
    }

    @Test("addTask with an ordinal that is not valid gives INVALID_ORDINAL and writes nothing")
    func addTaskInvalidOrdinal() async throws {
        let directory = try TemporaryDirectory()
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.addTask(with: #"ordinal: "\#(Self.invalidOrdinal)""#)),
            in: directory
        )
        #expect(error == .invalidOrdinal(ordinal: Self.invalidOrdinal))
    }

    @Test("addTask with a body writes one edit patch with the diff from the empty text")
    func addTaskWithBody() async throws {
        let directory = try TemporaryDirectory()
        let response = try await ColumnActorTests.respond(
            to: Self.bodyMutation(of: Self.addTask(with: "body: $body")),
            with: Self.bodyVariables,
            onFixtureIn: directory
        )
        let task = try Self.firstTask(in: response)
        let edit = PatchEdit(body: ReplayTests.diff(from: "", to: Self.body))
        let expected = try PatchInput(node: .task(task), set: Self.addedValues, edit: edit)
        #expect(try ColumnActorTests.patches(of: .task(task), in: directory) == [expected])
    }

    @Test("addTask with U+2028, U+2029 and U+0085 in the title and the body gives the same text after a new load")
    func addTaskKeepsUnicodeBreaksAfterNewLoad() async throws {
        let directory = try TemporaryDirectory()
        let text = EventLogTests.unicodeBreakText
        let response = try await ColumnActorTests.respond(
            to: "mutation($title: String!, $body: String) { addTask(input: { title: $title, body: $body }) { id } }",
            with: ["title": .string(text), "body": .string(text)],
            onFixtureIn: directory
        )
        let task = try Self.firstTask(in: response)
        let query = #"{ board { task(id: "\#(Self.sigilRef(of: task))") { title body } } }"#
        let read = try await KanbanGraphTests.execute(query, on: KanbanGraphTests.makeGraph(at: directory.url))
        let expected: NSDictionary = ["data": ["board": ["task": ["title": text, "body": text]]]]
        #expect(NSDictionary(dictionary: try KanbanGraphTests.object(of: read)) == expected)
    }

    // MARK: - addTask assignees

    @Test("addTask with assignees adds the assignee edges")
    func addTaskWithAssignees() async throws {
        let directory = try TemporaryDirectory()
        let input = "assignees: \(Self.list(of: [Self.alice, Self.bob]))"
        let mutation = Self.mutation(of: Self.addActors, Self.addTask(with: input))
        let task = try Self.firstTask(in: await ColumnActorTests.respond(to: mutation, onFixtureIn: directory))
        let expected = try PatchInput(
            node: .task(task),
            set: Self.addedValues,
            add: [PropertyName.assignees: Self.actorRefs(Self.alice, Self.bob)]
        )
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("addTask with an assignee that is not an actor gives ACTOR_NOT_FOUND and writes nothing")
    func addTaskUnknownAssignee() async throws {
        let directory = try TemporaryDirectory()
        let input = "assignees: \(Self.list(of: [Self.alice, Self.unknownActor]))"
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.addTask(with: input)),
            after: Self.mutation(of: Self.addActors),
            in: directory
        )
        #expect(error == .actorNotFound(reference: Self.unknownActor))
    }

    @Test("addTask with no assignee and a session actor that the call makes assigns nobody")
    func addTaskSkipsNewSessionActor() async throws {
        let directory = try TemporaryDirectory()
        let mutation = Self.mutation(of: Self.addTask(with: "", selecting: "{ assignees { id } }"))
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":{"assignees":[]}}}"#)
        #expect(try BoardMutationTests.storedRefs(inRepoAt: directory.url).contains(ReplayTests.actor))
    }

    @Test("addTask with no assignee assigns the session actor when it was a known actor before the call")
    func addTaskAssignsKnownSessionActor() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let actor = KanbanGraphTests.sessionActor
        let addActor = #"addActor(input: { id: "\#(actor.ref.localID ?? "")", name: "\#(actor.name)" }) { id }"#
        _ = try await KanbanGraphTests.execute(Self.mutation(of: addActor), on: graph)
        let mutation = Self.mutation(of: Self.addTask(with: "", selecting: "{ assignees { id } }"))
        let response = try await KanbanGraphTests.execute(mutation, on: graph)
        let assignee = Self.idJSON(of: actor.ref)
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"addTask":{"assignees":[\#(assignee)]}}}"#
        )
    }

    // MARK: - addTask tags

    @Test("addTask with an unknown tag writes a tag set patch and adds the tag edge")
    func addTaskWithNewTag() async throws {
        let directory = try TemporaryDirectory()
        let add = Self.addTask(with: #"tags: ["\#(Self.tagName)"]"#, selecting: "{ id tags { name } }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        let task = try Self.firstTask(in: response)
        let added = #"{"id":"\#(Self.id(of: task))","tags":[{"name":"\#(Self.storedTagName)"}]}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":\#(added)}}"#)
        let tag = LocalRef.tag(slug: Self.tagSlug)
        let tagPatch = try PatchInput(node: tag, set: [PropertyName.name: .string(Self.storedTagName)])
        #expect(try ColumnActorTests.patches(of: tag, in: directory) == [tagPatch])
        let expected = try PatchInput(
            node: .task(task),
            set: Self.addedValues,
            add: [PropertyName.tags: Self.tagRefs(Self.tagSlug)]
        )
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("addTask with the edge tag zeta and the body marker #alpha gives the tags sorted by slug")
    func addTaskGivesTagsSortedBySlug() async throws {
        let directory = try TemporaryDirectory()
        let input = ##"body: "#\##(Self.alphaSlug)", tags: ["\##(Self.zetaSlug)"]"##
        let add = Self.addTask(with: input, selecting: "{ tags { name } }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        let sorted = #""tags":[{"name":"\#(Self.alphaSlug)"},{"name":"\#(Self.zetaSlug)"}]"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":{\#(sorted)}}}"#)
    }

    @Test("addTask with a tag that the board has writes no second tag patch")
    func addTaskWithKnownTag() async throws {
        let directory = try TemporaryDirectory()
        let mutation = Self.mutation(
            of: "first: " + Self.addTask(with: #"tags: ["\#(Self.tagName)"]"#),
            "second: " + Self.addTask(with: #"tags: ["\#(Self.storedTagName.uppercased())"]"#)
        )
        _ = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        #expect(try ColumnActorTests.patches(of: .tag(slug: Self.tagSlug), in: directory).count == 1)
    }

    @Test("addTask with a tag URI adds the edge of that tag")
    func addTaskWithTagURI() async throws {
        let directory = try TemporaryDirectory()
        let tagID = ColumnActorTests.id(of: .tag(slug: Self.tagSlug))
        let mutation = Self.mutation(
            of: "first: " + Self.addTask(with: #"tags: ["\#(Self.tagName)"]"#),
            "second: " + Self.addTask(with: #"tags: ["\#(tagID)"]"#)
        )
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let second = try #require(try Self.taskULIDs(in: response).last)
        let added = [PropertyName.tags: Self.tagRefs(Self.tagSlug)]
        #expect(try Self.lastPatch(of: second, in: directory)?.add == added)
    }

    @Test("addTask with a tag name that gives an empty slug gives INVALID_TAG_NAME and writes nothing")
    func addTaskInvalidTagName() async throws {
        let directory = try TemporaryDirectory()
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.addTask(with: #"tags: ["\#(Self.emptySlugName)"]"#)),
            in: directory
        )
        #expect(error == .invalidTagName(name: Self.emptySlugName))
    }

    @Test("A new marker in the body writes a tag set patch, and the task has the tag with no tag edge")
    func addTaskBodyMarkerMakesTag() async throws {
        let directory = try TemporaryDirectory()
        let add = Self.addTask(with: #"body: "Fix #\#(Self.markerSlug)""#, selecting: "{ id tags { name } }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        let task = try Self.firstTask(in: response)
        let added = #"{"id":"\#(Self.id(of: task))","tags":[{"name":"\#(Self.markerSlug)"}]}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addTask":\#(added)}}"#)
        let tag = LocalRef.tag(slug: Self.markerSlug)
        let tagPatch = try PatchInput(node: tag, set: [PropertyName.name: .string(Self.markerSlug)])
        #expect(try ColumnActorTests.patches(of: tag, in: directory) == [tagPatch])
        #expect(try Self.lastPatch(of: task, in: directory)?.add.isEmpty == true)
    }

    @Test("A marker in the body to a tombstoned tag writes delete false for the tag")
    func addTaskBodyMarkerRevivesTag() async throws {
        let directory = try TemporaryDirectory()
        var ids = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).ids
        let log = EventLog(repositoryAt: directory.url)
        let tag = LocalRef.tag(slug: Self.oldSlug)
        let named = try PatchInput(node: tag, set: [PropertyName.name: .string(Self.oldSlug)])
        try KanbanGraphTests.append(named, mintingFrom: &ids, to: log)
        try KanbanGraphTests.append(PatchInput(node: tag, delete: true), mintingFrom: &ids, to: log)
        let add = Self.addTask(with: #"body: "See #\#(Self.oldSlug)""#, selecting: "{ tags { name } }")
        let response = try await KanbanGraphTests.execute(
            Self.mutation(of: add),
            on: KanbanGraphTests.makeGraph(at: directory.url)
        )
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"addTask":{"tags":[{"name":"\#(Self.oldSlug)"}]}}}"#
        )
        #expect(try ColumnActorTests.patches(of: tag, in: directory).last == PatchInput(node: tag, delete: false))
    }

    @Test("A marker with _ in the body gives the tag of its full slug, and makes no tag of the text before the _")
    func addTaskBodyMarkerWithUnderscore() async throws {
        let directory = try TemporaryDirectory()
        let body = #"body: "Fix #\#(TagMarkersTests.underscoreMarker)""#
        let add = Self.addTask(with: body, selecting: "{ tags { name } }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"addTask":{"tags":[{"name":"\#(TagMarkersTests.underscoreMarkerKey)"}]}}}"#
        )
        let head = LocalRef.tag(slug: TagMarkersTests.underscoreMarkerHead)
        #expect(try ColumnActorTests.patches(of: head, in: directory) == [])
    }

    // MARK: - addTask dependencies

    @Test(
        "addTask with a dependsOn URI or stored local ref of this board stores a local ref, and the task is blocked",
        arguments: LocalTaskRefForm.allCases
    )
    func addTaskDependsOnLocalTask(form: LocalTaskRefForm) async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let input = #"dependsOn: ["\#(form.reference(to: fixture.task))"]"#
        let add = Self.addTask(with: input, selecting: "{ id ready blockedBy { id } }")
        let mutation = Self.mutation(of: Self.doneColumn, add)
        let response = try await KanbanGraphTests.execute(mutation, on: fixture.graph)
        let task = try #require(try Self.taskULIDs(in: response).first { task in task != fixture.task })
        let json = #"{"blockedBy":[\#(Self.idJSON(of: .task(fixture.task)))],"#
            + #""id":"\#(Self.id(of: task))","ready":false}"#
        let done = Self.idJSON(of: .column(slug: Self.doneSlug))
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"addColumn":\#(done),"addTask":\#(json)}}"#)
        let expected = try PatchInput(
            node: .task(task),
            set: Self.addedValues,
            add: [PropertyName.dependsOn: [.local(.task(fixture.task))]]
        )
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("addTask with a dependsOn URI of a different board stores the full URI, and the task is blocked")
    func addTaskDependsOnRemoteTask() async throws {
        let directory = try TemporaryDirectory()
        let add = Self.addTask(with: #"dependsOn: ["\#(Self.remoteTask)"]"#, selecting: "{ id ready }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: add), onFixtureIn: directory)
        let task = try Self.firstTask(in: response)
        let added = try KanbanGraphTests.object(named: MutationName.addTask, in: response)
        #expect(added["ready"] as? Bool == false, "\(response)")
        try DependencyTargetWarningTests.expectWarning(
            coded: DependencyWarnings.boardNotFoundCode,
            naming: Self.remoteTask,
            in: response
        )
        let remote = try StoredRef(parsing: Self.remoteTask)
        #expect(try Self.lastPatch(of: task, in: directory)?.add == [PropertyName.dependsOn: [remote]])
    }

    @Test("addTask with a dependsOn ref that names no task gives NOT_FOUND and writes nothing")
    func addTaskUnknownDependency() async throws {
        let directory = try TemporaryDirectory()
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.addTask(with: #"dependsOn: ["\#(Self.unknownTask)"]"#)),
            in: directory
        )
        #expect(error == .notFound(type: .task, reference: Self.unknownTask))
    }

    /// The parameters `due` and `scheduled` of the Rust kanban give the same validation error
    /// (``NameWithNoMatchTests``).
    @Test("A created time in the input is a validation error, and the call writes nothing")
    func timeInputIsRefused() async throws {
        let field = "created"
        let directory = try TemporaryDirectory()
        let add = Self.addTask(with: #"\#(field): "2026-10-07T00:00:00Z""#)
        let document = Self.mutation(of: add)
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: directory)
        let start = try #require(document.range(of: field)).lowerBound
        let column = document.distance(from: document.startIndex, to: start) + 1
        let fields = "title, body, column, ordinal, assignees, tags, dependsOn, board, priority"
        let correction = #"AddTaskInput has no field \"\#(field)\". The fields of AddTaskInput are: \#(fields)."#
        let error = #"{"extensions":{"code":"GRAPHQL_VALIDATION_FAILED","correction":"\#(correction)"},"#
            + #""locations":[{"column":\#(column),"line":1}],"#
            + #""message":"This request uses a name that doesn’t exist.","path":[]}"#
        #expect(response == #"{"errors":[\#(error)]}"#)
    }

    // MARK: - updateTask fields

    @Test("updateTask with a title writes a set of the title only")
    func updateTaskTitle() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let update = Self.updateTask(task, with: #"title: "\#(Self.newTitle)""#, selecting: "{ title }")
        let response = try await ColumnActorTests.respond(to: Self.mutation(of: update), onFixtureIn: directory)
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"updateTask":{"title":"\#(Self.newTitle)"}}}"#
        )
        let expected = try PatchInput(node: .task(task), set: [PropertyName.title: .string(Self.newTitle)])
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("updateTask with no field changes nothing and writes no patch")
    func updateTaskWithNoField() async throws {
        let directory = try TemporaryDirectory()
        let update = Self.updateTask(try Self.fixtureTask(), with: "", selecting: "{ title }")
        let response = try await ColumnActorTests.respondWritingNothing(to: Self.mutation(of: update), in: directory)
        #expect(response == #"{"data":{"updateTask":{"title":"\#(KanbanGraphTests.taskTitle)"}}}"#)
    }

    @Test("updateTask with a null title keeps the title, writes nothing, and gives a NULL_IGNORED warning")
    func updateTaskNullTitleKeepsTitle() async throws {
        let directory = try TemporaryDirectory()
        let update = Self.updateTask(try Self.fixtureTask(), with: "title: null", selecting: "{ title }")
        let response = try await ColumnActorTests.respondWritingNothing(to: Self.mutation(of: update), in: directory)
        try ColumnActorTests.expectIgnoredNull(
            of: PropertyName.title,
            keeping: KanbanGraphTests.taskTitle,
            inField: MutationName.updateTask,
            of: response
        )
    }

    @Test("updateTask with a null title and a null body keeps the title and writes the diff to the empty body")
    func updateTaskNullTitleClearsNullBody() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let mutation = Self.bodyMutation(
            of: "first: " + Self.updateTask(task, with: "body: $body"),
            "second: " + Self.updateTask(task, with: "title: null, body: null", selecting: "{ title body }")
        )
        let response = try await ColumnActorTests.respond(
            to: mutation,
            with: Self.bodyVariables,
            onFixtureIn: directory
        )
        try ColumnActorTests.expectIgnoredNull(
            of: PropertyName.title,
            keeping: KanbanGraphTests.taskTitle,
            inField: "second",
            of: response
        )
        let edit = PatchEdit(body: ReplayTests.diff(from: Self.body, to: ""))
        #expect(try Self.lastPatch(of: task, in: directory) == PatchInput(node: .task(task), edit: edit))
    }

    @Test("updateTask with a null or an empty body writes the diff to the empty text", arguments: ["null", #""""#])
    func updateTaskClearsBody(emptyBody: String) async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let mutation = Self.bodyMutation(
            of: "first: " + Self.updateTask(task, with: "body: $body"),
            "second: " + Self.updateTask(task, with: "body: \(emptyBody)", selecting: "{ body }")
        )
        let response = try await ColumnActorTests.respond(
            to: mutation,
            with: Self.bodyVariables,
            onFixtureIn: directory
        )
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{"first":\#(Self.idJSON(of: .task(task))),"second":{"body":""}}}"#
        )
        let edit = PatchEdit(body: ReplayTests.diff(from: Self.body, to: ""))
        #expect(try Self.lastPatch(of: task, in: directory) == PatchInput(node: .task(task), edit: edit))
    }

    @Test("updateTask with an id that names no task gives NOT_FOUND and writes nothing")
    func updateTaskNotFound() async throws {
        let directory = try TemporaryDirectory()
        let update = #"updateTask(input: { id: "\#(Self.unknownTask)", title: "\#(Self.newTitle)" }) { id }"#
        let error = try await ColumnActorTests.failure(of: Self.mutation(of: update), in: directory)
        #expect(error == .notFound(type: .task, reference: Self.unknownTask))
    }

    // MARK: - updateTask lists

    @Test("updateTask with assignees writes the add and remove difference to the current list")
    func updateTaskReplacesAssignees() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let mutation = Self.mutation(
            of: Self.addActors,
            "first: " + Self.updateTask(task, with: "assignees: \(Self.list(of: [Self.alice]))"),
            "second: " + Self.updateTask(task, with: "assignees: \(Self.list(of: [Self.bob]))")
        )
        _ = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let expected = try PatchInput(
            node: .task(task),
            add: [PropertyName.assignees: Self.actorRefs(Self.bob)],
            remove: [PropertyName.assignees: Self.actorRefs(Self.alice)]
        )
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("updateTask with an empty or a null assignee list removes each assignee", arguments: ["[]", "null"])
    func updateTaskClearsAssignees(emptyList: String) async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let clear = Self.updateTask(task, with: "assignees: \(emptyList)", selecting: "{ assignees { id } }")
        let mutation = Self.mutation(
            of: Self.addActors,
            "first: " + Self.updateTask(task, with: "assignees: \(Self.list(of: [Self.alice]))"),
            "second: " + clear
        )
        let response = try await ColumnActorTests.respond(to: mutation, onFixtureIn: directory)
        let first = Self.idJSON(of: .task(task))
        #expect(
            KanbanGraphTests.withoutTransaction(response)
                == #"{"data":{\#(Self.addedActorsJSON),"first":\#(first),"second":{"assignees":[]}}}"#
        )
        let removed = [PropertyName.assignees: Self.actorRefs(Self.alice)]
        #expect(try Self.lastPatch(of: task, in: directory) == PatchInput(node: .task(task), remove: removed))
    }

    @Test("updateTask with an assignee that is not an actor gives ACTOR_NOT_FOUND and keeps the list")
    func updateTaskUnknownAssignee() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let assign = Self.updateTask(task, with: "assignees: \(Self.list(of: [Self.alice]))")
        let input = "assignees: \(Self.list(of: [Self.bob, Self.unknownActor]))"
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.updateTask(task, with: input)),
            after: Self.mutation(of: Self.addActors, assign),
            in: directory
        )
        #expect(error == .actorNotFound(reference: Self.unknownActor))
    }

    @Test("updateTask with addTags and removeTags writes an add patch, a remove patch, and a set patch for a new tag")
    func updateTaskAddsAndRemovesTags() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let patches = try await Self.changeTags(
            of: task,
            after: Self.firstTags,
            adding: Self.addedTag,
            removing: Self.removedTag,
            in: directory
        )
        let expected = try Self.tagChangePatches(of: task, adding: Self.addedTag, removing: Self.removedTag)
        #expect(patches == expected, "\(patches)")
        #expect(try ColumnActorTests.patches(of: .tag(slug: Self.addedTag), in: directory).count == 1)
    }

    @Test("updateTask with addTags and removeTags does the two in one transaction, and keeps the other tags")
    func updateTaskTagChangeKeepsOtherTags() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let response = try await Self.updatedTaskJSON(
            after: Self.mutation(of: Self.updateTask(task, with: Self.tagListInput(.addTags, Self.firstTags))),
            updating: task,
            by: Self.tagChangeInput(adding: [Self.addedTag], removing: [Self.removedTag]),
            in: directory
        )
        #expect(response == Self.updateTaskData(Self.tagsJSON([Self.addedTag, Self.keptTag])))
        let taskEvents = try BoardMutationTests.events(of: .task(task), inRepoAt: directory.url)
        let transaction = try #require(taskEvents.last).txn
        let tagEvents = try BoardMutationTests.events(of: .tag(slug: Self.addedTag), inRepoAt: directory.url)
        #expect(tagEvents.map(\.txn) == [transaction])
    }

    @Test("updateTask with addTags adds the tag, and the other tags do not change")
    func updateTaskAddTagsKeepsOtherTags() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let response = try await Self.updatedTaskJSON(
            after: Self.mutation(of: Self.updateTask(task, with: Self.tagListInput(.addTags, [Self.removedTag]))),
            updating: task,
            by: Self.tagListInput(.addTags, [Self.keptTag]),
            in: directory
        )
        #expect(response == Self.updateTaskData(Self.tagsJSON([Self.keptTag, Self.removedTag])))
        let added = [PropertyName.tags: Self.tagRefs(Self.keptTag)]
        #expect(try Self.lastTransactionPatches(of: task, in: directory) == [PatchInput(node: .task(task), add: added)])
    }

    @Test("updateTask with removeTags removes the tag edge and its marker in the body, and keeps the other tags")
    func updateTaskRemoveTagsRemovesEdgeAndMarker() async throws {
        try await Self.expectRemoveTags(
            [Self.markerSlug],
            afterAdding: [Self.markerSlug, Self.tagSlug],
            removingEdgeOf: Self.markerSlug,
            keeping: [Self.tagSlug]
        )
    }

    @Test("updateTask with removeTags with each tag of the task removes the tag edges and the body markers")
    func updateTaskRemoveTagsRemovesEachTag() async throws {
        try await Self.expectRemoveTags(
            [Self.tagSlug, Self.markerSlug],
            afterAdding: [Self.tagSlug],
            removingEdgeOf: Self.tagSlug,
            keeping: []
        )
    }

    @Test(
        "updateTask with one tag in addTags and in removeTags gives INVALID_TASK and writes nothing",
        arguments: conflictingTagNames
    )
    func updateTaskConflictingTagChange(names: (added: String, removed: String)) async throws {
        let task = try Self.fixtureTask()
        let tags = Self.tagListInput(.addTags, [Self.tagSlug, TagMutationTests.bug])
        let input = ##"body: "#\##(Self.markerSlug)", \##(tags)"##
        try await Self.expectConflictingTagChange(
            of: task,
            adding: names.added,
            removing: names.removed,
            after: Self.mutation(of: Self.updateTask(task, with: input))
        )
    }

    @Test(
        "updateTask with a renamed tag in removeTags, by its URI or its old name, and its new name in addTags gives INVALID_TASK",
        arguments: [ColumnActorTests.id(of: TagMutationTests.bugTag), TagMutationTests.bug]
    )
    func updateTaskRenamedTagChangeConflicts(removed: String) async throws {
        try await Self.expectConflictingTagChange(
            of: try Self.fixtureTask(),
            adding: TagMutationTests.defect,
            removing: removed,
            after: TagMutationTests.renameBugToDefect
        )
    }

    @Test(
        "updateTask with the URI of a removed tag in addTags and in removeTags gives NOT_FOUND, not INVALID_TASK, and writes nothing"
    )
    func updateTaskRemovedTagURIInBothListsIsNotFound() async throws {
        // addTags reads a tag URI with no tombstone, as tagTask does. removeTags reads it with tombstones, as
        // untagTask does. Thus the add names no live tag, and the call stops before the conflict check.
        let uri = ColumnActorTests.id(of: TagMutationTests.bugTag)
        let setup = Self.mutation(
            of: TagMutationTests.addTag(named: TagMutationTests.bug),
            TagMutationTests.trashTag()
        )
        let change = Self.tagChangeInput(adding: [uri], removing: [uri])
        let error = try await ColumnActorTests.failure(
            of: Self.mutation(of: Self.updateTask(try Self.fixtureTask(), with: change)),
            after: setup,
            in: try TemporaryDirectory()
        )
        #expect(error.code == "NOT_FOUND", "\(error)")
        #expect(error == .notFound(type: .tag, reference: uri), "\(error)")
    }

    @Test("updateTask with the tag name area/backend in addTags and backend in removeTags adds area%2Fbackend")
    func updateTaskTagNameWithSlashIsNotConflict() async throws {
        let directory = try TemporaryDirectory()
        let task = try Self.fixtureTask()
        let patches = try await Self.changeTags(
            of: task,
            after: [Self.backendTag],
            adding: Self.areaBackendName,
            removing: Self.backendTag,
            in: directory
        )
        let expected = try Self.tagChangePatches(of: task, adding: Self.areaBackendID, removing: Self.backendTag)
        #expect(patches == expected, "\(patches)")
    }

    @Test("updateTask with the old field tags gives GRAPHQL_VALIDATION_FAILED and writes nothing")
    func updateTaskTagsFieldIsRefused() async throws {
        let task = try Self.fixtureTask()
        let document = Self.mutation(of: Self.updateTask(task, with: TaskOperationTests.tagsInput(Self.addedTag)))
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: try TemporaryDirectory())
        #expect(try NameRewriteTests.errorCodes(of: response) == ["GRAPHQL_VALIDATION_FAILED"], "\(response)")
    }
    // MARK: - updateTask dependencies

    @Test("updateTask with dependsOn writes the add and remove difference to the current list")
    func updateTaskReplacesDependencies() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = Self.mutation(of: "b: " + Self.addTask(with: ""), "c: " + Self.addTask(with: ""))
        let added = try await Self.addedTasks(by: setup, on: fixture.graph)
        let (second, third) = (try #require(added.first), try #require(added.last))
        let mutation = Self.mutation(
            of: "first: " + Self.updateTask(fixture.task, with: Self.dependsOn(second)),
            "second: " + Self.updateTask(fixture.task, with: Self.dependsOn(third))
        )
        _ = try await KanbanGraphTests.execute(mutation, on: fixture.graph)
        let expected = try PatchInput(
            node: .task(fixture.task),
            add: [PropertyName.dependsOn: [.local(.task(third))]],
            remove: [PropertyName.dependsOn: [.local(.task(second))]]
        )
        #expect(try Self.lastPatch(of: fixture.task, in: directory) == expected)
    }

    @Test("updateTask with dependsOn that removes a target also removes its URL from the body")
    func updateTaskRemovesDependencyMarker() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let added = try await Self.addedTasks(by: Self.mutation(of: Self.addTask(with: "")), on: fixture.graph)
        let target = try #require(added.first)
        let markedBody = "Needs \(Self.id(of: target))\n"
        let mark = Self.updateTask(fixture.task, with: "body: $body, \(Self.dependsOn(target))")
        _ = try await KanbanGraphTests.execute(
            Self.bodyMutation(of: mark),
            variables: ["body": .string(markedBody)],
            on: fixture.graph
        )
        let clear = Self.updateTask(fixture.task, with: "dependsOn: []", selecting: "{ dependsOn { id } }")
        let response = try await KanbanGraphTests.execute(Self.mutation(of: clear), on: fixture.graph)
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"updateTask":{"dependsOn":[]}}}"#)
        let expected = try PatchInput(
            node: .task(fixture.task),
            remove: [PropertyName.dependsOn: [.local(.task(target))]],
            edit: PatchEdit(body: ReplayTests.diff(from: markedBody, to: "Needs\n"))
        )
        #expect(try Self.lastPatch(of: fixture.task, in: directory) == expected)
    }

    @Test("updateTask with dependsOn: [] removes the URL in normal text, and keeps the same URL in a code block")
    func updateTaskKeepsDependencyURLInCode() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let added = try await Self.addedTasks(by: Self.mutation(of: Self.addTask(with: "")), on: fixture.graph)
        let target = try #require(added.first)
        let codeBlock = "```\n\(Self.id(of: target))\n```\n"
        let markedBody = "Needs \(Self.id(of: target))\n" + codeBlock
        let mark = Self.updateTask(fixture.task, with: "body: $body")
        _ = try await KanbanGraphTests.execute(
            Self.bodyMutation(of: mark),
            variables: ["body": .string(markedBody)],
            on: fixture.graph
        )
        let clear = Self.updateTask(fixture.task, with: "dependsOn: []", selecting: "{ dependsOn { id } }")
        let response = try await KanbanGraphTests.execute(Self.mutation(of: clear), on: fixture.graph)
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"updateTask":{"dependsOn":[]}}}"#)
        let expected = try PatchInput(
            node: .task(fixture.task),
            edit: PatchEdit(body: ReplayTests.diff(from: markedBody, to: "Needs\n" + codeBlock))
        )
        #expect(try Self.lastPatch(of: fixture.task, in: directory) == expected)
    }

    @Test("A task URL in a code block that would close a cycle does not give DEPENDENCY_CYCLE")
    func dependencyURLInCodeMakesNoCycle() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let setup = Self.mutation(of: Self.addTask(with: Self.dependsOn(fixture.task)))
        let dependent = try #require(try await Self.addedTasks(by: setup, on: fixture.graph).first)
        let update = Self.updateTask(fixture.task, with: "body: $body", selecting: "{ dependsOn { id } }")
        let response = try await KanbanGraphTests.execute(
            Self.bodyMutation(of: update),
            variables: ["body": .string("Example:\n```\n\(Self.id(of: dependent))\n```\n")],
            on: fixture.graph
        )
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"updateTask":{"dependsOn":[]}}}"#)
    }

    @Test("A dependsOn edge that makes a cycle gives DEPENDENCY_CYCLE, and nothing of the field is written")
    func dependencyEdgeCycleIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let (error, expected) = try await Self.cycleFailure(in: directory) { added in Self.dependsOn(added) }
        #expect(error == expected)
    }

    @Test("A dependency marker in the body that makes a cycle gives DEPENDENCY_CYCLE, and nothing is written")
    func dependencyMarkerCycleIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let (error, expected) = try await Self.cycleFailure(in: directory) { added in
            #"body: "Needs \#(Self.id(of: added))""#
        }
        #expect(error == expected)
    }

    @Test("updateTask with a dependsOn URI whose host is in mixed case stores a local ref; a done target does not block")
    func updateTaskDependsOnMixedCaseHost() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try Self.makeRemoteKeyFixture(in: directory)
        let added = try await Self.addedTasks(by: Self.mutation(of: Self.addTask(with: "")), on: fixture.graph)
        let task = try #require(added.first)
        let input = #"dependsOn: ["\#(Self.mixedCaseID(of: fixture.task))"]"#
        let update = Self.updateTask(task, with: input, selecting: "{ ready }")
        let response = try await KanbanGraphTests.execute(Self.mutation(of: update), on: fixture.graph)
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"updateTask":{"ready":true}}}"#)
        let expected = try PatchInput(node: .task(task), add: [PropertyName.dependsOn: [.local(.task(fixture.task))]])
        #expect(try Self.lastPatch(of: task, in: directory) == expected)
    }

    @Test("A dependsOn URI whose host is in mixed case and that closes a cycle gives DEPENDENCY_CYCLE")
    func mixedCaseHostCycleIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try Self.makeRemoteKeyFixture(in: directory)
        let setup = Self.mutation(of: Self.addTask(with: Self.dependsOn(fixture.task)))
        let dependent = try #require(try await Self.addedTasks(by: setup, on: fixture.graph).first)
        let input = #"dependsOn: ["\#(Self.mixedCaseID(of: dependent))"]"#
        let response = try await CommentTests.run(Self.updateTask(fixture.task, with: input), on: fixture.graph)
        let path = [fixture.task, dependent, fixture.task].map(Self.sigilRef(of:))
        try ErrorCoverageTests.expectFailure(
            of: MutationName.updateTask,
            in: response,
            giving: .dependencyCycle(path: path),
            coded: "DEPENDENCY_CYCLE"
        )
    }

    // MARK: - Mint and concurrency

    @Test("addTask mints a new ULID when the first ULID has the short id of a task of the board")
    func addTaskMintsUniqueShortID() async throws {
        let directory = try TemporaryDirectory()
        let fixtureTask = try KanbanGraphTests.writeFixture(inRepoAt: directory.url).task
        var source = FixedULIDSource(at: ReplayTests.date(atStep: CommitTests.callStep))
        let transaction = source.makeULID()
        let prefix = source.makeULID().ulidString.prefix(ShortID.ulidLength - ShortID.length)
        let colliding = try #require(ULID(ulidString: String(prefix + fixtureTask.ulidString.suffix(ShortID.length))))
        let spare = (0..<Self.spareULIDCount).map { _ in source.makeULID() }
        let minted = try #require(spare.first)
        var session = try await CommitTests.makeSession(
            of: EventLog(repositoryAt: directory.url),
            mintingFrom: ScriptedULIDSource(candidates: [transaction, colliding] + spare)
        )
        let result = try await ColumnActorTests.result(of: Self.mutation(of: Self.addTask(with: "")), in: &session)
        #expect(result.errors.isEmpty)
        let stored = try BoardMutationTests.storedRefs(inRepoAt: directory.url)
        #expect(stored.contains(.task(minted)))
        #expect(!stored.contains(.task(colliding)))
    }

    @Test("Two processes add a task at the same time: both tasks are written, and the short ids are unique")
    func twoProcessesAddTasks() async throws {
        let directory = try TemporaryDirectory()
        let fixture = try ColumnActorTests.makeFixtureGraph(in: directory)
        let other = try KanbanGraphTests.makeGraph(at: directory.url)
        _ = try await KanbanGraphTests.execute(KanbanGraphTests.nameQuery, on: other)
        let add = Self.mutation(of: Self.addTask(with: ""))
        let first = try #require(try await Self.addedTasks(by: add, on: fixture.graph).first)
        let second = try #require(try await Self.addedTasks(by: add, on: other).first)
        let tasks = [fixture.task, first, second]
        #expect(Set(tasks.map(ShortID.init(of:))).count == tasks.count)
        #expect(try BoardMutationTests.events(of: .task(first), inRepoAt: directory.url).count == 1)
        let stored = try BoardMutationTests.storedRefs(inRepoAt: directory.url)
        #expect(stored.isSuperset(of: [.task(first), .task(second)]))
        let listed = try await KanbanGraphTests.execute(KanbanGraphTests.boardQuery, on: other)
        #expect(Set(try Self.taskULIDs(in: listed)) == Set(tasks))
    }
}
