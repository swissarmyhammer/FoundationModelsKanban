---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9kjazgm3njjpbfc26hmmj85
  text: |-
    ### Research (step 1 of the estimate on ^d6y9p5z)
    Verified in the code (main 5318fc20):
    - `BoardEngine.readSession()` exists: it gives `loggedSession`, one value: the session that the change log holds, with the cursor of the log. It changes only at `finishLogging()` (the end of the log write of an operation) and when the log gets a new cursor with no operation that logs. Until then a read gets the session from before the commit and the cursor from before the commit. It is used now for related boards whose gate a run does not hold (`relatedSessions(holding:)`).
    - A query run does not need the gate: `runCall` reads `readSessionHoldingGate()`, runs on a copy, and for a document with no patch `CommitSession.run` returns before any commit. But `runCall` then does `engine.replaceSession(with:)` on the (stale) copy: a gateless run must never do that.
    - Shared state that a query reads and that is NOT a value copy of the snapshot: (1) `ReadinessCache` (class, lock): it compares its inputs with the graph of each read, so it stays right for an old graph (it recomputes from the kept state). (2) `TaskSearch`: the catalog of one searcher that `page` replaces with the tasks of the view and then searches. With no gate, a commit (`updateSearch`) can replace the catalog between the two steps, so a search of an old snapshot would miss a task or rank a new title. Needs one lock for each search (`update` and the pair update+search).
    - All callers of `runField` are mutation resolvers (and the internal `patch` mutation). So a query document writes nothing; a test field that writes in a query document is the only way to a patch, and the run must then go to the gate (nothing is lost).
    - Operation kind: GraphQLGate of Extras selects the operation (name, or the only operation) and refuses a document with two operations of one name. Kanban parses the document again and selects the same way; only a selected `query` operation takes the snapshot path. A parse error, no selected operation, a mutation, or a subscription take the gate path as before.
    - `EventStamp.init` mints a txn ULID for each run, also for a query: a snapshot run does not keep the id source, so a later call does not continue after the ULIDs that a query minted.
    - ChangeFeed/ChangeLog: unchanged. A subscription start keeps the gate and reads `readSessionHoldingGate()` (state + newest cursor in one serial step); no commit runs while it holds the gate. The old cursor of a long query is as valid as any read cursor; the trim card ^w7qcgdy must treat the cursor of a query in flight as a read cursor.
  timestamp: 2026-12-11T22:07:20.084564+00:00
- actor: claude-code
  id: 01m9kkabe974dhgnkwqg686nhw
  text: |-
    ### implement — changed
    - evidence: Sources: KanbanGraph.swift (BoardAccess, access(ofDocument:), runInsideGate/runOnSnapshot, CallSurroundings, SerialGate.waitingCount), Commit.swift (CommitSession.runQuery), BoardGates.swift (QueryWrote), TaskSearch.swift (exclusion), BoardEngine.swift docs. Tests: QuerySnapshotTests (11), TaskSearchExclusionTests (1), KanbanGraphTests (one test moved to mutations, since two queries now overlap). Red before: 7 held-query tests timed out; exclusion test timed out; sneak test red with the fallback removed (mutation check). Full suite: `Test run with 2247 tests in 206 suites passed after 87.181 seconds with 4 known issues.` IntegrationTests: `Test run with 2 tests in 2 suites passed after 0.210 seconds.`
    - finding: a first ULID of each run is minted for a query too; a snapshot run does not keep the id source (no test needed a change for it).
    - next: review.
  timestamp: 2026-12-11T22:24:28.105747+00:00
- actor: claude-code
  id: 01m9n1trzzm895zv6061k7k27d
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD (38a7f935): 3 findings, 0 refuted — Sources/FoundationModelsKanban/Tool/Commit.swift:734, Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:1401, Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:1407
    - next: implementer removes the duplicated related-board load (runQuery/runReading) and the duplicated run setup (runOnSnapshot/runInsideGate), then re-review
  timestamp: 2026-12-12T11:57:20.767204+00:00
- actor: claude-code
  id: 01m9n1v1ejp3m4qnnjmea2fkfh
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — commit 38a7f935
    - test: green — 2247 tests passed, IntegrationTests 2 passed
    - commit: 38a7f935
    - review: findings — Commit.swift:734, KanbanGraph.swift:1401, KanbanGraph.swift:1407
  timestamp: 2026-12-12T11:57:29.426560+00:00
- actor: claude-code
  id: 01m9n2fnp9585890yh0d2e9cbd
  text: |-
    ### implement — changed
    - evidence: Commit.swift (loadInitialRelatedBoards shared by run and runQuery), KanbanGraph.swift (RunSetup + runSetup shared by runInsideGate and runOnSnapshot). Full suite: 2247 tests in 206 suites passed, 4 known issues, no compiler warnings. IntegrationTests: 2 tests passed (only a SwiftPM "missing creator for mutated node" build-system note for the mlx bundle).
    - next: review.
  timestamp: 2026-12-12T12:08:45.513648+00:00
- actor: claude-code
  id: 01m9n2k2gvwnxjgznnspbf3qp3
  text: |-
    ### review — clean
    - evidence: `review sha HEAD~1..HEAD` (e5187db9): 0 findings, 0 confirmed, 0 refuted. All 3 prior findings checked. Dead code checked by hand: `loadInitialRelatedBoards`, `RunSetup` (copy, held, surroundings, readRelated) and `runSetup` are each used.
    - next: none, task moved to done
  timestamp: 2026-12-12T12:10:36.955969+00:00
- actor: claude-code
  id: 01m9n2k76jn9w7ntnn4aqx5b4w
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — Commit.swift, KanbanGraph.swift (3 findings fixed)
    - test: green — 2247 passed, IntegrationTests 2 passed
    - commit: e5187db9
    - review: clean — 0 findings; task done
  timestamp: 2026-12-12T12:10:41.746577+00:00
position_column: done
position_ordinal: ffff9680
title: 'a person''s change must not wait behind a model''s document: step 1, run queries without the board gate'
---
From the coordinator (swissarmyhammer-4e, 2026-12-11): the user answered the limit question: no fixed time limit on a document; a cancel must stop the work (done: ^d6y9p5z). This card is step 1 of the estimate on ^d6y9p5z.

## Wanted
- [x] Step 1: a query runs without the board gate, on a consistent read of the board (`BoardEngine.readSession()`).
- [x] A person's write on another view no longer waits for a slow query on this view (`QuerySnapshotTests`, no clock).
- [x] Report what steps 2-4 still need (below).
- [x] Docs tell what really happens (divergence.md §59, README).

## What "consistent" means
A query reads, for each board, one state: the session that the change log of the board holds, with the cursor of the log, as one value. The value changes only after the changes of an operation are in the log. So a query never sees half of a commit. A query that started before a commit answers from its snapshot from first field to last, and its `cursor` is the cursor of that snapshot: `changes(after: cursor)` then gives the commit and each later change once. A query that starts after a write call returned sees the write. A subscription start keeps the gate and reads state and newest cursor in one step. A related board is read as its log holds it, when the run loads it; two boards are not one instant. A query holds no gate (current or related). A mutation holds the gates of the boards it commits to, as before. The operation kind comes from the selected operation after parse. A query run that keeps a patch runs again with the gate. The search has one lock per board (catalog update and search are one step).

## Steps 2-4 still needed
- Step 2 (3-5 days): a mutation document runs outside the gate and takes it only to commit; version check of the session so a stale copy never replaces a newer one; a rule for a model document that a person's writes starve (the limit the user answers). The file watcher apply and the search step wait at the gate too.
- Step 3 (2-3 days): `KanbanHost.publish` holds the gate while it waits for each view actor (also a busy one): a queue of change rounds per view, or the change log off the view actor; keep the log order (KANBAN-7).
- Step 4 (hours): make `gateRefusal` nonisolated (it reads only constants).
- Card ^w7qcgdy (trim of the change log) must treat the cursor of a query in flight as a read cursor.

## Review Findings (2026-12-12 05:54)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified. 8 file(s) reviewed, 14 not reviewed.

> 12 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 12 file(s)

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:734` `duplication/duplication` — `runQuery` repeats the initial related-board load of `runReading` verbatim: needs one shared helper. Done: `loadInitialRelatedBoards(with:)` in Commit.swift, called by `run` and `runQuery`.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:1401` `duplication/duplication` — `runOnSnapshot` repeats the setup and related-board closure of `runInsideGate`. Done: `RunSetup` and `runSetup(of:for:on:recordingWarningsIn:)` build copy, held gates, surroundings and the related-board loader once; both runs use them.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:1407` `reuse/reuse` — same duplication; one helper parameterized by session source and run vs runQuery. Done: same `runSetup` helper; the two runs differ only in the session read and the `run`/`runQuery` call.
