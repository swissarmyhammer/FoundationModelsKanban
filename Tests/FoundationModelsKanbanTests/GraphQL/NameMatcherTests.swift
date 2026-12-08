import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

extension CanonicalName {
    /// Makes the canonical name of a field, an argument, or an `input` field, with its aliases from the kanban name
    /// rules at a position.
    ///
    /// - Parameters:
    ///   - name: The GraphQL name, for example `body`.
    ///   - scope: The position of the name.
    init(field name: String, in scope: AliasScope) {
        self.init(name: name, aliases: GraphQLNameRules.kanban.aliases.aliases(of: name, in: scope))
    }
}

/// Tests the name matcher of the forgiving names (plan.md §4.5): each match step, ties, the root query verbs, and the
/// verbs for the noun `board` (divergence.md Q10, Q11).
@Suite("Name matcher")
struct NameMatcherTests {
    /// The top-level mutations of plan.md §4.2.
    static let mutations = [
        "initBoard", "updateBoard", "addTask", "updateTask", "moveTask", "completeTask", "assignTask",
        "unassignTask", "tagTask", "untagTask", "trashTask", "restoreTask", "undoChange", "redoChange",
        "addColumn",
        "updateColumn", "trashColumn", "restoreColumn", "addActor", "updateActor", "trashActor", "restoreActor",
        "addTag", "updateTag", "trashTag", "restoreTag", "addComment", "updateComment",
        "trashComment", "restoreComment",
    ].map { CanonicalName(field: $0, in: .selection(type: "Mutation")) }

    /// The fields of the `Task` type, with their aliases.
    static let taskFields = [
        "id", "body", "created", "updated", "trashedAt", "shortId", "title", "column", "ordinal", "assignees", "tags",
        "dependsOn", "blockedBy", "ready", "virtualTags", "progress", "comments", "started", "completed",
    ].map { CanonicalName(field: $0, in: .selection(type: "Task")) }

    /// The fields of the `Board` type. It has `task` and `tasks`, which differ by one letter.
    static let boardFields = [
        "id", "body", "created", "updated", "trashedAt", "key", "name", "columns", "actors", "tags", "task", "tasks",
        "summary",
    ].map { CanonicalName(field: $0, in: .selection(type: "Board")) }

    /// The root fields of the `Query` type.
    static let queryFields = ["board", "node", "nodes", "boards"].map { name in
        CanonicalName(field: name, in: .selection(type: "Query"))
    }

    /// The fields of the `Board` type that a root query field can move into: ``boardFields``, with `nextTask`,
    /// `searchTasks`, and `history`.
    static let boardQueryFields = boardFields + ["nextTask", "searchTasks", "history"].map { name in
        CanonicalName(field: name, in: .selection(type: "Board"))
    }

    /// The fields of the `input` object of `moveTask`.
    static let moveTaskInputFields = ["id", "column", "ordinal", "before", "after"].map { name in
        CanonicalName(field: name, in: .inputField(type: "MoveTaskInput", coordinate: "Mutation.moveTask"))
    }

    /// Gives the match of a top-level mutation name.
    ///
    /// - Parameter name: The name that the agent wrote.
    /// - Returns: The match among the mutations of plan.md §4.2.
    static func mutationMatch(for name: String) -> NameMatch {
        NameMatcher.match(for: name, among: mutations, at: .topLevelMutation, rules: .kanban)
    }

    /// Gives the match of a root query field name.
    ///
    /// - Parameters:
    ///   - name: The name that the agent wrote.
    ///   - candidates: The valid names. The default is ``boardQueryFields``.
    /// - Returns: The match among the candidates.
    static func queryMatch(for name: String, among candidates: [CanonicalName] = boardQueryFields) -> NameMatch {
        NameMatcher.match(for: name, among: candidates, at: .topLevelQuery, rules: .kanban)
    }

    /// Gives the match of a name at a position that is not a top-level mutation.
    ///
    /// - Parameters:
    ///   - name: The name that the agent wrote.
    ///   - candidates: The valid names at the position.
    /// - Returns: The match among the candidates.
    static func fieldMatch(for name: String, among candidates: [CanonicalName]) -> NameMatch {
        NameMatcher.match(for: name, among: candidates, at: .anyOther)
    }

    // MARK: - Step 1: the exact name

    @Test("The exact name gives itself")
    func exactNameGivesItself() {
        #expect(Self.mutationMatch(for: "addTask") == .found(canonical: "addTask"))
        #expect(Self.fieldMatch(for: "title", among: Self.taskFields) == .found(canonical: "title"))
    }

    // MARK: - Step 2: case and style

    @Test(
        "The same name in a different case or style gives the canonical name",
        arguments: [("Title", "title"), ("TITLE", "title"), ("short_id", "shortId"), ("short-id", "shortId"),
                    ("SHORTID", "shortId"), ("ShortId", "shortId"), ("depends_on", "dependsOn")]
    )
    func caseAndStyleGiveCanonicalName(name: String, expected: String) {
        #expect(Self.fieldMatch(for: name, among: Self.taskFields) == .found(canonical: expected))
    }

    @Test("An enum value in a different case gives the canonical value", arguments: ["done", "Done", "DONE"])
    func enumValueCaseGivesCanonicalValue(name: String) {
        let values = ["TODO", "DOING", "DONE"].map { CanonicalName(name: $0, aliases: []) }
        #expect(Self.fieldMatch(for: name, among: values) == .found(canonical: "DONE"))
    }

    // MARK: - Step 3: singular and plural

    @Test(
        "The singular or plural form gives the canonical name",
        arguments: [("tag", "tags"), ("assignee", "assignees"), ("comment", "comments"), ("blockedBys", "blockedBy")]
    )
    func numberGivesCanonicalName(name: String, expected: String) {
        #expect(Self.fieldMatch(for: name, among: Self.taskFields) == .found(canonical: expected))
    }

    @Test("A plural mutation name gives the singular mutation")
    func pluralMutationGivesSingular() {
        #expect(Self.mutationMatch(for: "tagTasks") == .found(canonical: "tagTask"))
    }

    @Test("A plural that ends in ies gives the form that ends in y")
    func iesPluralGivesY() {
        let candidates = [CanonicalName(name: "summary", aliases: [])]
        #expect(Self.fieldMatch(for: "summaries", among: candidates) == .found(canonical: "summary"))
    }

    // MARK: - Step 4: word order and verb synonyms

    @Test(
        "The other word order and the verb synonyms give the canonical mutation",
        arguments: [
            ("taskAdd", "addTask"), ("createTask", "addTask"), ("create_task", "addTask"), ("newTask", "addTask"),
            ("insertTask", "addTask"), ("TaskCreate", "addTask"), ("deleteTask", "trashTask"),
            ("removeTask", "trashTask"), ("rmTask", "trashTask"), ("delTask", "trashTask"), ("rmTag", "trashTag"),
            ("delComment", "trashComment"), ("deleteColumn", "trashColumn"), ("removeActor", "trashActor"),
            ("editTask", "updateTask"), ("modifyTask", "updateTask"),
            ("setTask", "updateTask"), ("patchTask", "updateTask"), ("mvTask", "moveTask"),
            ("doneTask", "completeTask"), ("finishTask", "completeTask"), ("closeTask", "completeTask"),
            ("labelTask", "tagTask"), ("unlabelTask", "untagTask"), ("undeleteTask", "restoreTask"),
            ("unarchiveTask", "restoreTask"), ("recoverTask", "restoreTask"), ("undeleteTag", "restoreTag"),
            ("untrashTask", "restoreTask"), ("putBackTask", "restoreTask"),
            ("boardInit", "initBoard"),
            ("tag_edit", "updateTag"), ("createTasks", "addTask"),
        ]
    )
    func wordOrderAndSynonymsGiveMutation(name: String, expected: String) {
        #expect(Self.mutationMatch(for: name) == .found(canonical: expected))
    }

    @Test(
        "The restore verb synonyms give the restore mutation of each noun",
        arguments: [
            ("undeleteColumn", "restoreColumn"), ("undeleteActor", "restoreActor"),
            ("undeleteComment", "restoreComment"), ("unarchiveColumn", "restoreColumn"),
            ("recoverActor", "restoreActor"), ("recoverComment", "restoreComment"), ("unarchiveTag", "restoreTag"),
            ("untrashColumn", "restoreColumn"), ("untrashComment", "restoreComment"), ("untrashTag", "restoreTag"),
            ("untrashActor", "restoreActor"),
        ]
    )
    func restoreSynonymsGiveRestoreOfEachNoun(name: String, expected: String) {
        #expect(Self.mutationMatch(for: name) == .found(canonical: expected))
    }

    @Test("putBack is no verb synonym: putBackColumn gives no mutation, and only the root field alias putBackTask exists")
    func putBackColumnGivesNoMutation() {
        #expect(Self.mutationMatch(for: "putBackColumn") == .notFound)
    }

    @Test(
        "archive is not a verb of a trash: an archive is a different fact, so archive and a noun give no mutation",
        arguments: ["archiveTask", "taskArchive", "archiveTasks"]
    )
    func archiveGivesNoMutation(name: String) {
        #expect(Self.mutationMatch(for: name) == .notFound)
    }

    @Test("The word order and the verb synonyms apply only to a top-level mutation")
    func wordOrderOnlyForMutation() {
        let candidates = [CanonicalName(name: "addTask", aliases: [])]
        #expect(Self.fieldMatch(for: "taskAdd", among: candidates) == .notFound)
        #expect(Self.fieldMatch(for: "createTask", among: candidates) == .notFound)
    }

    // MARK: - Step 5: the alias table

    @Test(
        "An alias of a field gives the field",
        arguments: [("description", "body"), ("desc", "body"), ("text", "body"), ("content", "body"),
                    ("Desc", "body"), ("status", "column"), ("labels", "tags"), ("label", "tags")]
    )
    func aliasGivesField(name: String, expected: String) {
        #expect(Self.fieldMatch(for: name, among: Self.taskFields) == .found(canonical: expected))
    }

    @Test("The task_id alias of an input field gives id, and status gives column")
    func inputFieldAliases() {
        #expect(Self.fieldMatch(for: "task_id", among: Self.moveTaskInputFields) == .found(canonical: "id"))
        #expect(Self.fieldMatch(for: "status", among: Self.moveTaskInputFields) == .found(canonical: "column"))
    }

    // MARK: - Step 6: one wrong letter

    @Test(
        "One changed, added, or removed letter gives the canonical name",
        arguments: [("titls", "title"), ("tite", "title"), ("titlex", "title"), ("ordnal", "ordinal"),
                    ("redy", "ready")]
    )
    func closeSpellingGivesCanonicalName(name: String, expected: String) {
        #expect(Self.fieldMatch(for: name, among: Self.taskFields) == .found(canonical: expected))
    }

    @Test("A close spelling of a mutation gives the mutation")
    func closeSpellingOfMutation() {
        #expect(Self.mutationMatch(for: "moveTsk") == .found(canonical: "moveTask"))
    }

    @Test("A name of fewer than 4 letters does not match by close spelling")
    func shortNameHasNoCloseSpelling() {
        #expect(Self.fieldMatch(for: "nme", among: Self.boardFields) == .notFound)
        #expect(Self.fieldMatch(for: "ky", among: Self.boardFields) == .notFound)
    }

    @Test("A name with two wrong letters does not match")
    func twoWrongLettersDoNotMatch() {
        #expect(Self.fieldMatch(for: "tilte", among: Self.taskFields) == .notFound)
    }

    // MARK: - Ties

    @Test("A tie at a step gives the list of matches, not one name")
    func tieGivesListOfMatches() {
        #expect(Self.fieldMatch(for: "taskz", among: Self.boardFields) == .tie(matches: ["task", "tasks"]))
    }

    @Test("A tie of two styles of one name gives the list of matches")
    func styleTieGivesListOfMatches() {
        let candidates = [CanonicalName(name: "taskId", aliases: []), CanonicalName(name: "task_id", aliases: [])]
        #expect(Self.fieldMatch(for: "TASKID", among: candidates) == .tie(matches: ["taskId", "task_id"]))
    }

    @Test("The first step with one match wins over a later step")
    func earlierStepWins() {
        // `tasks` is an exact name at step 1, and `task` is one letter away at step 6.
        #expect(Self.fieldMatch(for: "tasks", among: Self.boardFields) == .found(canonical: "tasks"))
    }

    // MARK: - The verbs for the noun board

    @Test(
        "create and new give init for the noun board",
        arguments: ["createBoard", "newBoard", "boardCreate", "board_new", "createBoards", "CreateBoard"]
    )
    func createAndNewGiveInitForBoard(name: String) {
        #expect(Self.mutationMatch(for: name) == .found(canonical: "initBoard"))
    }

    @Test(
        "create and new give add for each noun other than board",
        arguments: [("createTask", "addTask"), ("newTask", "addTask"), ("createColumn", "addColumn"),
                    ("newTag", "addTag"), ("createComment", "addComment")]
    )
    func createAndNewGiveAddForOtherNouns(name: String, expected: String) {
        #expect(Self.mutationMatch(for: name) == .found(canonical: expected))
    }

    // MARK: - Step 4: the root query verbs

    @Test(
        "A get, show, read, or fetch verb and a noun give the singular field",
        arguments: [("getTask", "task"), ("get_task", "task"), ("getTasks", "task"), ("taskGet", "task"),
                    ("showTask", "task"), ("readTask", "task"), ("fetchTask", "task"), ("FETCH_TASKS", "task")]
    )
    func getVerbGivesSingularField(name: String, expected: String) {
        #expect(Self.queryMatch(for: name) == .found(canonical: expected))
    }

    @Test(
        "A get verb and a noun with no singular field give the field that lists the noun",
        arguments: [("showColumn", "columns"), ("getColumns", "columns"), ("readTag", "tags"),
                    ("getSummary", "summary"), ("fetchHistory", "history")]
    )
    func getVerbWithNoSingularFieldGivesList(name: String, expected: String) {
        #expect(Self.queryMatch(for: name) == .found(canonical: expected))
    }

    @Test(
        "A list or query verb and a noun give the plural field",
        arguments: [("listTasks", "tasks"), ("listTask", "tasks"), ("queryTasks", "tasks"),
                    ("list_columns", "columns"), ("tasksList", "tasks"), ("listHistory", "history"),
                    ("ListTasks", "tasks"), ("LIST_TASKS", "tasks")]
    )
    func listVerbGivesPluralField(name: String, expected: String) {
        #expect(Self.queryMatch(for: name) == .found(canonical: expected))
    }

    @Test(
        "find is the verb of the search, not of a list, so find and a noun with no search give no list field",
        arguments: ["findColumn", "findBoards"]
    )
    func findVerbGivesNoListField(name: String) {
        #expect(Self.queryMatch(for: name) == .notFound)
    }

    @Test("search, with or without the noun task, and findTasks give searchTasks", arguments: [
        "search", "Search", "searchTask", "search_task", "tasksSearch", "findTasks",
    ])
    func searchGivesSearchTasks(name: String) {
        #expect(Self.queryMatch(for: name) == .found(canonical: "searchTasks"))
    }

    @Test("next, with or without a get verb or the noun task, gives nextTask", arguments: [
        "next", "Next", "getNext", "getNextTask", "showNext", "next_tasks",
    ])
    func nextGivesNextTask(name: String) {
        #expect(Self.queryMatch(for: name) == .found(canonical: "nextTask"))
    }

    @Test(
        "A query verb gives a root field of the query type",
        arguments: [("getBoard", "board"), ("fetchBoard", "board"), ("listBoards", "boards"), ("getNode", "node")]
    )
    func queryVerbGivesRootField(name: String, expected: String) {
        #expect(Self.queryMatch(for: name, among: Self.queryFields) == .found(canonical: expected))
    }

    @Test("find is the verb of the search, so findBoard gives no root field of the query type")
    func findBoardGivesNoRootField() {
        #expect(Self.queryMatch(for: "findBoard", among: Self.queryFields) == .notFound)
    }

    @Test("A query verb with no noun, and a noun with no field, give no match", arguments: [
        "get", "list", "getFrobnicate",
    ])
    func queryVerbWithNoFieldGivesNoMatch(name: String) {
        #expect(Self.queryMatch(for: name) == .notFound)
    }

    @Test("The root query verbs apply only at the root of a query")
    func queryVerbsOnlyAtRootOfQuery() {
        #expect(Self.fieldMatch(for: "getTask", among: Self.boardQueryFields) == .notFound)
        #expect(Self.fieldMatch(for: "listTasks", among: Self.boardQueryFields) == .notFound)
    }

    @Test("A name with no match gives no match")
    func unknownNameGivesNoMatch() {
        #expect(Self.fieldMatch(for: "frobnicate", among: Self.taskFields) == .notFound)
        #expect(Self.mutationMatch(for: "frobnicateTask") == .notFound)
    }
}
