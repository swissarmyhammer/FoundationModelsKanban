import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL

/// An error of the kanban schema that the tool returns to the caller in the `errors` list of a GraphQL response
/// (plan.md §4.4).
///
/// Each case has one fixed ``code`` and a ``message`` that tells the caller how to correct the call. Each case
/// holds the data that its message needs, for example the matching ids and titles of an ambiguous ULID prefix. The
/// errors that each endpoint can give, whatever its schema, are the ``GraphQLToolkitError`` of the toolkit, for
/// example `GRAPHQL_PARSE_FAILED` and `SUBSCRIPTION_NOT_IN_TOOL`. Both types are a ``CodedError``, so the toolkit
/// codes them the same way.
enum KanbanError: CodedError, Hashable {
    /// `NOT_FOUND`: no node of the type has the reference.
    case notFound(type: PatchNodeType, reference: String)

    /// `NOT_FOUND`: two or more refs of the list of a list mutation name no node of the type, so the call wrote
    /// nothing (divergence.md §20). The references are these refs as the call wrote them, in the order of the list.
    case nodesNotFound(type: PatchNodeType, references: [String])

    /// `NOT_FOUND`: the scan finds no board for the board ref (plan.md §6.6). The search roots are the places that
    /// the scan looked in, in scan order.
    case boardNotFound(reference: String, searchRoots: [String])

    /// `NOT_FOUND`: `undoChange` or `redoChange` of a transaction cannot reach a board that the transaction changed: no
    /// loaded copy of the board has the events of the transaction (plan.md §6.5, many boards; divergence.md X5, S8).
    /// The call writes nothing on any board. The transaction is its ULID, and the board is the key of that board.
    case transactionBoardNotLoaded(transaction: String, board: String)

    /// `INCOMPATIBLE_BOARD`: a `.kanban/` directory has a file or a directory of the old Rust kanban, so the engine
    /// does not read it, write to it, or make a new board in it (divergence.md Q6). The directory is the path of that
    /// `.kanban/` directory.
    case incompatibleBoard(directory: String)

    /// `AMBIGUOUS_ID`: the reference is a ULID prefix of more than one id (divergence.md P5). Each match gives the id
    /// that names it alone and its title, so that the next call can send one of these ids. A 7-character short id
    /// that more than one id has is not this error: it names the first match (divergence.md Q20).
    case ambiguousID(reference: String, matches: [AmbiguousMatch])

    /// `ACTOR_NOT_FOUND`: no actor has the reference.
    case actorNotFound(reference: String)

    /// `DUPLICATE_ID`: the board already has a node of the type with the id.
    case duplicateID(type: PatchNodeType, id: String)

    /// `COLUMN_NOT_EMPTY`: the column has live tasks, so the call cannot move it to the Trash.
    case columnNotEmpty(column: String, liveTaskCount: Int)

    /// `NOT_IN_TRASH`: the `ids` of `emptyTrash` name a task that is not in the Trash, so the call wrote nothing
    /// (divergence.md §39). The references are the refs of these tasks as the call wrote them, in the order of the list.
    case notInTrash(references: [String])

    /// `NOT_PURGEABLE`: the `ids` of `emptyTrash` name a column, a tag, or an actor, so the call wrote nothing
    /// (divergence.md §39). `emptyTrash` never removes such a node: it stays in the Trash, and its restore mutation can
    /// put it back. The references are the refs of these nodes as the call wrote them, in the order of the list.
    case notPurgeable(references: [String])

    /// `DEPENDENCY_CYCLE`: a `dependsOn` edge makes a cycle. The path goes from a task along the cycle and back to
    /// the same task.
    case dependencyCycle(path: [String])

    /// `TAG_RENAME_CYCLE`: a tag rename makes a cycle. The path goes from a tag name along the renames and back to
    /// the same name.
    case tagRenameCycle(path: [String])

    /// `NOTHING_TO_UNDO`: the board has no transaction to undo.
    case nothingToUndo

    /// `UNDO_CONFLICT`: later transactions changed the same properties as the transaction to undo.
    case undoConflict(transaction: String, laterTransactions: [String])

    /// `INVALID_QUERY`: a query or a filter does not parse, or a search asks for the Trash. The code, the text, and the
    /// place of the problem come from FoundationModelsMetadataRegistry (`SearchQueryError`), so they are the same on
    /// each noun.
    case query(SearchQueryError)

    /// `INVALID_PAGE_SIZE` or `INVALID_CURSOR`: the `first` or the `after` of a list or a search is not valid (catalog
    /// contract, the search section). The code and the text come from the toolkit, so they are the same on each noun.
    case page(PageError)

    /// `INVALID_TAG_NAME`: the tag name has no key: it has no character other than a separator (``TagName``).
    case invalidTagName(name: String)

    /// `INVALID_TAG_NAME`: the tag name gives the id ``Slug/reservedForBoard``, which the board URI reserves
    /// (plan.md §3.2).
    case reservedTagName

    /// `INVALID_TAG_NAME`: the tag name is the name of a virtual tag by the tag rule (plan.md §6,
    /// ``VirtualTag/init(named:)``). The filter atom of that name matches only the virtual tag, so a real tag with
    /// this name is not useful. The tag is the virtual tag that the name names.
    case virtualTagName(tag: VirtualTag)

    /// `INVALID_SLUG`: the name of a column or an actor gives an empty slug.
    case invalidSlug(name: String)

    /// `INVALID_SLUG`: the id that an input gives for a new tag is not the id of the key of the tag name. The id of a
    /// tag is always the key of its name, encoded (``TagID/id(forKey:)``). The value is the id of the key of the name.
    case tagIDNotNameKey(expectedID: String)

    /// `INVALID_SLUG`: the name or the id of a column or an actor gives the slug ``Slug/reservedForBoard``, which the
    /// board URI reserves (plan.md §3.2). The type is the node type of the node.
    case reservedSlug(type: PatchNodeType)

    /// `INVALID_ORDINAL`: the ordinal is not a valid fractional index.
    case invalidOrdinal(ordinal: String)

    /// `INVALID_TASK`: the input of `updateTask` names a tag in `addTags` and in `removeTags`. The tags are the names
    /// of `addTags` that are also in `removeTags`.
    case conflictingTagChange(tags: [String])

    /// `CONFLICTING_PLACEMENT`: the input of a move gives more than one place field. The fields are the names of
    /// these place fields, in the order of the input type.
    case conflictingPlacement(fields: [String])

    /// `CONFLICTING_PLACEMENT`: the `after` column and the `before` column of a `moveColumn` call are not neighbors in
    /// the board order, so the place of the column is not clear, and the call wrote nothing (divergence.md §25). The
    /// two columns are the refs as the call wrote them.
    case conflictingColumnPlacement(after: String, before: String)

    /// `MISSING_PLACEMENT`: a `moveColumn` call gives no `before` and no `after`, so the call does not know the place
    /// of the column, and it wrote nothing (divergence.md §25). The column is the column ref as the call wrote it.
    case missingColumnPlacement(column: String)

    /// `STALE_WRITE`: the `ifVersion` of an `updateTask` call is not the current version of the task, so a different
    /// change came first, and the call wrote nothing (divergence.md §18). The task is the task ref as the call wrote
    /// it, the given version is the `ifVersion` as the call wrote it, and the current version is the ULID of the last
    /// event of the task.
    case staleWrite(task: String, givenVersion: String, currentVersion: String)

    /// `EMPTY_COMMENT`: the comment of a `rejectTask` call is empty or holds only white space, so the call wrote
    /// nothing (divergence.md §21).
    case emptyComment

    /// `NO_PREVIOUS_COLUMN`: a `rejectTask` call names no column, and the task shows in the first column, so no column
    /// comes before it, and the call wrote nothing (divergence.md §21). The task is the task ref as the call wrote it,
    /// and the column is the slug of the first column.
    case noPreviousColumn(task: String, column: String)

    /// `BOARD_BUSY`: the log of the board changed during each commit attempt (plan.md §5.4).
    case boardBusy(attempts: Int)

    /// `CANCELLED`: the caller cancelled the task of the call, so the work stopped at this place (divergence.md §50).
    /// The count is the number of mutation fields of the document that ran before the cancel; the call keeps their
    /// changes.
    case cancelled(mutationFieldsRan: Int)

    /// `BOARD_UNREADABLE`: a field that must not give `null` (catalog contract: `Query.tasks` and `Query.searchTasks`)
    /// names a board that the call cannot read now, for example a related board whose log is broken. The warning
    /// `BOARD_UNREADABLE` of the same call tells the cause. The reference is the board ref as the call wrote it.
    case unreadableBoard(reference: String)

    /// `NOT_FOUND`: no checklist item of the task matches an item ref of `updateChecklistItem`, `addChecklistItem`, or
    /// `removeChecklistItem` (divergence.md §30, §31, §32). The task and the item are the refs as the call wrote them.
    /// The items are each item of the body, with its index, so that the next call can name one of them. The field is
    /// the input field of the item ref, for example `item` or `before`.
    case checklistItemNotFound(
        task: String,
        item: String,
        items: [ChecklistMatch],
        field: String = checklistItemField
    )

    /// `AMBIGUOUS_ITEM`: two or more checklist items of the task match an item ref of `updateChecklistItem`,
    /// `addChecklistItem`, or `removeChecklistItem` at one step of the match (divergence.md §30, §31, §32). The matches
    /// are these items, with their indexes. The field is the input field of the item ref.
    case ambiguousChecklistItem(
        task: String,
        item: String,
        matches: [ChecklistMatch],
        field: String = checklistItemField
    )

    /// `INVALID_ITEM_TEXT`: the text of a new checklist item of `addChecklistItem` is empty after its box and its white
    /// space are removed, so the call wrote nothing (divergence.md §31).
    case emptyChecklistItemText

    /// `INVALID_ITEM_TEXT`: the text of a new checklist item of `addChecklistItem` has a line break, so it is not one
    /// item, and the call wrote nothing (divergence.md §31). The text is the text as the call wrote it.
    case multilineChecklistItemText(text: String)

    /// `CONFLICTING_ITEM_STATE`: the text of a new checklist item of `addChecklistItem` starts with a box whose state
    /// is not the value of `checked`, so the call wrote nothing (divergence.md §31). The text is the text as the call
    /// wrote it, and `checked` is the value of the call.
    case conflictingChecklistItemState(text: String, checked: Bool)

    /// `CONFLICTING_PLACEMENT`: the `before` item and the `after` item of an `addChecklistItem` call are not next to
    /// each other, so the place of the new item is not clear, and the call wrote nothing (divergence.md §31). The task
    /// and the two items are the refs as the call wrote them.
    case conflictingChecklistPlacement(task: String, before: String, after: String)

    /// `RESERVED_RESPONSE_KEY`: the document uses a response key that the name rewrite keeps for itself, so the call
    /// ran no field (divergence.md §49). The key is the key as the call wrote it.
    case reservedResponseKey(key: String)

    /// `UNCHECKABLE_DOCUMENT`: `GraphQLGate` cannot read the document as the engine runs it, so a rule check would
    /// not see what runs, and the call ran no field (divergence.md §49). The reason tells what is wrong and what the
    /// caller can do.
    case uncheckableDocument(reason: String)

    /// `DOCUMENT_TOO_LARGE`: the document or a variable is past a ceiling, so the call ran no field (divergence.md
    /// §49).
    case documentTooLarge(DocumentCeiling)

    /// `GRAPHQL_VALIDATION_FAILED`: fragments of the document spread each other in a cycle, so the call ran no field
    /// (divergence.md §49). The name is the name of one of them.
    case fragmentCycle(name: String)

    /// `GRAPHQL_PARSE_FAILED`: the text of the document ends inside an escape of a string, so the call ran no field
    /// (divergence.md §49).
    case unfinishedEscape

    /// `GRAPHQL_VALIDATION_FAILED`: the document has a definition that is no operation and no fragment, so the call
    /// ran no field (divergence.md §49).
    case definitionNotExecutable

    /// `GRAPHQL_VALIDATION_FAILED`: the document has an anonymous operation beside another operation, so the call ran
    /// no field (divergence.md §49).
    case anonymousOperationNotAlone

    /// `GRAPHQL_VALIDATION_FAILED`: two operations of the document have one name, so the call ran no field
    /// (divergence.md §49).
    case repeatedOperationName(name: String)
}

// MARK: - Code and message

extension KanbanError {
    /// The text between two items of a list in a message.
    static let listSeparator = ", "

    /// The text between two steps of a cycle path in a message.
    static let pathSeparator = " -> "

    /// The correction for a name that gives an empty slug.
    static let emptySlugCorrection = "Use a name that has one or more letters or digits."

    /// The correction for a tag name that no tag can have.
    static let tagNameCorrection = "Use a tag name with a different key."

    /// The code of the error, as `extensions.code` gives it, for example `NOT_FOUND`.
    var code: String {
        switch self {
        case .notFound, .nodesNotFound, .boardNotFound, .transactionBoardNotLoaded: "NOT_FOUND"
        case .incompatibleBoard: "INCOMPATIBLE_BOARD"
        case .ambiguousID: "AMBIGUOUS_ID"
        case .actorNotFound: "ACTOR_NOT_FOUND"
        case .duplicateID: "DUPLICATE_ID"
        case .columnNotEmpty: "COLUMN_NOT_EMPTY"
        case .notInTrash: "NOT_IN_TRASH"
        case .notPurgeable: "NOT_PURGEABLE"
        case .dependencyCycle: "DEPENDENCY_CYCLE"
        case .tagRenameCycle: "TAG_RENAME_CYCLE"
        case .nothingToUndo: "NOTHING_TO_UNDO"
        case .undoConflict: "UNDO_CONFLICT"
        case .query(let error): error.code
        case .page(let error): error.code
        case .invalidTagName, .reservedTagName, .virtualTagName: "INVALID_TAG_NAME"
        case .invalidSlug, .reservedSlug, .tagIDNotNameKey: "INVALID_SLUG"
        case .invalidOrdinal: "INVALID_ORDINAL"
        case .conflictingTagChange: "INVALID_TASK"
        case .conflictingPlacement, .conflictingColumnPlacement: "CONFLICTING_PLACEMENT"
        case .missingColumnPlacement: "MISSING_PLACEMENT"
        case .staleWrite: "STALE_WRITE"
        case .emptyComment: "EMPTY_COMMENT"
        case .noPreviousColumn: "NO_PREVIOUS_COLUMN"
        case .boardBusy: "BOARD_BUSY"
        case .cancelled: "CANCELLED"
        case .unreadableBoard: "BOARD_UNREADABLE"
        case .checklistItemNotFound: "NOT_FOUND"
        case .ambiguousChecklistItem: "AMBIGUOUS_ITEM"
        case .emptyChecklistItemText, .multilineChecklistItemText: "INVALID_ITEM_TEXT"
        case .conflictingChecklistItemState: "CONFLICTING_ITEM_STATE"
        case .conflictingChecklistPlacement: "CONFLICTING_PLACEMENT"
        case .reservedResponseKey: "RESERVED_RESPONSE_KEY"
        case .uncheckableDocument: "UNCHECKABLE_DOCUMENT"
        case .documentTooLarge: "DOCUMENT_TOO_LARGE"
        case .unfinishedEscape: "GRAPHQL_PARSE_FAILED"
        case .fragmentCycle, .definitionNotExecutable, .anonymousOperationNotAlone, .repeatedOperationName:
            "GRAPHQL_VALIDATION_FAILED"
        }
    }

    /// The text for a model of a toolkit error that the case holds (`INVALID_QUERY`, `INVALID_PAGE_SIZE`,
    /// `INVALID_CURSOR`), or `nil`. Each other case has one text, its ``message``, and no correction.
    var correction: String? {
        switch self {
        case .query(let error): error.correction
        case .page(let error): error.correction
        case .notFound, .nodesNotFound, .boardNotFound, .transactionBoardNotLoaded, .incompatibleBoard, .ambiguousID,
            .actorNotFound, .duplicateID, .columnNotEmpty, .notInTrash, .notPurgeable, .dependencyCycle,
            .tagRenameCycle, .nothingToUndo, .undoConflict, .invalidTagName, .reservedTagName, .virtualTagName,
            .invalidSlug, .tagIDNotNameKey, .reservedSlug, .invalidOrdinal, .conflictingTagChange,
            .conflictingPlacement, .conflictingColumnPlacement, .missingColumnPlacement, .staleWrite, .emptyComment,
            .noPreviousColumn, .boardBusy, .cancelled, .unreadableBoard, .checklistItemNotFound, .ambiguousChecklistItem,
            .emptyChecklistItemText, .multilineChecklistItemText, .conflictingChecklistItemState,
            .conflictingChecklistPlacement, .reservedResponseKey, .uncheckableDocument, .documentTooLarge,
            .fragmentCycle, .unfinishedEscape, .definitionNotExecutable, .anonymousOperationNotAlone,
            .repeatedOperationName:
            nil
        }
    }

    /// The message of the error: what is wrong, and how to correct the call. For a toolkit error that the case holds,
    /// the text for a person of that error; its ``correction`` is the text for a model.
    var message: String {
        switch self {
        case .notFound(let type, let reference):
            "No \(Self.noun(for: type)) has the reference \"\(reference)\". Query the board to get the correct ids, "
                + "and then send the call again."
        case .nodesNotFound(let type, let references):
            "No \(Self.noun(for: type)) has the references "
                + "\(references.map { reference in "\"\(reference)\"" }.joined(separator: Self.listSeparator)), so the "
                + "call wrote nothing. Query the board to get the correct ids, and then send the call again."
        case .boardNotFound(let reference, let searchRoots):
            "No board has the reference \"\(reference)\". The scan looked for git repos and for folders with a "
                + ".kanban/ folder in: \(searchRoots.joined(separator: Self.listSeparator)). Use a board key, a board "
                + "ID, a folder name, or a path from these places, and then send the call again."
        case .transactionBoardNotLoaded(let transaction, let board):
            "Transaction \"\(transaction)\" also changed the board \"\(board)\", and no loaded copy of that board has "
                + "its changes, so the call wrote nothing on any board. Name the copy by its path, for example "
                + "\(MutationName.undoChange)(input: { txn: \"\(transaction)\", boards: [\"/path/to/copy\"] }), and "
                + "then send the call again."
        case .incompatibleBoard(let directory):
            "There is an incompatible board at `\(directory)`. Remove it, then try again."
        case .ambiguousID(let reference, let matches):
            "The reference \"\(reference)\" matches more than one id: "
                + "\(matches.map(\.text).joined(separator: Self.listSeparator)). Send one of these ids."
        case .actorNotFound(let reference):
            "No actor has the reference \"\(reference)\". Add the actor with addActor, "
                + "or use the id of an actor of the board."
        case .duplicateID(let type, let id):
            "The board already has the \(Self.noun(for: type)) with the id \"\(id)\". Use a different id, "
                + "or update that \(Self.noun(for: type))."
        case .columnNotEmpty(let column, let liveTaskCount):
            "The column \"\(column)\" has \(liveTaskCount) live tasks. Move or trash these tasks, "
                + "and then trash the column again."
        case .notInTrash(let references):
            "These tasks are not in the Trash: "
                + "\(references.map { reference in "\"\(reference)\"" }.joined(separator: Self.listSeparator)), so "
                + "\(MutationName.emptyTrash) wrote nothing. Move each one to the Trash with \(MutationName.trashTask) "
                + "first, or leave it out of ids, and then send the call again."
        case .notPurgeable(let references):
            "These ids name a column, a tag, or an actor: "
                + "\(references.map { reference in "\"\(reference)\"" }.joined(separator: Self.listSeparator)), so "
                + "\(MutationName.emptyTrash) wrote nothing. \(MutationName.emptyTrash) removes only tasks and comments "
                + "for good. A column, a tag, or an actor stays in the Trash, and its restore mutation puts it back. "
                + "Leave these ids out of ids, and then send the call again."
        case .dependencyCycle(let path):
            "The dependency makes a cycle: \(path.joined(separator: Self.pathSeparator)). "
                + "Remove one dependency of the cycle."
        case .tagRenameCycle(let path):
            "The tag rename makes a cycle: \(path.joined(separator: Self.pathSeparator)). "
                + "Rename the tag to a name that is not in the cycle."
        case .nothingToUndo:
            "There is no transaction to undo. Use board { history } to find the id of a transaction, "
                + "and then send \(MutationName.undoChange)(input: { txn: <id> })."
        case .undoConflict(let transaction, let laterTransactions):
            "Later transactions changed the same properties as transaction \"\(transaction)\": "
                + "\(laterTransactions.joined(separator: Self.listSeparator)). Undo these transactions first, "
                + "or send \(MutationName.undoChange)(input: { txn: \"\(transaction)\", force: true }) to write the "
                + "inverse anyway."
        case .query(let error):
            error.message
        case .page(let error):
            error.message
        case .invalidTagName(let name):
            "The tag name \"\(name)\" has no character other than a space, a - or a _, so it has no key. "
                + "Use a tag name with one or more other characters."
        case .reservedTagName:
            "\(Self.reservedSlugProblem(for: .tag)) \(Self.tagNameCorrection)"
        case .virtualTagName(let tag):
            "The tag key \"\(TagKey.normalized(tag.rawValue) ?? tag.rawValue)\" is the key of the virtual tag "
                + "\(tag.rawValue), and the filter #\(tag.rawValue) matches only the virtual tag, so a tag cannot "
                + "have it. "
                + Self.tagNameCorrection
        case .invalidSlug(let name):
            "The name \"\(name)\" gives an empty slug. \(Self.emptySlugCorrection)"
        case .tagIDNotNameKey(let expectedID):
            "The id of a tag is the key of its name: use id \(expectedID) or leave id out."
        case .reservedSlug(let type):
            "\(Self.reservedSlugProblem(for: type)) Use a name or an id that gives a different slug."
        case .invalidOrdinal(let ordinal):
            "The ordinal \"\(ordinal)\" is not a valid fractional index. Use before or after with a neighbor task, "
                + "or leave out the ordinal to put the task at the end of the column."
        case .conflictingTagChange(let tags):
            "The tags \(tags.joined(separator: Self.listSeparator)) are in addTags and in removeTags. Give each tag in "
                + "one of the two lists only."
        case .conflictingPlacement(let fields):
            "The input gives more than one place field: \(fields.joined(separator: Self.listSeparator)). "
                + "Give only one of ordinal, before, and after, or give none of them to put the task at the end of "
                + "the column."
        case .conflictingColumnPlacement(let after, let before):
            "The after column \"\(after)\" and the before column \"\(before)\" are not next to each other, so the "
                + "place of the column is not clear, and the call wrote nothing. Give only one of before and after, or "
                + "give two columns that are next to each other, and then send the call again."
        case .missingColumnPlacement(let column):
            "The call gives no place for the column \"\(column)\", so the call wrote nothing. Give after with the "
                + "column to put this column after, or before with the column to put this column before, and then "
                + "send the call again."
        case .staleWrite(let task, let givenVersion, let currentVersion):
            "The task \"\(task)\" changed after the version \"\(givenVersion)\": its current version is "
                + "\"\(currentVersion)\", so the call wrote nothing. Read the task again, and then send the call "
                + "again with ifVersion: \"\(currentVersion)\", or with no ifVersion to write over the change."
        case .emptyComment:
            "The comment is empty, so the call wrote nothing. Give a comment that tells why the task goes back, and "
                + "then send the call again."
        case .noPreviousColumn(let task, let column):
            "The task \"\(task)\" is in the first column \"\(column)\", so no column comes before it, and the call "
                + "wrote nothing. Give the column of the task, and then send the call again."
        case .boardBusy(let attempts):
            "The board changed during each of the \(attempts) commit attempts, so the call wrote nothing. "
                + "Send the call again."
        case .cancelled(let ran):
            "The caller cancelled this call, so the work stopped here. Mutation fields of the document that ran before "
                + "the cancel: \(ran). The call keeps their changes. Send again only the fields that did not run."
        case .unreadableBoard(let reference):
            "The board \"\(reference)\" cannot be read now. The warning BOARD_UNREADABLE of this call tells why. Correct "
                + "the board, or read the current board."
        case .checklistItemNotFound(let task, let item, let items, let field):
            Self.checklistItemNotFoundMessage(task: task, item: item, items: items, field: field)
        case .ambiguousChecklistItem(let task, let item, let matches, let field):
            "The item \"\(item)\" matches more than one checklist item of the task \"\(task)\": "
                + "\(matches.map(\.label).joined(separator: Self.listSeparator)), so the call wrote nothing. Give the "
                + "index of one item as \(field), and then send the call again."
        case .emptyChecklistItemText:
            "The text of the new checklist item is empty, so the call wrote nothing. Give the text of the item, for "
                + "example text: \"Add a test\", and then send the call again."
        case .multilineChecklistItemText(let text):
            "The text \"\(text)\" has a line break, so it is not one checklist item, and the call wrote nothing. "
                + "Send one call for each item, and then send the call again."
        case .conflictingChecklistItemState(let text, let checked):
            "The text \"\(text)\" has \(checked ? "an open" : "a checked") box, and checked is \(checked), so the "
                + "state of the new item is not clear, and the call wrote nothing. Remove the box from the text, or "
                + "give the state of the box as checked, and then send the call again."
        case .conflictingChecklistPlacement(let task, let before, let after):
            "The before item \"\(before)\" and the after item \"\(after)\" of the task \"\(task)\" are not next "
                + "to each other, so the place of the new item is not clear, and the call wrote nothing. Give only one "
                + "of before and after, or give two items that are next to each other, and then send the call again."
        case .reservedResponseKey(let key):
            "The response key \"\(key)\" is reserved for the board, so the call ran no field. Give the field a "
                + "different alias, and then send the call again."
        case .uncheckableDocument(let reason):
            "The rule checks cannot read the document as it runs, so the call ran no field. \(reason)"
        case .documentTooLarge(let ceiling):
            "The document is too large to run, so the call ran no field. \(ceiling.reason)"
        case .fragmentCycle(let name):
            "The fragment \"\(name)\" spreads itself, directly or through other fragments, so the call ran no field. "
                + "Remove the cycle, and then send the call again."
        case .unfinishedEscape:
            "The document ends inside an escape of a string, so the call ran no field. Finish the escape, close the "
                + "string, and then send the call again."
        case .definitionNotExecutable:
            "The document defines a schema, a type, or a directive, so the call ran no field. Send only queries, "
                + "mutations, subscriptions, and fragments."
        case .anonymousOperationNotAlone:
            "The document has an anonymous operation beside another operation, so the call ran no field. Give each "
                + "operation its own name, or send one operation."
        case .repeatedOperationName(let name):
            "Two operations of the document have the name \"\(name)\", so the call ran no field. Give each "
                + "operation its own name."
        }
    }

    /// The input field of the item ref of `updateChecklistItem` and `removeChecklistItem`: the field of a checklist
    /// item error that names no other field (divergence.md §30, §32).
    static let checklistItemField = "item"

    /// Gives the message of ``checklistItemNotFound(task:item:items:field:)``.
    ///
    /// - Parameters:
    ///   - task: The task ref as the call wrote it.
    ///   - item: The item ref as the call wrote it.
    ///   - items: Each checklist item of the task.
    ///   - field: The input field of the item ref.
    /// - Returns: The message. It lists the items. When the task has none, it tells how to add one, in words that are
    ///   correct for each checklist mutation.
    private static func checklistItemNotFoundMessage(
        task: String,
        item: String,
        items: [ChecklistMatch],
        field: String
    ) -> String {
        let problem = "No checklist item of the task \"\(task)\" matches \"\(item)\", so the call wrote nothing."
        guard !items.isEmpty else {
            return problem + " The body of the task has no checklist line, so no item can match. To add an item, use "
                + "\(MutationName.addChecklistItem) with no before or after."
        }
        return problem + " The items are: \(items.map(\.label).joined(separator: Self.listSeparator)). Give the "
            + "index or the text of one item as \(field), and then send the call again."
    }

    /// Gives the noun of a node type in a message, for example `task`.
    ///
    /// - Parameter type: The node type.
    /// - Returns: The name of the type, in lowercase.
    private static func noun(for type: PatchNodeType) -> String {
        type.rawValue.lowercased()
    }

    /// Gives the problem part of the message of a slug that the board URI reserves (plan.md §3.2).
    ///
    /// - Parameter type: The node type of the node that cannot have the slug.
    /// - Returns: The text, for example `The slug "board" is reserved for the board URI
    ///   kanban://<board-key>/board, so a column cannot have it.`
    private static func reservedSlugProblem(for type: PatchNodeType) -> String {
        let boardURI = "\(NodeURI.scheme)<board-key>\(LocalRef.separator)\(LocalRef.board)"
        return "The slug \"\(Slug.reservedForBoard)\" is reserved for the board URI \(boardURI), "
            + "so a \(noun(for: type)) cannot have it."
    }
}

// MARK: - Extension fields

extension KanbanError {
    /// The key of `extensions` of a `CANCELLED` error that gives the number of mutation fields that ran.
    static let mutationFieldsRanKey = "mutationFieldsRan"

    /// The other keys of `extensions` for the error, beside `code`.
    ///
    /// `INVALID_QUERY` gives the keys of the registry (`SearchQueryError.extensionFields`): `start` and `end` of the
    /// place of the problem, in characters from 0, with `end` after the last character. A problem with no place gives
    /// no key. `CANCELLED` gives ``mutationFieldsRanKey``. Each other case gives no key.
    var extensionFields: [String: Map] {
        switch self {
        case .query(let error):
            error.extensionFields
        case .cancelled(let ran):
            [Self.mutationFieldsRanKey: .int(ran)]
        case .notFound, .nodesNotFound, .boardNotFound, .transactionBoardNotLoaded, .incompatibleBoard, .ambiguousID,
            .actorNotFound, .duplicateID, .columnNotEmpty, .notInTrash, .notPurgeable, .dependencyCycle, .tagRenameCycle, .nothingToUndo,
            .undoConflict, .page, .invalidTagName,
            .reservedTagName, .virtualTagName, .invalidSlug, .tagIDNotNameKey, .reservedSlug, .invalidOrdinal, .conflictingTagChange, .conflictingPlacement, .conflictingColumnPlacement, .missingColumnPlacement,
            .staleWrite, .emptyComment, .noPreviousColumn, .boardBusy, .unreadableBoard,
            .checklistItemNotFound, .ambiguousChecklistItem, .emptyChecklistItemText, .multilineChecklistItemText,
            .conflictingChecklistItemState, .conflictingChecklistPlacement, .reservedResponseKey,
            .uncheckableDocument, .documentTooLarge, .fragmentCycle, .unfinishedEscape, .definitionNotExecutable,
            .anonymousOperationNotAlone, .repeatedOperationName:
            [:]
        }
    }
}

// MARK: - Cancel

extension KanbanError {
    /// `true` for the error of a cancel, ``cancelled(mutationFieldsRan:)``.
    var isCancel: Bool {
        guard case .cancelled = self else {
            return false
        }
        return true
    }
}

// MARK: - Call failure

extension KanbanError {
    /// Gives the ``KanbanError`` of an error that stops a call, when the caller can correct it: a ``KanbanError``
    /// itself, or the ``EventLogError/incompatibleBoard(directory:)`` of a `.kanban/` with Rust files
    /// (divergence.md Q6).
    ///
    /// - Parameter error: The error that stopped the call.
    /// - Returns: The error for the response, or `nil` for an I/O fault that the caller cannot correct.
    init?(callFailure error: any Error) {
        switch error {
        case let error as KanbanError:
            self = error
        case EventLogError.incompatibleBoard(let directory):
            self = .incompatibleBoard(directory: directory)
        default:
            return nil
        }
    }
}

// MARK: - Ambiguous reference

extension KanbanError {
    /// One node that an ambiguous ULID prefix matches, as the `AMBIGUOUS_ID` error lists it (divergence.md P5).
    struct AmbiguousMatch: Hashable, Sendable {
        /// The id that names this node alone, as the caller sends it: the short id with a leading ``ShortID/sigil``,
        /// for example `^ajv8v4t`, or the full ULID when a different node of the lookup has the same short id.
        let id: String

        /// The title of the task, or `nil` for a node with no title, for example a comment.
        let title: String?

        /// The match in a message: the id, then the title in quotes, for example `^ajv8v4t "Fix the build"`. A
        /// match with no title or with the empty title gives the id alone.
        var text: String {
            guard let title, !title.isEmpty else {
                return id
            }
            return "\(id) \"\(title)\""
        }
    }
}

// MARK: - Checklist item

extension KanbanError {
    /// One checklist item that an error of `updateChecklistItem`, `addChecklistItem`, or `removeChecklistItem` lists
    /// (divergence.md §30, §31, §32).
    struct ChecklistMatch: Hashable, Sendable {
        /// The index of the item among the items of the body, from 0.
        let index: Int

        /// The text of the item.
        let text: String

        /// The item in a message: the index, then the text in quotes, for example `1 "Add a test"`.
        var label: String {
            "\(index) \"\(text)\""
        }
    }
}

extension KanbanError.ChecklistMatch {
    /// Makes the match of an item of a body.
    ///
    /// - Parameter item: The checklist item.
    init(_ item: ChecklistItem) {
        self.init(index: item.index, text: String(item.text))
    }
}
