import Foundation
import FoundationModelsExtras
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the error catalog (plan.md §4.4): the code of each case, the corrective message of each case, and the
/// GraphQL error JSON.
@Suite("Kanban errors")
struct KanbanErrorTests {
    /// The number of live tasks in the column of the `COLUMN_NOT_EMPTY` test.
    static let liveTaskCount = 3

    /// The number of commit attempts in the `BOARD_BUSY` test.
    static let commitAttempts = 5

    /// The start of the failure position in the `INVALID_FILTER` test.
    static let filterFailureStart = 5

    /// The end of the failure position in the `INVALID_FILTER` test.
    static let filterFailureEnd = 7

    /// The index in the response path of the JSON test.
    static let pathIndex = 2

    /// The matches that the `AMBIGUOUS_ID` test gives for the prefix `01KT6SA`: a task with a title, and a comment,
    /// which has no title.
    static let ambiguousMatches = [
        KanbanError.AmbiguousMatch(id: "^jraj9vg", title: "Fix the build"),
        KanbanError.AmbiguousMatch(id: "^rc9rb4g", title: nil),
    ]

    /// The `INVALID_FILTER` error of the codes test and of the span test.
    static let filterError = KanbanError.invalidFilter(
        filter: "#bug &&",
        position: filterFailureStart..<filterFailureEnd,
        detail: "an operand must follow &&",
        example: "#bug && @alice"
    )

    /// The error of a search query that does not parse.
    static let queryError = KanbanError.invalidQuery(
        query: "#bug &&",
        position: filterFailureStart..<filterFailureEnd,
        detail: "an operand must follow &&",
        example: "#bug @alice"
    )

    /// One error of each case, with the code that the case must give.
    static let codes: [(KanbanError, String)] = [
        (.notFound(type: .task, reference: "^zzzzzzz"), "NOT_FOUND"),
        (.ambiguousID(reference: "01KT6SA", matches: ambiguousMatches), "AMBIGUOUS_ID"),
        (.actorNotFound(reference: "alice"), "ACTOR_NOT_FOUND"),
        (.duplicateID(type: .column, id: "doing"), "DUPLICATE_ID"),
        (.columnNotEmpty(column: "doing", liveTaskCount: liveTaskCount), "COLUMN_NOT_EMPTY"),
        (.notInTrash(references: ["^aaaaaaa"]), "NOT_IN_TRASH"),
        (.notPurgeable(references: ["doing"]), "NOT_PURGEABLE"),
        (.dependencyCycle(path: ["^aaaaaaa", "^bbbbbbb", "^aaaaaaa"]), "DEPENDENCY_CYCLE"),
        (.tagRenameCycle(path: ["bug", "defect", "bug"]), "TAG_RENAME_CYCLE"),
        (.nothingToUndo, "NOTHING_TO_UNDO"),
        (.undoConflict(transaction: "01KTXN0001", laterTransactions: ["01KTXN0002"]), "UNDO_CONFLICT"),
        (filterError, "INVALID_FILTER"),
        (queryError, "INVALID_QUERY"),
        (.page(.pageSizeBelowOne), "INVALID_PAGE_SIZE"),
        (.page(.invalidCursor), "INVALID_CURSOR"),
        (.invalidTagName(name: "!!!"), "INVALID_TAG_NAME"),
        (.invalidSlug(name: "---"), "INVALID_SLUG"),
        (.invalidOrdinal(ordinal: "zz!"), "INVALID_ORDINAL"),
        (.conflictingPlacement(fields: ["before", "after"]), "CONFLICTING_PLACEMENT"),
        (.missingColumnPlacement(column: firstColumn), "MISSING_PLACEMENT"),
        (.staleWrite(task: "^aaaaaaa", givenVersion: staleVersion, currentVersion: currentVersion), "STALE_WRITE"),
        (.emptyComment, "EMPTY_COMMENT"),
        (.noPreviousColumn(task: "^aaaaaaa", column: firstColumn), "NO_PREVIOUS_COLUMN"),
        (.boardBusy(attempts: commitAttempts), "BOARD_BUSY"),
        (.incompatibleBoard(directory: rustBoardPath), "INCOMPATIBLE_BOARD"),
        (.unreadableBoard(reference: "x"), "BOARD_UNREADABLE"),
        (.ambiguousChecklistItem(task: "^aaaaaaa", item: "add", matches: checklistMatches), "AMBIGUOUS_ITEM"),
        (.emptyChecklistItemText, "INVALID_ITEM_TEXT"),
        (.conflictingChecklistItemState(text: "- [x] a", checked: false), "CONFLICTING_ITEM_STATE"),
    ]

    /// The two checklist items of the `updateChecklistItem` error tests (divergence.md §30).
    static let checklistMatches = [
        KanbanError.ChecklistMatch(index: 0, text: "Add a test"),
        KanbanError.ChecklistMatch(index: 1, text: "Add a doc"),
    ]

    /// The errors of the checklist mutations that share a code of ``codes`` (divergence.md §30, §31): a checklist item
    /// ref that names no item, a new item text with a line break, and a `before` and an `after` that name different
    /// places. The test of distinct codes does not read them.
    static let checklistItemCodes: [(KanbanError, String)] = [
        (.checklistItemNotFound(task: "^aaaaaaa", item: "deploy", items: checklistMatches), "NOT_FOUND"),
        (.multilineChecklistItemText(text: "a\nb"), "INVALID_ITEM_TEXT"),
        (.conflictingChecklistPlacement(task: "^aaaaaaa", before: "0", after: "1"), "CONFLICTING_PLACEMENT"),
    ]

    /// The old version of the task in the `STALE_WRITE` tests: the version that the caller read.
    static let staleVersion = "01KTXN0001AAAAAAAAAAAAAAAA"

    /// The current version of the task in the `STALE_WRITE` tests.
    static let currentVersion = "01KTXN0002BBBBBBBBBBBBBBBB"

    /// The slug of the first column in the `NO_PREVIOUS_COLUMN` tests.
    static let firstColumn = "todo"

    /// The task refs that name no task, in the test of `NOT_FOUND` for a list of ids.
    static let missingTaskRefs = ["^zzzzzzz", "^yyyyyyy"]

    /// The path of a `.kanban/` directory of the old Rust kanban, in the `INCOMPATIBLE_BOARD` tests.
    static let rustBoardPath = "/tmp/rust-repo/.kanban"

    /// The errors of the reserved slugs: the slug `board`, and the names of the virtual tags. Each has the code of the
    /// slug rule of its node type. These cases share the codes of ``codes``, so the test of distinct codes does not
    /// read them.
    static let reservedSlugCodes: [(KanbanError, String)] = [
        (.reservedSlug(type: .column), "INVALID_SLUG"),
        (.reservedSlug(type: .actor), "INVALID_SLUG"),
        (.reservedTagName, "INVALID_TAG_NAME"),
        (.virtualTagName(tag: .done), "INVALID_TAG_NAME"),
    ]

    /// The error of a `moveColumn` call whose `after` and `before` columns are not neighbors (divergence.md §25). It
    /// has the code of the task placement error in ``codes``, so the test of distinct codes does not read it.
    static let columnPlacementCodes: [(KanbanError, String)] = [
        (.conflictingColumnPlacement(after: firstColumn, before: lastColumn), "CONFLICTING_PLACEMENT"),
    ]

    /// Each case of each code table.
    static let allCodes = codes + reservedSlugCodes + columnPlacementCodes + checklistItemCodes

    /// The slug of the terminal column in the `CONFLICTING_PLACEMENT` test of `moveColumn`.
    static let lastColumn = "done"

    // MARK: - Codes

    @Test("Each case gives its exact code", arguments: allCodes)
    func caseGivesItsCode(error: KanbanError, expectedCode: String) {
        #expect(error.code == expectedCode)
    }

    @Test("Each case of the code table gives a different code")
    func codesAreDistinct() {
        #expect(Set(Self.codes.map { $0.0.code }).count == Self.codes.count)
    }

    // MARK: - Extension fields

    /// The codes of the errors that give the span of a filter error in `extensions`.
    static let spanCodes: Set = ["INVALID_FILTER", "INVALID_QUERY"]

    /// The `extensions` keys of the span of ``filterError``: its start and its end, in characters.
    static let filterErrorSpan: [String: Map] = [
        "start": .number(Number(filterFailureStart)),
        "end": .number(Number(filterFailureEnd)),
    ]

    @Test("INVALID_FILTER and INVALID_QUERY give the start and the end of its position in extensions")
    func invalidFilterGivesTheSpan() {
        #expect(Self.filterError.extensionFields == Self.filterErrorSpan)
        #expect(Self.queryError.extensionFields == Self.filterErrorSpan)
    }

    @Test(
        "An error with no filter error gives no extension field",
        arguments: allCodes.map(\.0).filter { error in
            !spanCodes.contains(error.code)
        }
    )
    func errorWithNoSpanGivesNoExtensionField(error: KanbanError) {
        #expect(error.extensionFields == [:])
    }

    // MARK: - Messages

    @Test("INCOMPATIBLE_BOARD names the .kanban/ directory, and tells the caller to remove it")
    func incompatibleBoardMessage() {
        #expect(
            KanbanError.incompatibleBoard(directory: Self.rustBoardPath).message
                == "There is an incompatible board at `/tmp/rust-repo/.kanban`. Remove it, then try again."
        )
    }

    // MARK: - Call failure

    @Test("A call failure gives the KanbanError itself, and INCOMPATIBLE_BOARD for an incompatible event log")
    func callFailureGivesCorrectableError() {
        #expect(KanbanError(callFailure: KanbanError.nothingToUndo) == .nothingToUndo)
        #expect(
            KanbanError(callFailure: EventLogError.incompatibleBoard(directory: Self.rustBoardPath))
                == .incompatibleBoard(directory: Self.rustBoardPath)
        )
    }

    @Test("A call failure that the caller cannot correct gives no KanbanError")
    func callFailureKeepsIOFault() {
        let fault = EventLogError.fileSystem(path: Self.rustBoardPath, detail: "denied")
        #expect(KanbanError(callFailure: fault) == nil)
    }

    @Test("NOT_FOUND names the node type and the reference")
    func notFoundMessage() {
        let error = KanbanError.notFound(type: .task, reference: "^zzzzzzz")
        #expect(
            error.message
                == "No task has the reference \"^zzzzzzz\". Query the board to get the correct ids, "
                + "and then send the call again."
        )
    }

    @Test("NOT_IN_TRASH names each live task, and tells that emptyTrash wrote nothing")
    func notInTrashMessage() {
        let error = KanbanError.notInTrash(references: ["^aaaaaaa", "^bbbbbbb"])
        #expect(
            error.message
                == "These tasks are not in the Trash: \"^aaaaaaa\", \"^bbbbbbb\", so emptyTrash wrote nothing. Move each "
                + "one to the Trash with trashTask first, or leave it out of ids, and then send the call again."
        )
    }

    @Test("NOT_PURGEABLE names each column, tag, or actor, and tells that emptyTrash wrote nothing")
    func notPurgeableMessage() {
        let error = KanbanError.notPurgeable(references: ["doing", "bug"])
        #expect(
            error.message
                == "These ids name a column, a tag, or an actor: \"doing\", \"bug\", so emptyTrash wrote nothing. "
                + "emptyTrash removes only tasks and comments for good. A column, a tag, or an actor stays in the "
                + "Trash, and its restore mutation puts it back. Leave these ids out of ids, and then send the call "
                + "again."
        )
    }

    @Test("NOT_FOUND for a list of ids has the code NOT_FOUND, names each reference, and tells that nothing changed")
    func nodesNotFoundMessage() {
        let error = KanbanError.nodesNotFound(type: .task, references: Self.missingTaskRefs)
        #expect(error.code == "NOT_FOUND")
        #expect(
            error.message
                == "No task has the references \"^zzzzzzz\", \"^yyyyyyy\", so the call wrote nothing. Query the board "
                + "to get the correct ids, and then send the call again."
        )
    }

    @Test("NOT_FOUND for a board has the code NOT_FOUND, names the reference, and lists the search roots")
    func boardNotFoundMessage() {
        let error = KanbanError.boardNotFound(reference: "github.com/o/missing", searchRoots: ["/src", "/work"])
        #expect(error.code == "NOT_FOUND")
        #expect(
            error.message
                == "No board has the reference \"github.com/o/missing\". The scan looked for git repos and for "
                + "folders with a .kanban/ folder in: /src, /work. Use a board key, a board ID, a folder name, or a "
                + "path from these places, and then send the call again."
        )
    }

    @Test("NOT_FOUND for a board of a transaction names the board key and tells how to name a copy by its path")
    func transactionBoardNotLoadedMessage() {
        let error = KanbanError.transactionBoardNotLoaded(transaction: "01KTXN0001", board: "github.com/o/lib")
        #expect(error.code == "NOT_FOUND")
        #expect(
            error.message
                == "Transaction \"01KTXN0001\" also changed the board \"github.com/o/lib\", and no loaded copy of "
                + "that board has its changes, so the call wrote nothing on any board. Name the copy by its path, "
                + "for example undoChange(input: { txn: \"01KTXN0001\", boards: [\"/path/to/copy\"] }), and then "
                + "send the call again."
        )
    }

    @Test("AMBIGUOUS_ID gives the id and the title of each match, and the id alone for a match with no title")
    func ambiguousIDMessage() {
        let error = KanbanError.ambiguousID(reference: "01KT6SA", matches: Self.ambiguousMatches)
        #expect(
            error.message
                == "The reference \"01KT6SA\" matches more than one id: ^jraj9vg \"Fix the build\", ^rc9rb4g. "
                + "Send one of these ids."
        )
    }

    @Test("AMBIGUOUS_ID gives a full id as the caller sends it, and leaves out an empty title")
    func ambiguousIDMessageWithFullIDs() {
        let matches = [
            KanbanError.AmbiguousMatch(id: ShortIDTests.ownerOf0123456, title: "Merge the branch"),
            KanbanError.AmbiguousMatch(id: ShortIDTests.secondOwnerOf0123456, title: ""),
        ]
        let error = KanbanError.ambiguousID(reference: "01KT6", matches: matches)
        #expect(
            error.message
                == "The reference \"01KT6\" matches more than one id: 01KT6R6HR3KJT6JVNDR0123456 \"Merge the branch\", "
                + "01KT6SAMJAJ40XVQ9YJ0123456. Send one of these ids."
        )
    }

    @Test("ACTOR_NOT_FOUND tells how to add the actor")
    func actorNotFoundMessage() {
        let error = KanbanError.actorNotFound(reference: "alice")
        #expect(
            error.message
                == "No actor has the reference \"alice\". Add the actor with addActor, "
                + "or use the id of an actor of the board."
        )
    }

    @Test("DUPLICATE_ID names the node type and the id")
    func duplicateIDMessage() {
        let error = KanbanError.duplicateID(type: .column, id: "doing")
        #expect(
            error.message
                == "The board already has the column with the id \"doing\". Use a different id, "
                + "or update that column."
        )
    }

    @Test("COLUMN_NOT_EMPTY gives the number of live tasks")
    func columnNotEmptyMessage() {
        let error = KanbanError.columnNotEmpty(column: "doing", liveTaskCount: Self.liveTaskCount)
        #expect(
            error.message
                == "The column \"doing\" has 3 live tasks. Move or trash these tasks, "
                + "and then trash the column again."
        )
    }

    @Test("DEPENDENCY_CYCLE gives the cycle path")
    func dependencyCycleMessage() {
        let error = KanbanError.dependencyCycle(path: ["^aaaaaaa", "^bbbbbbb", "^aaaaaaa"])
        #expect(
            error.message
                == "The dependency makes a cycle: ^aaaaaaa -> ^bbbbbbb -> ^aaaaaaa. "
                + "Remove one dependency of the cycle."
        )
    }

    @Test("TAG_RENAME_CYCLE gives the rename chain")
    func tagRenameCycleMessage() {
        let error = KanbanError.tagRenameCycle(path: ["bug", "defect", "bug"])
        #expect(
            error.message
                == "The tag rename makes a cycle: bug -> defect -> bug. "
                + "Rename the tag to a name that is not in the cycle."
        )
    }

    @Test("NOTHING_TO_UNDO tells how to find a transaction")
    func nothingToUndoMessage() {
        #expect(
            KanbanError.nothingToUndo.message
                == "There is no transaction to undo. Use board { history } to find the id of a transaction, "
                + "and then send undoChange(input: { txn: <id> })."
        )
    }

    @Test("UNDO_CONFLICT gives the later transactions and the force option")
    func undoConflictMessage() {
        let error = KanbanError.undoConflict(
            transaction: "01KTXN0001",
            laterTransactions: ["01KTXN0002", "01KTXN0003"]
        )
        #expect(
            error.message
                == "Later transactions changed the same properties as transaction \"01KTXN0001\": "
                + "01KTXN0002, 01KTXN0003. Undo these transactions first, "
                + "or send undoChange(input: { txn: \"01KTXN0001\", force: true }) to write the inverse anyway."
        )
    }

    @Test("INVALID_FILTER gives the position, the detail, and an example")
    func invalidFilterMessage() {
        let error = KanbanError.invalidFilter(
            filter: "#bug &&",
            position: Self.filterFailureStart..<Self.filterFailureEnd,
            detail: "an operand must follow &&",
            example: "#bug && @alice"
        )
        #expect(
            error.message
                == "The filter \"#bug &&\" is not valid at 5..7: an operand must follow &&. "
                + "Correct the filter, for example: #bug && @alice"
        )
    }

    @Test("INVALID_TAG_NAME tells what a tag name must hold")
    func invalidTagNameMessage() {
        #expect(
            KanbanError.invalidTagName(name: "-_-").message
                == "The tag name \"-_-\" has no character other than a space, a - or a _, so it has no key. "
                + "Use a tag name with one or more other characters."
        )
    }

    @Test("INVALID_SLUG tells what a name must hold")
    func invalidSlugMessage() {
        #expect(
            KanbanError.invalidSlug(name: "---").message
                == "The name \"---\" gives an empty slug. Use a name that has one or more letters or digits."
        )
    }

    @Test("INVALID_SLUG for the slug board tells that the board URI reserves the slug")
    func reservedSlugMessage() {
        #expect(
            KanbanError.reservedSlug(type: .column).message
                == "The slug \"board\" is reserved for the board URI kanban://<board-key>/board, so a column cannot "
                + "have it. Use a name or an id that gives a different slug."
        )
    }

    @Test("INVALID_TAG_NAME for the slug board tells that the board URI reserves the slug")
    func reservedTagNameMessage() {
        #expect(
            KanbanError.reservedTagName.message
                == "The slug \"board\" is reserved for the board URI kanban://<board-key>/board, so a tag cannot "
                + "have it. Use a tag name with a different key."
        )
    }

    @Test("INVALID_TAG_NAME for the name of a virtual tag names the virtual tag")
    func virtualTagNameMessage() {
        #expect(
            KanbanError.virtualTagName(tag: .trashed).message
                == "The tag key \"trashed\" is the key of the virtual tag TRASHED, and the filter #TRASHED matches only "
                + "the virtual tag, so a tag cannot have it. Use a tag name with a different key."
        )
    }

    @Test("INVALID_ORDINAL tells the other ways to place a task")
    func invalidOrdinalMessage() {
        #expect(
            KanbanError.invalidOrdinal(ordinal: "zz!").message
                == "The ordinal \"zz!\" is not a valid fractional index. Use before or after with a neighbor task, "
                + "or leave out the ordinal to put the task at the end of the column."
        )
    }

    @Test("STALE_WRITE names the task and both versions, and tells the caller to read the task again")
    func staleWriteMessage() {
        let error = KanbanError.staleWrite(
            task: "^aaaaaaa",
            givenVersion: Self.staleVersion,
            currentVersion: Self.currentVersion
        )
        #expect(
            error.message
                == "The task \"^aaaaaaa\" changed after the version \"01KTXN0001AAAAAAAAAAAAAAAA\": its current version "
                + "is \"01KTXN0002BBBBBBBBBBBBBBBB\", so the call wrote nothing. Read the task again, and then send the "
                + "call again with ifVersion: \"01KTXN0002BBBBBBBBBBBBBBBB\", or with no ifVersion to write over the "
                + "change."
        )
    }

    @Test("EMPTY_COMMENT tells that nothing changed, and asks for a comment that tells why the task goes back")
    func emptyCommentMessage() {
        #expect(
            KanbanError.emptyComment.message
                == "The comment is empty, so the call wrote nothing. Give a comment that tells why the task goes back, "
                + "and then send the call again."
        )
    }

    @Test("NOT_FOUND of a checklist item names the task and the ref, and lists each item with its index")
    func checklistItemNotFoundMessage() {
        #expect(
            KanbanError.checklistItemNotFound(task: "^aaaaaaa", item: "deploy", items: Self.checklistMatches).message
                == "No checklist item of the task \"^aaaaaaa\" matches \"deploy\", so the call wrote nothing. The "
                + "items are: 0 \"Add a test\", 1 \"Add a doc\". Give the index or the text of one item as item, and "
                + "then send the call again."
        )
    }

    @Test("NOT_FOUND of a checklist item on a body with no item tells how to add an item")
    func checklistItemNotFoundOnEmptyBodyMessage() {
        #expect(
            KanbanError.checklistItemNotFound(task: "^aaaaaaa", item: "0", items: []).message
                == "No checklist item of the task \"^aaaaaaa\" matches \"0\", so the call wrote nothing. The body "
                + "of the task has no checklist line, so no item can match. To add an item, use addChecklistItem with "
                + "no before or after."
        )
    }

    @Test("NOT_FOUND of a checklist item names the field of the ref")
    func checklistItemNotFoundNamesField() {
        let error = KanbanError.checklistItemNotFound(
            task: "^aaaaaaa",
            item: "deploy",
            items: Self.checklistMatches,
            field: "before"
        )
        #expect(error.message.hasSuffix("Give the index or the text of one item as before, and then send the call "
            + "again."))
    }

    @Test("AMBIGUOUS_ITEM names the field of the ref")
    func ambiguousChecklistItemNamesField() {
        let error = KanbanError.ambiguousChecklistItem(
            task: "^aaaaaaa",
            item: "add",
            matches: Self.checklistMatches,
            field: "after"
        )
        #expect(error.message.hasSuffix("Give the index of one item as after, and then send the call again."))
    }

    @Test("INVALID_ITEM_TEXT of an empty text asks for the text of the item")
    func emptyChecklistItemTextMessage() {
        #expect(
            KanbanError.emptyChecklistItemText.message
                == "The text of the new checklist item is empty, so the call wrote nothing. Give the text of the "
                + "item, for example text: \"Add a test\", and then send the call again."
        )
    }

    @Test("INVALID_ITEM_TEXT of a text with a line break asks for one call for each item")
    func multilineChecklistItemTextMessage() {
        #expect(
            KanbanError.multilineChecklistItemText(text: "a\nb").message
                == "The text \"a\nb\" has a line break, so it is not one checklist item, and the call wrote "
                + "nothing. Send one call for each item, and then send the call again."
        )
    }

    @Test("CONFLICTING_ITEM_STATE names the box of the text and the value of checked")
    func conflictingChecklistItemStateMessage() {
        #expect(
            KanbanError.conflictingChecklistItemState(text: "- [x] a", checked: false).message
                == "The text \"- [x] a\" has a checked box, and checked is false, so the state of the new item is "
                + "not clear, and the call wrote nothing. Remove the box from the text, or give the state of the box "
                + "as checked, and then send the call again."
        )
    }

    @Test("CONFLICTING_PLACEMENT of a checklist item names the two refs")
    func conflictingChecklistPlacementMessage() {
        #expect(
            KanbanError.conflictingChecklistPlacement(task: "^aaaaaaa", before: "0", after: "1").message
                == "The before item \"0\" and the after item \"1\" of the task \"^aaaaaaa\" are not next to each "
                + "other, so the place of the new item is not clear, and the call wrote nothing. Give only one of "
                + "before and after, or give two items that are next to each other, and then send the call again."
        )
    }

    @Test("AMBIGUOUS_ITEM names the ref and the task, and lists the matches with their indexes")
    func ambiguousChecklistItemMessage() {
        #expect(
            KanbanError.ambiguousChecklistItem(task: "^aaaaaaa", item: "add", matches: Self.checklistMatches).message
                == "The item \"add\" matches more than one checklist item of the task \"^aaaaaaa\": 0 \"Add a "
                + "test\", 1 \"Add a doc\", so the call wrote nothing. Give the index of one item as item, and then "
                + "send the call again."
        )
    }

    @Test("NO_PREVIOUS_COLUMN names the task and the first column, and asks for the column")
    func noPreviousColumnMessage() {
        #expect(
            KanbanError.noPreviousColumn(task: "^aaaaaaa", column: Self.firstColumn).message
                == "The task \"^aaaaaaa\" is in the first column \"todo\", so no column comes before it, and the call "
                + "wrote nothing. Give the column of the task, and then send the call again."
        )
    }

    @Test("CONFLICTING_PLACEMENT of moveColumn names the two columns, and asks for one ref or for two neighbors")
    func conflictingColumnPlacementMessage() {
        #expect(
            KanbanError.conflictingColumnPlacement(after: Self.firstColumn, before: Self.lastColumn).message
                == "The after column \"todo\" and the before column \"done\" are not next to each other, so the place "
                + "of the column is not clear, and the call wrote nothing. Give only one of before and after, or give "
                + "two columns that are next to each other, and then send the call again."
        )
    }

    @Test("MISSING_PLACEMENT names the column, and asks for after or before")
    func missingColumnPlacementMessage() {
        #expect(
            KanbanError.missingColumnPlacement(column: Self.firstColumn).message
                == "The call gives no place for the column \"todo\", so the call wrote nothing. Give after with the "
                + "column to put this column after, or before with the column to put this column before, and then "
                + "send the call again."
        )
    }

    @Test("BOARD_BUSY tells the caller to send the call again")
    func boardBusyMessage() {
        #expect(
            KanbanError.boardBusy(attempts: Self.commitAttempts).message
                == "The board changed during each of the 5 commit attempts, so the call wrote nothing. "
                + "Send the call again."
        )
    }

    @Test("UNREACHABLE_BOARD names the board ref and tells the caller to leave it out, with no word on the board")
    func unreachableBoardMessage() {
        let error = KanbanError.unreachableBoard(reference: CrossRepoReadTests.missingKey)
        #expect(error.code == ViewerReachTests.unreachableCode)
        #expect(
            error.message
                == "This client reaches only the board of the folder of its session, so the call cannot name the board "
                + "\"\(CrossRepoReadTests.missingKey)\". Leave out the board ref, or name the board of that folder, and "
                + "then send the call again."
        )
    }

    @Test("BOARD_UNREADABLE names the board ref and tells the caller to read the warning of the call")
    func unreadableBoardMessage() {
        let error = KanbanError.unreadableBoard(reference: CrossRepoReadTests.missingKey)
        #expect(error.code == UnreadableRelatedBoardTests.warningCode)
        #expect(
            error.message
                == "The board \"\(CrossRepoReadTests.missingKey)\" cannot be read now. The warning BOARD_UNREADABLE of "
                + "this call tells why. Correct the board, or read the current board."
        )
    }

    @Test("UNREACHABLE_BOARD for a field that reaches other boards names the field and tells the caller to leave it out")
    func unreachableBoardsMessage() {
        let error = KanbanError.unreachableBoards(field: BoardStore.boardsField)
        #expect(error.code == ViewerReachTests.unreachableCode)
        #expect(
            error.message
                == "This client reaches only the board of the folder of its session, so the call cannot use boards, "
                + "which reaches other boards. Leave out the board ref, or name the board of that folder, and then send "
                + "the call again."
        )
    }

    @Test("SUBSCRIPTION_NOT_IN_TOOL with the kanban hint tells the agent to use the history")
    func subscriptionNotInToolMessage() {
        #expect(
            GraphQLToolkitError.subscriptionNotInTool(hint: KanbanTool.subscriptionHint).message
                == "The tool does not run a subscription. Use board { history(since: <txn>) } "
                + "to get the changes after a known transaction."
        )
    }

    // MARK: - GraphQL error JSON

    @Test("The JSON form has message, path, and extensions.code")
    func responseErrorJSON() throws {
        let error = KanbanError.notFound(type: .task, reference: "^zzzzzzz")
        let path: [CodedErrorJSON.PathComponent] = [.key("addTask"), .key("tasks"), .index(Self.pathIndex)]
        let object = try Self.jsonObject(of: CodedErrorJSON(error, at: path))
        #expect(object["message"] as? String == error.message)
        let decodedPath = try #require(object["path"] as? [Any])
        #expect(decodedPath.count == path.count)
        #expect(decodedPath.first as? String == "addTask")
        #expect(decodedPath.last as? Int == Self.pathIndex)
        let extensions = try #require(object["extensions"] as? [String: Any])
        #expect(extensions["code"] as? String == "NOT_FOUND")
    }

    @Test("An error with no field has an empty path")
    func responseErrorWithoutPath() throws {
        let object = try Self.jsonObject(of: CodedErrorJSON(KanbanError.nothingToUndo))
        let decodedPath = try #require(object["path"] as? [Any])
        #expect(decodedPath.isEmpty)
    }

    @Test("The response of a call that fails has the error JSON in errors and no data")
    func responseJSONHasOnlyErrors() throws {
        let error = KanbanError.boardBusy(attempts: Self.commitAttempts)
        let object = #"{"extensions":{"code":"BOARD_BUSY"},"message":"\#(error.message)","path":[]}"#
        #expect(try error.responseJSON() == #"{"errors":[\#(object)]}"#)
    }

    @Test("The response of a call that fails with INVALID_FILTER has the start and the end in extensions")
    func invalidFilterResponseJSONHasTheSpan() throws {
        let error = Self.filterError
        let span = ErrorCoverageTests.spanJSON(of: Self.filterFailureStart..<Self.filterFailureEnd)
        let extensions = #"{"code":"INVALID_FILTER",\#(span)}"#
        let message = try KanbanArgumentsTests.jsonLiteral(of: error.message)
        let object = #"{"extensions":\#(extensions),"message":\#(message),"path":[]}"#
        #expect(try error.responseJSON() == #"{"errors":[\#(object)]}"#)
    }

    @Test("The JSON form decodes to the same value")
    func responseErrorRoundTrip() throws {
        let original = CodedErrorJSON(KanbanError.nothingToUndo, at: [.key("undoChange"), .index(0)])
        let data = try JSONEncoder().encode(original)
        #expect(try JSONDecoder().decode(CodedErrorJSON.self, from: data) == original)
    }

    /// Encodes a value, for example a response error, and reads the JSON back as an object.
    ///
    /// - Parameter value: The value to encode.
    /// - Returns: The JSON object.
    /// - Throws: An error when the encode fails or the JSON is not an object.
    static func jsonObject(of value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
