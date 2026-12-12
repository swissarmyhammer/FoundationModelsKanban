---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jyq1jb3zz22enj7rmdc5m3
  text: |-
    Implementation on main, 2026-12-11.

    - `CallCancellation` (new): a task local of one run, with `checkPoint()` and the count of mutation fields. Points: start of each mutation field, of root query fields, of each page and single-item field, and each item of the caller's lists. `SerialGate.runUnlessCancelled` lets a cancelled call leave the queue. New code `CANCELLED` with `extensions.mutationFieldsRan`.
    - Found: the commit sorted the file list of the transaction once for EACH event. For 800 `addTask` that was most of 62 s (debug). It now sorts once for each transaction; the log lines are the same.
    - Still O(n squared): each log line holds the file list of the whole transaction (Q23), and each line is fsynced. That is the 1.5 s commit of 800 tasks in release.
    - Did not work: a point in the `ID` scalar decode (see Items for Extras, 3).
    - Under load a cancel from a task of the cooperative pool can itself start late: a 1 s `Task.sleep` timer woke at 3.6 s while 100 query fields held the pool. The measurements send the cancel from a Dispatch queue.
    - Tests: `CancelledDocumentTests` (8 tests). The cancel is the number of a cancellation point, so no test reads a clock.

    ### implement — changed
    - evidence: red (sources without the change): `✘ Test run with 8 tests in 1 suite failed after 62.621 seconds with 13 issues.` full: `━ Test run with 2208 tests in 200 suites passed after 64.133 seconds with 4 known issues.` (the 4 known issues are the intended `withKnownIssue` tests of TestGate and FolderEventWait). The commit id follows.
    - next: the user decides all-or-nothing; then the app line. Card stays in doing.
  timestamp: 2026-12-11T16:24:23.883748+00:00
- actor: claude-code
  id: 01m9jyq700t5gm2y5nevwdbs36
  text: 'Commit of the main part: 79a08c17 (local, not pushed). It also holds the board records that were not committed in this checkout.'
  timestamp: 2026-12-11T16:24:29.440304+00:00
- actor: claude-code
  id: 01m9jyxx8gk23mnptach4vc1jv
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — `main` part: cancellation points, `CANCELLED` errors with mutationFieldsRan, one sort per transaction
    - test: green — "Test run with 2208 tests in 200 suites passed after 64.133 seconds with 4 known issues."
    - commit: 79a08c17, 4f6d4d3c (local)
    - review: findings — KanbanGraph.swift:439,511 (can throw BoardKeyError.cancelled) and :1488 (change round runs cancelled), divergence.md:1765,1770 + README.md:175 (not true after a retry), TaskOperationMutations.swift:532, TaskMutations.swift:130, Schema.swift:1042,1099 (no cancellation point), CancelledDocumentTests.swift:117,171 (do not prove their titles)
  timestamp: 2026-12-11T16:28:08.848229+00:00
- actor: claude-code
  id: 01m9jzx8xh0en0bp9r5zxtg7hr
  text: |-
    Fix of the 7 review findings of 10:27, 2026-12-11.

    - Both doors and `cancellableField` now use `CallCancellation.isCancel` (`CancellationError` and `BoardKeyError.cancelled`). `loadRelatedBoard` stops a cancelled call with `CancellationError`.
    - `KanbanHost.publish` runs the round in a task of its own, for each view and each caller.
    - Points added in each loop over an input list: `untag`, `TagChange.check`, `emptyTrash` ids, the board refs of `checkLinks`, `repairLinks`, `undoChange`/`redoChange`, the `sources` of `collectBoards`. `nextTask` and `viewer` are wrapped.
    - `Task.column`, `Comment.task`, `Comment.author` and the plain lists of a node have no point; divergence.md §58 says so now.
    - Changed expectation of an old test, `cancelledScanStoresNoIndex`: it expected the call to throw `BoardKeyError`; it now expects `CANCELLED` (finding 1 changes that behaviour).
    - Did not work: a gate test that counts all waiters. A watcher batch waits at the same gate, so the count is now only the waits that a cancel can end.
    - A scan with only known keys reads no git, so it does not see a cancel. The change round test must add a new repo at the cancel.
  timestamp: 2026-12-11T16:45:16.593940+00:00
- actor: claude-code
  id: 01m9jzxfbr14ahe2ew3g2zthnm
  text: |-
    ### implement — changed
    - evidence: commit 4f033856 (local, not pushed). Red: "✘ Test run with 22 tests in 5 suites failed after 0.367 seconds with 15 issues." First full run (one old test expected the throw): "✘ Test run with 2217 tests in 201 suites failed after 70.261 seconds with 6 issues (including 4 known issues)." Full, after the change of that test: "━ Test run with 2217 tests in 201 suites passed after 58.836 seconds with 4 known issues." After that run, one unused `import GraphQL` left `CancelledRunTests.swift`; that suite then: "✔ Test run with 7 tests in 1 suite passed after 0.297 seconds."
    - next: review of 4f033856. The user decides all-or-nothing; then the app line. Card stays in doing.
  timestamp: 2026-12-11T16:45:23.192809+00:00
- actor: claude-code
  id: 01m9k06qqm1nb1xhxp0wbjgddy
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the 7 findings of 10:27
    - test: green — "Test run with 2217 tests in 201 suites passed after 58.836 seconds with 4 known issues."
    - commit: 4f033856, eba47794 (local)
    - review: findings — loops with no cancellation point: CollectBoardsField.swift:208, CheckLinksField.swift:114, RepairLinksField.swift:83, Commit.swift:430 (emptyTrash purge). Second time that this cause is found.
  timestamp: 2026-12-11T16:50:26.676445+00:00
- actor: claude-code
  id: 01m9k2997pdjn9421fknarc5de
  text: |-
    Fix of the review findings of 10:47 and complete loop audit, 2026-12-11. Code commit 0f45fe59 (local, not pushed).

    ## What changed
    - `emptyTrash` purge: a point for each ref of `purge` before it makes the record, and for each task of `purgeRefs`. The record of all refs is one patch, and no point follows it, so a cancel purges nothing or the purge is complete.
    - Per-board loops: the read of each source of `collectBoards` (and each log file of a source), each other board and each shared node of its report, each board of `checkLinks` and `repairLinks` (and each task and link of a link check), the write of each board of `repairLinks`, the boards of `Query.boards`, `reachableTargets`, `loadedTargets`, and the boards that `undoChange`/`redoChange` search, name, and write. `KanbanHost.pathCopy` checks the cancel for each known folder.
    - Loops over the board or its history (quadratic work for each item): tasks of the page, of `TaskSelection` (`nextTask`, `tasks(filteredBy:)`, the check of a column) and of `searchTasks`; transactions, changes, and node updates of `history` (also the second pass for the unknown keys); comments and steps of `timeline`; nodes, bodies, and transactions of the undo log; the tasks and rewrites of `repairLinks`; the nodes that `collectBoards` merges.
    - Loops over lists of the call that had none: the new tags of a body, the removed dependencies and edges of a change of a task, the warnings of the dependencies, the tags that `copyTask` copies, the columns that `moveColumn` renumbers, the markers that `untag` removes.
    - `collectBoards` makes its report before it writes (a point after the patches of a field would answer CANCELLED for changes that the commit writes).
    - Rule recorded in divergence.md §58 and in the doc comment of `CallCancellation`: a loop has a point when the call or the board sets its length and one item is a list item of the call, a board, or work that reads a file, the whole board, or a body. No point after the patches of a field, none in the commit.
    - Tests: new `CancelledLoopTests` (5 tests: the purge, with ids and with the whole Trash; 13 board and list loops; 3 lists of boards; the boards of the listing; the known folders). Each loop test counts the points with one item and with one more item. Changed: `rerunForARelatedBoardAfterTheCancelCommitsNothing` cancels at point 5 (the warning of the dependency is point 4 now); `TaskTimelineTests` adds `try`.

    ## Checked on the way
    - A first try for the delta of `history` was 2 per item; the real number is 4 (transaction, change, and the 2 node updates of the change of an added task); the test states 4 (7 for the filtered page).
    - Not done on purpose, with the reason in the table: the commit, the change round, the load of the logs, the fold of events, and the derivation of the read view (also used in the commit, or shared by all views); the walk of the commits of a repo for its key (cancel is checked before it, not inside it); the search and the page inside FoundationModelsExtras.
    - Not measured: the time of the dependency walk (class DW) on a board with very long dependency chains.

    ### Evidence
    - red 1 (tests only, no change of the sources): `✘ Test run with 4 tests in 1 suite failed after 0.752 seconds with 18 issues.` (purge not cut: `.named`, `.whole`; 10 of 12 loops; 3 of 3 board lists; the listing).
    - later red steps: one expectation each for the loops of `history`, `undoChange`, the unknown keys, and the known folders, for example `✘ Test run with 5 tests in 1 suite failed after 1.216 seconds with 1 issue.`
    - green after the change: `✔ Test run with 5 tests in 1 suite passed after 0.605 seconds.`
    - full: `━ Test run with 2222 tests in 202 suites passed after 73.471 seconds with 4 known issues.` (the 4 known issues are the intended `withKnownIssue` tests). Documentation tests after the last text change: `✔ Test run with 19 tests in 2 suites passed after 0.423 seconds.`

    ## Audit table
    ### Loop audit of Sources/FoundationModelsKanban (line numbers of the code commit 0f45fe59)

    Method: a script took each line with `for`, `while`, `repeat`, `map`, `compactMap`, `flatMap`, `reduce`, `forEach`, `filter`, `contains`, `first`, `last`, `min`, `max`, `sorted`, `split`, `joined`, `Dictionary(`, `firstByKey`, `concurrentMap` and the like, in each file but SchemaDescription* (texts only). 1294 lines. Each line is in one row below. The classes are by function and file; a line that is no loop can stand in the class of its function.

    - **P** HAS A POINT.
    - **PF** HAS A POINT, in the function that runs for each item.
    - **NL** not a loop (Optional map, or one stored value).
    - **K** constant bound (default columns, enum cases, fixed field lists, 5 commit runs).
    - **T** one text (a body, title, key, ref or file name): bounded by the length of that text.
    - **N** bounded by the fields, edges or events of ONE node; in memory, constant work for each.
    - **C1** in memory, constant work for each item, no I/O, over a list that a loop with a point read or made (or a page).
    - **B** one pass over ONE board (or its history) in memory, no I/O, constant work for each item; the caller has a point per field or item.
    - **D** derivation of the read view (columns, readiness, dependency walks, change building): non-throwing, in memory, also used by the commit and the change round.
    - **BT** bounded by the boards of the run; in memory, constant work or one pass for each board, no I/O.
    - **W** after the field wrote its patches: a point would answer CANCELLED for changes that the commit writes.
    - **X** commit or after it (past the point of no return): no point allowed.
    - **L** load, scan, fold, or write of the node logs (Events/*, Loader, the scan, the live graph): shared by all views of the host, and the commit uses the same code, so no point; a git read and a scan stop by themselves, and the next field start sees the cancel before any write.
    - **G** the walk of the commits of ONE repo to find its root commit: a read of git. The cancel is checked before the read (BoardKey rule), not inside it; the size is the history of a repo, not a list of the call or the board; the key is kept after the first read.
    - **H** host, watcher, gate, or close machinery; no list of the call (a gate wait already ends on cancel).
    - **R** change round or subscription relay: runs after execute/subscribe returned, not before a commit.
    - **E** text of an error or a warning.
    - **Q** bounded by the live columns of one board (MoveColumn: O(columns squared)) or by the transactions of one board with id comparisons only (redo: O(transactions squared)); in memory, no I/O; the field has a point.
    - **DW** dependency walk of one board: one walk for each dependency, so long chains cost more than one pass (time NOT measured); non-throwing, in a cache that the commit and the change round also use; the next point sees the cancel.
    - **O** outside execute/subscribe: the app board read, or the tool answer after execute.

    | file | class | lines (function) |
    |---|---|---|
    | Body/BodyLines.swift | T | 34 (content); 45 (editedLine); 59,63,65 (body) |
    | Body/ColumnTrigger.swift | T | 98,99 (init); 111 (parse); 146 (movesToNext); 197 (yamlValue); 231 (warning); 288,297 (yamlDoubleQuoted) |
    | Body/DiffApply.swift | T | 62 (applier); 121,122 (nearestMatch); 242,243 (lines); 252,258 (isPresent) |
    | Body/FrontmatterLines.swift | T | 30 (text); 35 (isBlank); 48 (set); 64 (removingLines); 91,95,99 (line) |
    | Body/MarkdownCode.swift | T | 33 (markerBearingLines); 48 (editingMarkerBearingLines); 64,65 (markerBearingFlags); 126 (inlineCodeEnd); 140 (delimiterRunEnd); 166 (init); 178 (canOpen); 186 (closes) |
    | Body/UnifiedDiff.swift | T | 30,84,181 (text); 40,191,192,193 (reversed); 74,75 (lines); 155 (oldLines); 160 (newLines); 224,225,226,318,319,394,396,518 (init); 254,255,256 (hunk); 341,344 (nextKind); 424,425 (parseHunk) |
    | CollectionHelpers.swift | C1 | 13 (firstByKey) |
    | CrossRepo/BareBoard.swift | L | 34 (nearestBoardFolder) |
    | CrossRepo/BoardCollect.swift | P | 91,93 (read); 197 (conflicts); 256,258 (addCollected) |
    | CrossRepo/BoardCollect.swift | K | 263 (addCollected) |
    | CrossRepo/BoardCollect.swift | N | 68,69,70 (record); 97,98,99,106,107,110 (read); 210,211,212,215,216,217,221,223 (conflicts); 285,287,290,291,292,293 (keepBoardNames) |
    | CrossRepo/BoardCollect.swift | B | 180,181,182,183,184 (sharedNodes); 189 (slugMerges) |
    | CrossRepo/BoardLocator.swift | L | 37 (places); 64,65,69,71,72,74,75,77 (scan); 125 (board); 164,165,166 (repos); 201,207,209,210,212 (keys); 335,350,351,352,426 (resolution); 373,376 (directory); 410 (copy); 480 (listed) |
    | CrossRepo/BoardPlaceWarnings.swift | L | 33 (nearest); 77,78,80,81 (shared); 88 (warningMessage) |
    | CrossRepo/FolderBoard.swift | L | 34 (resolution) |
    | CrossRepo/LinkCheck.swift | P | 157 (storedLinks) |
    | CrossRepo/LinkCheck.swift | N | 176,177,178,180,181 (storedLinks); 206 (targets); 220 (replacing) |
    | CrossRepo/LinkRepair.swift | N | 31 (init) |
    | CrossRepo/PathRefRecord.swift | L | 56 (isExpired) |
    | CrossRepo/RelatedBoards.swift | BT | 162,163 (node); 244 (with); 281,282,285 (centered); 331 (loadedSessions); 387,388,389,390,393 (unreadableBoards); 400,401,405 (oldBoardNames); 445 (board); 454 (isDone); 515 (loadedCrossBoardRequests); 524,527,531 (satisfies); 554 (crossBoardRequests); 598 (install); 618,619,620 (remoteBoardKeys) |
    | CrossRepo/RunningScan.swift | L | 71 (finish) |
    | CrossRepo/ScanCache.swift | L | 88 (apply) |
    | CrossRepo/ScanChange.swift | L | 56 (init); 73,158 (change); 89 (changes); 187 (isExpired); 222,223,268 (forgetting); 243,248 (readingBoardLog); 297,298 (keeping) |
    | CrossRepo/ScanMarks.swift | L | 24,25,28,29,30 (init); 49 (isChanged); 65,66,166 (changes) |
    | CrossRepo/StoredRefNames.swift | N | 14 (storedEdges) |
    | Derived/BrokenMergeDisplay.swift | D | 20 (comments); 31,37 (allComments); 62 (actor) |
    | Derived/ChecklistItem.swift | T | 60,76,78 (items); 103 (editedLine) |
    | Derived/ChecklistItemAddition.swift | T | 44,49 (read); 69,72,165 (init); 219 (place); 270 (inserting); 284 (appending) |
    | Derived/ChecklistItemDeletion.swift | T | 21,23,25 (body) |
    | Derived/ChecklistItemMatch.swift | T | 36,39,40,42,45,49 (item); 91 (items); 109 (comparisonKey) |
    | Derived/ColumnOrder.swift | D | 23,29,32 (init) |
    | Derived/DependencyMarkers.swift | T | 37 (all); 67,69 (markers); 84 (markerRanges); 112,113,115,116 (urlEnd); 193,194 (editedLine); 216 (dependencies) |
    | Derived/DependencyWalk.swift | D | 49,52,54 (cycle); 70 (path); 88,91 (dependencies) |
    | Derived/Progress.swift | D | 40 (init) |
    | Derived/Readiness.swift | D | 115 (listedDependencies); 151 (unresolvedDependencies); 172 (unresolvedRef); 423,424,425,447,448 (liveDependencies); 465 (column); 477 (isDone); 487,488,492,495,498 (boardOrder); 509,512,513 (priorityTiers) |
    | Derived/Readiness.swift | DW | 136,248,251 (blockers); 275,276 (hasDependencyPath); 298 (nextSteps); 342 (step) |
    | Derived/ReadinessCache.swift | D | 42 (readiness); 133,137,138,139,261,385,386 (init); 172,177,184,185,187,188,190,197,198,199 (updated); 238,240 (changedPositions); 279 (knows); 302,306,312 (change); 321 (position); 333,334,335,336 (indexedGraphs); 349 (missingKeysStillMissing); 358,359,360 (loadedBoards); 406 (updating); 424,425 (closure); 446,449,450,453,455 (replaceTargets); 467 (taskRefs); 487,490 (dependencyURIs); 502 (uri) |
    | Derived/Summary.swift | D | 39,42,43,44 (summary); 63 (readyCount); 71 (liveTasks) |
    | Derived/Timeline.swift | D | 15 (started) |
    | Derived/TrashPurge.swift | P | 19 (purgeRefs) |
    | Derived/TrashPurge.swift | B | 21,22,26,28 (purgeRefs); 36,37 (trashedRefs) |
    | Derived/VirtualTags.swift | D | 47 (init); 94 (virtualTags) |
    | EditDistance.swift | T | 17,19 (editDistance) |
    | Events/BoardLock.swift | L | 37 (lock); 49,52 (lockOrder); 87 (callFlock) |
    | Events/Event.swift | L | 170 (sortedFiles) |
    | Events/EventLog.swift | L | 109,125 (append); 176 (checkEncoding); 197 (prepareDirectory); 311,312,313,317,320 (events); 347 (isDropped); 387 (signature); 398,401,402,403,404 (nodeFileSignatures); 418,419 (nodeRefs); 464 (nodeType) |
    | Events/IncompatibleBoard.swift | L | 48,51,54,55 (hasRustOnlyPath); 78 (isRustEntityFile) |
    | Events/Loader.swift | L | 143 (join); 180,182,185,188 (readStages); 217 (checkTransactions); 246,247,248,251 (logs); 270,276 (recordReturnedFiles); 294,299,301,302 (listFiles); 313,318,320 (readFiles); 330,331 (joinOrder); 358,363 (runWorker); 409,410 (init); 432 (checked); 474 (removeAll); 511 (merged) |
    | Events/LogVersionMerge.swift | L | 66 (key); 80,89,90 (merged); 103,104 (wholeLines); 119 (merge); 222 (markResolved); 259,297,298 (resolveConflicts); 316,322 (resolve); 342 (holdsBoardDirectory); 357,361 (checkedFiles); 378,379,380 (allFiles) |
    | Events/NodeLogs.swift | L | 37 (init); 60 (merging); 69 (merge) |
    | Events/PatchInput.swift | L | 57,58,64 (withSortedKeys); 182 (init); 252,255 (map); 270,271 (object); 279 (refList); 399 (readUnset); 435,436,438 (readProperties); 458 (readMembers) |
    | Events/PurgeRecord.swift | L | 23 (init); 60,64 (value); 79,80,88,89 (nodes); 101 (returnedFiles); 117 (entry); 150,153 (returnedPurgedFiles) |
    | Events/Replay.swift | L | 36,37,49,86,289 (init); 58,59 (uniqueEvents); 140 (steps); 177,179,183 (apply); 303,599,600,603,606,607 (update); 468,469 (changes); 499,500,501 (valueChanges); 517,520,521 (memberChanges); 664 (removeEdge); 672 (removeEdges); 681 (removeBoardNames); 699,706 (removeBoardIDs); 750 (compactMap); 780 (textList); 799 (ordinal) |
    | Events/TransactionCheck.swift | L | 27 (init); 46,47,48 (missingFiles); 63,64 (holdDetail); 99,100 (excluding); 110,111,115,116 (refolded) |
    | GraphQL/AddChecklistItemMutation.swift | E | 54 (sameTextWarnings) |
    | GraphQL/CheckLinksField.swift | P | 109,113,114 (linkChecks); 149 (checkedLinks) |
    | GraphQL/CheckLinksField.swift | C1 | 41,45 (checkLinks); 89 (counted); 121 (linkChecks); 130 (boardReferences); 151 (checkedLinks); 170 (check) |
    | GraphQL/ChecklistItemMutation.swift | T | 75,76 (body); 86,87,88 (oneLine) |
    | GraphQL/CollectBoardsField.swift | P | 169,170 (collectBoards); 201 (collectedSources); 275,276 (otherTargets); 362 (init) |
    | GraphQL/CollectBoardsField.swift | PF | 211 (collectedSources) |
    | GraphQL/CollectBoardsField.swift | NL | 230 (sourceBoard) |
    | GraphQL/CollectBoardsField.swift | C1 | 157,162,164,180,181 (collectBoards); 209,210 (collectedSources); 278 (otherTargets); 297,298 (sourceLinks); 327 (write); 364,370,371,374 (init) |
    | GraphQL/CollectBoardsField.swift | B | 396,397 (eventsByNode) |
    | GraphQL/CollectBoardsField.swift | W | 330,338 (write) |
    | GraphQL/ColumnActorMutations.swift | NL | 73,74 (columnBody); 269,270 (updateColumn); 345,346 (addActor); 373,374,375 (updateActor); 473 (object); 521 (changeNode); 665,666 (nextColumnOrder); 749 (init) |
    | GraphQL/ColumnActorMutations.swift | K | 621,622 (ensureActor) |
    | GraphQL/DependencyWarnings.swift | P | 32,34 (warnings) |
    | GraphQL/DependencyWarnings.swift | C1 | 52 (warning) |
    | GraphQL/EmptyTrashMutation.swift | P | 125,133 (trashedTaskRefs) |
    | GraphQL/EmptyTrashMutation.swift | NL | 106 (emptyTrash); 154 (namesUnpurgeableNode) |
    | GraphQL/EmptyTrashMutation.swift | W | 80 (emptyTrash) |
    | GraphQL/EmptyTrashMutation.swift | E | 130,138 (trashedTaskRefs) |
    | GraphQL/Errors.swift | E | 271,286,298,303,305,382 (message); 425 (checklistItemNotFoundMessage) |
    | GraphQL/MoveColumnMutation.swift | P | 182,183 (move) |
    | GraphQL/MoveColumnMutation.swift | B | 172,173,174,179 (move); 219 (init); 308 (liveColumns) |
    | GraphQL/MoveColumnMutation.swift | Q | 265,266,267,268,269,272 (keptIndices); 288,289 (order) |
    | GraphQL/MutationResolvers.swift | NL | 285,344,345 (changeBoard); 612 (node) |
    | GraphQL/MutationResolvers.swift | K | 410 (addDefaultColumns) |
    | GraphQL/MutationResolvers.swift | N | 459 (addActor); 488,489,490,495,498 (recordBoardNames); 513 (newBoardIDs); 538,539,567,568,571 (init) |
    | GraphQL/PriorityInput.swift | NL | 213 (ordinal) |
    | GraphQL/QueryResolvers.swift | NL | 107 (trashID); 112 (version); 150,670 (object); 266,267 (node); 293 (referenceText); 320 (boardNode); 444 (searchTasks); 658 (liveObject); 747 (authorSlot) |
    | GraphQL/QueryResolvers.swift | N | 621 (assignees); 634 (dependsOn); 639 (blockedBy); 647 (unresolvedDependsOn); 683 (virtualTags) |
    | GraphQL/QueryResolvers.swift | B | 161 (liveObjects); 186 (allTasks); 192 (liveTasks) |
    | GraphQL/RejectTaskMutation.swift | NL | 113 (reject); 146 (columnRef) |
    | GraphQL/RepairLinksField.swift | P | 83 (repairLinks); 105 (repairTargets); 127 (write); 155,185 (rewrite) |
    | GraphQL/RepairLinksField.swift | C1 | 85,86 (repairLinks); 113 (repairTargets); 177,178,179,180,192,193 (rewrite) |
    | GraphQL/RepairLinksField.swift | W | 95 (repairLinks) |
    | GraphQL/Schema.swift | P | 176 (nodes); 231 (listedViews); 391,427 (loadedTargets); 455,456 (reachableTargets); 554 (runField); 813 (boards) |
    | GraphQL/Schema.swift | NL | 138 (view); 161 (resolution); 312 (loadedTarget); 342 (linkedBoard); 789 (board); 810 (boards); 1477 (init) |
    | GraphQL/Schema.swift | C1 | 180,871 (nodes); 433,440 (loadedTargets) |
    | GraphQL/Schema.swift | W | 406,407,409 (addToCommit) |
    | GraphQL/TagMutations.swift | NL | 114 (addTag); 162,315,316,317 (updateTag) |
    | GraphQL/TagMutations.swift | N | 281,288 (renameTag) |
    | GraphQL/TagMutations.swift | B | 342,345 (checkNoRenameCycle); 358,362 (renameCycle) |
    | GraphQL/TaskMutations.swift | P | 139,145 (check); 369 (actorRefs); 404 (dependencyRefs); 578 (write); 619,620,621 (removedEdges); 648,649 (removedDependencies); 696 (tagRefs); 721,722 (addMarkerTags) |
    | GraphQL/TaskMutations.swift | NL | 222,225,228,243 (addTask); 287 (updateTask); 428,432 (tag); 519 (place); 575,587 (write); 820 (nextOrdinal); 830 (storedRef) |
    | GraphQL/TaskMutations.swift | K | 486,487,488,490 (edges); 623,627 (removedEdges) |
    | GraphQL/TaskMutations.swift | C1 | 651,653 (removedDependencies) |
    | GraphQL/TaskMutations.swift | B | 805,806,807,808 (tasks) |
    | GraphQL/TaskOperationMutations.swift | P | 540,557,558 (untag); 937 (changeTombstones); 1001 (taskRefs); 1052 (move) |
    | GraphQL/TaskOperationMutations.swift | NL | 652 (ordinal) |
    | GraphQL/TaskOperationMutations.swift | K | 200,201,202,204,206 (init) |
    | GraphQL/TaskOperationMutations.swift | N | 549 (untag); 680 (titleCaseName) |
    | GraphQL/TaskOperationMutations.swift | C1 | 1007,1018 (taskRefs) |
    | GraphQL/TaskOperationMutations.swift | W | 980 (changeTasks) |
    | GraphQL/TaskPage.swift | P | 48 (init) |
    | GraphQL/TaskPage.swift | C1 | 52,69,140 (init); 156,157,158 (sorted); 172 (orderText); 183 (trashText); 313 (sortedPage) |
    | GraphQL/TaskSelection.swift | P | 38 (tasks) |
    | GraphQL/TaskSelection.swift | NL | 23 (init) |
    | GraphQL/TaskTransferMutations.swift | P | 377 (addCopy) |
    | GraphQL/TaskTransferMutations.swift | N | 191,192,193,199 (init); 379,383,385 (addCopy); 447,449 (copiedValues) |
    | GraphQL/TaskTransferMutations.swift | C1 | 311 (transfer) |
    | GraphQL/UndoMutations.swift | P | 176 (newestTarget); 216 (targets); 241,242,243 (boards); 268,273 (laterReferences); 328,329,330 (copies); 413,414,415 (reverse); 436 (checkCycles) |
    | GraphQL/UndoMutations.swift | C1 | 159 (searchedBoards); 178,180 (newestTarget); 250 (boards); 276 (laterReferences); 293,294 (tombstonedURIs); 319,332 (copies) |
    | GraphQL/UndoMutations.swift | W | 142,146,409 (reverse); 354,355,360 (change); 370 (adding) |
    | Identity/BoardKey.swift | T | 68 (init); 100,103,116 (normalizedText); 142,143 (host); 157,158 (pathSegments); 265 (topLevel); 279 (originKey) |
    | Identity/BoardNames.swift | N | 34,35 (init); 55 (all); 77 (kind) |
    | Identity/BoardRepo.swift | G | 140 (lowestRootCommit) |
    | Identity/LocalRef.swift | T | 99,107,167 (init) |
    | Identity/NodeURI.swift | T | 66,69 (init); 82 (refSegmentCount) |
    | Identity/RefResolver.swift | B | 150 (anyLocalRef); 477,481 (titleSlugRef); 520,522,523,524,526 (ulidRef); 544 (ref); 573 (refs); 627 (firstMatch); 656 (isTombstone); 673 (sharedRefWarning); 691,692,693 (ambiguousMatches); 706 (title); 726,727 (taskSlots) |
    | Identity/ShortID.swift | T | 119 (resolve); 130,132,134 (canonicalMatches); 170,171 (collisions); 189 (makeULID) |
    | Model/CommentNode.swift | N | 32,33 (updateEdges) |
    | Model/Graph.swift | D | 72 (isLive); 114 (remove); 131,134,135,136,137 (changedRefs); 209 (replaceEdges) |
    | Model/Ordinal.swift | T | 46 (value); 136,140,153,168,188,213,219 (bytes) |
    | Model/TagNode.swift | N | 47 (updateEdges) |
    | Model/TaskNode.swift | N | 60,61,62,63,64 (updateEdges) |
    | Observe/BoardFolderChanges.swift | H | 140,141 (start); 250,260,358,363,368,369,381,388,525 (changes); 280 (resolveConflicts); 327 (changedFiles); 405,406,409 (changedPaths); 437,441,560,561 (kinds); 454 (namedRefs); 548,549 (allTaskRefs); 582 (changedTaskID) |
    | Observe/BoardWatcher.swift | H | 88,103 (watchers) |
    | Observe/Change.swift | N | 181 (node); 301 (ids); 434 (enumType) |
    | Observe/ChangeBuilder.swift | D | 66,96,99,102 (changes); 114,115 (lastPatchers); 123 (derivedUpdates); 141,149,152 (change); 184 (update); 228 (purged); 243 (grouping); 255,484,486 (trackedFields); 263 (idValue); 272,276,277,279,281 (tasks); 297 (isActor); 328 (ids); 354,355 (init); 513 (edgeIDs) |
    | Observe/ChangeFeed.swift | R | 179,185 (append); 199,211 (restart); 268,271 (moveSubscribers); 297,312 (finish); 332,336 (hold); 473 (subscribers); 482 (remove); 731 (relay) |
    | Observe/ChangeFilter.swift | P | 50,53,60 (applied); 90,92,98 (unknownKeys) |
    | Observe/ChangeFilter.swift | R | 30 (init); 122 (updates) |
    | Observe/ChangeRound.swift | R | 83,87 (init); 106 (changes); 134,137,141 (changesOfOtherBoards) |
    | Observe/ChangeSubscription.swift | R | 30 (changes) |
    | Observe/LiveGraph.swift | L | 116 (merged); 144,148,149,158,160 (apply); 201,202,207,208 (adopt); 223,234,243 (changedRefs); 261,265,267,268 (reload); 279,280 (fileSignatures); 287 (raiseLargestEventID); 314 (install) |
    | Observe/SessionFeeds.swift | H | 70 (removeAll); 100 (finish) |
    | Search/BoardQuery.swift | T | 42 (filter); 65 (all) |
    | Search/NodeSearchItem.swift | N | 82,94,95,97,106,120,122 (init); 167,168,169,170,173,175,177,178 (values); 189,190,191,192,193,194,195,198,206,209,257,258 (references); 223,224,225,226,230,233,234,237 (nounValues); 302 (relatedNode); 365 (ids); 375 (unique) |
    | Search/TaskSearch.swift | P | 87 (page) |
    | Search/TaskSearch.swift | C1 | 92,105,113 (page); 141 (sharedPage) |
    | Search/TaskSearch.swift | L | 43 (update) |
    | Snapshot/BoardSnapshot.swift | O | 165,166,168,236,237,238,239,240,280 (init); 177 (recordedKey); 258 (taskID) |
    | Snapshot/BoardStamp.swift | O | 69,70,71,72 (init); 91,92,93 (entries); 110,111 (nodeItems) |
    | Tags/AutoColor.swift | T | 44 (fnv1aHash) |
    | Tags/TagID.swift | T | 62 (tagSlot) |
    | Tags/TagMarkers.swift | D | 36,37 (keys); 74,77 (markers); 108 (editedLine); 129 (keptText); 157,163,164,165,166,168 (tagSlots); 177 (boardTagSlots); 193 (renameTarget); 215 (tagRef) |
    | Tags/TagSlug.swift | T | 67 (normalizedText); 161,162 (cleanedName) |
    | Tool/AgentPlan.swift | X | 17,68 (init); 96 (postAgentPlans); 107,108 (patchesTasks) |
    | Tool/BoardEngine.swift | H | 754 (receive); 1109 (started); 1210 (init) |
    | Tool/BoardGates.swift | BT | 21,22 (init); 30 (holds) |
    | Tool/Commit.swift | P | 373 (merge); 435 (purge) |
    | Tool/Commit.swift | NL | 811 (makeWorkingCopy) |
    | Tool/Commit.swift | K | 43 (init); 121 (successor); 547 (changeKey); 691,703 (run); 1256 (withBoard) |
    | Tool/Commit.swift | C1 | 261,295 (runField); 342 (writes); 347 (wroteInRunTransaction); 360,361 (writtenTransaction) |
    | Tool/Commit.swift | B | 319 (hasEvents); 377,383 (merge); 463 (events); 1235,1236 (shortIDs) |
    | Tool/Commit.swift | BT | 735,746 (runReading); 776,777 (readOnlyWork) |
    | Tool/Commit.swift | W | 439,450 (purge) |
    | Tool/Commit.swift | X | 846,847,850,852,854,855,861,868,869 (commit); 886,887 (applyRemoval); 919,920,923,927,935,1091,1092,1097,1099,1100,1101,1102,1103,1104,1107 (append); 949 (abort); 1021 (collectedLocks); 1033 (applyChangedFiles); 1039 (keptNodes); 1057 (envelope); 1124 (removePurgedLogs); 1202 (boardsRead); 1216 (recording) |
    | Tool/Commit.swift | L | 591,596 (apply) |
    | Tool/HostTasks.swift | H | 68 (isInsideWork); 86 (runAsWork); 216 (waitUntilEmpty); 259 (remove); 269 (sorted) |
    | Tool/KanbanFieldOperations.swift | H | 134 (operations); 157 (descriptors) |
    | Tool/KanbanGraph.swift | BT | 1063,1064 (holdingGates); 1282 (checkUnreadableBoards); 1301 (addPlaceWarnings); 1325 (addWarnings); 1339,1347,1349,1351 (admit) |
    | Tool/KanbanGraph.swift | X | 1402,1403,1405,1407 (logLiveChanges); 1466,1467,1494,1499,1508,1523 (logRound); 1532 (gatesOfRelatedBoards); 1562,1563 (changesOfLoadedEngines); 1699 (storeRelatedBoards) |
    | Tool/KanbanGraph.swift | L | 1575 (loadedSessions); 1586 (relatedSessions); 1663,1664,1665,1668,1670,1672 (relatedBoards); 1759 (loadedCopies); 1816 (resolution); 1830 (loadEachCopy); 1884 (loadRelatedBoard); 2000,2009,2011,2012 (concurrentMap); 2024 (concurrentMapValues) |
    | Tool/KanbanGraph.swift | H | 663 (endCloseWaitsIfReleased); 692 (release); 723 (startRelease); 858,867 (followingMovedBoards); 900 (followMovedBoards); 1943 (all); 2178 (waitingCancellableCount); 2266 (endWait) |
    | Tool/KanbanHost.swift | PF | 1702,1703,1704,1707 (pathCopy) |
    | Tool/KanbanHost.swift | BT | 1006,1012,1016 (loadedCopies); 1021 (loadedEngines) |
    | Tool/KanbanHost.swift | X | 1984,1987,1991 (runRound); 2005 (nextView) |
    | Tool/KanbanHost.swift | L | 1062 (currentScanIndex); 1734 (copy) |
    | Tool/KanbanHost.swift | H | 593 (callDidFinish); 601,605 (waitForRunningCalls); 801 (startLoad); 839,842,843 (retireEngines); 988 (runningWatcherCount); 1164 (updatePlaces); 1176 (settlePlaces); 1191,1192,1196,1201 (queuePlaceStep); 1218 (performPlaceStep); 1229 (stopUnneededWatches); 1251,1261,1265 (startNeededWatches); 1325 (makePlaceWatches); 1345 (placeDidChange); 1356 (isWatching); 1364 (placesKey); 1397,1400 (releasePlaces); 1420 (releaseUses); 1434,1441 (takeUnusedWatches); 1458 (unusedKeys); 1665 (knownFolderDidChange); 1832 (gitInitChange); 2096 (closeOrRefuse); 2120,2123,2131,2135,2139 (stopBoardWork); 2150,2151,2152 (takeHostWatches) |
    | Tool/KanbanToolContext.swift | O | 36,42 (response); 125 (page); 164,173 (cut); 214,331,332 (init); 225 (description); 295,298 (map); 307 (values) |
    | Tool/KanbanToolOperations.swift | O | 45,50 (-) |
    | Tool/LiveAppHosts.swift | H | 50 (add); 88 (runChangeActions) |
    | Tool/SessionActor.swift | B | 53 (init); 75 (slugRefs); 84 (owns); 100,101 (resolved); 118 (ownRefs); 132 (aliases) |
    | Tool/ViewReleaseSignal.swift | H | 30 (end) |
    | Undo/History.swift | P | 51 (changes); 136 (history) |
    | Undo/History.swift | C1 | 53 (changes) |
    | Undo/History.swift | D | 102 (apply) |
    | Undo/Inverse.swift | N | 32 (keeps); 51 (reversedDiff); 228,229 (setMembers); 240 (makesEdge) |
    | Undo/TaskTimeline.swift | P | 241,246 (timelineEntries) |
    | Undo/TaskTimeline.swift | N | 207 (column); 279,281,282 (changes); 295,300 (commentChanges) |
    | Undo/TaskTimeline.swift | C1 | 251,253,254 (timelineEntries) |
    | Undo/UndoLog.swift | P | 205 (inverses); 249,255 (conflicts); 283,284 (references); 325,326 (addsMarker) |
    | Undo/UndoLog.swift | B | 24,25,26 (groupedByTransaction); 48 (undoes); 60 (isFinal); 77 (init); 106,107,108,109 (target); 154 (currentUndo); 201,202,215 (inverses); 225 (events); 258,260,263 (conflicts); 290,295 (references); 308 (isLaterChange); 322,323 (addsMarker); 346 (markerURIs) |
    | Undo/UndoLog.swift | Q | 174 (isCandidate); 183 (index) |
    | Undo/UndoneState.swift | B | 30 (init); 43,44 (targets); 54 (isUndone) |
  timestamp: 2026-12-11T17:26:47.286677+00:00
- actor: claude-code
  id: 01m9k29gkrt5yfk272xmp1a6k9
  text: |-
    ### implement — changed
    - evidence: commit 0f45fe59 (local, not pushed). Red (tests only): `✘ Test run with 4 tests in 1 suite failed after 0.752 seconds with 18 issues.` (correction of the comment above: all 12 of the 12 board and list loops failed, with the 2 purge cases, the 3 lists of boards, and the listing). Full: `━ Test run with 2222 tests in 202 suites passed after 73.471 seconds with 4 known issues.` Findings checked off: both open items of "Review Findings (2026-12-11 10:47)". The audit table is in the comment above.
    - next: review of 0f45fe59. Open items of the card are unchanged: the tests of the seven slow cases (app line), the app line, and the user's answer on all-or-nothing. Card stays in doing.
  timestamp: 2026-12-11T17:26:54.840818+00:00
- actor: claude-code
  id: 01m9k2ga234f5tmmaqv3p38t1n
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — complete loop audit, points in every loop of the call, purge and collectBoards ordering
    - test: green — "Test run with 2222 tests in 202 suites passed after 73.471 seconds with 4 known issues."
    - commit: 0f45fe59, 6d3f9f68 (local)
    - review: findings — UndoLog.swift:174,183 and MoveColumnMutation.swift:265 (quadratic loops, reason false); Readiness.swift:248,275,298,342 (walks not measured); CancelledLoopTests.swift:12,168 (write phase and 7 loops untested, no "purge all" test); false comments (CallCancellation.swift:11, CollectBoardsField.swift:205, KanbanHost.swift:1707). Different lines each time; same family as iterations 1 and 2.
  timestamp: 2026-12-11T17:30:37.507672+00:00
- actor: claude-code
  id: 01m9k5dbeg0dta2eehwt15j124
  text: |-
    Fix of the 4 open items of "Review Findings (2026-12-11 11:29)" and second pass, 2026-12-11. Code commit 6c987d0f (local, not pushed).

    ## Item 1: quadratic loops (reason Q was false)
    - `UndoLog`: `positions` (txn to index) is built in `init`; `index(of:)` reads one entry, so the target of a call with no `txn` is linear. Row `UndoLog 174,183`: Q -> B (linear).
    - `MoveColumnMutation`: `ColumnRenumber.init` now throws; `keptIndices` (quadratic) and the new order of each column (`kept.contains/last/first`, also quadratic: found in the second pass) have a point for each column. Rows `265-272, 288-289`: Q -> P. Test: `BoardLoop.moveColumn` (2 points for each added column).
    - Other Q rows: none left. Q is removed from the table.

    ## Item 2: dependency walks (reason DW), MEASURED
    Debug build, m5u1.local, serialized, first readiness of a board (`ReadinessState(computing:)`), a chain of done tasks (each depends on the one before):
    - 1 000 tasks 0.30 s; 2 000 tasks 1.2 s; 4 000 tasks 5.3 s (3 999 walks). A change of the first task (all dependents touched): 4 000 tasks 5.0 s.
    - 2 000 tasks that each depend on the 3 tasks before: 7.9 s (5 994 walks).
    - The rest of the derivation is linear: 20 000 tasks, no dependency 0.11 s; 20 000 tasks in a chain, no done dependency (no walk) 0.16 s; 40 000 tasks 0.33 s; update after a change of the first of 40 000: 0.20 s; `Readiness.init` of 40 000 tasks 0.14 s. So `liveDependencies`, `DependencyIndex.init` and `replaceTargets`, `closure`, `boardOrder`, `priorityTiers`: linear, each state why in the table (rows D).
    - `indexedGraphs`: bounded by the loaded related boards of one key (copies of one repo); `graphs.contains` compares storage first.
    - Fix: one point for each task in the computation (`ReadinessState`, `CallCancellation.derivationIsCancelled()`). It cannot throw (the derivation runs where no error can be given, also in the commit): a cancel stops the computation; the state has the blockers of the tasks that it did walk for; the cache keeps nothing of it (`isComplete`); `Readiness.blockers(ofTaskAt:)` walks for a task with no entry. Answers are the same as a full walk (test). The point reports to `KanbanCallObserver.reachedDerivationPoint()`, not to the count of the loop points (a first try with one count shifted the numbers of 14 other tests, so the two counts are apart). Rows DW -> PW. Tests: `ReadinessCancelTests` (one point for each task, for an update, a cancel stops at its point, the cancelled readiness equals a full walk and the cache keeps nothing).

    ## Item 3: tests
    - `CancelledWriteTests` (new, 6 tests): write of `repairLinks` with `dryRun` off: real = 2 x (dry + write), write = 1 board + 1 task + 1 link (the call runs again after the write, because the new link names a board that the first run did not load; `CommitSession.runReading`); the same for `collectBoards` (write = merged nodes + 1 for the board lines + sources + tasks + links); a cancel at the last point of a write leaves the links as they were (`repairLinks`), and, with the other board and `reach`, leaves the target with no `.kanban/` and the sources and the other board as they were (`runAtomically`). Reach loops (`Schema` reachable boards, `otherTargets`): +4 points for the other board. `undoChange` and `redoChange`: the function of each point is counted in the last run (keys 1 / 2, later references 3 / 4, copies 1 / 2, loaded 2, loaded with key 1 / 2). The observer got `reachedCancellationPoint(in:)`, so a test counts the points of ONE loop.
    - `CancelledLoopTests`: `moveColumn`, `purgedHistory` (the purged id of `ChangeFilter.applied`), `columnCounts`, `taskItems`/`taskComments`, and `cancelAfterThePurgeLoopPurgesAll` (a second field after `emptyTrash`; the cancel is at the start of that field, after the last purge point: the Trash is empty, the second field gives CANCELLED with the count 1). `CancelledDocumentTests.ListCall`: `addTaskTags` (`tagRefs`), `addTaskAssignees` and `updateTaskAssignees` (`actorRefs`). The `changes` loops of `ChangeFilter` (`applied`, `unknownKeys`) were counted by `history` and `emptyHistoryPage` already; `purgedHistory` adds the purged loop. `merge` with more than one node: the `collectBoards` write count has the nodes of two sources.

    ## Item 4: texts
    - `CallCancellation` doc, `CollectBoardsField` comment, divergence.md §58: "No point follows the last patch of a field"; a field can have points after its first patch (`merge`, `addCollected`, `rewrite`, `move`, `untag`, `addMarkerTags`); the engine discards the field (`runField`, `runAtomically`), so a field keeps all of its patches or none. README: one sentence.
    - `KanbanHost.pathCopy`: NOT as the finding says. `Self.copy(of:named:)` is not a read of memory: it calls `BoardNames.read(fromRepoAt:key:)` -> `BoardNode.stored(inRepoAt:)` -> `EventLog.readLog(of: .board)`, a read of the board log from disk, for EACH folder that has a copy on disk, before the match is known. The old comment ("each folder costs a read of its board log") was true. I made it exact (a folder with a copy costs the read, a folder with no copy none; the point comes before it). If the coordinator disagrees, the code says otherwise: BoardNames.swift:116, BoardNode.swift:51.

    ## Second pass (the same cause, found by looking again)
    - `Column.taskCount`, `Column.readyCount`: one pass over the tasks for each column; 204 columns x 20 204 tasks took 4.3 s (debug). Now a point at the start of each field (`cancellableField`). `Task.comments`: `Graph.allComments` reads each node for each task: point at the start too. Tests: `columnCounts`, `taskComments`. divergence.md names them.
    - Linear now (were quadratic in the list of one node, class N "constant work for each" was false): `Graph.renameCycle` (`walk.contains`) with a Set; `FieldChange.init` (ChangeBuilder, `old.contains`) and `PropertyBag.memberChanges` and the remove of `Replay` with Sets; `removedEdges` and `removedDependencies` of `TaskMutations` (`list.contains`, `kept.contains` inside a loop with a point) with Sets.
    - Class texts that I corrected: N is "linear in the list of one node" (not "constant for each"); D rows state the measured numbers above.
    - Still not stopped, and said in divergence.md: the executor and the argument phase of the engine (Items for Extras).

    ## Table: rows that changed (line numbers of 6c987d0f are not kept; each loop is by function)
    | file | was | now | reason |
    |---|---|---|---|
    | Undo/UndoLog.swift (isCandidate, index) | Q | B | dictionary `positions`; one entry for each lookup |
    | GraphQL/MoveColumnMutation.swift (keptIndices, order, init) | Q | P | a point for each column in both loops |
    | Derived/Readiness.swift (blockers, hasDependencyPath, nextSteps, step) | DW | PW | measured 5.3 s for 4 000 done tasks in a chain; a point for each task in `ReadinessState`, non-throwing, partial state not cached |
    | Derived/ReadinessCache.swift (closure, replaceTargets, indexedGraphs, init, updated) | D | D | measured linear (40 000 tasks 0.33 s); `indexedGraphs` bounded by the copies of one key |
    | GraphQL/QueryResolvers.swift (ColumnObject.taskCount, readyCount, TaskObject.comments) | N | P | field start is a point; 4.3 s for 204 columns |
    | GraphQL/TagMutations.swift (renameCycle) | B | B | Set instead of `contains` on an array |
    | Observe/ChangeBuilder.swift (FieldChange.init), Events/Replay.swift (memberChanges, remove) | N | N | Sets; linear in the lists of one node |
    | GraphQL/TaskMutations.swift (removedEdges, removedDependencies) | P | P | Set for the test of each item |
    All other rows are as in the table of the comment before.
  timestamp: 2026-12-11T18:21:26.352694+00:00
- actor: claude-code
  id: 01m9k5dfqc4v9yq4kp1vy97sfs
  text: |-
    ### implement — changed
    - evidence: commit 6c987d0f (local, not pushed). Red (new tests, sources without the change): `✘ Test run with 26 tests in 4 suites failed after 1.319 seconds with 9 issues.` (readiness: 3 tests, moveColumn, and the write-phase counts of the first design; the later tests of `CancelledWriteTests` and the ListCall, purge, column, and comment cases cover code that was already right, or were written with the change, and passed at once). Full: `━ Test run with 2233 tests in 204 suites passed after 64.374 seconds with 4 known issues.` (the 4 known issues are the intended `withKnownIssue` tests). Findings checked off: the 4 open items of "Review Findings (2026-12-11 11:29)". One part of finding 4 (the `pathCopy` comment) is not as the finding says: see the comment above (BoardNames.read reads the board log from disk for each folder with a copy).
    - next: review of 6c987d0f. Open items of the card are unchanged: the tests of the seven slow cases (app line), the app line, and the user's answer on all-or-nothing. Card stays in doing.
  timestamp: 2026-12-11T18:21:30.732974+00:00
- actor: claude-code
  id: 01m9k5mqyymjwk6qng5n0ph9rt
  text: |-
    ### finish iteration 4 — findings
    - implement: changed — the 4 findings of 11:29, plus second-pass points and Set changes
    - test: green — "Test run with 2233 tests in 204 suites passed after 64.374 seconds with 4 known issues."
    - commit: 6c987d0f, a9e67535 (local)
    - review: findings — Tests/.../Derived/ReadinessCancelTests.swift:129 (cancelledReadinessIsStillRight proves nothing: no skipped task has a blocker; no test of the `updated(to:)` path). The code is right. The pathCopy comment is true (the earlier finding was wrong).
  timestamp: 2026-12-11T18:25:28.542169+00:00
- actor: claude-code
  id: 01m9k61y3m73qw5zcgncv6f85h
  text: |-
    ### implement — changed
    - evidence: ReadinessCancelTests.swift only. New board `blockedBoard()` (open task, open dependents, a done dependent, a cycle of two done tasks): each task but one has a real blocker. `cancelledReadinessIsStillRight` now uses it; new `cancelledUpdateKeepsTheOldState` cancels in `updated(to:)`, checks the cache walkCount stays, a read of the old graph walks nothing, and the next uncancelled read is full.
    - mutation proof: with `knownBlockers?[slot] ?? []` in Readiness.blockers(ofTaskAt:) both tests failed (8 issues); the product file was restored with git checkout (no diff in Sources).
    - full suite: Test run with 2234 tests in 204 suites passed, 4 known issues (not from this change).
  timestamp: 2026-12-11T18:32:40.820250+00:00
- actor: claude-code
  id: 01m9k63m6b3evftpab64tnp7av
  text: |-
    ### review — findings
    - evidence: range a9e67535..12429f08, test-only; no change under Sources. The fallback checks are right (blockedBoard has real blockers on skipped tasks; both tests fail without the walk fallback; the tests do not depend on the random Set order). One finding: cancelledUpdateKeepsTheOldState does not prove the `updated(to:)` path (the full computation gives the same counts). See "Review Findings (2026-12-11 12:52)". Card stays in review.
  timestamp: 2026-12-11T18:33:36.203292+00:00
- actor: claude-code
  id: 01m9k640p9q611hw3wm70vygh9
  text: |-
    ### finish iteration 5 — findings
    - implement: changed — readiness cancel tests with real blockers and an updated(to:) test
    - test: green — "Test run with 2234 tests in 204 suites passed after 64.291 seconds with 4 known issues."
    - commit: 12429f08 (local)
    - review: findings — ReadinessCancelTests.swift:189 (cancelledUpdateKeepsTheOldState does not prove the update path: the full computation gives the same counts)
  timestamp: 2026-12-11T18:33:49.001900+00:00
- actor: claude-code
  id: 01m9k6wxj7t4er4kkvmempk22e
  text: "### implement — changed\n- ReadinessCancelTests: new test cancelStopsTheUpdate (before.updated(to:) cancelled at point 1: derivationPointCount == 1, blockers.count == 6 - 2 touched == 4, isComplete == false; a full computation gives 0 blockers). eachTouchedTaskHasAPoint now changes the middle task of the chain (3 of 6 tasks touched: 3 points, 3 walks; a full computation has 6 points, 5 walks). The old cancelledUpdateKeepsTheOldState keeps its checks; its title no longer names the update path (cancelledReadOfAChangeKeepsTheOldState), because it passes on both paths.\n- Mutation proof: with `if true { return nil }` at the start of ReadinessState.updated(to:inBoard:reading:), the two update tests failed (5 issues) and the old test stayed green. Sources/.../ReadinessCache.swift restored with git checkout (no diff under Sources).\n- Same-weakness check of the tests that name a path (counts or sums that another path could give): \n  - CancelledWriteTests repairLinks and collectBoards write tests compared only the sum of points. Now also the points of each loop (merge, addCollected, write, rewrite, rewrite ofTask) from the probe, real minus dry run (the dry run of collectBoards also merges in a working copy: 10 merge points and 2 addCollected points each in the dry part and in the write).\n  - CancelledWriteTests eachReachedBoardHasAPoint: each of reachableTargets, otherTargets, storedLinks, collectBoards adds exactly 1 point, not only 4 in sum.\n  - CancelledLoopTests eachBoardOfTheListingHasAPoint: boards(context:arguments:) and listedViews(enabled:) add 1 each, not only 2 in sum.\n  - Checked, no change needed: cancelStopsTheSearchOfTheKnownFolders (the only cancel check of pathCopy is in the folder loop, and the cancel is set before the call), the purge tests (the outcome 0 or all purged fixes the loop), the reverse-loops test (already counts by function name).\n  - Not changed: eachItemOfABoardLoopHasAPoint and eachBoardOfAListHasAPoint claim a number of loops for each call (a count by design); they have no function names."
  timestamp: 2026-12-11T18:47:24.999081+00:00
- actor: claude-code
  id: 01m9k6zqaee9trxq62ncp9fpbk
  text: |-
    ### review — clean

    Range 12429f08..HEAD (code commit 449cd03d). Found by reading the code. No build and no test ran. No file under Sources changed (only Tests and .kanban).

    - `cancelStopsTheUpdate`: the cancel is at point 1 of `before.updated(to:)` on `blockedBoard()`. The test expects `blockers.count == 4` (the 4 tasks that the change does not touch) and `isComplete == false`. A full computation stops at point 1 with 0 blockers, and `updated` that gives `nil` makes `state?.blockers.count` nil. So the test cannot pass on the full computation or on `nil`.
    - `eachTouchedTaskHasAPoint`: the change is at place 3 of a chain of 6. It touches places 3 to 5, so the update has 3 points and 3 walks. A full computation has 6 points and 5 walks. The test cannot pass on the full computation.
    - `cancelledReadOfAChangeKeepsTheOldState`: the new title is true (it is the path through the cache), and the update path has its own test now.
    - Per-loop checks: `pointCountInLastRun(of:)` counts the points of one function in the last run, taken under one lock, in a call of one root field. For the write tests the fields run in series. The functions `merge(_:)`, `addCollected`, `write(_:as:at:)`, both `rewrite`, `reachableTargets()`, `otherTargets(besides:)`, `boards(context:arguments:)` and `listedViews(enabled:)` each have one point, so a count per function is a count per loop. In `collectBoards(_:at:)` the one loop that grows with the other board is the `others.map` loop. A wrong function name gives 0 and fails the expected non-zero difference. The checks are deterministic.
    - Count-only tests (`eachItemOfABoardLoopHasAPoint`, `eachBoardOfAListHasAPoint`): not a real weakness. A loop that loses its point lowers the sum, so the test fails. Only a loop that loses its point while another loop of the same call gains one at the same time can pass, and that is a deliberate move, not a lost point. The per-function checks that this round added cover the loops where a move is likely (write phase, reach, listing).

    Not reviewed here, as the coordinator said: the app-line part and the seven slow cases on the app line.
  timestamp: 2026-12-11T18:48:56.910748+00:00
- actor: claude-code
  id: 01m9ka8ed071ev1zz4j2zqhghb
  text: |-
    App line (branch `rewrite-gate-app`), code commit 1b915804, pushed (f2111393..1b915804). divergence.md section 50 on the branch (the number on `main` is 58).

    ## What was done
    - The six code commits of `main` (79a08c17, 4f033856, 0f45fe59, 6c987d0f, 12429f08, 449cd03d) were applied to the branch (code, tests, README, divergence). Conflicts were only in the old `KanbanGraph` (observer protocol, doc text), `KanbanHost.pathCopy` (the app line has the older, synchronous `pathCopy`: now `throws(BoardKeyError)`, a point for each known folder, `try await` at its one caller), and `TaskSearch.page` (the app line has the older page type). `KanbanGraph.host` is `nonisolated let` (a test reaches the gate of a board). Test helpers that only `main` has were written for the branch in `CancelTestSupport.swift` (`CancelBoard`, `CancelledCall`, `HeldCallProbe`, `RefusingFolderEvents` for the FolderWatch pin of this branch); `KanbanGraphTests.makeGraph` got a `watchingWith:` parameter.
    - NEW on this branch: the checks of the document before the run (`refusal(of:)`) are loops too. `CallCancellation` has a phase (`run`, `refusal`); the points of the checks report to `KanbanCallObserver.reachedRefusalPoint(in:)`, so the numbers of the points of a run do not depend on the size of the document. `CallCancellation.walkIsCancelled()` is the point of a rule that the library walks (`WrongNames.rule`, `GateReading.wholeDocumentRule`): it returns `.break`, which ends the walk of that one rule, and the next point throws. `GateReading.faultOfGateRead` rethrows the `KanbanError` of a point (its `catch` would have turned a cancel into UNCHECKABLE_DOCUMENT).
    - Points added (all are in the phase refusal, answer `CANCELLED` with count 0, no field runs): `DocumentTextScan.addToken` (each token and each block-string line), `DocumentCeiling.nests` (each value of each variable), `DocumentDefinitions.check` (two loops), `DocumentShape` (fragments, operations, selections, fragment definitions, arguments, directives, values), `ReservedResponseKeys` (definitions, selections: now a loop, first key in the same order), `VariableReadSizes` (each value), `WrongNames` (rule walk, variable definitions, each value of `unknownKeys`), `GateReading` (`operation(of:named:)`, `numberFault` each value, the variable-default loop, a point after each read of a library), `GateFieldReads` (variables, definitions, selections, arguments, values), `KanbanGraph.uncodedRefusal` (a point before each read of a library).

    ## Audit table of the endpoint refusals (new code, line classes as on main)
    P = point. T = one text, bounded by the 1 MiB ceiling. K = constant table. L = read of a library (no point inside: Extras item).
    - DocumentTextScan: `check` while loop over steps: bytes are T (scan and parse of a 1 MB name 0.1 s debug); tokens and block-string lines P (`addToken`). skipComment/skipString/skipEscape/skipBlockString/skipWord/skipNumber/skip(while:): T.
    - DocumentCeiling: `nests` each value P; `admittedDocument` loop over variables P (in `nests`); `writtenDocument` parse and rewrite: L.
    - DocumentDefinitions.check: definitions P, operations P.
    - DocumentShape: fragments P, operations P, selections P, fragment definitions of one name P, `size(of: [Argument])` P, `size(of: [Directive])` P, `size(of: Value)` each value P (list items, object fields); `sum`/`add`: no loop.
    - ReservedResponseKeys: definitions P, selections P.
    - EngineDocument: no loop of its own; `DocumentRewriter` and `parse`: L; `validate`: L; its calls to the shape and sizes are P.
    - VariableReadSizes: each value P.
    - WrongNames: `validate(rules:[rule])` walk P (soft point, `.break`); variable definitions P; `unknownKeys` each value P; `names.reduce` (sum of bytes of the wrong names): constant work for each name of a list that points made.
    - GateReading: `operation(of:named:)` P; `validate` x2: L; `wholeDocumentRule` walk P (soft); `numberFault(in:)` each value P, the sorted variables: one sort of the names, then P in each value; `literalFault`/`wrongType`: one node, constant work for each; `faultOfGateRead` rewrite and parse: L, default-variable loop P.
    - GateFieldReads: variables (JSON encode of each) P, definitions P, selections P, `read(_ value:)` each value P (list items, object fields), `read(_ field:)` arguments P (through the value).
    - Run-side loops of the name rules (`KanbanFieldAliases`, `KanbanNameRules`, `KanbanNoun` tables): K, built one time; the lookups run inside the rewrite of Extras: Extras item 4.
    - PriorityInput, Errors: no loop over the call.
    The other loops of the app line are the files of the table of `main` (same code, ported). Files that differ on the branch from `main` only by older code (`TaskSearch`, `KanbanHost`, `Schema`, `KanbanNoun`, `ChangeFeed`) were read for loops: only `TaskSearch.page` and `pathCopy` had one (both have a point now).

    ## Tests
    `CancelledRefusalTests` (new, 4 tests, 10 loop cases): one more item adds exactly the points of each loop (counted by function), a cancel at the first, a middle, and the last point of the checks runs no field and leaves the board as it was (the run's point count stays 0), a cancel in each of the two rule walks stops the walk (1 point of the rule, the next point after the walk throws), a subscription start cancelled in the checks gives one CANCELLED response. Mutation proof: removing 6 of the points (text scan token, reserved keys, rule walk `.break`, `numberFault`, `size(of: argument)`, `GateFieldReads.read`) gave `✘ Test run with 4 tests in 1 suite failed after 1.077 seconds with 10 issues.`; the files were put back (no diff).

    ## Measured (m5u1.local, cancel at 1.0 s sent from a thread of its own, one run each; after = from cancel to return; every cancelled call gave CANCELLED)
    | case | no cancel (card, debug / release) | debug after cancel | release after cancel | under 2 s? |
    |---|---|---|---|---|
    | a: 100 fields read 10,000 ids | 13.2 / 5.1 | 3.14 s | 2.48 s | no / no |
    | b100: 1 MB string read by 100 fields | 25.6 / 16.0 | 1.84 s | 0.89 s | yes / yes |
    | m800: 800 addTask (0 written, count 0) | 79 / 12.0 | 2.18 s | 0.22 s | no (2.18) / yes |
    | 4,000 unknown fields | 6.3 / 2.1 | 1.24 s | refused at 0.81 s, before the cancel | yes / yes |
    | 14,000 unknown fields | 21.2 / 7.5 | 6.86 s | 1.79 s | no / yes |
    | one unknown name of 1 MB | 6 (card) | refused at 0.49 s before the cancel | refused at 0.24 s before the cancel | yes / yes (the 6 s input could not be built again: 1,000,000 letters take 0.5 s) |
    | 10,000 unknown keys in $input | 11.2 / 3.9 | 9.62 s | 2.60 s | no / no |
    | 100,000 unknown keys in $input | 122 / 50 | 107.3 s | 36.7 s | no / no |
    | 400 aliased __schema reads (15.6 MB) | 8.2 / 5.3 | 8.80 s (not stopped) | 5.22 s (not stopped) | no / no |
    Where the time goes (gaps between two points, from a probe): the rewrite of Extras between two points of `uncodedRefusal` (m800 3.2 s, 14,000 fields 7.8 s, 10,000 keys 10.6 s debug); the start of the engine call before its first field (a: 1.3 s); the argument decode between two field starts (a: 0.5-0.9 s each; b100 last field 2.4 s debug). The 800 addTask cancel at 1 s lands in the name rewrite, so nothing is written; a cancel inside the run commits the fields before it (CancelledDocumentTests, `cancelKeepsTheFieldsThatRan`). The scratch test was deleted.

    ## Items for Extras (also in divergence.md section 50)
    1. GraphQL.swift executor: no check of the cancel in `executeFieldsSerially`, `executeFields`, `completeListValue`. Phase: execution of the fields, inside the board gate.
    2. Introspection fields (`__schema`, `__type`): execution phase, inside the gate. 400 aliased reads: 8.8 s debug / 5.2 s release after the cancel, 15.6 MB.
    3. Argument phase before each resolver (variable coercion of GraphQL.swift, argument decode of Graphiti): a 3.1 / 2.5 s, b100 1.8 / 0.9 s.
    4. The name rewrite of FoundationModelsExtras (`DocumentRewriter`, with the name rules of Kanban): phase checks of the document (`EngineDocument`, `GateReading` x2) and the engine call. 14,000 fields 6.9 / 1.8 s, 10,000 keys 9.6 / 2.6 s, 100,000 keys 107 / 37 s, m800 2.2 / 0.2 s. A check in its loop over names would end all of them.
    5. Parse, `validate` of GraphQL.swift, and the gate check of Extras (`GraphQLGate`): phase checks of the document and the start of the engine call before the first field (1.3 s debug, 1.1 s release for 100 fields).
    6. The copies of the ceilings and scans (`DocumentCeiling`, `DocumentTextScan`, `DocumentShape`, `DocumentDefinitions`, `VariableReadSizes`, `WrongNames`) move to Extras at gate-defaults-app: Extras needs a hook for the cancel check in these loops, or the points are lost.

    ### implement (app line) - changed
    - evidence: commit 1b915804 (pushed to branch rewrite-gate-app, no force). Red (mutation of 6 points, new suite only): `✘ Test run with 4 tests in 1 suite failed after 1.077 seconds with 10 issues.` Full run on the final tree: `✔ Test run with 2244 tests in 195 suites passed after 110.537 seconds.` No compiler warning of the package in the build log.
    - next: review of 1b915804 on the app line; the user's answer on all-or-nothing and on the limit for a person's change that waits behind a model's document stay open.
  timestamp: 2026-12-11T19:46:08.416880+00:00
- actor: claude-code
  id: 01m9kagjnrfh4gfa5mfx4ex4jf
  text: |-
    ### review — clean (app line)

    Range f2111393..1b915804 (branch rewrite-gate-app). Found by reading. No build, no test, no `review` tool.

    Checked and right:
    1. SECURITY. Every cancel in the pre-run checks ends as a refusal, never as a pass. The two walks of rules (`GateReading.wholeDocumentRule`, `WrongNames.rule`) stop at a cancel with `.break`, and a `checkPoint()` follows each `validate` call at once (GateReading lines 53/55, WrongNames line 31), so a half walk never gives "no fault". Both rules are used only inside `refusal(of:)`, so no run of the engine can see the early stop. `GateReading.faultOfGateRead` catches `KanbanError` first and rethrows it, so a cancel is not "the rule checks cannot read the document" and is not nil. Each loop that I rewrote (`operation(of:named:)`, `numberFault`, `unknownKeys`, `GateFieldReads`, `DocumentShape.size`, `nests`, `reservedKey`) gives the same result as the old form (first match, order, the `levels > 0` rule). A pre-cancelled task gives CANCELLED at the first point. A cancel after the last point stops at the gate wait (`Task.checkCancellation()` first, also when a slot is free) or at the start of the first field.
    2. The main-line findings. The patch of each shared source file is identical to main (79a08c17..449cd03d) except the text `§58` to `§50`, the `Phase` of the refusal points, `nonisolated host`, and `pathCopy`. So the doors with `isCancel`, the change round in its own task, the points in each loop of the call, the all-or-nothing purge, the readiness cache that keeps only a complete state, the `UndoLog` index, and the Set changes (same order) are the same as main.
    3. Adaptations. `pathCopy` throws `BoardKeyError.cancelled` before the read of each folder, and the old order and the old result are kept. Its only caller is in the run, inside the doors. `TaskSearch.page` makes the items with a point for each task and calls `searcher.update(items:)`, as `update(from:)` does. `nonisolated let host` is a `let` of an actor, so it is safe. The `SerialGate` waiter has a number, and `endWait`, the check before the append, and `leave()` cover each order of cancel and release; a slot is not lost.
    4. Tests. The refusal tests count the points by function with one more item, cancel at a point number, and read no clock. The walk test shows that a cancel ends one rule and that the next point throws. The changed test `cancelledScanStoresNoIndex` states the new result. No other test was weakened.
    5. Docs. divergence §50 and README say what the code does (points, phases, CANCELLED with count 0, no point after the last patch, the list of work that does not stop). The reference to §58 of main is right (main has §58). The measured numbers could not be checked by reading.

    Own loop audit of the refusal code (text scan, ceilings, shape walk, definitions, variable sizes, wrong names, reserved keys, gate read, fault): each loop over a list of the document, the variables, or a value has a point. Not stopped, and bounded: the byte loops of `DocumentTextScan` (1 MiB, 15,000 tokens; each token has a point), the `compactMap` and `Dictionary(grouping:)` over the definitions in `DocumentShape.init` (at most the token ceiling, no I/O), the sort of the variable names, and the calls of the libraries (said in §50).

    Not checked (as said in the request): build and test.
  timestamp: 2026-12-11T19:50:34.936212+00:00
- actor: claude-code
  id: 01m9kah14wqn489yb50kc6za7m
  text: |-
    ### finish iteration 6 — clean, with items for other packages
    - implement: changed — test-strength round on main; then the app-line port (1b915804, pushed on rewrite-gate-app)
    - test: green — main: "Test run with 2235 tests in 204 suites passed after 67.427 seconds with 4 known issues."; app line: "Test run with 2244 tests in 195 suites passed after 110.537 seconds."
    - commit: main 449cd03d (pushed); app line 1b915804 (pushed)
    - review: clean on main and on the app line

    STUCK for one item: "each slow case with a cancel at 1 s ends in under 2 s" is not met where the time is in code of other packages (Extras: the GraphQL.swift executor, introspection fields, argument decode, the name rewrite, parse/validate/gate; see the card comment). Measured table on the app line (debug / release, after a cancel at 1 s): 100x10,000 ids 3.1/2.5 s; 1 MB string x100 1.8/0.9 s; 800 addTask 2.2/0.2 s; 14,000 unknown fields 6.9/1.8 s; 10,000 unknown keys 9.6/2.6 s; 100,000 unknown keys 107/37 s; 400 __schema reads 8.8/5.2 s (not stopped). Open for the user: the all-or-nothing question, the limit, and a person's change waiting behind a model's document (estimate on the card).
  timestamp: 2026-12-11T19:50:49.756054+00:00
- actor: claude-code
  id: 01m9n3cmj987x3h1bspnf3m1zm
  text: 'All-or-nothing change, 2026-12-12 (main only, per user via coordinator). Design: `CommitSession.run` got a step `checkingBeforeCommitWith` that runs after `admit` and before `commit` of each attempt. `KanbanGraph.runInsideGate` gives it a check that throws `KanbanError.cancelled(mutationFieldsRan:)` when `Task.isCancelled`; the count comes from a new `RunOutcome` that `CallSurroundings.run` returns with the response (read from the run''s `CallCancellation`). The error fails the call as a whole through `runSchemaCall`: one CANCELLED error, no data, nothing committed, no change for subscribers/change logs (the call logs none). A discarded rerun still gives per-field CANCELLED with count 0 and no commit. RED before the change (12 issues across CancelledDocumentTests, CancelledRunTests, CancelledLoopTests, CommitTests) then green after. Tests added: 800 addTask cancel (commits none, reports 49), 1 MB variable x 100 fields, uncancelled document commits each field, CommitTests check-before-commit. Text updated: README, divergence.md §58, doc comments (CallCancellation, KanbanGraph.execute, Errors.cancelled, Commit.run). Tests item checked: cases of the seven that main can satisfy have tests; cases 1 (100 fields x 10,000 ids) and 3 (400 aliased __schema) stay not reachable (Extras items 3 and 2). App line item left unchecked on purpose.'
  timestamp: 2026-12-12T12:24:34.633761+00:00
- actor: claude-code
  id: 01m9n3g7480yacve2k6tp7mjmp
  text: 'Scope change 2026-12-12 (user via coordinator): BASIC CANCEL ONLY. Kept: check between the mutation fields of a request and the one check before the one commit; a cancelled request commits nothing; the answer reports how many fields ran. This run added no per-loop point and extended none (the new tests use only the field-start points and the check before the commit). The per-loop points and their tests from earlier work stay untouched; a later card removes them. divergence.md §58 now states this scope at its top. The gate, gateRefusal, executableSchema and the Extras ceilings are untouched. The "seven slow cases" tests item in the description is superseded by this reduced scope.'
  timestamp: 2026-12-12T12:26:31.944617+00:00
- actor: claude-code
  id: 01m9n40skv8fj36m3d4p8a1sey
  text: |-
    ### implement — changed
    - evidence: red before the change: 12 issues in the 20 selected tests (CancelledDocumentTests, CancelledRunTests, CancelledLoopTests purge, CommitTests check). Green after: full suite `Test run with 2251 tests in 206 suites passed after 51.777 seconds with 4 known issues` (zero new warnings); IntegrationTests `Test run with 2 tests in 2 suites passed`. One earlier full run failed from a 60 s stall under machine load (other lanes ran swift-test at the same time); it passed on the rerun with no code change, and the Cancelled suites passed alone (37 tests).
    - files: Sources/.../Tool/Commit.swift, Tool/KanbanGraph.swift, Tool/CallCancellation.swift, GraphQL/Errors.swift, README.md, divergence.md, Tests CancelledDocumentTests/CancelledRunTests/CancelledLoopTests/CommitTests/CommitSessionTestRun.
    - next: review. Not committed.
  timestamp: 2026-12-12T12:35:35.163649+00:00
- actor: claude-code
  id: 01m9n46gngdygnk3nmaqyqj2z8
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD (ed71d4b7): 4 findings, all reuse/reuse in tests: CancelledDocumentTests.swift:129, :369, :376, CancelledRunTests.swift:139. 2 refuted. Per-loop points left for ^yd11rdc were not raised.
    - next: implementer removes the duplicated document builder, the "after" run, and the task-id count by shared helpers, in both files.
  timestamp: 2026-12-12T12:38:42.608201+00:00
- actor: claude-code
  id: 01m9n472dch9t45ccy0131gb69
  text: |-
    ### finish iteration 7 — findings
    - implement: changed — cancelled mutation document commits nothing (basic cancel only); 2251 tests green, IntegrationTests 2 green
    - commit: ed71d4b7
    - review: findings — CancelledDocumentTests.swift:129, :369, :376; CancelledRunTests.swift:139 (duplicated test helpers)
  timestamp: 2026-12-12T12:39:00.780039+00:00
- actor: claude-code
  id: 01m9n52at165z5x7hmahvab0vj
  text: |-
    ### implement — changed
    - evidence: CancelledDocumentTests.swift and CancelledRunTests.swift. One `addTasksDocument(count:selecting:lastFields:)` builds each addTask document (addTasks, the 800 document, addTasksWithTimeline); one `runAfterCancel(on:observedBy:)` and one `addedTaskCount(in:)` replace the two copies of the after run and the task-id filter. Full swift test: 2251 tests, 206 suites green on the third run (the first two showed only 60 s and 105 s timeouts under load 20-36 from other lanes; the Cancelled and DirectDoor suites passed alone, 48 tests). IntegrationTests: 2 tests green.
    - next: review
  timestamp: 2026-12-12T12:53:54.113791+00:00
- actor: claude-code
  id: 01m9n54nahaqxvejj9kmwm723s
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (checkpoint 1e04ccf0), 0 findings (7 pairs attempted, 0 failed); all prior findings checked. Dead code by hand: addTasksDocument, runAfterCancel, addedTaskCount are each used by both suites.
    - next: none; moved to done. App line stays out of scope per coordinator.
  timestamp: 2026-12-12T12:55:10.417298+00:00
- actor: claude-code
  id: 01m9n54wrh9yaccmdx2n8q4b78
  text: |-
    ### finish iteration 8 — clean
    - implement: changed — 4 test-duplication findings fixed; 2251 tests green, IntegrationTests 2 green
    - commit: 1e04ccf0
    - review: clean — 0 findings; task done (app-line item left open on purpose: rewrite-gate-app archived as tag archive/rewrite-gate-app)
  timestamp: 2026-12-12T12:55:18.033320+00:00
position_column: done
position_ordinal: ffff9a80
title: 'defect: a cancelled request must stop its work and commit nothing after the cancel (main, then the app line)'
---
From the coordinator (swissarmyhammer-4e, 2026-12-11). A defect, no decision needed. Measured on the app line f2111393 (cards ^gfp091g ^240awrz ^g3249zc): `Task.cancel()` stops no slow call; each runs to its end and answers normally, and a cancelled mutation of 800 addTask commits all 800.

Do it on `main` first, then on the app line (branch `rewrite-gate-app`). UPDATE 2026-12-12 (coordinator): main only; the app line gets no new work.

## Wanted
- [x] A cancelled request stops within about a second in each slow case: check for cancellation in the per-field and per-item loops and between the mutations of one document. Parts of the engine or of Extras that this package cannot reach go to Extras with the exact phase. (main: done; the unreachable phases are under "Items for Extras")
- [x] A cancelled mutation document commits nothing after the cancel is seen. DECIDED 2026-12-12 (the user, relayed by the coordinator): ALL OR NOTHING. A cancelled document commits NOTHING: one check before the one commit; no field of the document is written, also not a field that ran before the cancel. The answer still reports how many fields ran (`extensions.mutationFieldsRan`, `CANCELLED`). This replaces the earlier rule that the fields before the cancel stay. (main: done)
- [x] Tests: each of the seven slow cases with a cancel at one second ends in under two seconds; 800 addTask cancelled at one second commits fewer than 800 and reports the count. (main: the tests of the cases that main can satisfy exist, see "Tests on main"; the cases that this package cannot reach are items 2 and 3 of "Items for Extras"; the 800 addTask case now commits NONE)
- [x] Estimate (no code), recorded here: what it takes for a person's change not to wait behind a model's document. The behaviour itself stays open until the user answers on the limit.
- [ ] The app line (branch `rewrite-gate-app`). NOT DONE ON PURPOSE: main only, per the coordinator (2026-12-12). The app line gets no new work, so it also does not get the all-or-nothing rule.

## How a mutation document commits (main) — DECIDED: all or nothing
All fields of one document write to one working copy in memory. The store commits ONE time, one transaction, after the last field. No field commits on its own. One check comes before that commit (`CommitSession.run`, the step `checkingBeforeCommitWith`): when the task of the call is cancelled, the commit is not made.

An error in the middle of a document (not a cancel) is unchanged: the failed field keeps none of its patches, is `null` with its error, the later fields still run (each mutation field is nullable), and the commit writes the fields that did not fail.

A cancel (decided 2026-12-12, replaces the rule "the fields before it are committed"):
- The field that the cancel stops keeps none of its patches, and each later field stops at its start.
- The check before the commit sees the cancel, so NOTHING commits: no field of the document. The session views and the subscribers get no change (the call logged none).
- The answer is the one error `CANCELLED` with `extensions.mutationFieldsRan` (the number of fields that ran on the working copy), and no `data`.
- A cancel after the last mutation field (for example at a point in the selection of a result, `timeline`, or with no point after the last field) also commits nothing: the check is after the run and before the commit.
- A cancel that comes after the check, while the commit writes, does not stop the commit: a half commit is not allowed.
- A document that no cancel reaches commits each field, as before.
- When the engine discards a run after the cancel and runs the document again (a log of a board changed before the commit, or the run asked for a related board that it did not have), each field of the new run stops at its start: the count is 0 and nothing commits. When the new run must read git or scan to load the related board, the cancel stops that read, and the answer is one `CANCELLED` error with the count 0.

## Tests on main (2026-12-12; each test states the cancel as the number of a cancellation point, so no test reads a clock)
- `CancelledDocumentTests`: a cancelled document of 6 `addTask` fields commits none and gives one `CANCELLED` with the count (3); an uncancelled document commits each field; a cancelled document of 800 `addTask` fields (cancel at point 50) stops, commits none, and reports 49; 100 query fields that each read a variable of 1 MB stop at a cancel and give `CANCELLED`; a subscriber gets no change of a cancelled document (its first change is the next document that commits).
- `CancelledRunTests`: a cancel after the last mutation field commits none and the count is every field; the same with a log of the board changed by a different process; a subscriber gets no change of a cancelled document also when a change round would scan; a rerun for a related board after the cancel commits nothing.
- `CancelledLoopTests`: a cancel after the last point of `emptyTrash` purges nothing now.
- `CommitTests`: a check before the commit that throws writes nothing and keeps the live graph.
- The four slow inputs that the gate refuses at once (`DOCUMENT_TOO_LARGE`: wrong names, one name of 1 MB, unknown keys) are covered by the ceiling tests of `DirectDoorFaultTests`.

## Measured on main (m5u1.local, one run each, scratch tests deleted) — measured BEFORE the all-or-nothing change
Of the seven slow inputs, THREE are slow on main. The other four are refused at once with `DOCUMENT_TOO_LARGE`: 4,000 wrong names 0.04 s, 14,000 wrong names 0.08 s, one name of 1 MB 0.04 s, 10,000 unknown keys 0.002 s.

Cancel sent at 1.0 s. "total" is call start to return.

| case | before, debug (no cancel / after cancel) | after, debug (after cancel / total) | after, release (after cancel / total) |
|---|---|---|---|
| 100 fields read 10,000 ids | 22.6 s / 19.3 s | 2.8 s / 3.8 s (over 2 s) | 3.3 s / 4.4 s (over 2 s) |
| 1 MB string read by 100 fields | 20.8 s / 19.3 s | 0.12 s / 1.14 s | 0.07 s / 1.09 s |
| 400 aliased `__schema` reads | 9.4 s / 6.6 s | 7.8 s / 8.9 s (over 2 s) | 4.1 s / 5.3 s (over 2 s) |
| 800 `addTask` | 62.5 s / 66.4 s, all 800 committed | 1.07 s / 2.08 s, 319 ran and committed (a little over 2 s) | see below |

800 `addTask`, release: the 800 fields run in less than 1 s. A cancel at 0.4 s: 440 ran and committed, return at 1.0 s total. A cancel at 1.0 s: all 800 had run, so all 800 commit, return at 2.5 s total, no error. The commit (about 1.5 s) is not stopped. (With the rule of 2026-12-12 these cancels commit none: the count is 440 or 800, and the commit is not made.)

## Items for Extras (this package cannot reach them)
1. GraphQL.swift executor has no cancellation check anywhere (`executeFieldsSerially`, `executeFields`, `completeListValue`).
2. Introspection fields, resolved by the engine, in the execution phase inside the board gate: 400 aliased `__schema` reads run to the end after a cancel (7.8 s debug, 4.1 s release) and return 43 MB. NOT REACHABLE from main: no test of this case under 2 s.
3. Argument phase before each resolver (variable coercion of GraphQL.swift and the argument decode of Graphiti): 100 fields x 10,000 ids returns 2.8 s (debug) / 3.3 s (release) after the cancel. Tried here: a cancellation point in the decode of the `ID` scalar. The engine then gives `GRAPHQL_VALIDATION_FAILED`, not `CANCELLED`, and the time is still 2.0 s. Reverted. NOT REACHABLE from main: no test of this case under 2 s.
4. Gate check, parse, and validation of a document are not interruptible (800-field document, debug: at a cancel at 0.3 s no field had run yet). The encode of a response is not interruptible.

## Estimate: a person's change not waiting behind a model's document (no code; sizes are estimates)
Today one `SerialGate` for each board is held from before the execution until after the commit and the publish.
1. Queries do not take the gate: run them on `BoardEngine.readSession()`, which exists. 1-2 days. This alone ends the wait behind a slow query.
2. A mutation document runs outside the gate and takes it only to commit. The commit already runs the document again when the log changed (`CommitSession.maximumRuns` = 5, then `BOARD_BUSY`). Needed: a version check of the engine session, so that a stale copy never replaces a newer one, and a rule for a model document that a person's writes starve (this is the limit the user must answer). 3-5 days.
3. `KanbanHost.publish` holds the gate while it waits for each view actor, also a busy one: give each view a queue of change rounds, or move the change log off the view actor, and keep the order of the log (KANBAN-7). 2-3 days.
4. The gate refusal runs on the view actor: make `gateRefusal` nonisolated, it reads only constants. Some hours.
The watcher apply waits at the same gate; item 2 frees it too.

## Review Findings (2026-12-11 10:27)

Range 391de843..4f6d4d3c. Found by reading the code. No build and no test ran.

- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:439` and `:511` — A cancelled call can throw `BoardKeyError.cancelled` instead of an answer with `CANCELLED`. `execute` and `subscribe` catch only `CancellationError`. Path 1: the view has no resolved board (a view with no `prepareBoard`, or after `close()`, or after a moved board). `resolveBoard` reads `BoardKey.worktreeTop`, which throws `.cancelled` for a cancelled task. `resolveBoard` catches only `.notARepo`, no gate is taken, and `run.board.get()` throws. `KanbanError(callFailure:)` gives `nil` for this error. Path 2: the loader of the related boards (`relatedBoards`, documented "Throws: BoardKeyError.cancelled") needs a scan or a git read under the cancel, for example `Query.boards` or a first load of a cross-board dependency. The doc comment of `execute`, README.md and divergence.md §58 say that the call does not throw. The test `cancelledBeforeTheCallWritesNothing` uses a view whose board is already resolved.
- [x] `divergence.md:1770` (also `:1765`, `README.md:175`, and the section "How a mutation document commits" of this card) — "A cancel that comes after the last mutation field of a document changes nothing: each field commits, and the response has no error" and "The call keeps the changes of those fields" are not true when the run is discarded after the cancel. A `BOARD_BUSY` retry (a log changed before the commit) and a rerun for a related board (`CommitSession.runReading`) make a new `CallCancellation`. Each field then stops at its start, the count is 0, and nothing commits. The data and the count are correct. The text is not. State this case, and test it.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:1488` (`logRound`) — The change round of a commit runs in the cancelled task. When its load of the related boards must scan or read git, `relatedBoards` throws `BoardKeyError.cancelled`. `logRound` then logs no change for that view, and the host restarts the change log of the board. The subscribers do not get the changes of the fields that were committed. `host.publish` also runs the rounds of the OTHER views of the process in this cancelled task. divergence.md §58 says that the session views and the subscribers get the changes. `subscriberGetsTheChangesOfTheFieldsThatRan` has no cross-board edge.
- [x] `Sources/FoundationModelsKanban/GraphQL/TaskOperationMutations.swift:532` (`untag`) and `Sources/FoundationModelsKanban/GraphQL/TaskMutations.swift:130` (`TagChange.check`) — These loops over a list of the call have no `CallCancellation.checkPoint()`: `untagTask(tags:)`, `updateTask(removeTags:)`, and the check of `addTags` against `removeTags`. divergence.md §58 ("Each item of a list of the call: ... the assignees, tags, and dependencies of an input") and the doc comment of `CallCancellation` ("each item of a loop whose length the call or the board sets") say that they have one. Add the points, and examine each other loop over an input list for the same cause.
- [x] `Sources/FoundationModelsKanban/GraphQL/Schema.swift:1099` (`Board.nextTask`) and `:1042` (`Query.viewer`) — These two fields are not wrapped with `cancellableField`. `nextTask` gives one item and reads the tasks of the board, and `viewer` is a root query field. divergence.md §58 ("each field that gives a page or one item") and the doc comment of `CallCancellation` ("of each root query field") say that they stop.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledDocumentTests.swift:117` (`cancelStopsAnItemLoop`) — The test does not prove "the field keeps nothing". Point 10 is in the resolve loop of `taskRefs`, before the field makes a patch, so `total == 0` is true with or without the discard. The 100 ids are one task, so the move loop has no point. No test cancels a field after it made a patch. Use different tasks and cancel in the move loop or the trash loop, after one patch.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledDocumentTests.swift:171` (`cancelEndsTheWaitForTheGate`) — The test does not prove that a call that WAITS for the gate returns. `waiting.cancel()` comes immediately after the task is made, with no signal that the second call is in the queue. The cancel can come before `Task.checkCancellation()` in `enterUnlessCancelled`, and then the queue removal (`withTaskCancellationHandler`, `endWait`) does not run. Cancel only after the gate has the waiter.

## Review Findings (2026-12-11 10:47)

Range 4f6d4d3c..eba47794 (code commit 4f033856). Found by reading the code. No build and no test ran. The 7 findings of 10:27 are fixed at the places that they name. Findings 1, 2, 4, 5, 6, and 7 are fixed in the whole file. The cause of finding 3 stays at the places below.

- [x] `Sources/FoundationModelsKanban/GraphQL/CollectBoardsField.swift:208` (`collectedSources`, `.map(Self.read)`), `Sources/FoundationModelsKanban/GraphQL/CheckLinksField.swift:114` (`linkChecks`, `boardViews.map`), and `Sources/FoundationModelsKanban/GraphQL/RepairLinksField.swift:83` (`repairLinks`, `targets.map`) — These loops go over the boards of a list of the call (`sources`, `boards`) and have no `CallCancellation.checkPoint()`. Only the loop that resolves the refs has a point. A cancel during the work on the first board does not stop the work on the other boards. For `collectBoards` and `repairLinks`, a cancel that comes after the last point is then not seen, and the field commits (`collectBoards` also removes the `.kanban/` of each source). The doc comment of `CallCancellation` says "each item of a loop over a list of the call". divergence.md §58 says "Each item of a list of the call: ... the `sources` of `collectBoards`". Add the points, and test each loop.
- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:430` (`purge`) — `emptyTrash(ids:)` makes one purge record for each task of the list of the call (each item reads the events of the node). This loop has no point. A cancel during the loop is not seen, and the purge commits. No undo can reverse a purge. Add a point for each item of the list, and test it.

## Review Findings (2026-12-11 11:29)

Range eba47794..6d3f9f68 (code commit 0f45fe59). Third round. Found by reading the code. No build and no test ran. My own audit of the loops agrees with the table for each loop with a point: I found no loop of a list of the call, of a board list, or of the purge that has no point. The purge is right: the last point is before the one purge record, so a cancel purges nothing or all. `collectBoards` builds its report before it writes, and its write runs in `runAtomically`, so a cancel in the write leaves nothing. No real error is changed to CANCELLED: `isCancel` takes only `CancellationError` and `BoardKeyError.cancelled`. The findings are below.

- [x] `Sources/FoundationModelsKanban/Undo/UndoLog.swift:174` (`isCandidate`) and `:183` (`index(of:)`) — Reason `Q` of the table is false. For `redoChange` with no `txn`, `target` runs `transactions.last { ... isCandidate ... }`. `isCandidate` calls `index(of:)`, which is a linear search of ALL transactions of the board. So the loop is O(transactions squared), and one item reads the whole history. The rule of divergence.md §58 and of the doc comment of `CallCancellation` (a point when one item reads the whole board) needs a point here, or a dictionary from txn to index so that the loop is linear. "Id comparisons only, in memory" is not a reason in the rule. The loop has no point: the next point is after it, at `inverses`. The same holds for `MoveColumnMutation.swift:265` (`keptIndices`: `zip(chains, slack).filter` for each column, O(columns squared)): its reason `Q` is the same, and the point at `:184` comes after it.
- [x] `Sources/FoundationModelsKanban/Derived/Readiness.swift:248` (`blockers`), `:275` (`hasDependencyPath`), `:298` (`nextSteps`), `:342` (`step`) — Reason `DW` is not shown true. The table says "time NOT measured". A walk starts for each done dependency of each task, and a walk reads the dependency graph of the board (and of related boards): this is a loop whose item reads the whole board, with no point. "Non-throwing and also used by the commit" is a reason of the shape of the API, not of the rule: the derivation also runs in the field phase of a call (read views, `checkedLinks`, `snapshot.view`). Measure it (a board with a long chain of done dependencies, a cancel at one second), and then add a point (a throwing walk, or a point for each task before the walk) or state the measured time in the table. The same cause applies to the other `D` rows that the table gives with no measure (`ReadinessCache` `closure`, `replaceTargets`, `indexedGraphs`): state for each one why it is bounded.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledLoopTests.swift:12` (suite title "each loop of a call has a cancellation point") and `:168` (`eachBoardOfAListHasAPoint`) — The tests do not prove their titles. `SourcesCall.repairLinks` and `.collectBoards` run with `dryRun: true`, so the write phase is not counted: the write loop of `RepairLinksField.swift:128`, the points of `rewrite` at `:156` and `:186`, and the write of `collectBoards` have no test. Add a run with `dryRun` off (a real repair) and count the points, and cancel at the last point of the write: the board must stay as before (the `runAtomically` claim). Also no test counts these loops that the table gives with a point: `MoveColumnMutation.swift:184` (`moveColumn`), `TaskMutations.swift:370` (the assignees of `addTask`/`updateTask`) and `:697` (`tagRefs`), the `reach` loops (`Schema.swift:392`, `:428`, `:457`, `CollectBoardsField.swift:277`), the boards that `undoChange` and `redoChange` search (`UndoMutations.swift:241-244`), the `changes` query (`ChangeFilter.swift:50-60`, `:90-99`), and `Commit.swift:374` for a call with more than one node. And no test cancels `emptyTrash` AFTER the last point to show that the purge is then complete (the title of the card says "nothing or all"; `cancelInThePurgeLoopPurgesNothing` proves only "nothing").
- [x] `Sources/FoundationModelsKanban/Tool/CallCancellation.swift:11`, `Sources/FoundationModelsKanban/GraphQL/CollectBoardsField.swift:205` (comment "no cancellation point can follow the patches of a field"), the rule in divergence.md §58, and `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1707` — The texts are not true. (1) "No point comes after a field wrote its patches": the points of `merge` (`Commit.swift:374`), `addCollected` (`BoardCollect.swift:259`), `rewrite`, `move` (`MoveColumnMutation.swift:184`), `untag` (`TaskOperationMutations.swift:559`) and `addMarkerTags` (`TaskMutations.swift:723`) come after earlier patches of the SAME field. The behaviour is right (the field is discarded by `runField` or `runAtomically`), so the text must say that: "No point follows the LAST patch of a field", and the field keeps none of its patches. (2) In `pathCopy` the point is before `Self.copy(of:named:)`, which is a read of memory; the read of the board log is only for the folder that matches, after the check. Correct the comment.

## Review Findings (2026-12-11 12:24)

Range 6d3f9f68..a9e67535 (code commit 6c987d0f). Fourth round. Found by reading the code. No build and no test ran. I read the readiness cache, the walk, and all users of the state. A cancelled derivation leaves no wrong state: `ReadinessCache.readiness` stores only a state with `isComplete`, the lock holds no cancellation point, a task that reads while another task was cancelled finds the old state, finds it not current, and computes a full one. A complete state has an entry for each task slot (`liveDependencies` gives one for each task node, also an empty list), and the only reader of `blockers` is `Readiness.blockers(ofTaskAt:)`, which walks for a missing slot, so the answers are the same as a full walk. `UndoLog.positions` is a `let` that the one `init` builds from the same array as `transactions` (the txn values are unique, because `groupedByTransaction` groups by txn), so it cannot fall out of step; there is no append, remove, or redo that changes the log. The Set changes keep the order (each `filter` runs over the array, the set only tests membership); `StoredRef` and `LocalRef` are `Hashable`, and the `Map` of `ChangeBuilder` holds only strings in these lists, so the hash of a `Number` (which includes the storage type, where `==` does not) does not matter. The new points for `Column.taskCount`, `Column.readyCount`, and `Task.comments` are right. The `pathCopy` comment: the implementer is right. `copy(of:named:)` calls `BoardNames.read` for each folder that has a copy and an existing directory, and that read IS the check of the name, so the board log is read for every such folder, not only for the one that matches. My finding of 11:29 was wrong on this point. The new comment is true. The finding is below.

- [x] `Tests/FoundationModelsKanbanTests/Derived/ReadinessCancelTests.swift:129` (`cancelledReadinessIsStillRight`) — The test does not prove its title ("gives the same blockers as a full walk"). The chain is a chain of DONE tasks with no cycle, so each task has no blocker: `full.blockers(ofTaskAt:)` is `[]` for each slot. A cancelled state that lacks a slot gives `[]` also with the old code (`blockers[slot, default: []]`) or with `?? []`. So the equality passes if the walk fallback of `Readiness.blockers(ofTaskAt:)` (`knownBlockers?[slot] ?? walk.blockers(...)`) is removed, and this fallback is the part that makes a cancelled answer right. Use a board where the tasks that the cancel skips have blockers: a dependency that is not done, and a cycle of done tasks (a done dependency that a walk comes back from), and check that the cancelled state gives the non-empty blockers. Also test the other path of `ReadinessCache.readiness`: a cache that holds a complete state, a change of the board, a cancel in `updated(to:)`; the cache must keep the OLD state (the `walkCount` and the next read of the old graph take it), and the next uncancelled read of the new graph must give the full blockers. Now only the path `computing:` has a test.


## Review Findings (2026-12-11 12:52)

Range a9e67535..12429f08 (test-only commit; no change under Sources). Fifth round. Found by reading the code. No build and no test ran. Checked and right: the board of `blockedBoard()` has a real blocker for each task but the first (open dependency; a cycle of two done tasks that a walk comes back from), `blockedTaskCount` 5 and `doneWalkCount` 2 are right, a cancel at point 3 skips 4 of 6 tasks and at least 3 of them have a blocker, so `cancelledReadinessIsStillRight` fails without the walk fallback of `Readiness.blockers(ofTaskAt:)`. The skipped task of `cancelledUpdateKeepsTheOldState` is task 3 or 4 (the order of a Set and a Dictionary is random), and each has the other as blocker, so that test also fails without the fallback. The result does not depend on the order.

- [x] `Tests/FoundationModelsKanbanTests/Derived/ReadinessCancelTests.swift:189` (`cancelledUpdateKeepsTheOldState`) — The test does not prove that the cancel is in the `updated(to:)` path. If `ReadinessState.updated(to:inBoard:reading:)` gave `nil` (the full computation, `ReadinessState(computing:)`), each check still holds: the full computation also has 2 points when it is cancelled at point 2 (`probe.derivationPointCount == updatePoint`), it is also not complete, so the cache keeps the old state (`walkCount` stays 2), and the next uncancelled read also adds 2 walks (the board has 2 walks in total, and `doneWalkCount * 2` is 4 in both paths). So a change that makes `updated` return `nil` for this board (the cycle, the index, a changed ref) keeps the test green, and the title and the comment "The change touches the two tasks of the cycle, and no other task" are not proven. Add a check that only the update path gives: for example a run with the cancel at `.max` that has `probe.derivationPointCount == 2` (the full computation has 6) and `state.walkCount == doneWalkCount` for `before.updated(to:...)` on this board, or a cancel at point 1 and `#expect(probe.derivationPointCount == 1)` with a state that keeps the blockers of the 4 untouched tasks (`state.blockers.count == 4`).

## Review Findings (2026-12-12 06:35)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified. 9 file(s) reviewed, 16 not reviewed.

> 14 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 14 file(s)

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledDocumentTests.swift:129` `reuse/reuse` — The new test builds a mutation document by hand with the same join-and-brace pattern as the existing `addTasks` constant, instead of parameterizing it. This is a near-match that was not extended, so the document shape now lives in two places and can drift. Generalize `addTasks` into a helper such as `static func addTasks(count: Int, selecting field: String = "title") -> String` and call it from both places. Keep `addTasks` as the default-argument instance so existing callers stay unchanged.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledDocumentTests.swift:369` `reuse/reuse` — The post-cancel 'after' addTask run is written inline here and again in CancelledRunTests. Two copies of the same test setup step will diverge. Move the 'after' run into one helper on `CancelledDocumentTests`, such as `static func runAfterCancel(on:observedBy:)`, and call it from both tests.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledDocumentTests.swift:376` `reuse/reuse` — The task-id filter `added.filter { id in id.contains("/task/") }.count == 1` is inlined here and repeated in CancelledRunTests. Counting task ids in a change event is a shared test operation that is written twice. Extract a helper such as `static func taskIDCount(in event: ...)` next to `KanbanGraphTests.object(named:in:)` and use it from both tests.
- [x] `Tests/FoundationModelsKanbanTests/Tool/CancelledRunTests.swift:139` `reuse/reuse` — This is the second copy of the 'after' addTask run, inlined with the same literal and arguments as CancelledDocumentTests. The duplicated setup step should be one shared helper. Call the shared 'after' helper proposed for CancelledDocumentTests.swift:369 instead of repeating the literal.
