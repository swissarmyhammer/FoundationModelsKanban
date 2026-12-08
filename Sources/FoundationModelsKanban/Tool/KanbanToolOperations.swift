import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Operations

/// The selections of the answers of ``KanbanOperationTool``.
enum KanbanToolSelection {
    /// The fields of a task in a list or a search: the short facts, with no body.
    static let listedTask = """
        id shortId title column { name } ordinal tags { name } assignees { name } virtualTags ready
        """

    /// The fields of one task: the fields of a list, the body, the dependencies, and the comments.
    static let task = """
        \(listedTask) body version created updated progress { completed total } dependsOn { id title } \
        blockedBy { id title } comments { id body author { name } }
        """

    /// The fields of a task that goes to the Trash or comes back: the short facts, and the time when it went to the
    /// Trash.
    static let trashedTask = "id shortId title trashedAt"

    /// The selection of a page of tasks.
    static let taskPage = "{ items { \(listedTask) } nextCursor unknownKeys }"

    /// The selection of a page of a search.
    static let searchPage = "{ items { task { \(listedTask) } } nextCursor unknownKeys }"

    /// The text of the parameter `board`.
    static let boardText = """
        Optional. The board: a board key, a repo folder name, a path, or a board URI. Leave it out for the board of \
        this repo.
        """

    /// The text of the parameter `id` of a task.
    static let idText = "The task: its id, its short id (^abc1234), or the slug of its title."

    /// The text of a list of tags.
    static let tagsText = "Tag names, for example bug. A tag that the board does not have is made."
}

extension Optional where Wrapped == String {
    /// The tool value of an optional text.
    var toolValue: KanbanToolValue? { self.map(KanbanToolValue.text) }
}

extension Optional where Wrapped == [String] {
    /// The tool value of an optional list of texts.
    var toolValue: KanbanToolValue? { self.map(KanbanToolValue.texts) }
}

// MARK: - Reads

@Generable
@Operation(
    verb: "list", noun: "tasks",
    description: "List the tasks of the board in board order, 10 on each page. A filter selects the tasks.",
    isReadOnly: true)
struct ListTasks {
    @Guide(description: "Optional. Only the tasks that pass it. \(SearchQuery.syntaxSummary)")
    var filter: String?
    @Guide(description: KanbanToolSelection.boardText)
    var board: String?
    @Guide(description: ListPaging.limitText)
    var limit: Int?
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

extension ListTasks {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.tasksPage(board: board, filter: filter, limit: limit, cursor: cursor)
    }
}

extension KanbanToolContext {
    /// Gives one page of `tasks`, made to fit the room of one tool result.
    func tasksPage(board: String?, filter: String?, limit: Int?, cursor: String?) async throws -> KanbanToolAnswer {
        let document = """
            query($board: String, $filter: String, $first: Int, $after: String) { \
            tasks(board: $board, filter: $filter, first: $first, after: $after) \(KanbanToolSelection.taskPage) }
            """
        return try await page(size: limit) { size in
            let variables = KanbanToolValue.values(["board": board.toolValue, "filter": filter.toolValue, "first": .count(size), "after": cursor.toolValue])
            return try await value("tasks", of: document, variables: variables) as? [String: Any] ?? [:]
        } id: { item in item[KanbanToolJSON.idKey] as? String }
    }
}

@Generable
@Operation(
    verb: "show", noun: "task",
    description: "Show one task: its fields, its body, its dependencies, and its comments.",
    isReadOnly: true)
struct ShowTask {
    /// The task. A call with no id gives the first page of the list, as `list tasks` does (catalog contract).
    @Guide(description: "\(KanbanToolSelection.idText) Leave it out for the first page of list tasks.")
    var id: String?
    @Guide(description: KanbanToolSelection.boardText)
    var board: String?
}

extension ShowTask {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        guard let id else {
            return try await context.tasksPage(board: board, filter: nil, limit: nil, cursor: nil)
        }
        let document = "query($board: String, $id: ID!) { task(board: $board, id: $id) { \(KanbanToolSelection.task) } }"
        return try await context.answer("task", of: document, variables: KanbanToolValue.values(["board": board.toolValue, "id": .text(id)]))
    }
}

@Generable
@Operation(
    verb: "search", noun: "tasks",
    description: "Search the tasks of the board. The best match comes first. A plain word ranks the tasks.",
    isReadOnly: true)
struct SearchTasks {
    @Guide(description: SearchQuery.syntaxSummary)
    var query: String
    @Guide(description: "Optional. Each task must pass it. It does not rank. \(SearchQuery.syntaxSummary)")
    var filter: String?
    @Guide(description: KanbanToolSelection.boardText)
    var board: String?
    @Guide(description: ListPaging.limitText)
    var limit: Int?
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

extension SearchTasks {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        let document = """
            query($board: String, $query: String!, $filter: String, $first: Int, $after: String) { \
            searchTasks(board: $board, query: $query, filter: $filter, first: $first, after: $after) \
            \(KanbanToolSelection.searchPage) }
            """
        return try await context.page(size: limit) { size in
            let variables = KanbanToolValue.values([
                "board": board.toolValue, "query": .text(query), "filter": filter.toolValue, "first": .count(size),
                "after": cursor.toolValue,
            ])
            return try await context.value("searchTasks", of: document, variables: variables) as? [String: Any] ?? [:]
        } id: { item in (item["task"] as? [String: Any])?[KanbanToolJSON.idKey] as? String }
    }
}

// MARK: - Writes

@Generable
@Operation(
    verb: "add", noun: "task",
    description: "Makes a new task at the end of its column, or of the first column. Each other task stays as it is.",
    facts: [.change])
struct AddTask {
    @Guide(description: "The title of the task.")
    var title: String
    @Guide(description: "Optional. The Markdown body of the task.")
    var body: String?
    @Guide(description: "Optional. The column: its id or its name. A name that no column has makes a column.")
    var column: String?
    @Guide(description: "Optional. The place of the task in its column, as a fractional index. Leave it out for the end.")
    var ordinal: String?
    @Guide(description: "Optional. The actors of the task: ids or names.")
    var assignees: [String]?
    @Guide(description: "Optional. The first tags of the task. \(KanbanToolSelection.tagsText)")
    var tags: [String]?
    @Guide(description: "Optional. The tasks that this task waits for: ids or short ids.")
    var dependsOn: [String]?
    @Guide(description: KanbanToolSelection.boardText)
    var board: String?
    @Guide(description: "Optional. urgent or high puts the task at the top of its column, low at the end.")
    var priority: String?
}

extension AddTask {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        let input = KanbanToolValue.values([
            "title": .text(title), "body": body.toolValue, "column": column.toolValue, "ordinal": ordinal.toolValue,
            "assignees": assignees.toolValue, "tags": tags.toolValue, "dependsOn": dependsOn.toolValue, "board": board.toolValue,
            "priority": priority.toolValue,
        ])
        return try await context.answer(
            "addTask",
            of: "mutation($input: AddTaskInput!) { addTask(input: $input) { \(KanbanToolSelection.task) } }",
            variables: ["input": .object(input)])
    }
}

@Generable
@Operation(
    verb: "edit", noun: "task",
    description: """
        Changes the given fields of one task. Each field that the call leaves out stays as it is. A column moves the \
        task to the end of that column.
        """,
    facts: [.change])
struct EditTask {
    @Guide(description: KanbanToolSelection.idText)
    var id: String
    @Guide(description: "Optional. The new title.")
    var title: String?
    @Guide(description: "Optional. The new Markdown body: the full text.")
    var body: String?
    @Guide(description: "Optional. The new list of the actors of the task: ids or names.")
    var assignees: [String]?
    @Guide(description: "Optional. Tags to add. The other tags stay. \(KanbanToolSelection.tagsText)")
    var addTags: [String]?
    @Guide(description: "Optional. Tags to remove, also their #markers in the body. A tag cannot be in addTags too.")
    var removeTags: [String]?
    @Guide(description: "Optional. The new list of the tasks that this task waits for.")
    var dependsOn: [String]?
    @Guide(description: "Optional. The column to move the task to. The task goes to the end of the column.")
    var column: String?
    @Guide(description: "Optional. urgent or high puts the task at the top of its column, low at the end.")
    var priority: String?
    @Guide(description: "Optional. The version of the task that you read. Another version gives STALE_WRITE.")
    var ifVersion: String?
}

extension EditTask {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        let input = KanbanToolValue.values([
            "id": .text(id), "title": title.toolValue, "body": body.toolValue, "assignees": assignees.toolValue,
            "addTags": addTags.toolValue, "removeTags": removeTags.toolValue, "dependsOn": dependsOn.toolValue, "column": column.toolValue,
            "priority": priority.toolValue, "ifVersion": ifVersion.toolValue,
        ])
        return try await context.answer(
            "updateTask",
            of: "mutation($input: UpdateTaskInput!) { updateTask(input: $input) { \(KanbanToolSelection.task) } }",
            variables: ["input": .object(input)])
    }
}

/// The operation `trash task`: the mutation `trashTask` (decision of the user, 2026-12-07). The noun table gives it
/// the other verbs `remove`, `delete`, `rm`, and `del`. The task can come back, so the operation changes and does not
/// delete.
@Generable
@Operation(
    verb: "trash", noun: "task",
    description: """
        Moves one task to the Trash. The lists no longer show it, and list tasks with the filter is:trashed shows the \
        Trash. restore task puts it back.
        """,
    facts: [.change])
struct TrashTask {
    /// The task.
    @Guide(description: KanbanToolSelection.idText)
    var id: String
}

extension TrashTask {
    /// Moves the task to the Trash.
    ///
    /// - Parameter context: The context of the tool.
    /// - Returns: The task, with the time when it went to the Trash.
    /// - Throws: The error of the endpoint, for example `NOT_FOUND`.
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.answer(
            MutationName.trashTask,
            of: "mutation($id: ID!) { trashTask(input: { id: $id }) { \(KanbanToolSelection.trashedTask) } }",
            variables: ["id": .text(id)])
    }
}

/// The operation `restore task`: the mutation `restoreTask`, which puts a task back from the Trash.
@Generable
@Operation(
    verb: "restore", noun: "task",
    description: "Puts one task back from the Trash. A task that is not in the Trash does not change.",
    facts: [.change])
struct RestoreTask {
    /// The task.
    @Guide(description: KanbanToolSelection.idText)
    var id: String
}

extension RestoreTask {
    /// Puts the task back from the Trash.
    ///
    /// - Parameter context: The context of the tool.
    /// - Returns: The task, with no time of the Trash.
    /// - Throws: The error of the endpoint, for example `NOT_FOUND`.
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.answer(
            MutationName.restoreTask,
            of: "mutation($id: ID!) { restoreTask(input: { id: $id }) { \(KanbanToolSelection.trashedTask) } }",
            variables: ["id": .text(id)])
    }
}

/// The operation `empty trash`: the mutation `emptyTrash` (divergence.md §39). It is the one operation that removes
/// tasks for good, so it deletes.
@Generable
@Operation(
    verb: "empty", noun: "trash",
    description: """
        Removes the tasks in the Trash for good, with their comments, and each comment, column, and tag in the Trash \
        that nothing references. This cannot be undone. ids removes only those tasks.
        """,
    facts: [.delete])
struct EmptyTrash {
    /// The tasks to remove for good, or `nil` for the whole Trash.
    @Guide(description: """
        Optional. The tasks to remove for good: ids or short ids (^abc1234). Each one must be in the Trash. Leave it \
        out to empty the whole Trash.
        """)
    var ids: [String]?

    /// The board whose Trash the call empties, or `nil` for the board of this repo.
    @Guide(description: KanbanToolSelection.boardText)
    var board: String?
}

extension EmptyTrash {
    /// Removes the tasks in the Trash for good.
    ///
    /// - Parameter context: The context of the tool.
    /// - Returns: The count and the id of each removed node.
    /// - Throws: The error of the endpoint, for example `NOT_IN_TRASH` for a task that is not in the Trash.
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.answer(
            MutationName.emptyTrash,
            of: "mutation($input: EmptyTrashInput!) { emptyTrash(input: $input) { count ids } }",
            variables: ["input": .object(KanbanToolValue.values(["ids": ids.toolValue, "board": board.toolValue]))])
    }
}

@Generable
@Operation(
    verb: "tag", noun: "task",
    description: "Adds tags to one task. The other tags of the task stay.",
    facts: [.change])
struct TagTask {
    @Guide(description: KanbanToolSelection.idText)
    var id: String
    @Guide(description: KanbanToolSelection.tagsText)
    var tags: [String]
}

extension TagTask {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.answer(
            "tagTask",
            of: "mutation($id: ID!, $tags: [String!]!) { tagTask(input: { id: $id, tags: $tags }) { \(KanbanToolSelection.listedTask) } }",
            variables: ["id": .text(id), "tags": .texts(tags)])
    }
}

@Generable
@Operation(
    verb: "untag", noun: "task",
    description: "Removes tags from one task, also their #markers in the body. The other tags of the task stay.",
    facts: [.change])
struct UntagTask {
    @Guide(description: KanbanToolSelection.idText)
    var id: String
    @Guide(description: "The tag names to remove.")
    var tags: [String]
}

extension UntagTask {
    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        try await context.answer(
            "untagTask",
            of: "mutation($id: ID!, $tags: [String!]!) { untagTask(input: { id: $id, tags: $tags }) { \(KanbanToolSelection.listedTask) } }",
            variables: ["id": .text(id), "tags": .texts(tags)])
    }
}

// MARK: - A document

@Generable
@Operation(
    verb: "run", noun: "kanban",
    description: """
        Runs one GraphQL document on the board, for each other work: it can read and change each node of the \
        board, move it to the Trash, and remove a checklist item, for example moveTask, completeTask, a column, a \
        comment, or undoChange. Gives {data, errors}.
        """,
    facts: [.read, .change, .delete])
struct RunKanban {
    @Guide(description: "The GraphQL document, for example { board { name } }. To learn the schema, query __schema.")
    var query: String
    @Guide(description: "Optional. The values of the variables of the document, as a JSON object text.")
    var variables: String?
    @Guide(description: "Optional. The operation of the document to run, when it has more than one.")
    var operationName: String?
}

extension RunKanban {
    /// The keys of the arguments of ``KanbanTool``.
    private enum Key {
        static let query = "query"
        static let variables = "variables"
        static let operationName = "operationName"
    }

    func execute(in context: KanbanToolContext) async throws -> KanbanToolAnswer {
        // The document runs through KanbanTool, so it gets the same check of the variables and the same refusal of a
        // subscription as the GraphQL tool.
        let arguments = [Key.query: query, Key.variables: variables, Key.operationName: operationName]
            .compactMapValues { value in value }
        let content = try GeneratedContent(json: KanbanToolJSON.text(arguments))
        let response = try await KanbanTool(graph: context.graph).call(arguments: KanbanArguments(content))
        return KanbanToolAnswer(try JSONSerialization.jsonObject(with: Data(response.utf8)))
    }

    /// Gives a payload whose `variables` is a JSON object as text, so that a caller can send the variables as an
    /// object, as ``KanbanTool`` takes them. The parameter of the operation is a text, because a `@Generable` value
    /// cannot be a free JSON object.
    ///
    /// The payload is read as the resolver reads it: a payload in one `arguments` key is unwrapped
    /// (`OperationResolver.unwrappingArguments(_:)`), and a key matches `variables` in each letter case and with each
    /// `_`, `-`, or white space, as the resolver compares a key (``compacted(_:)``).
    ///
    /// - Parameter arguments: The payload of a call.
    /// - Returns: The same payload, with `variables` as text when it was an object.
    static func normalized(_ arguments: GeneratedContent) -> GeneratedContent {
        let payload = OperationResolver.unwrappingArguments(arguments)
        guard case .structure(var properties, let keys) = payload.kind else {
            return arguments
        }
        let target = compacted(Key.variables)
        var changed = false
        for (key, value) in properties where compacted(key) == target {
            if case .structure = value.kind {
                properties[key] = GeneratedContent(value.jsonString)
                changed = true
            }
        }
        return changed ? GeneratedContent(kind: .structure(properties: properties, orderedKeys: keys)) : arguments
    }

    /// Gives a key in the form in which the resolver of the operation tool compares keys: in lowercase, with no `_`,
    /// `-`, or white space. The resolver has this rule in `OperationResolver.compacted(_:)`, which is not public.
    ///
    /// - Parameter key: The key.
    /// - Returns: The compared form.
    private static func compacted(_ key: String) -> String {
        String(key.lowercased().filter { character in character != "_" && character != "-" && !character.isWhitespace })
    }
}
