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

A cancel that comes after the last field changes nothing: all fields commit and the answer has no error.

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