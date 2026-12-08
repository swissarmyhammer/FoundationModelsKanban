import FoundationModelsMetadataRegistry

/// The descriptions of the public schema (divergence.md R17).
///
/// The agent learns the schema with introspection (plan.md §12 item 10). Introspection and the SDL show these texts,
/// so that the agent learns what a field or an argument does when its name does not tell it. Each text is short, so
/// that the SDL stays small. The texts tell only the behavior that the code has now.
enum SchemaDescription {
    /// The form of the full URI of a task, for example a task on a different board.
    static let taskURIForm = "kanban://<board-key>/task/<id>"

    /// The rule for a dependency on a task of a different board: only the full URI names it.
    private static let crossBoardDependency =
        "For a task on a different board, give its full \(taskURIForm) URI."

    /// The forms of a board ref (plan.md §6.6).
    private static let boardForms =
        "A board key, a repo directory name, a repo path, or a kanban://<board-key> URI."

    /// The rule for a task ref that is the slug of a task title (divergence.md C3, E4).
    private static let taskTitleSlugRef = """
        A task ref can also be the title slug of a task, for example fix-login-bug for the title Fix login bug. A \
        ULID or a short id wins over a title slug. When two tasks have the title slug, the call uses the first \
        (a live task, then the lowest id) and gives a \(RefResolver.sharedTitleSlugWarningCode) warning.
        """

    // MARK: - Board refs

    /// The `id` argument of `Query.board`.
    static let boardToRead = "The board to read. \(boardForms) No value reads the current board."

    /// The `board` argument of `Query.tasks`, `Query.task`, and `Query.searchTasks`.
    static let taskBoard = "The board of the tasks. \(boardForms) No value reads the current board."

    /// The `Query.tasks` field.
    static let queryTasks = """
        One page of the tasks of a board that the filter selects: Board.tasks of that board. \(taskListOrder)
        """

    /// The order of a list of tasks in pages: `Board.tasks`, `Query.tasks`, and the `tasks` field of `Column`,
    /// `Actor`, and `Tag`.
    static let taskListOrder = """
        The tasks in the Trash that the filter keeps come first, the newest trash id first. Then the live tasks come \
        in board order. The cursor keeps this order across the pages.
        """

    /// The `Query.task` field.
    static let queryTask = "One task of a board by its id, or null: Board.task of that board."

    /// The `Query.searchTasks` field.
    static let querySearchTasks = "One page of the tasks of a board that match the query: Board.searchTasks of that board."

    /// The `boards` argument of `Query.checkLinks`.
    static let boardsToCheck = """
        The boards whose links to check. Each item is a board ref. \(boardForms) No value, or an empty list, checks \
        the current board.
        """

    /// The `board` argument of `Subscription.changes`.
    static let boardToObserve = "The board to observe. \(boardForms) No value observes the current board."

    /// The `board` argument of `Query.cursor`.
    static let cursorBoard = "The board of the cursor. \(boardForms) No value gives the cursor of the current board."

    /// The `board` field of a mutation input.
    static let boardToChange = """
        The board to change. \(boardForms) No value changes the current board. The short refs of the input name \
        nodes of this board.
        """

    /// The `board` field of `UndoChangeInput` and `RedoChangeInput`.
    static let boardOfTransaction = """
        The board that holds the transaction. \(boardForms) No value searches the current board and the loaded \
        related boards.
        """

    /// The `boards` field of `UndoChangeInput` and `RedoChangeInput`.
    static let copiesOfTransaction = """
        More copies of the other boards of the transaction to reverse, for example the path of a second worktree of \
        a repo.
        """

    // MARK: - Filters

    /// The rule of a list or a feed, which tests each item. In a search, a plain word only ranks.
    private static let wordTest = "Here each plain word is a test: the text of the item must have it."

    /// The `filter` argument of a task list: `Board.tasks`, and the `tasks` field of `Column`, `Actor`, and `Tag`.
    static let taskFilter = """
        \(SearchQuery.syntaxSummary) \(wordTest) \(taskKeys) No filter gives each live task, done or not. A task in \
        the Trash shows only when the filter names trashed, for example is:trashed. \(blankFilter)
        """

    /// The metadata of a task that a query can name: facts of the board, not a part of the syntax.
    static let taskKeys = """
        A task refers to its column, its assignees, its tags, the tasks that it depends on, and its comments. \
        Examples: column:todo, assignee:alice, dependsOn:<task>. The column, the assignees, and the tags also give \
        the keys <noun>.id (the full id) and <noun>.name (the name): column.name:"In Progress", actor.id:<id>, \
        tag.name:bug. A virtual tag, for example \
        #\(VirtualTag.ready.rawValue), is also a tag.
        """

    /// The `filter` argument of `Board.nextTask`.
    static let nextTaskFilter = "\(SearchQuery.syntaxSummary) \(wordTest) \(taskKeys) \(blankFilter)"

    /// The rule of a blank `filter` argument, the same for each list, `nextTask`, the change feed, and the filter of
    /// `searchTasks` (the rule of `SearchQuery.listPage` of the registry).
    static let blankFilter = "A blank filter is no filter."

    /// The rule of the `filter` argument of each part of the change feed: the test of the updates.
    private static let updateFilterRule = """
        \(SearchQuery.syntaxSummary) \(wordTest) An update stays when its node matches. The key type is the node type: \
        type:task, type:column, type:tag, type:actor, type:comment, or type:board. Of the updates of a task in the \
        Trash, only its move to the Trash stays, unless the filter has is:trashed. \(blankFilter)
        """

    /// The `filter` argument of the changes of the feed: `Board.history` and `Subscription.changes`.
    static let updateFilter = """
        \(updateFilterRule) A node that emptyTrash removed has no update: its id stays in Change.removed when its id \
        and its type match, for example type:task, and a change stays when an update or such an id stays. No filter \
        in Change.updates keeps each update of the change.
        """

    /// The `filter` argument of `Change.updates`. It tests only the updates, so it does not change `Change.removed`.
    static let changeUpdatesFilter = "\(updateFilterRule) No filter keeps each update of the change."

    // MARK: - Task fields

    /// The `Task.dependsOn` field.
    static let taskDependsOn = """
        The tasks that this task depends on: the dependsOn edges and the task URLs in the body. A task in the Trash is \
        in this list, with trashedAt set; it does not stop this task. A task on a different board has a full \
        \(taskURIForm) id. A dependency that no loaded board has, also a task that emptyTrash removed, is not in this \
        list. See unresolvedDependsOn.
        """

    /// The `Task.blockedBy` field.
    static let taskBlockedBy = """
        The live tasks that stop this task: each dependency that is not done, or that is in a dependency cycle with \
        this task. The tasks of other boards are in the list. A task in the Trash never stops a task, so it is not in \
        this list. A dependency that cannot resolve is not in this list. See unresolvedDependsOn.
        """

    /// The `Task.unresolvedDependsOn` field.
    static let taskUnresolvedDependsOn = """
        The full kanban:// URI of each dependency that no loaded board has as a task. For example, a URI with a \
        typo, or a task of a repo that is not on this computer. Each one stops the task, except a task that \
        emptyTrash removed for good: it is in this list, and it does not stop the task.
        """

    /// The `Task.ready` field.
    static let taskReady = """
        True when no dependency stops the task. The column of the task has no effect, so a done task can be ready. \
        The #\(VirtualTag.ready.rawValue) virtual tag gives only the open tasks that are ready.
        """

    /// The `Task.virtualTags` field: the names of all virtual tags, from ``VirtualTag``.
    static let taskVirtualTags = """
        The virtual tags of the task, from its state: \
        \(VirtualTag.allCases.map(\.rawValue).joined(separator: ", ")). A filter can name them, for example \
        #\(VirtualTag.ready.rawValue).
        """

    // MARK: - Board fields

    /// The `Board.task` field (EXTRAS-9 rule 5).
    static let boardTask = singleItem(
        of: "task",
        forms: "its ULID, a ULID prefix, ^<short id>, its title slug, task/<ULID>"
    )

    /// The `Board.column` field (EXTRAS-9 rule 5).
    static let boardColumn = singleItem(of: "column", forms: "its slug, its name, column/<slug>")

    /// The `Board.actor` field (EXTRAS-9 rule 5).
    static let boardActor = singleItem(of: "actor", forms: "its slug, its name, actor/<slug>")

    /// The `Board.tag` field (EXTRAS-9 rule 5).
    static let boardTag = singleItem(of: "tag", forms: "its name, tag/<id>")

    /// Gives the description of a single-item field of the board (EXTRAS-9 rule 5).
    ///
    /// - Parameters:
    ///   - noun: The node type in lowercase, for example `column`.
    ///   - forms: The short forms of the id of the node, for example `its slug, its name, column/<slug>`.
    /// - Returns: The description.
    private static func singleItem(of noun: String, forms: String) -> String {
        "One live \(noun) of the board by its id: \(forms), or the full kanban:// URI. Null, with no error, when no "
            + "live \(noun) has the id."
    }

    /// The `Board.nextTask` field.
    static let nextTask = """
        The first task in board order that has the \(VirtualTag.ready.rawValue) virtual tag and matches the filter: \
        a live task that is not done, and that no dependency stops. Null when no task is ready.
        """

    /// The `Board.model` field and the `model` field of `InitBoardInput` and `UpdateBoardInput` (divergence.md Q19).
    static let boardModel = """
        The model of the board as text, for example the chat model haiku, or null. The board does not check the text.
        """

    /// The `Board.virtualTags` field (divergence.md Q19).
    static let boardVirtualTags = """
        One page of the virtual tags, with the name, color, and description of each one, in a fixed order: READY \
        first. A virtual tag is not stored: the board calculates it for each task. See Task.virtualTags.
        """

    /// The `BoardSummary.totalActors` field (divergence.md Q19).
    static let summaryTotalActors = "The number of live actors of the board."

    /// The `Column.taskCount` field (divergence.md Q19).
    static let columnTaskCount = """
        The number of live tasks in the column. A task whose column is not a live column counts in the first column.
        """

    /// The `Column.readyCount` field (divergence.md Q19).
    static let columnReadyCount = """
        The number of live tasks in the column that no dependency stops. A done task can be ready, the same as \
        Task.ready.
        """

    // MARK: - Virtual tag fields

    /// The `VirtualTag.name` field.
    static let virtualTagName = """
        The name of the virtual tag, for example \(VirtualTag.ready.rawValue). A filter atom #name matches it.
        """

    /// The `VirtualTag.color` field.
    static let virtualTagColor = "The display color of the virtual tag: 6 hex digits with no #."

    /// The `VirtualTag.description` field.
    static let virtualTagDescription = "The meaning of the virtual tag in one sentence."

    // MARK: - Actor and progress fields

    /// The `Actor.aliases` field (divergence.md §26). With `id` and `name`, the `Actor` type has the fields of the
    /// `Actor` type of FoundationModelsExtras (`SchemaBuilder.addActorType()`), in the same form.
    static let actorAliases = """
        The ids of the person that this actor records, for example local/<user name> and the iCloud user record id, \
        in sort order. Empty for an actor that no client of a person wrote, for example an agent.
        """

    /// The `Query.viewer` field (divergence.md §26).
    static let queryViewer = """
        The caller of this call. Compare viewer.actor.id with the actor.id of a Change to find the changes of the \
        caller.
        """

    /// The `Viewer` type (divergence.md §26).
    static let viewer = "The caller of a call."

    /// The `Viewer.actor` field (divergence.md §26).
    static let viewerActor = """
        The actor that the changes of this call reference: the person of the client, or the agent of the session \
        when the client gives no person. Its id, name, and aliases have the same form as the Actor of other \
        endpoints.
        """

    /// The `Actor.avatar` field and the `avatar` field of `AddActorInput` and `UpdateActorInput` (divergence.md Q19).
    static let actorAvatar = """
        The avatar of the actor as text, for example a URL or an emoji. Null when the actor has no avatar.
        """

    /// The `name` field of `AddActorInput`.
    static let addActorName = "The name of the actor. No name gives the slug of the id as the name."

    /// The `Progress.percent` field (divergence.md Q19).
    static let progressPercent = "The part of the checklist that is checked, from 0 to 100: fraction times 100."

    // MARK: - Task inputs

    /// The `board` field of `MoveTaskInput` and `CopyTaskInput` (divergence.md Q21, E6).
    static let taskTargetBoard = """
        The board to move or copy the task to. \(boardForms) No value, or the board of the task, keeps the task in \
        its board. The new task keeps its tags (a missing tag is made), and each ref to the old board becomes a full \
        URI. A move puts the old task in the Trash and adds a line with the new URI to its body. One undo reverses \
        both boards.
        """

    /// The `dependsOn` field of `AddTaskInput`.
    static let addTaskDependsOn = """
        The tasks that this task depends on. A short ref names a task of the board of the input. \
        \(taskTitleSlugRef) \(crossBoardDependency) A task URL in the body is also a dependency.
        """

    /// The `dependsOn` field of `UpdateTaskInput`.
    static let updateTaskDependsOn = """
        The new list of the tasks that this task depends on. It replaces the old list, and removes from the body the \
        task URLs that the list drops. A short ref names a task of the board of this task. \(taskTitleSlugRef) \
        \(crossBoardDependency)
        """

    /// The `column` field of `UpdateTaskInput` (divergence.md E5).
    static let updateTaskColumn = """
        The column to move the task to, in the same change. The task goes to the end of the column, or to the top \
        when the priority moves it there. A slug that no column has makes the column, the same as moveTask.
        """

    /// The `ifVersion` field of `UpdateTaskInput` (divergence.md §18).
    static let updateTaskIfVersion = """
        The version of the task that you read (Task.version). When a different change came first, the call gives \
        STALE_WRITE with the current version and writes nothing. No value writes with no check.
        """

    /// The `priority` field of `AddTaskInput` and `UpdateTaskInput` (divergence.md P2 and K15).
    static let taskPriority = """
        Not stored: a task has no priority field, and the place in the column is the priority. urgent, critical, \
        high, P0, P1, or true moves the task to the top of its column; low, P3, or P4 moves it to the end. Each other \
        value makes no move. The case does not matter, and the response gives a warning.
        """

    // MARK: - Comment inputs

    /// The `task` field of `UpdateCommentInput`, `TrashCommentInput`, and `RestoreCommentInput` (divergence.md E5,
    /// K16).
    static let commentTask = """
        The task of the comment. The comment id alone names the comment. When this task is not the task of the \
        comment, the call gives NOT_FOUND and changes nothing.
        """

    // MARK: - Link checks

    /// The `Query.checkLinks` field (divergence.md M9).
    static let checkLinks = """
        Reads the stored links of the boards and gives one page of them, each with its class, in the order of the \
        board, the task, the field, and the target. The links are the dependsOn edges, the assignee URIs, and the \
        task URLs in the body of each live task, and the moved line of each task in the Trash. Reads only.
        """

    /// The `LinkCheck.board` field.
    static let linkBoard = "The current key of the board that holds the link."

    /// The `LinkCheck.node` field.
    static let linkNode = "The full URI of the task that holds the link."

    /// The `LinkCheck.field` field.
    static let linkField = """
        Where the task holds the link: \(LinkField.dependsOn.rawValue), \(LinkField.assignee.rawValue), \
        \(LinkField.body.rawValue) (a task URL in the body), or \(LinkField.trashed.rawValue) (the line of a \
        moved task in the Trash).
        """

    /// The `LinkCheck.target` field.
    static let linkTarget = """
        The target of the link as a full kanban:// URI. A dependsOn link that the board stores with no board key gets \
        the current key of the board.
        """

    /// The `LinkCheck.status` field. The exact rule is in ``LinkedBoard/check(of:)``.
    static let linkStatus = """
        \(LinkStatus.ok.rawValue): the link names its board by a name that is not an old name, and the board has \
        the node or cannot be read. \(LinkStatus.oldName.rawValue): the same, with an old name of the board. \
        \(LinkStatus.dangling.rawValue): no reachable board has the name. \(LinkStatus.missingNode.rawValue): the \
        board is found, and it does not have the node.
        """

    /// The `LinkCheck.currentName` field.
    static let linkCurrentName = """
        The current key of the board that the link names. Null for a \(LinkStatus.dangling.rawValue) link.
        """

    // MARK: - Link repairs

    /// The `Mutation.repairLinks` field (divergence.md M9).
    static let repairLinks = """
        Rewrites each \(LinkStatus.oldName.rawValue) link of the boards to the current name of its board, and lists \
        each \(LinkStatus.oldName.rawValue) and \(LinkStatus.dangling.rawValue) link. A \
        \(LinkStatus.dangling.rawValue) link does not change. One undoChange reverses the rewrite in each board.
        """

    /// The `RepairLinksInput` type (divergence.md M9).
    static let repairLinksInput = """
        The fields of repairLinks. No field is required: input: {} rewrites the links of the current board.
        """

    /// The `boards` field of `RepairLinksInput`.
    static let boardsToRepair = """
        The boards whose links to rewrite. Each item is a board ref. \(boardForms) No value, or an empty list, names \
        the current board. The call writes to no other board, unless reach is true.
        """

    /// The `reach` field of `RepairLinksInput`.
    static let repairReach = """
        True also rewrites the links of each board that the scan reaches: the boards of Query.boards.
        """

    /// The `dryRun` field of `RepairLinksInput`.
    static let repairDryRun = "True lists the same links and writes nothing."

    /// The `LinkRepair.newTarget` field.
    static let linkNewTarget = """
        The link after the rewrite: the full kanban:// URI with the current name of its board. Null for a \
        \(LinkStatus.dangling.rawValue) link, which does not change.
        """

    // MARK: - Collect

    /// The `Mutation.collectBoards` field (divergence.md M9).
    static let collectBoards = """
        Combines the .kanban folders of the source boards into the target board, the same as a git union merge. Tasks \
        and comments keep their ids. A column, a tag, or an actor with the same slug becomes one node, and the event \
        order decides a field that two boards set. Each name of a source becomes an old name of the target, and the \
        call removes each source .kanban folder. The call rewrites each \(LinkStatus.oldName.rawValue) link of the \
        target to the current name. undoChange does not reverse the call. A board of the old Rust kanban gives \
        INCOMPATIBLE_BOARD and the call writes nothing.
        """

    /// The `CollectBoardsInput` type (divergence.md M9).
    static let collectBoardsInput = """
        The fields of collectBoards. No field is required: no sources collects no board.
        """

    /// The `sources` field of `CollectBoardsInput`.
    static let collectSources = """
        The boards to combine into the target. Each item is a folder that holds a .kanban folder (also a subfolder of \
        a git repo), or a board ref. \(boardForms) A source that is the target is left out.
        """

    /// The `target` field of `CollectBoardsInput`.
    static let collectTarget = """
        The board that gets the sources: a board ref. \(boardForms) No value names the current board. A target with \
        no board gets a new board with a new board ID. In a git repo, the target is the top folder of the repo.
        """

    /// The `reach` field of `CollectBoardsInput`.
    static let collectReach = """
        True also rewrites each link of otherLinks: the link then names the target by its current key. Otherwise the \
        call only lists these links.
        """

    /// The `dryRun` field of `CollectBoardsInput`.
    static let collectDryRun = "True lists the slug merges, the conflicts, and the link repairs, and writes nothing."

    /// The `CollectBoardsResult.target` field.
    static let collectResultTarget = "The current key of the target board."

    /// The `CollectBoardsResult.sources` field.
    static let collectResultSources = "Each source board: its folder and its names, which are old names of the target."

    /// The `CollectBoardsResult.slugMerges` field.
    static let collectResultSlugMerges = "Each column, tag, and actor that more than one board has: one node now."

    /// The `CollectBoardsResult.conflicts` field.
    static let collectResultConflicts = "Each field that two or more boards set to different values, and the winner."

    /// The `CollectBoardsResult.repairs` field. The exact rule is on ``CollectReport/repairs``.
    static let collectResultRepairs = """
        The \(LinkStatus.oldName.rawValue) and \(LinkStatus.dangling.rawValue) links of the target after the merge, \
        and with reach also the links of otherLinks. A \(LinkStatus.dangling.rawValue) link has no new target and \
        does not change.
        """

    /// The `CollectBoardsResult.otherLinks` field. The exact rule is on ``CollectReport/otherLinks``.
    static let collectResultOtherLinks = """
        Each link of a different board that the scan reaches, that names a source by a name that is an old name of \
        the target after the merge, and whose node the target has. Only reach rewrites these links.
        """

    /// The `CollectBoardsResult.dryRun` field.
    static let collectResultDryRun = "True for a dry run: the call wrote nothing."

    /// The `CollectedBoard.path` field.
    static let collectedPath = "The folder of the source board."

    /// The `CollectedBoard.names` field.
    static let collectedNames = """
        The names of the source board, each one time: the key that the board ref of the call gave, its board IDs, its \
        git key, and its old names.
        """

    /// The `SlugMerge.node` field and the `FieldConflict.node` field.
    static let collectNode = "The full URI of the node in the target board."

    /// The `SlugMerge.boards` field.
    static let slugMergeBoards = "The folder of each board that has the node, the target first."

    /// The `FieldConflict.field` field.
    static let conflictField = "The name of the field, for example name, or body."

    /// The `FieldConflict.values` field.
    static let conflictValues = "The value that each board gives the field, each one time."

    /// The `FieldConflict.winner` field.
    static let conflictWinner = """
        The value after the collect: the merge of the events of all the boards. Null when a property has no value. An \
        empty body gives the empty text.
        """
}
