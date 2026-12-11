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
position_column: doing
position_ordinal: '80'
title: 'defect: a cancelled request must stop its work and commit nothing after the cancel (main, then the app line)'
---
From the coordinator (swissarmyhammer-4e, 2026-12-11). A defect, no decision needed. Measured on the app line f2111393 (cards ^gfp091g ^240awrz ^g3249zc): `Task.cancel()` stops no slow call; each runs to its end and answers normally, and a cancelled mutation of 800 addTask commits all 800.

Do it on `main` first, then on the app line (branch `rewrite-gate-app`).

## Wanted
- [x] A cancelled request stops within about a second in each slow case: check for cancellation in the per-field and per-item loops and between the mutations of one document. Parts of the engine or of Extras that this package cannot reach go to Extras with the exact phase. (main: done; the unreachable phases are under "Items for Extras")
- [x] A cancelled mutation document commits nothing after the cancel is seen. State here what is kept of the fields that ran before it. The coordinator's reading: fields already committed stay, as for an error in the middle of a mutation document, and the answer says how many ran. If this store can do all-or-nothing for one document at no cost, say so, and the coordinator asks the user. (main: done)
- [ ] Tests: each of the seven slow cases with a cancel at one second ends in under two seconds; 800 addTask cancelled at one second commits fewer than 800 and reports the count. (main: partly, see "Measured on main"; app line: not started)
- [x] Estimate (no code), recorded here: what it takes for a person's change not to wait behind a model's document. The behaviour itself stays open until the user answers on the limit.
- [ ] The app line (branch `rewrite-gate-app`).

## How a mutation document commits (main) — QUESTION FOR THE USER
All fields of one document write to one working copy in memory. The store commits ONE time, one transaction, after the last field. No field commits on its own.

So **all-or-nothing is possible at no cost**: one check before the commit would make a cancelled document write nothing.

What is built now is the behaviour of an error in the middle of a mutation document today: the failed field keeps none of its patches, is `null` with its error, the later fields still run (each mutation field is nullable), and the commit writes the fields that did not fail. A cancel does the same: the fields before it are committed; the stopped field and each later field are `null` with `CANCELLED` and `extensions.mutationFieldsRan`.

A cancel that comes after the last mutation field ran stops no mutation field: all fields commit. The response has no error, unless a point in the selection of a result comes after the cancel (for example `timeline`); that field then gives `CANCELLED` with the count of all the fields.

**One case keeps nothing.** The engine can discard a run after the cancel and run the document again: a log of a board changed before the commit (the `BOARD_BUSY` retry), or the run asked for a related board that it did not have. Each field of the new run stops at its start: the count is 0 and nothing commits, also not the fields that ran in the discarded run. When the new run must read git or scan to load the related board, the cancel stops that read, and the answer is one `CANCELLED` error with the count 0.

## Measured on main (m5u1.local, one run each, scratch tests deleted)
Of the seven slow inputs, THREE are slow on main. The other four are refused at once with `DOCUMENT_TOO_LARGE`: 4,000 wrong names 0.04 s, 14,000 wrong names 0.08 s, one name of 1 MB 0.04 s, 10,000 unknown keys 0.002 s.

Cancel sent at 1.0 s. "total" is call start to return.

| case | before, debug (no cancel / after cancel) | after, debug (after cancel / total) | after, release (after cancel / total) |
|---|---|---|---|
| 100 fields read 10,000 ids | 22.6 s / 19.3 s | 2.8 s / 3.8 s (over 2 s) | 3.3 s / 4.4 s (over 2 s) |
| 1 MB string read by 100 fields | 20.8 s / 19.3 s | 0.12 s / 1.14 s | 0.07 s / 1.09 s |
| 400 aliased `__schema` reads | 9.4 s / 6.6 s | 7.8 s / 8.9 s (over 2 s) | 4.1 s / 5.3 s (over 2 s) |
| 800 `addTask` | 62.5 s / 66.4 s, all 800 committed | 1.07 s / 2.08 s, 319 ran and committed (a little over 2 s) | see below |

800 `addTask`, release: the 800 fields run in less than 1 s. A cancel at 0.4 s: 440 ran and committed, return at 1.0 s total. A cancel at 1.0 s: all 800 had run, so all 800 commit, return at 2.5 s total, no error. The commit (about 1.5 s) is not stopped.

## Items for Extras (this package cannot reach them)
1. GraphQL.swift executor has no cancellation check anywhere (`executeFieldsSerially`, `executeFields`, `completeListValue`).
2. Introspection fields, resolved by the engine, in the execution phase inside the board gate: 400 aliased `__schema` reads run to the end after a cancel (7.8 s debug, 4.1 s release) and return 43 MB.
3. Argument phase before each resolver (variable coercion of GraphQL.swift and the argument decode of Graphiti): 100 fields x 10,000 ids returns 2.8 s (debug) / 3.3 s (release) after the cancel. Tried here: a cancellation point in the decode of the `ID` scalar. The engine then gives `GRAPHQL_VALIDATION_FAILED`, not `CANCELLED`, and the time is still 2.0 s. Reverted.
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