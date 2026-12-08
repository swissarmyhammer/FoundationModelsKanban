import FoundationModelsMetadataRegistry

/// The descriptions of the query fields and of the object types of the public schema: the `Node` interface, the
/// board types, the task types, and the `Priority` scalar (EXTRAS-9 rule 11). Each part of the schema has a
/// description, because the agent learns the schema with introspection.
extension SchemaDescription {
    // MARK: - Query fields

    /// The `Query.board` field.
    static let queryBoard = """
        One board: the current board, or the board that id names. The board of a different repo is read from its \
        .kanban folder.
        """

    /// The `Query.node` field.
    static let queryNode = """
        One node of any type by its id, live or in the Trash. Null when no node has the id. A full URI of a different \
        board reads that board.
        """

    /// The `id` argument of `Query.node`, and of the single-item fields of `Board`: `task`, `column`, `actor`, and
    /// `tag`.
    static let nodeID = "The id of the node: its full kanban:// URI, or a short form."

    /// The `Query.nodes` field.
    static let queryNodes = """
        The nodes of the ids, in the order of the ids, live or in the Trash. An id that names no node is not in the \
        list.
        """

    /// The `ids` argument of `Query.nodes`.
    static let nodeIDs = "The ids of the nodes. Each id is a full kanban:// URI, or a short form."

    /// The `Query.boards` field (``BoardLocator/places(around:)``).
    static let queryBoards = """
        One page of the boards that the scan finds, with their paths, in the order of the board key, then of the \
        path. The scan looks at each repo or board folder one level down in the parent folder of the current repo, \
        the current repo included, then in each search root of the config. A board that cannot be read is not in the \
        list, and the response gives a warning that names it.
        """

    /// The `enabled` argument of `Query.boards`.
    static let boardsEnabled = """
        True lists only the copies that have a board log (.kanban/board.jsonl), false lists only the copies that do \
        not. No value lists each copy.
        """

    // MARK: - Node interface

    /// The `Node` interface.
    static let node = """
        A node of the graph: a board, a column, an actor, a tag, a task, or a comment. Each node has a Markdown body.
        """

    /// The `id` field of `Node`.
    static let nodeIDField = "The full kanban:// URI of the node."

    /// The `body` field of `Node`.
    static let nodeBody = "The Markdown body of the node. Empty when the node has no body."

    /// The `created` field of `Node`.
    static let nodeCreated = "The time of the first change of the node."

    /// The `updated` field of `Node`.
    static let nodeUpdated = "The time of the last change of the node."

    /// The `trashedAt` field of `Node`.
    static let nodeTrashedAt = """
        The time when the node went to the Trash, in ISO 8601 and UTC. Null for a live node; a value means that the \
        node is in the Trash.
        """

    /// The `trashID` field of `Node` (the shared item field of the Trash, `docs/SHARED-SURFACES.md` of Extras).
    static let nodeTrashID = """
        The trash id of the node: the ULID of the event that moved the node to the Trash. Null for a live node. A \
        list of tasks gives the tasks in the Trash first, the newest trash id first.
        """

    /// The `version` field of `Node` (divergence.md §18).
    static let nodeVersion = """
        The version of the node: the ULID of its last change. Each change of the node gives a new version. Give it \
        as ifVersion to updateTask, so that the call writes only when no other change came first. Null only for a \
        board that no change wrote yet.
        """

    // MARK: - Board

    /// The `Board` type.
    static let board = """
        A kanban board: the root of its columns, actors, tags, and tasks. The events of the board are in the .kanban \
        folder of its repo.
        """

    /// The `Board.key` field.
    static let boardKey = """
        The current key of the board, for example github.com/owner/repo. The kanban:// URI of each node of the board \
        starts with it.
        """

    /// The `Board.name` field.
    static let boardNameField = "The display name of the board."

    /// The `Board.columns` field.
    static let boardColumns = """
        One page of the live columns, in board order: by order, then by id. The first column comes first, the \
        terminal column last.
        """

    /// The `Board.actors` field.
    static let boardActors = "One page of the live actors of the board, in the order of their ids."

    /// The `Board.tags` field.
    static let boardTags = """
        One page of the live tags of the board, in the order of their ids. A renamed tag is not in the list; the tag \
        of its new name is.
        """

    /// The `Board.tasks` field.
    static let boardTasks = "One page of the tasks that the filter selects. \(taskListOrder)"

    /// The `Board.searchTasks` field.
    static let boardSearchTasks = """
        One page of the live tasks that match the query, the best match first. A plain word ranks the tasks. It is \
        not a test, as it is in the filter of tasks, so the two can give different tasks. The Trash is a list, not a \
        search: a query or a filter that names trashed gives INVALID_QUERY. A cursor opens only the search of the \
        board, the query, and the filter that made it.
        """

    /// The `query` argument of `Board.searchTasks`.
    static let searchQuery = "\(SearchQuery.syntaxSummary) \(taskKeys)"

    /// The `filter` argument of `Board.searchTasks`.
    static let searchFilter = """
        \(SearchQuery.syntaxSummary) Each task must pass the filter, also each plain word of it. The filter does not \
        rank: only the query ranks. The search has no task in the Trash: a query or a filter that names trashed gives \
        INVALID_QUERY. Use tasks(filter: "is:trashed") for the Trash. \(blankFilter)
        """

    /// The `Board.summary` field and the `BoardSummary` type.
    static let boardSummary = "The counts of the live tasks and of the live actors of the board."

    /// The `Board.path` field.
    static let boardPath = "The root folder of the repo of the board. Null for a board in memory only."

    /// The `Board.history` field.
    static let boardHistory = """
        One page of the transactions that changed the board, newest first, that the filter keeps. after gives the \
        older changes. A change of this call is not in the list.
        """

    /// The `since` argument of `Board.history`.
    static let historySince = """
        The id of a transaction. The list holds only the transactions after it: since is the lower limit of the \
        list, and after is the place of the page in it. No value lists each transaction.
        """

    // MARK: - Column, actor, and tag

    /// The `Column` type.
    static let column = """
        A column of the board. Each live task shows in one column. The YAML frontmatter at the top of the body holds \
        the trigger of the column: \(ColumnTrigger.triggerKey): <skill> and \(ColumnTrigger.nextKey): <true or false>.
        """

    /// The `Column.name` field.
    static let columnNameField = "The display name of the column."

    /// The `Column.order` field.
    static let columnOrderField = """
        The sort key of the column on the board. The column with the lowest order is the first column, and the column \
        with the highest order is the terminal column: a task there is done.
        """

    /// The `Column.trigger` field.
    static let columnTriggerField = """
        The skill that runs when a task enters the column, from the \(ColumnTrigger.triggerKey) key of the frontmatter \
        of the body. Null when the body has no trigger, or when its frontmatter is not valid.
        """

    /// The `Column.next` field.
    static let columnNextField = """
        True when the task moves to the next column when the skill of the trigger ends, from the \
        \(ColumnTrigger.nextKey) key of the frontmatter of the body. True when the body does not give a valid value.
        """

    /// The `tasks` field of `Column`, `Actor`, and `Tag`.
    static let nodeTasks = "One page of the tasks of this node that match the filter. \(taskListOrder)"

    /// The `Actor` type. Its `id`, `name`, and `aliases` fields have the same form as the `Actor` type of
    /// FoundationModelsExtras (`SchemaBuilder.addActorType()`), so that `viewer { actor { id name aliases } }` has one
    /// form in each endpoint (divergence.md §26).
    static let actor = "A person or an agent: an assignee of tasks, the author of comments, and the actor of changes."

    /// The `Tag` type.
    static let tag = """
        A label of tasks. A task gets a tag from a tag edge or from a #tag marker in its body. Two tag names are one \
        tag when they differ only in letter case and in their separators: a space, - and _ are the same, so Bug Fix \
        and bug-fix are one tag. Each other character stays, so c++, c# and c are three tags.
        """

    /// The `name` field of `Actor` and `Tag`.
    static let labelName = "The display name."

    /// The `color` field of `Actor` and `Tag`.
    static let labelColor = """
        The display color: the text that the last write stored, with no check of its form. A tag with no color gets \
        a fixed color from its id: 6 hex digits with no #. An actor with no color gives null.
        """

    // MARK: - Summary and virtual tags

    /// The `BoardSummary.total` field.
    static let summaryTotal = "The number of live tasks."

    /// The `BoardSummary.ready` field.
    static let summaryReady = "The number of live tasks that no dependency stops. A done task can be ready."

    /// The `BoardSummary.blocked` field.
    static let summaryBlocked = "The number of live tasks that a dependency stops: total minus ready."

    /// The `BoardSummary.done` field.
    static let summaryDone = "The number of live tasks in the terminal column."

    /// The `BoardSummary.percent` field.
    static let summaryPercent = """
        The part of the live tasks that is done, from 0 to 100, rounded to a whole number. 0 when the board has no \
        live task.
        """

    /// The `VirtualTag` type.
    static let virtualTag = """
        A tag that the board calculates from the state of each task. The board does not store it.
        """

    // MARK: - Task and comment

    /// The `Task` type.
    static let task = """
        A task of the board: a title, a Markdown body, a column, and links to actors, tags, and other tasks.
        """

    /// The `shortId` field of `Task` and `Comment`.
    static let shortID = """
        The short id: the last \(ShortID.length) characters of the ULID, in lowercase. The ref ^<short id> names the \
        node.
        """

    /// The `Task.title` field.
    static let taskTitleField = "The title of the task."

    /// The `Task.column` field.
    static let taskColumn = """
        The column where the task shows. A task whose column is not a live column shows in the first column.
        """

    /// The `Task.ordinal` field.
    static let taskOrdinal = """
        The place of the task in its column, as a fractional index: the column sorts the tasks by this text.
        """

    /// The `Task.assignees` field.
    static let taskAssignees = """
        The live actors of the task. An actor of a different board is in the list when a loaded board has it.
        """

    /// The `Task.tags` field.
    static let taskTags = "The live tags of the task, from the tag edges and the #tag markers of the body, by id."

    /// The `Task.progress` field.
    static let taskProgress = "The counts of the checklist lines of the body."

    /// The `Task.comments` field.
    static let taskComments = "The live comments of the task, oldest first. Empty for a task in the Trash."

    /// The `Task.started` field.
    static let taskStarted = """
        The time of the first change that put the task in a column that is not the first column, the add included. \
        Null when no change did.
        """

    /// The `Task.completed` field.
    static let taskCompleted = """
        The time of the last column move of the task, when the task is now done. Null when the task is not done, or \
        when no change set its column.
        """

    /// The `Comment` type.
    static let comment = "A comment on a task, with its author."

    /// The `Comment.task` field.
    static let commentTaskField = "The task of the comment, live or in the Trash."

    /// The `Comment.author` field.
    static let commentAuthorField = "The actor that wrote the comment, live or in the Trash."

    // MARK: - Progress

    /// The `Progress` type.
    static let progress = """
        The counts of the Markdown checklist lines of a task body: an open line is - [ ], a checked line is - [x] \
        or - [X].
        """

    /// The `Progress.total` field.
    static let progressTotal = "The number of checklist lines."

    /// The `Progress.completed` field.
    static let progressCompleted = "The number of checked checklist lines."

    /// The `Progress.fraction` field.
    static let progressFraction = """
        The part of the checklist that is checked, from 0 to 1. 0 when the body has no checklist line.
        """

    // MARK: - Pages

    /// The `TaskPage` type.
    static let taskPage = """
        One page of a list of tasks: the tasks in the Trash first, the newest trash id first, then the live tasks in \
        board order.
        """

    /// The `ColumnPage` type.
    static let columnPage = "One page of the columns of a board, in board order."

    /// The `ActorPage` type.
    static let actorPage = "One page of the actors of a board, in the order of their ids."

    /// The `TagPage` type.
    static let tagPage = "One page of the tags of a board, in the order of their ids."

    /// The `VirtualTagPage` type.
    static let virtualTagPage = "One page of the virtual tags."

    /// The `BoardPage` type.
    static let boardPage = """
        One page of the boards that the scan finds, in the order of the board key, then of the path.
        """

    /// The `LinkCheckPage` type.
    static let linkCheckPage = """
        One page of the checked links, in the order of the board, the task, the field, and the target.
        """

    /// The `ChangePage` type.
    static let changePage = "One page of the history of a board, newest first."

    /// The `TimelineEntryPage` type.
    static let timelinePage = "One page of the timeline of a task, newest first."

    /// The `items` field of a page.
    static let pageItems = "The items of the page, in the order of the list."

    /// The `nextCursor` field of a page.
    static let pageNextCursor = "The cursor of the next page, for the argument after. Null on the last page."

    /// The `total` field of a page of a list: the list counts its items before it cuts the page, so it is never null.
    static let pageTotal = "The count of the items of the whole list that match the request, on each page."

    /// The `TaskSearchPage.rows` field.
    static let searchRows = """
        The row of the unified search of each item, in the order of items: the id of the task, the noun tasks, the \
        title, and the matched keys. The snippet is always null. A host shows these rows in the section tasks of its \
        one search.
        """

    /// The `TaskSearchPage.total` field.
    static let searchTotal = "The count of the tasks that match the query and the filter, on each page."

    /// The `TaskPage.unknownKeys` field.
    static let listUnknownKeys = """
        The metadata keys of the filter that no task of the list has. They tell why a page is empty, so only an empty \
        first page with a filter has them.
        """

    /// The `TaskHit.task` field.
    static let theTask = "The task."

    // MARK: - Search

    /// The `TaskSearchPage` type.
    static let taskSearchPage = "One page of a search."

    /// The `TaskSearchPage.items` field.
    static let searchItems = "The tasks of the page, the best match first."

    /// The `TaskSearchPage.nextCursor` field.
    static let searchNextCursor = "The cursor of the next page. Give it as after. Null on the last page."

    /// The `TaskSearchPage.unknownKeys` field.
    static let searchUnknownKeys = """
        The metadata keys of the query that no task has. They tell why a page is empty.
        """

    /// The `TaskHit` type.
    static let taskHit = "One task that a search found."

    // MARK: - Scalars

    /// The `Priority` scalar (``PriorityMove/init(of:)``).
    static let priority = """
        A priority value of a task input: text, a word, a number, or a Boolean. The board stores no priority: urgent, \
        critical, high, p0, p1, or true moves the task to the top of its column; low, p3, or p4 moves it to the end; \
        each other value keeps its place. The case does not matter.
        """
}
