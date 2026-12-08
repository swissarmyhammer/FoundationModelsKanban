/// The descriptions of the mutations of the public schema, of their `input` arguments, and of the `input` types and
/// their fields (EXTRAS-9 rule 11: each part of the schema has a description). The texts tell only the behavior that
/// the code has now (plan.md §4.2).
extension SchemaDescription {
    // MARK: - Texts of one form

    /// Gives the description of a mutation that moves a node to the Trash.
    ///
    /// - Parameters:
    ///   - type: The node type.
    ///   - restore: The name of the mutation that puts the node back, for example `restoreTask`.
    /// - Returns: The description.
    private static func trashText(of type: PatchNodeType, restoredBy restore: String) -> String {
        "Moves the \(noun(of: type)) to the Trash. \(restore) puts it back."
    }

    /// Gives the description of a mutation that puts a node back from the Trash.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The description.
    private static func restoreText(of type: PatchNodeType) -> String {
        let name = noun(of: type)
        return "Puts the \(name) back from the Trash. When the \(name) is not in the Trash, it does not change."
    }

    /// Gives the description of the `id` field of an `input` type that makes a node with a slug id (plan.md §3.2,
    /// ``RefResolver/newNodeKey(for:ofType:)``).
    ///
    /// - Parameter type: The node type.
    /// - Returns: The description.
    private static func newIDText(of type: PatchNodeType) -> String {
        let name = noun(of: type)
        return """
            The id of the new \(name): a full URI, the stored form \(name)/<id>, or a name. The slug of the name or of \
            the <id> part is the id. No id gives the slug of the name field.
            """
    }

    /// Gives the description of a field that names a column or an actor that the board has (``RefResolver``): a full
    /// URI, the stored form `<type>/<slug>`, the slug, or a name that gives the slug.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The description.
    private static func slugReferenceText(of type: PatchNodeType) -> String {
        "The \(noun(of: type)): \(slugForms(of: type))."
    }

    /// Gives the forms of a ref to a column or an actor that the board has (``RefResolver``).
    ///
    /// - Parameter type: The node type.
    /// - Returns: The forms, for example "a full URI, the stored form column/<slug>, the slug, or a name that gives
    ///   the slug".
    private static func slugForms(of type: PatchNodeType) -> String {
        "a full URI, the stored form \(noun(of: type))/<slug>, the slug, or a name that gives the slug"
    }

    /// The forms of a list of refs to actors (``RefResolver``), for the `assignees` field of a task input.
    private static let actorForms = "full URIs, stored forms actor/<slug>, slugs, or names that give the slug"

    /// Gives the noun of a node type in a description.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The GraphQL name of the type in lowercase, for example `column`.
    private static func noun(of type: PatchNodeType) -> String {
        type.rawValue.lowercased()
    }

    // MARK: - Input arguments

    /// The `input` argument of a mutation (EXTRAS-9 rule 7). The argument is required also when its type has no
    /// required field.
    static let mutationInput = """
        The input object of the call. Its type tells what each field does. The input is required: a call that sets no \
        field sends input: {}.
        """

    /// Gives the description of the `input` type of a mutation whose type has only the fields of the mutation, for
    /// example `AssignTaskInput`.
    ///
    /// - Parameter mutation: The name of the mutation, from ``MutationName``.
    /// - Returns: The description, for example "The fields of assignTask.".
    static func mutationFields(of mutation: String) -> String {
        "The fields of \(mutation)."
    }

    // MARK: - Board mutations

    /// The `Mutation.initBoard` field.
    static let initBoard = """
        Makes the board with the default columns todo, doing, review, and done. On a board that exists, it changes \
        only the given fields that differ, and adds no column.
        """

    /// The `Mutation.updateBoard` field.
    static let updateBoard = "Changes the name, the model, or the body of the board."

    // MARK: - Column and actor mutations

    /// The `Mutation.addColumn` field.
    static let addColumn = "Makes a column. A trigger or next goes into the frontmatter of the body."

    /// The `Mutation.updateColumn` field (divergence.md §22).
    static let updateColumn = """
        Changes the name, the order, the body, or the trigger of a column. A trigger or next goes into the frontmatter \
        of the body, and the other lines of the body do not change.
        """

    /// The `Mutation.moveColumn` field (divergence.md §25).
    static let moveColumn = """
        Moves a column to a place in the board order, in one transaction, so one undoChange reverses it. When an \
        integer is between the orders of the new neighbors, only the order of the moved column changes. Else the call \
        changes the orders of as few columns as possible, and each other column keeps its place in the board order. \
        After the move, no two live columns have the same order. The terminal column is the column with the highest \
        order, and a task in it is done. The terminal column changes only when the call puts a column after the \
        terminal column, or when the call moves the terminal column. A place where the column is now, or a ref to the \
        column itself, writes nothing.
        """

    /// The `Mutation.trashColumn` field.
    static let trashColumn = trashText(of: .column, restoredBy: MutationName.restoreColumn)
        + " Only an empty column can go to the Trash: a column with live tasks gives COLUMN_NOT_EMPTY."

    /// The `Mutation.restoreColumn` field.
    static let restoreColumn = restoreText(of: .column)

    /// The `Mutation.addActor` field.
    static let addActor = "Makes an actor. The input gives an id, a name, or both."

    /// The `Mutation.updateActor` field.
    static let updateActor = "Changes the name, the color, the avatar, or the body of an actor."

    /// The `Mutation.trashActor` field.
    static let trashActor = trashText(of: .actor, restoredBy: MutationName.restoreActor)

    /// The `Mutation.restoreActor` field.
    static let restoreActor = restoreText(of: .actor)

    // MARK: - Task mutations

    /// The `Mutation.addTask` field.
    static let addTask = """
        Makes a task. The task goes to the end of its column, unless a priority moves it to the top. An ordinal gives \
        the place when the priority makes no move. A priority that moves the task wins over the ordinal.
        """

    /// The `Mutation.updateTask` field.
    static let updateTask = """
        Changes the given fields of a task. A list replaces the old list. A column moves the task to the end of that \
        column, or to the top when the priority moves it there. An ifVersion that is not the current version of the \
        task gives STALE_WRITE, and the call writes nothing.
        """

    /// The `Mutation.updateChecklistItem` field (divergence.md §30).
    static let updateChecklistItem = """
        Sets the state of one checklist item of the body of a task, and can change its text. Each other line of the \
        body does not change. A second call with the same value changes nothing.
        """

    /// The `Mutation.addChecklistItem` field (divergence.md §31).
    static let addChecklistItem = """
        Adds one checklist item to the body of a task. Each other line of the body does not change. No before and no \
        after put the item after the last checklist item, or at the end of a body that has no checklist item.
        """

    /// The `Mutation.removeChecklistItem` field (divergence.md §32).
    static let removeChecklistItem = """
        Removes one checklist item from the body of a task: the line of the item and its line break. Each other line \
        of the body does not change. If the item is on the last line and that line has no line break, the line break \
        before it also goes away. An item ref that names no item gives NOT_FOUND, and the call writes nothing.
        """

    /// The `Mutation.moveTask` field.
    static let moveTask = """
        Moves a task to a column and to a place in that column. No place puts the task at the end of the column. A \
        board field that names a different board moves the task to that board.
        """

    /// The `Mutation.completeTask` field.
    static let completeTask = "Moves a task to the end of the terminal column."

    /// The `Mutation.assignTask` field.
    static let assignTask = "Adds an actor to the assignees of a task."

    /// The `Mutation.unassignTask` field.
    static let unassignTask = "Removes an actor from the assignees of a task."

    /// The `Mutation.tagTask` field.
    static let tagTask = "Adds tags to a task. A tag that the board does not have is made."

    /// The `Mutation.untagTask` field.
    static let untagTask = "Removes tags from a task: the tag edges, and the #markers of the body."

    /// The `Mutation.trashTask` field.
    static let trashTask = trashText(of: .task, restoredBy: MutationName.restoreTask)

    /// The `Mutation.restoreTask` field.
    static let restoreTask = restoreText(of: .task)

    /// The rule of a list mutation of tasks (divergence.md §20).
    private static let taskListRule = """
        The call is one transaction, so one undoChange reverses it. When a ref names no task, the call writes \
        nothing, and the error names each such ref.
        """

    /// The `Mutation.moveTasks` field (divergence.md §20).
    static let moveTasks = """
        Moves a list of tasks to a column, as one block at one place in that column, in the order of the list. No \
        place puts the tasks at the end of the column. \(taskListRule)
        """

    /// The `Mutation.trashTasks` field (divergence.md §20).
    static let trashTasks = "Moves each task of a list to the Trash. \(taskListRule)"

    /// The `Mutation.restoreTasks` field (divergence.md §20).
    static let restoreTasks = """
        Puts each task of a list back from the Trash. A task that is not in the Trash does not change. \(taskListRule)
        """

    /// The `Mutation.emptyTrash` field (divergence.md §39).
    static let emptyTrash = """
        Removes the tasks and the comments in the Trash of one board for good. This cannot be undone: undoChange never \
        reverses it, and a removed node cannot come back. With no ids, for example input: {}, it removes each task in \
        the Trash with its comments, and each comment in the Trash. With ids, it removes only those tasks with their \
        comments; each one must be in the Trash, else it gives NOT_IN_TRASH and writes nothing. It never removes a \
        column, a tag, or an actor: they stay in the Trash, and restoreColumn, restoreTag, and restoreActor put them \
        back. An id of such a node in ids gives NOT_PURGEABLE and writes nothing. The count and the ids of the answer \
        give only the removed tasks and comments. The board log keeps a purged record of each removed node, so a \
        dependency on a removed task does not stop a task.
        """

    /// The `EmptyTrashTasksInput` type (divergence.md §39).
    static let emptyTrashInput = "The input of emptyTrash."

    /// The `ids` field of `EmptyTrashTasksInput` (divergence.md §39).
    static let emptyTrashIDs = """
        The tasks to remove for good: full ids or short ids. Each one must be in the Trash. An id of a column, a tag, \
        or an actor gives NOT_PURGEABLE. Leave it out, as in input: {}, to remove each task and comment in the Trash \
        of the board.
        """

    /// The `EmptyTrashPayload` type (divergence.md §39).
    static let emptyTrashPayload = "The answer of emptyTrash: the tasks and the comments that it removed for good."

    /// The `count` field of `EmptyTrashPayload` (divergence.md §39).
    static let emptyTrashCount = "The number of tasks and comments that the call removed for good."

    /// The `ids` field of `EmptyTrashPayload` (divergence.md §39).
    static let emptyTrashPayloadIDs = """
        The full id of each task and comment that the call removed for good, sorted by text.
        """

    /// The `Mutation.rejectTask` field (divergence.md §21).
    static let rejectTask = """
        Sends a task back with a comment to the agent: the review verb "reject with a comment". The call adds the \
        comment to the task, with the session actor as the author, and moves the task, in one transaction, so one \
        undoChange reverses both. No column moves the task to the column before the column where it shows, for \
        example from done to review. No place puts the task at the end of the column.
        """

    /// The `Mutation.copyTask` field.
    static let copyTask = """
        Copies a task to a column and to a place in that column, in the same board or in a different board. No board \
        field copies the task in its board.
        """

    // MARK: - Comment mutations

    /// The `Mutation.addComment` field.
    static let addComment = "Adds a comment to a task."

    /// The `Mutation.updateComment` field.
    static let updateComment = "Changes the body of a comment."

    /// The `Mutation.trashComment` field.
    static let trashComment = trashText(of: .comment, restoredBy: MutationName.restoreComment)

    /// The `Mutation.restoreComment` field.
    static let restoreComment = restoreText(of: .comment)

    // MARK: - Tag mutations

    /// The `Mutation.addTag` field.
    static let addTag = """
        Makes a tag. When the board has the tag that the id names, or, with no id, a tag with the key of the name, \
        the call writes no name, color, or body: it follows the rename redirect, gives the tag at the end of the \
        rename chain, and puts that tag back when it is in the Trash. An id that names no tag, with a name whose key \
        a tag has, gives DUPLICATE_ID.
        """

    /// The `Mutation.updateTag` field.
    static let updateTag = """
        Changes the name, the color, or the body of a tag. A name with a new key renames the tag: the old tag \
        redirects to the new tag, so each task with the old tag shows the new tag. A new key that a tag has already \
        merges the two tags.
        """

    /// The `Mutation.trashTag` field.
    static let trashTag = trashText(of: .tag, restoredBy: MutationName.restoreTag)

    /// The `Mutation.restoreTag` field.
    static let restoreTag = restoreText(of: .tag)

    // MARK: - Undo mutations

    /// The `Mutation.undoChange` field.
    static let undoChange = """
        Reverses a transaction: it writes the inverse of each change of the transaction. No txn reverses the newest \
        transaction of the session actor that is not undone, is not an undo or a redo, and comes after the newest \
        collectBoards or emptyTrash transaction. A collectBoards or emptyTrash transaction cannot be reversed. A later \
        change that conflicts with the inverse gives UNDO_CONFLICT, unless force is true.
        """

    /// The `Mutation.redoChange` field.
    static let redoChange = """
        Reverses the undo of a transaction. No txn reverses the newest undo of the session actor that is not undone, \
        is not a redo, and comes after the newest collectBoards or emptyTrash transaction.
        """

    // MARK: - Shared input fields

    /// The `body` field of an `input` type that makes a node.
    static let newNodeBody = "The Markdown body: the full text. No body gives an empty body."

    /// The `body` field of an `input` type that changes a node.
    static let changedBody = "The new Markdown body: the full text. The call writes the diff from the current body."

    /// The rule of `null` on a required text field of an `input` type that changes a node (``IgnoredNull``).
    static let nullIgnored = "Null gives no change and a warning."

    /// The rule of a tag ref that names a tag that a rename redirects (plan.md §6.2).
    static let renamedTagRule = "A renamed tag names the tag that it redirects to."

    /// The rule of the place fields of `MoveTaskInput` and `CopyTaskInput`.
    static let placementRule = "Give at most one of ordinal, before, and after."

    /// The rule of a `before` or `after` ref that names no live task (divergence.md P1).
    static let missingNeighbor = "A ref that names no live task puts the task at the end of the column, with a warning."

    /// The `name` field of an `input` type that changes a column or an actor.
    static let changedName = "The new name. \(nullIgnored)"

    /// The `color` field of an `input` type that changes an actor or a tag.
    static let changedColor = "The new color."

    /// The `id` field of an `input` type that names a task.
    static let taskReference = "The task: a full URI or a short form."

    /// The `id` field of an `input` type that names a comment.
    static let commentReference = "The comment: a full URI or a short form."

    /// The `actor` field of `AssignTaskInput`, and the `id` field of `UpdateActorInput`.
    static let actorReference = slugReferenceText(of: .actor)

    /// The tag forms of a list of tags in an `input` type.
    static let tagForms = """
        Each tag is a tag name, the stored form tag/<id>, or a tag URI. A name gives the tag of its key only, never \
        a tag by its id: give an id as tag/<id>. Two names with the same key are one tag: letter case does not \
        count, and a space, - and _ are the same.
        """

    // MARK: - Board input

    /// Gives the description of the `input` type of a board mutation: `InitBoardInput` or `UpdateBoardInput`.
    ///
    /// - Parameter mutation: The name of the mutation: `initBoard` or `updateBoard`.
    /// - Returns: The description.
    static func boardInput(of mutation: String) -> String {
        "\(mutationFields(of: mutation)) A name, model, or body that is not set does not change, and null clears it."
    }

    /// The `name` field of `InitBoardInput` and `UpdateBoardInput`.
    static let boardName = "The name of the board."

    // MARK: - Column and actor inputs

    /// The `AddColumnInput` type.
    static let addColumnInput = "The fields of addColumn."

    /// The `id` field of `AddColumnInput`.
    static let newColumnID = newIDText(of: .column)

    /// The `name` field of `AddColumnInput`.
    static let columnName = "The name of the column."

    /// The `order` field of `AddColumnInput`.
    static let columnOrder = "The sort key of the column. No order puts the column after the terminal column."

    /// The `UpdateColumnInput` type.
    static let updateColumnInput = """
        The fields of updateColumn. A field that is not set does not change. Null for the order gives the order 0; \
        null clears the body; null for the trigger or next removes its key from the frontmatter of the body; null for \
        the name gives no change and a warning. A trigger or next with a body goes into the frontmatter of that body.
        """

    /// The `id` field of `UpdateColumnInput`.
    static let columnReference = slugReferenceText(of: .column)

    /// The `order` field of `UpdateColumnInput`.
    static let changedColumnOrder = "The new sort key of the column."

    /// The `MoveColumnInput` type (divergence.md §25).
    static let moveColumnInput = """
        The fields of moveColumn. Give before, after, or both. Before and after together must name two columns that \
        are next to each other, else the call gives CONFLICTING_PLACEMENT and writes nothing. No before and no after \
        gives MISSING_PLACEMENT, and the call writes nothing.
        """

    /// The rule of a `before` or `after` ref of `MoveColumnInput` that names no live column (divergence.md P1, §25).
    static let missingColumnNeighbor = """
        When this ref names no live column, the call uses the other ref, with a warning. When no given ref names a \
        live column, the call gives NOT_FOUND and writes nothing.
        """

    /// Gives the description of a `before` or an `after` place field: the neighbor, the forms of its ref, and the
    /// rule of the ref.
    ///
    /// - Parameters:
    ///   - neighbor: The kind of the neighbor, for example "column".
    ///   - placed: The thing that the call puts, for example "this column".
    ///   - side: The place field.
    ///   - forms: The forms of the ref.
    ///   - rule: The sentences of the rule of the ref.
    /// - Returns: The description, for example "The column to put this column before: …".
    private static func neighborText(
        of neighbor: String,
        placing placed: String,
        on side: NeighborSide,
        forms: String,
        rule: String
    ) -> String {
        "The \(neighbor) to put \(placed) \(side.rawValue): \(forms). \(rule)"
    }

    /// Gives the description of the `before` or the `after` field of `MoveColumnInput` (divergence.md §25).
    ///
    /// - Parameter side: The place field.
    /// - Returns: The description, for example "The column to put this column before: …".
    private static func columnNeighborText(on side: NeighborSide) -> String {
        neighborText(
            of: "column",
            placing: "this column",
            on: side,
            forms: slugForms(of: .column),
            rule: missingColumnNeighbor
        )
    }

    /// The `before` field of `MoveColumnInput` (divergence.md §25).
    static let columnBefore = columnNeighborText(on: .before)

    /// The `after` field of `MoveColumnInput` (divergence.md §25).
    static let columnAfter = columnNeighborText(on: .after)

    /// The `trigger` field of `AddColumnInput` and `UpdateColumnInput` (divergence.md §22).
    static let columnTrigger = """
        The skill that runs when a task enters the column. The call writes it as the \(ColumnTrigger.triggerKey) key \
        of the YAML frontmatter at the top of the body, and keeps the other keys and the text. Null or empty text \
        removes the key: the column then has no trigger.
        """

    /// The `next` field of `AddColumnInput` and `UpdateColumnInput` (divergence.md §22).
    static let columnNext = """
        True when the task moves to the next column when the skill of the trigger ends. The call writes it as the \
        \(ColumnTrigger.nextKey) key of the frontmatter of the body. Null removes the key, and no key gives true.
        """

    /// The `AddActorInput` type.
    static let addActorInput = "The fields of addActor. The input gives an id, a name, or both."

    /// The `id` field of `AddActorInput`.
    static let newActorID = newIDText(of: .actor)

    /// The `color` field of `AddActorInput`.
    static let actorColor = "The color of the actor. No color gives an actor with no color."

    /// The `ensure` field of `AddActorInput` (divergence.md Q16).
    static let actorEnsure = """
        True gives the actor with the id when the board has it: an actor in the Trash comes back, and each given \
        name, color, and avatar that differs is written. Else an actor with the id gives DUPLICATE_ID.
        """

    /// The `UpdateActorInput` type.
    static let updateActorInput = """
        The fields of updateActor. A field that is not set does not change. Null clears the color, the avatar, or the \
        body; null for the name gives no change and a warning.
        """

    /// Gives the description of the `input` type of a mutation that names one node and has no other field: the type of
    /// ``NodeReferenceInput``, for example `TrashTaskInput`.
    ///
    /// - Parameter mutation: The name of the mutation, for example `trashTask`.
    /// - Returns: The description, for example "The node of trashTask.".
    static func nodeReferenceInput(of mutation: String) -> String {
        "The node of \(mutation)."
    }

    /// The `id` field of the `input` type of ``NodeReferenceInput``.
    static let nodeReference = "The node: a full URI or a short form."

    // MARK: - Task inputs

    /// The `AddTaskInput` type.
    static let addTaskInput = "The fields of addTask."

    /// The `title` field of `AddTaskInput`.
    static let taskTitle = "The title of the task."

    /// The `column` field of `AddTaskInput`.
    static let newTaskColumn = "The column of the task. No column gives the column with the lowest order."

    /// The `ordinal` field of `AddTaskInput`.
    static let newTaskOrdinal = """
        The place of the task in its column, as a fractional index. No ordinal puts the task at the end of the \
        column, unless the priority moves it. A priority that moves the task wins over the ordinal.
        """

    /// The `assignees` field of `AddTaskInput`.
    static let newTaskAssignees = """
        The actors of the task: \(actorForms). No list gives the session actor, when it is a live actor of the board \
        before the call.
        """

    /// The `tags` field of `AddTaskInput`.
    static let newTaskTags = "The tags of the task. \(tagForms) A tag that the board does not have is made."

    /// The `UpdateTaskInput` type.
    static let updateTaskInput = """
        The fields of updateTask. A field that is not set does not change. Null clears the body, the assignees, or \
        dependsOn; null for the title gives no change and a warning; null for the column or the priority is the same \
        as no value. The assignees and dependsOn lists replace the old lists. addTags and removeTags change only the \
        tags that they name.
        """

    /// The `title` field of `UpdateTaskInput`.
    static let changedTaskTitle = "The new title. \(nullIgnored)"

    /// The `assignees` field of `UpdateTaskInput`.
    static let changedTaskAssignees = "The new actors of the task: \(actorForms)."


    /// The `addTags` field of `UpdateTaskInput`.
    static let updateTaskAddTags = """
        The tags to add to the task, the same as tagTask. The other tags of the task do not change. A tag cannot also \
        be in removeTags. \(tagForms)
        """

    /// The `removeTags` field of `UpdateTaskInput`.
    static let updateTaskRemoveTags = """
        The tags to remove from the task, the same as untagTask: also their #markers in the body. The other tags of \
        the task do not change. \(tagForms)
        """

    /// The `MoveTaskInput` type.
    static let moveTaskInput = "The fields of moveTask. \(placementRule)"

    /// The `CopyTaskInput` type.
    static let copyTaskInput = "The fields of copyTask. \(placementRule)"

    /// The `column` field of `MoveTaskInput` and `CopyTaskInput`.
    static let placementColumn = """
        The column: a full URI, the slug, or a name. A slug that no column has makes the column. No column gives the \
        column where the task shows. On a different board, no column gives the live column with the same slug, else \
        the first column.
        """

    /// The descriptions of the place fields `ordinal`, `before`, and `after` of the `input` type of a move or a copy.
    struct PlaceFields: Sendable {
        /// The description of the `ordinal` field.
        let ordinal: String

        /// The description of the `before` field (divergence.md P1).
        let before: String

        /// The description of the `after` field (divergence.md P1).
        let after: String

        /// Makes the place fields of a move or a copy.
        ///
        /// - Parameters:
        ///   - ordinal: The description of the `ordinal` field.
        ///   - placed: The tasks that the call puts, for example "this task".
        init(ordinal: String, placing placed: String) {
            self.ordinal = ordinal
            before = Self.taskNeighborText(placing: placed, on: .before)
            after = Self.taskNeighborText(placing: placed, on: .after)
        }

        /// Gives the description of the `before` or the `after` field of a move or a copy (divergence.md P1).
        ///
        /// - Parameters:
        ///   - placed: The tasks that the call puts.
        ///   - side: The place field.
        /// - Returns: The description, for example "The task to put this task before: …".
        private static func taskNeighborText(placing placed: String, on side: NeighborSide) -> String {
            neighborText(
                of: "task",
                placing: placed,
                on: side,
                forms: "a full URI or a short form",
                rule: missingNeighbor
            )
        }

        /// The place fields of `MoveTaskInput` and `CopyTaskInput`: the place of one task.
        static let oneTask = PlaceFields(
            ordinal: """
                The place in the column, as a fractional index. No ordinal, before, or after puts the task at the end \
                of the column.
                """,
            placing: "this task"
        )

        /// The place fields of `MoveTasksInput`: the place of the block of tasks (divergence.md §20).
        static let taskBlock = PlaceFields(
            ordinal: """
                The place of the first task in the column, as a fractional index. Each next task goes after the task \
                before it. No ordinal, before, or after puts the tasks at the end of the column.
                """,
            placing: "the tasks"
        )
    }

    /// The `MoveTasksInput` type (divergence.md §20).
    static let moveTasksInput = "The fields of moveTasks. \(placementRule)"

    /// The `column` field of `MoveTasksInput` (divergence.md §20).
    static let taskBlockColumn = """
        The column: a full URI, the slug, or a name. A slug that no column has makes the column. No column gives the \
        column where the first task of the list shows.
        """

    /// The `id` field of the `input` type of a list mutation of tasks (divergence.md §20).
    static let taskListReference = """
        The tasks: a list of full URIs or short forms, or one of them. A JSON array in one string is also a list. The \
        result gives each task one time, in the order of the list. When a ref names no task, the call writes nothing, \
        and the error names each such ref.
        """

    /// Gives the description of the `input` type of a list mutation of tasks that names only the tasks.
    ///
    /// - Parameter mutation: The name of the mutation, for example `trashTasks`.
    /// - Returns: The description, for example "The tasks of trashTasks.".
    static func taskListInput(of mutation: String) -> String {
        "The tasks of \(mutation)."
    }

    /// The `RejectTaskInput` type (divergence.md §21).
    static let rejectTaskInput = "The fields of rejectTask. \(placementRule)"

    /// The `comment` field of `RejectTaskInput` (divergence.md §21).
    static let rejectComment = """
        The Markdown body of the comment to the agent: why the task goes back. A comment that is empty or holds only \
        white space gives EMPTY_COMMENT, and the call writes nothing.
        """

    /// The `column` field of `RejectTaskInput` (divergence.md §21).
    static let rejectColumn = """
        The column: a full URI, the slug, or a name. A slug that no column has makes the column. No column gives the \
        column before the column where the task shows, in board order. For a task in the first column, no column \
        gives NO_PREVIOUS_COLUMN, and the call writes nothing.
        """

    /// The `tags` field of `TagTaskInput` and `UntagTaskInput`.
    static let tagTaskTags = "The tags to add or to remove. \(tagForms)"

    // MARK: - Checklist item input

    /// The `UpdateChecklistItemInput` type (divergence.md §30).
    static let updateChecklistItemInput = """
        The fields of updateChecklistItem. Give checked, text, or both. A field that is not set does not change. An \
        input with neither field gives the task with no change and a warning.
        """

    /// The `item` field of `UpdateChecklistItemInput` (divergence.md §30).
    static let checklistItemReference = """
        The checklist item: an index from 0, for example 2 or "2", or the text of the item. The call tries an index in \
        range, then the exact text, then the text with case and white space ignored, then a prefix, then a part of \
        the text. The first step with one match names the item. Two matches at one step give AMBIGUOUS_ITEM, and no \
        match gives NOT_FOUND. Each error lists the items with their indexes.
        """

    /// The `checked` field of `UpdateChecklistItemInput` (divergence.md §30).
    static let checklistItemChecked = """
        The new state of the item: true checks it, and false unchecks it. The state that the item already has writes \
        nothing. No value keeps the state.
        """

    /// The `text` field of `UpdateChecklistItemInput` (divergence.md §30).
    static let checklistItemText = """
        The new text of the item, after its box. A line break becomes a space. No value keeps the text.
        """

    /// The `AddChecklistItemInput` type (divergence.md §31).
    static let addChecklistItemInput = """
        The fields of addChecklistItem. Give at most one of before and after. A before and an after that name two \
        items next to each other are also correct. Other before and after items give CONFLICTING_PLACEMENT.
        """

    /// The `text` field of `AddChecklistItemInput` (divergence.md §31).
    static let newChecklistItemText = """
        The text of the new item. A box or a bullet at the start, for example - [ ], [x], or -, is removed, and a box \
        gives the state when checked has no value. An empty text or a text with a line break gives \
        INVALID_ITEM_TEXT. A #tag marker in the text adds the tag to the task. A text that a different item has gives \
        the warning DUPLICATE_ITEM_TEXT.
        """

    /// The `checked` field of `AddChecklistItemInput` (divergence.md §31).
    static let newChecklistItemChecked = """
        The state of the new item: true gives a checked box, and false gives an open box. No value gives the state of \
        the box in text, or an open box. A box in text with a different state gives CONFLICTING_ITEM_STATE.
        """

    /// Gives the description of the `before` or the `after` field of `AddChecklistItemInput` (divergence.md §31).
    ///
    /// - Parameter side: The place field.
    /// - Returns: The description, for example "The item to put the new item before: …".
    private static func checklistItemNeighborText(on side: NeighborSide) -> String {
        neighborText(
            of: "item",
            placing: "the new item",
            on: side,
            forms: #"an index from 0, for example 2 or "2", or the text of the item"#,
            rule: "The match is the match of item in updateChecklistItem. The new item gets the indent of this item."
        )
    }

    /// The `before` field of `AddChecklistItemInput` (divergence.md §31).
    static let newChecklistItemBefore = checklistItemNeighborText(on: .before)

    /// The `after` field of `AddChecklistItemInput` (divergence.md §31).
    static let newChecklistItemAfter = checklistItemNeighborText(on: .after)

    /// The `RemoveChecklistItemInput` type (divergence.md §32).
    static let removeChecklistItemInput = """
        The fields of removeChecklistItem. The call removes the item that item names, and gives the task after the \
        change.
        """

    // MARK: - Comment inputs

    /// The `AddCommentInput` type.
    static let addCommentInput = "The fields of addComment."

    /// The `task` field of `AddCommentInput`.
    static let newCommentTask = "The task of the comment: a full URI or a short form."

    /// The `body` field of `AddCommentInput`.
    static let newCommentBody = "The Markdown body of the comment: the full text."

    /// The `actor` field of `AddCommentInput`.
    static let commentAuthor = """
        The author of the comment: a full URI, a slug, or a name. A slug or a name that no actor has makes the actor. \
        No actor gives the session actor.
        """

    /// The `UpdateCommentInput` type.
    static let updateCommentInput = """
        The fields of updateComment. A body that is not set does not change, and null clears it.
        """

    /// Gives the description of the `input` type of a comment mutation that names one comment: the type of
    /// ``CommentReferenceInput``, `TrashCommentInput` or `RestoreCommentInput`.
    ///
    /// - Parameter mutation: The name of the mutation: `trashComment` or `restoreComment`.
    /// - Returns: The description, for example "The comment of trashComment.".
    static func commentReferenceInput(of mutation: String) -> String {
        "The comment of \(mutation)."
    }

    // MARK: - Tag inputs

    /// The `AddTagInput` type.
    static let addTagInput = "The fields of addTag. The input gives an id, a name, or both."

    /// The `id` field of `AddTagInput`.
    static let newTagID = """
        The id of the tag: a full URI, the stored form tag/<id>, or a text. For a URI or tag/<id>, a tag with that \
        id is the tag; else the tag with the key of the decoded id. A text is a name: the tag with the key of the \
        text, with its percent-encoding decoded, never a tag by its id. When the call finds no tag, a name field \
        whose key a tag has gives DUPLICATE_ID with the id of that tag. No id gives the tag with the key of the name \
        field. A new tag gets the key as \
        its id, with each character other than a-z, 0-9 and - percent-encoded: c++ gives c%2B%2B. When a tag with \
        a different key has that id, the new tag gets the first free suffix, for example c~2.
        """

    /// The `name` field of `AddTagInput` (``TagName/init(normalizing:)``).
    static let newTagName = """
        The tag name. The tag name rule removes NUL and the white space at the two ends, and changes each run of white \
        space to _. No name gives the text of the id, with its percent-encoding decoded, after this rule: a short \
        form, or the <id> part of a full URI or of the stored form tag/<id>.
        """

    /// The `color` field of `AddTagInput`.
    static let newTagColor = "The color of the tag. No color gives the auto color of the id."

    /// The `UpdateTagInput` type.
    static let updateTagInput = """
        The fields of updateTag. A field that is not set does not change. Null clears the color or the body; null \
        for the name gives no change and a warning.
        """

    /// The forms of a ref to one tag (``RefResolver``).
    private static let tagReferenceForms = """
        a full URI, the stored form tag/<id>, or a tag name. A name gives the tag of its key only, never a tag by its \
        id
        """

    /// The `id` field of `UpdateTagInput`.
    static let tagReference = "The tag: \(tagReferenceForms). \(renamedTagRule)"

    /// The `name` field of `UpdateTagInput` (divergence.md C4).
    static let changedTagName = """
        The new tag name. A name with the same key changes only the display name, and a name with a new key renames \
        the tag. \(nullIgnored)
        """

    // MARK: - Undo inputs

    /// The `txn` field of `UndoChangeInput` and `RedoChangeInput`.
    static let undoTransaction = """
        For undoChange, the transaction to reverse. For redoChange, the original transaction whose undo to reverse. \
        No txn gives the newest target of the session actor after the newest collectBoards transaction: for \
        undoChange, a transaction that is not undone and is not an undo or a redo; for redoChange, an undo that is \
        not undone and is not a redo.
        """

    /// The `force` field of `UndoChangeInput` and `RedoChangeInput`.
    static let undoForce = "True writes the inverse also when a later change conflicts with it."
}
