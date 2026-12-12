---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9na1p9bvczcpcyjzg2k08aw
  text: |-
    ### implement — changed
    - Removed per-loop/query/derivation cancel points, cancellableField, derivation point, isComplete, point-only throwing variants, KanbanError.isCancel; kept per-mutation-field start check (CallCancellation.checkFieldStart), check before commit, CANCELLED + mutationFieldsRan. Texts: divergence §58, README, CallCancellation docs.
    - Deleted CancelledLoopTests, CancelledWriteTests, ReadinessCancelTests; CancelledDocumentTests/CancelledRunTests trimmed (dropped the discarded-run-for-related-board test: needs a mid-field trigger).
    - Hang found and fixed: reverse-patching restored TaskSearch.searchStep calling update(from:) which takes the gate the step holds (self-deadlock).
    - Tests: full suite 2226 tests / 203 suites green (26 s); IntegrationTests 2 tests green. 40 files, +271/-2168.
  timestamp: 2026-12-12T14:20:55.979945+00:00
- actor: claude-code
  id: 01m9na9n0gqbb7wx5sqrxxw8gd
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD, 6 findings: TaskMutations.swift:145, ChangeFilter.swift:43 (x2), TaskSearch.swift:121 (x2), KanbanHost.swift:1706. Dead-code check by hand: no leftover of checkPoint, derivationIsCancelled, reachedCancellationPoint, reachedDerivationPoint, isCancel (KanbanError), isComplete; KanbanCallObserver keeps only reachedFieldStart, used by CallCancellation and the test probe; the helpers of CancelledDocumentTests and CancelledRunTests are each used. Note for the implementer on KanbanHost.swift:1706: the removed code had the same skip (`guard Self.copy(...) != nil else { continue }`), so the prefilter does not change which folders reach `board(ofFolderAt:usedBy:)`.
    - next: implementer fixes the open items, then re-review.
  timestamp: 2026-12-12T14:25:16.816723+00:00
- actor: claude-code
  id: 01m9na9x20a6nptgxhf4a9vpq0
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 40 files, +271/-2168; TaskSearch.searchStep deadlock fixed
    - test: green — 2226 tests / 203 suites, IntegrationTests 2
    - commit: bd817dac (pushed)
    - review: findings — TaskMutations.swift:145, ChangeFilter.swift:43, TaskSearch.swift:121 (x2), KanbanHost.swift:1706
  timestamp: 2026-12-12T14:25:25.056345+00:00
- actor: claude-code
  id: 01m9nagx4nmhfsmw4ch47n29w1
  text: |-
    ### implement — changed (findings round 1)
    - TaskMutations.swift: `both` is now a `let` from `added.filter`, and `removedTags` (same accumulator cause) a `let Set(removed.map)`; both closures are `(name) throws(KanbanError)`, typed throws compiles (swift build green). Other `var`s in the file are mutated by subscript or are a mutating walk, not accumulators.
    - ChangeFilter.swift: `applied` calls `updates(of:readingNodesOf:)`; `keeps` variable removed, purged nodes use `keeps(purged:)`.
    - TaskSearch.swift: new private `indexTasks(of:)` (takes NO gate); `update(from:)` calls it inside `exclusion.run`, `searchStep` calls it directly inside the step that already holds the gate. No deadlock.
    - KanbanHost.swift:1706, why the finding does not hold as stated: the prefilter is not new. `git show 0f45fe59~1` has the identical `for folder in folders where Self.copy(of: folder.record.board, named: key) != nil`; ^d6y9p5z had changed it to `guard ... continue` and this card restored it, so the set of folders that reach `board(ofFolderAt:usedBy:)` is the same before and after. The rule is also not applied at two competing sites: `Self.copy(of:named:)` reads the board log live (`BoardNames.read`), the record only locates the copy. Resuming every paused folder and making the view a user of every folder on each key ref would be the behavior change (drop-the-prefilter option), so it stays. To remove the doubt in the code: the candidate selection is now one helper `candidateFolders(holding:)` (lazy, so the board log of a later folder is still not read after a match), the loop only refreshes candidates via `board(ofFolderAt:usedBy:)`, and the doc comment of `pathCopy` now states that a folder whose record has no copy with the name is not asked, and why. The existing test `keyResolvesThroughPausedRecord` (PlaceRaceTests) covers a paused folder matched and used by the view.
    - Tests: swift build --build-tests green; full suite 2226 tests / 203 suites passed (4 known issues, as before); IntegrationTests 2 tests passed. Run via /tmp/sah-build.
    - next: re-review. No commit, no push.
  timestamp: 2026-12-12T14:29:14.517973+00:00
- actor: claude-code
  id: 01m9najjffq6wrrmj6h2bsn6bx
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (checkpoint 22ebfd97): 0 findings, 0 confirmed, 0 refuted; 7 pairs attempted, 0 failed. All 6 prior findings checked.
    - next: task moved to done.
  timestamp: 2026-12-12T14:30:09.135753+00:00
- actor: claude-code
  id: 01m9najr088fmqwe3hb9rak3kq
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — 6 findings fixed in 4 files
    - test: green — 2226 tests / 203 suites, IntegrationTests 2
    - commit: 22ebfd97 (pushed)
    - review: clean — 0 findings; task done. Note: dead-code by hand was not redone in this round (the round before, bd817dac, found it clean).
  timestamp: 2026-12-12T14:30:14.792867+00:00
position_column: done
position_ordinal: ffff9c80
title: 'Cancel: basic cancel only — remove the per-loop cancellation points and their tests (user decision 2026-12-12)'
---
User decision, relayed by the coordinator (swissarmyhammer-4e): "Basic cancel only". Keep the cancel check between the changes (mutation fields) of one request and before the one commit; a cancelled request commits nothing; the answer reports how many fields ran (^d6y9p5z).

Remove: the per-loop `CallCancellation.checkPoint()` calls (20+ files) and the tests that only count them (Cancelled*Tests, CancelledLoopTests, ReadinessCancelTests and similar), and the texts about them (divergence §58, README, doc comments of CallCancellation). Keep the tests for the basic cancel. Order: after ^d6y9p5z is done.

## Review Findings (2026-12-12 08:21)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified.

- [x] `Sources/FoundationModelsKanban/GraphQL/TaskMutations.swift:145` `swift/immutability` — `both` is built by a `var` accumulator filled inside a `for ... where` loop with `both.append(name)`. The mutable array is live for the whole loop, so a reader must read the body to learn its final value. The rule asks for `map`/`compactMap`/`filter` here. Derive `both` as a `let` from `added`, e.g. `let both = try added.filter { name in removedTags.contains(try tag(named: name, includingTombstones: false, resolvingWith: resolver)) }`, and keep the `guard both.isEmpty` check after it. Check that the typed-throws `throws(KanbanError)` signature still compiles, because `filter` is `rethrows` and may widen the error type. If it does not, keep the loop and say why in a comment.
- [x] `Sources/FoundationModelsKanban/Observe/ChangeFilter.swift:43` `duplication/duplication` — `applied(to:readingNodesOf:)` re-implements the body of the existing `updates(of:readingNodesOf:)` (line 83-85), which is `updates.filter(test(over: view))`. The marked line `change.nodeUpdates.filter(keeps)` repeats that filter over the same `test(over:)` closure. The two copies can drift: a change to how updates are kept (for example the trash handling in `test(over:)`) would have to land in both places. Call the existing helper instead of repeating its body: `let updates = self.updates(of: change.nodeUpdates, readingNodesOf: view)`. Keep `keeps` only for the purged nodes, which use `keeps(purged:)`. Do not change `updates(of:readingNodesOf:)`, since it is unchanged and already shared.
- [x] `Sources/FoundationModelsKanban/Observe/ChangeFilter.swift:43` `reuse/reuse` — `applied(to:readingNodesOf:)` re-implements the per-update test that `updates(of:readingNodesOf:)` already provides. Line 43 filters `change.nodeUpdates` with the `keeps` test, which is the same operation as `updates(of:readingNodesOf:)` (line 84: `updates.filter(test(over: view))`). Two copies of the same keep-rule can drift apart. A change to how an update is tested (for example, the trash-showing rule in `test(over:)`) would have to be made in both places. Replace line 43 with `let updates = self.updates(of: change.nodeUpdates, readingNodesOf: view)`. This keeps one call path for the update test. The cost is that `test(over:)` is rebuilt once per change, which is negligible. Alternatively, have `applied` call the helper and compute `keeps` only for the purged nodes.
- [x] `Sources/FoundationModelsKanban/Search/TaskSearch.swift:121` `duplication/duplication` — The added line in `searchStep` repeats the body of `update(from:)` verbatim: `await searcher.update(items: view.liveTasks.map(NodeSearchItem.init(of:)))`. The comment says it is "the same as ``update(from:)``", so the two copies must stay in step by hand. If the item mapping or the update call changes in one place and not the other, the search step will index different tasks than the update path does. This is a same-file copy of a call expression, not a language-forced shape, so the carve-outs do not apply. Extract a private helper, for example `private func indexTasks(of view: BoardView) async { await searcher.update(items: view.liveTasks.map(NodeSearchItem.init(of:))) }`, and call it from both `update(from:)` (inside the `exclusion.run` closure) and from `searchStep`. Delete the inline copy in `searchStep`. The change touches only this file, so the fix stays inside the change.
- [x] `Sources/FoundationModelsKanban/Search/TaskSearch.swift:121` `reuse/reuse` — The added line in searchStep repeats the body of update(from:) (line 50) and runs the same catalog replacement, `searcher.update(items: view.liveTasks.map(NodeSearchItem.init(of:)))`. The only difference is that update(from:) wraps it in `exclusion.run`. Two copies of the catalog-building expression can drift apart, for example if the item mapping changes in one place only. Extract the ungated part into one private helper, for example `private func replaceCatalog(with view: BoardView) async { await searcher.update(items: view.liveTasks.map(NodeSearchItem.init(of:))) }`. Have update(from:) call it inside `exclusion.run(inSlot:)` and have searchStep call it directly. The single expression then lives in one place.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1706` `completeness/invariant-propagation` — The new prefilter `for folder in folders where Self.copy(of: folder.record.board, named: key) != nil` decides which folders to check from the stored record, and only calls `board(ofFolderAt:usedBy:)` for folders that pass. The doc comment above (lines 1684-1686) says every match goes through `board(ofFolderAt:usedBy:)` so that the session view becomes a user of the folder, a paused folder starts its watch and compares its files first, and a folder whose repo changed reads git again. A folder whose stored record lacks the key is now skipped without any of that. So a paused folder is never watched and compared, and a folder whose repo changed since the record was written is never re-read, and a copy added to git since the record was written is missed. The prefilter applies the name rule at one site and bypasses the refresh the rest of the function relies on. Either drop the prefilter and keep the loop calling `board(ofFolderAt:usedBy:)` for every folder in sort order, or confirm that `FolderBoard.copy` in the record is kept current for paused folders and repos. If the prefilter stays, add a test where a paused folder, or a folder whose repo gained the board name after the record was written, is still matched and used by the calling view.
