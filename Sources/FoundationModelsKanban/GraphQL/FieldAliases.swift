import FoundationModelsExtras

/// The aliases of the fields, the arguments, and the `input` fields of the public schema: the other names that the
/// agent can write for each name (plan.md §4.5, step 5; divergence.md Q9, Q14, E5, tables 4.2 and 4.3).
///
/// The schema has one name for each field, and introspection shows only that name. The forgiving name rewrite of the
/// toolkit reads these tables through ``GraphQLNameRules/kanban``, so that the Swift code stays the one source of the
/// names (plan.md §1). An alias applies only in the positions of its table: a name that has one meaning in one
/// position can have a different meaning, or none, in a different position. For example, `assignee` names `assignees`
/// in a task input and `actor` in the input of `assignTask`. When two names of one position have the same alias, the
/// name of the agent gives `AMBIGUOUS_NAME`.
///
/// Each mutation has an `input` type of its own name (EXTRAS-9 rule 7), so the aliases of the fields of an `input`
/// object are by the name of its type, also when two mutations share the shape of the type: `TrashTaskInput` and
/// `TrashColumnInput` have the same fields, and different aliases.
enum KanbanFieldAliases {
    /// The aliases that are safe at each position of a document. The old names `description` (Board, Tag, Task) and
    /// `text` (Comment) are aliases of `body` (plan.md §12, item 19). `label` is an alias of `tags`, because no field,
    /// argument, or `input` field has the name `tag`.
    static let everywhere: [String: [String]] = [
        "body": ["description", "desc", "text", "content"],
        "tags": ["labels", "label"],
        "created": ["createdAt"],
        "updated": ["updatedAt"],
    ]

    /// The aliases that apply to the fields of each `input` object type.
    static let inEachInput: [String: [String]] = [
        "body": ["notes", "details", "message", "comment"],
    ]

    /// The other names of a node ref in an input of its own node type: the type name, `<type>Id`, `ref`, `uri`, and
    /// `key`.
    ///
    /// - Parameter type: The GraphQL name of the node type in lowercase, for example `task`.
    /// - Returns: The aliases of `id`.
    static func refAliases(ofType type: String) -> [String] {
        [type, "\(type)Id", "ref", "uri", "key"]
    }

    /// The other keys of a column, an actor, or a tag in its single-item field of the board (EXTRAS-9 rule 5): the
    /// aliases of a node ref, its slug, and its name.
    ///
    /// - Parameter type: The GraphQL name of the node type in lowercase, for example `column`.
    /// - Returns: The aliases of `id`.
    private static func itemAliases(ofType type: String) -> [String] {
        refAliases(ofType: type) + ["slug", "name"]
    }

    /// The aliases of the page size of a list: `limit`, the name of the page size in the model tool (catalog contract).
    private static let pageSize = ["limit"]

    /// The aliases of the column of a task.
    static let column = ["state", "status", "lane", "col", "columnId", "to", "toColumn"]

    /// The aliases of the title of a task.
    static let title = ["name", "subject", "summary"]

    /// The aliases of the assignees of a task.
    static let assignees = ["assignTo", "owner", "owners"]

    /// The aliases of the dependencies of a task. `blockedBy` is a synonym here, because the agent means a
    /// dependency (divergence.md Q14).
    static let dependsOn = [
        "dependencies", "dependency", "depends", "deps", "blockers", "prerequisites", "blockedBy",
    ]

    /// The aliases of the priority value of a task input (divergence.md P2 and K15).
    static let priority = ["prio", "urgent"]

    /// The aliases of the version check of `UpdateTaskInput` (divergence.md §18).
    static let ifVersion = ["version", "expectedVersion", "baseVersion", "ifMatch", "etag"]

    /// The aliases of the avatar of an actor input (divergence.md Q19).
    private static let avatar = ["avatarUrl", "image", "imageUrl", "icon", "picture", "photo", "emoji"]

    /// The aliases of the model of a board input (divergence.md Q19).
    private static let model = ["modelId", "chatModel", "agentModel", "llm"]

    /// The aliases of the trigger fields of a column (divergence.md §22): the skill of the trigger, and `next`.
    private static let columnTrigger = [
        "trigger": ["skill", "triggerSkill", "onEnter", "onEntry"],
        "next": ["autoAdvance", "advance", "moveNext", "goNext"],
    ]

    /// The aliases of the `id` of an input that names a task.
    static let taskID = refAliases(ofType: "task")

    /// The aliases of the `id` of an input that names a comment.
    private static let commentID = refAliases(ofType: "comment")

    /// The aliases of a `task` field that holds the task of a comment.
    private static let commentTask = ["taskId"]

    /// The aliases of the fields of the input of `moveTask` and `copyTask`: the task, the column, the neighbors, and
    /// the target board (divergence.md Q21).
    private static let taskPlacement = [
        "id": taskID, "column": column, "before": ["beforeId", "beforeTask"], "after": ["afterId", "afterTask"],
        "board": ["toBoard", "targetBoard", "destination", "repo"],
    ]

    /// The aliases of the `id` field of an input that names a list of tasks (divergence.md §20): the aliases of a task
    /// ref, and the plural forms.
    private static let taskListID = taskID + ["ids", "tasks", "taskIds", "refs", "uris", "keys"]

    /// The aliases of the list field `id` of `MoveTasksInput` (divergence.md §20).
    private static let taskList = ["id": taskListID]

    /// The aliases of the fields of `TrashTasksInput` and `RestoreTasksInput`: their list field is `ids` (the shared
    /// name of `docs/SHARED-SURFACES.md` of FoundationModelsExtras), and `id` and the other names of a list of tasks
    /// are its aliases, so that an old call with `id: [...]` still runs.
    private static let trashList = ["ids": ["id"] + taskListID.filter { alias in alias != "ids" }]

    /// Gives the aliases of `MoveTaskInput` with no `board` field, together with more aliases. Each input that moves
    /// tasks only in their own board, for example `MoveTasksInput` and `RejectTaskInput`, uses this table.
    ///
    /// - Parameter extra: The aliases to add. An alias list of `extra` replaces the placement list of the same field.
    /// - Returns: The alias table.
    private static func taskPlacementWithoutBoard(merging extra: [String: [String]]) -> [String: [String]] {
        taskPlacement
            .filter { field, _ in field != "board" }
            .merging(extra) { _, value in value }
    }

    /// The aliases of the fields of `MoveTasksInput` (divergence.md §20): the aliases of `MoveTaskInput` with no
    /// `board` field, and the aliases of a list of tasks.
    private static let taskBlockPlacement = taskPlacementWithoutBoard(merging: taskList)

    /// The aliases of the comment of `RejectTaskInput` (divergence.md §21). The input has no `body` field, so the
    /// `body` aliases of ``everywhere`` and ``inEachInput`` do not apply there, and these names name only the comment.
    private static let rejectComment = ["body", "message", "text", "reason", "feedback", "note", "notes"]

    /// The aliases of the fields of `RejectTaskInput` (divergence.md §21): the aliases of `MoveTaskInput` with no
    /// `board` field, and the aliases of the comment.
    private static let taskReject = taskPlacementWithoutBoard(merging: ["comment": rejectComment])

    /// The aliases of the fields of `MoveColumnInput` (divergence.md §25): the aliases of a column ref, and of the
    /// neighbor columns.
    private static let columnPlacement = nodeReference(ofType: "column").merging([
        "before": ["beforeId", "beforeColumn"], "after": ["afterId", "afterColumn"],
    ]) { reference, _ in reference }

    /// The aliases of the `boards` argument of `checkLinks` and `repairLinks`: the boards of the links (divergence.md
    /// M9).
    private static let linkBoards = ["board", "ids", "id", "keys", "key", "repos", "repo", "paths", "path"]

    /// The aliases of the reach option and the dry run option of `repairLinks` and `collectBoards` (divergence.md M9).
    private static let repairOptions = [
        "reach": ["reachable", "includeReachable", "related", "allBoards"],
        "dryRun": ["dry", "preview", "simulate", "whatIf", "plan"],
    ]

    /// The aliases of the fields of `RepairLinksInput` (divergence.md M9): the boards, the reach option, and the dry
    /// run option.
    private static let linkRepair = repairOptions.merging(["boards": linkBoards]) { option, _ in option }

    /// The aliases of the fields of `CollectBoardsInput` (divergence.md M9): the source boards, the target board, the
    /// reach option, and the dry run option.
    private static let boardCollect = repairOptions.merging([
        "sources": ["source", "boards", "board", "from", "folders", "folder", "paths", "path", "repos", "repo"],
        "target": ["into", "to", "destination", "targetBoard", "toBoard"],
    ]) { option, _ in option }

    /// The aliases of the state of a checklist item (divergence.md §30, §31).
    private static let checklistItemChecked = ["done", "isChecked", "isDone", "complete", "completed"]

    /// The aliases of the item ref of `UpdateChecklistItemInput` and `RemoveChecklistItemInput` (divergence.md §30,
    /// §32).
    private static let checklistItemReference = ["subtask", "checklistItem", "index", "line"]

    /// The aliases of the fields of `UpdateChecklistItemInput` (divergence.md §30): the task, the item, the state, and
    /// the text.
    private static let checklistItemChange = [
        "id": taskID,
        "item": checklistItemReference,
        "checked": checklistItemChecked,
        "text": ["newText", "title", "name"],
    ]

    /// The aliases of the fields of `AddChecklistItemInput` (divergence.md §31): the task, the text, the state, and
    /// the neighbor items.
    private static let checklistItemAddition = [
        "id": taskID,
        "text": ["item", "subtask", "checklistItem", "title", "name"],
        "checked": checklistItemChecked,
        "before": ["beforeItem", "beforeIndex", "above"],
        "after": ["afterItem", "afterIndex", "below"],
    ]

    /// The aliases of the fields of `RemoveChecklistItemInput` (divergence.md §32): the task and the item.
    private static let checklistItemDeletion = ["id": taskID, "item": checklistItemReference]

    /// The aliases of the fields of `AssignTaskInput` and `UnassignTaskInput`: the task and the actor.
    private static let taskAssignee = ["id": taskID, "actor": ["assignee", "actorId", "user", "who"]]

    /// The aliases of the fields of an `input` type that names one comment, and can name the task of the comment.
    private static let commentReference = ["id": commentID, "task": commentTask]

    /// The aliases of the fields of `InitBoardInput` and `UpdateBoardInput`.
    private static let boardChange = ["model": model]

    /// The aliases of the fields of `UndoChangeInput` and `RedoChangeInput`.
    private static let reverseInput = ["txn": ["transaction", "txnId", "id"]]

    /// Gives the aliases of the `id` field of an `input` type that names one node of its own node type.
    ///
    /// - Parameter type: The GraphQL name of the node type in lowercase, for example `task`.
    /// - Returns: The aliases of the `id` field.
    private static func nodeReference(ofType type: String) -> [String: [String]] {
        ["id": refAliases(ofType: type)]
    }

    /// The aliases of each object type and each `input` object type, by its GraphQL name. The alias of a mutation
    /// name can be the bare verb (EXTRAS-9 rule 7): `undo` names `undoChange`.
    private static let byType: [String: [String: [String]]] = [
        // `find` is an alias of the search on each noun (catalog contract). The noun table gives `findTasks` at the
        // root, and this gives it in `board { … }`.
        "Board": ["searchTasks": ["findTasks"]],
        "Task": [
            "column": ["status", "state", "lane"],
            "timeline": ["history", "activity", "events", "log", "taskHistory"],
        ],
        "Mutation": [
            // `trash` is the verb of the Trash (decision of the user, 2026-12-07). The old names `remove` and
            // `delete` of a trash stay as its aliases, and `rm` and `del` reach `trash` by the verbs of the noun
            // (``GraphQLNameRules/kanban``). The noun table gives the aliases of `trashTask`.
            "trashTasks": ["removeTasks", "deleteTasks"],
            "unassignTask": ["removeAssignee"], "assignTask": ["addAssignee"], "undoChange": ["undo"],
            "redoChange": ["redo"], "rejectTask": ["rejectReview"],
            "updateChecklistItem": ["checkSubtask", "updateSubtask", "checkItem"],
            "addChecklistItem": ["addSubtask", "addItem", "appendSubtask"],
            // A checklist item is a line of a body, so it has no Trash: `remove` is its verb. The old `delete` name
            // stays as its alias (catalog contract, rule 3), and `rm` and `del` reach `remove` by the verbs of the
            // toolkit.
            "removeChecklistItem": [
                "deleteChecklistItem", "deleteSubtask", "deleteItem", "removeSubtask", "removeItem",
            ],
            "trashColumn": ["removeColumn", "deleteColumn"], "trashActor": ["removeActor", "deleteActor"],
            "trashComment": ["removeComment", "deleteComment"], "trashTag": ["removeTag", "deleteTag"],
        ],
        "Subscription": ["changes": ["kanbanChanges"]],
        "AddTaskInput": [
            "title": title, "column": column, "assignees": assignees, "dependsOn": dependsOn, "priority": priority,
        ],
        "UpdateTaskInput": [
            "id": taskID, "title": title, "column": column, "assignees": assignees, "dependsOn": dependsOn,
            "priority": priority, "ifVersion": ifVersion,
        ],
        "MoveTaskInput": taskPlacement,
        "CopyTaskInput": taskPlacement,
        "CompleteTaskInput": nodeReference(ofType: "task"),
        "AssignTaskInput": taskAssignee,
        "UnassignTaskInput": taskAssignee,
        "TagTaskInput": nodeReference(ofType: "task"),
        "UntagTaskInput": nodeReference(ofType: "task"),
        "TrashTaskInput": nodeReference(ofType: "task"),
        "RestoreTaskInput": nodeReference(ofType: "task"),
        "MoveTasksInput": taskBlockPlacement,
        "TrashTasksInput": trashList,
        "RestoreTasksInput": trashList,
        "RejectTaskInput": taskReject,
        "UpdateChecklistItemInput": checklistItemChange,
        "AddChecklistItemInput": checklistItemAddition,
        "RemoveChecklistItemInput": checklistItemDeletion,
        "AddCommentInput": ["task": commentTask, "actor": ["author", "user"]],
        "UpdateCommentInput": commentReference,
        "TrashCommentInput": commentReference,
        "RestoreCommentInput": commentReference,
        "Column": columnTrigger,
        "AddColumnInput": columnTrigger,
        "UpdateColumnInput": nodeReference(ofType: "column").merging(columnTrigger) { reference, _ in reference },
        "TrashColumnInput": nodeReference(ofType: "column"),
        "RestoreColumnInput": nodeReference(ofType: "column"),
        "MoveColumnInput": columnPlacement,
        "AddActorInput": ["avatar": avatar],
        "UpdateActorInput": ["id": refAliases(ofType: "actor"), "avatar": avatar],
        "TrashActorInput": nodeReference(ofType: "actor"),
        "RestoreActorInput": nodeReference(ofType: "actor"),
        "InitBoardInput": boardChange,
        "UpdateBoardInput": boardChange,
        "UpdateTagInput": nodeReference(ofType: "tag"),
        "TrashTagInput": nodeReference(ofType: "tag"),
        "RestoreTagInput": nodeReference(ofType: "tag"),
        "UndoChangeInput": reverseInput,
        "RedoChangeInput": reverseInput,
        "RepairLinksInput": linkRepair,
        "CollectBoardsInput": boardCollect,
    ]

    /// The aliases of the arguments of each field, by the coordinate `Type.field`. A mutation has no argument but
    /// `input`, so the aliases of its fields are in ``byType``, by the name of its `input` type.
    private static let byField: [String: [String: [String]]] = [
        "Query.board": ["id": ["path", "board", "key", "repo"]],
        "Query.checkLinks": ["boards": linkBoards],
        "Query.node": ["id": ["task", "column", "actor", "tag", "comment", "ref", "uri", "key", "nodeId"]],
        "Board.task": ["id": taskID],
        "Board.column": ["id": itemAliases(ofType: "column")],
        "Board.actor": ["id": itemAliases(ofType: "actor")],
        "Board.tag": ["id": itemAliases(ofType: "tag")],
        "Board.tasks": ["first": pageSize, "after": ["cursor"]],
        "Board.searchTasks": ["query": ["text", "q"], "first": pageSize, "after": ["cursor"]],
        "Board.history": ["first": pageSize, "after": ["cursor"]],
        "Column.tasks": ["first": pageSize, "after": ["cursor"]],
        "Actor.tasks": ["first": pageSize, "after": ["cursor"]],
        "Tag.tasks": ["first": pageSize, "after": ["cursor"]],
        "Task.timeline": ["first": pageSize, "after": ["cursor"]],
    ]

    /// The alias tables of the public schema, for the toolkit name rewrite.
    static let table = GraphQLAliasTable(
        everywhere: everywhere,
        inEachInput: inEachInput,
        byType: byType,
        byField: byField
    )
}
