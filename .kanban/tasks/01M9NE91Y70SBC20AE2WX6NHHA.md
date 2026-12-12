---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nfanyjvqkkv0rsmt9nykra
  text: |-
    ### implement - changed
    - SubscriberPosition (ChangeLogBound.swift) now moves over changes the filter leaves out: the feed calls appended(through:) after each log append; the relay's where-closure counts kept changes (PositionRun.keep), the relay marks delivery (PositionRun.delivered, also for a nil event), and the run arms after changes(after:) registered (so replay-kept changes hold). Only existing Extras API used (ChangeLog.append entry cursor, ChangeLogPosition, dropEntries).
    - RED: ChangeLogBoundTests narrow-filter test failed (RESYNC not given; log held). GREEN after fix. New SubscriberPositionTests (11 unit tests, no waits).
    - holdLog replaced by ChangeCursorTests.holdLog(on:boardAt:) = ChangeFeed.holdRead(at:) via graph.host.engine; ChangeLogBoundTests/ChangeFeedTests holder tests converted or removed (two live-holder tests duplicated read-hold tests). README bullet and divergence 60 narrow-filter bullet dropped, 60 bound/tests text updated.
    - Root suite 2225 tests passed (4 known issues pre-existing), IntegrationTests 2 passed, zero warnings.
    - Note: test class ReadHold in BoardFolderProofTests shadows the production ReadHold; tests qualify FoundationModelsKanban.ReadHold.
  timestamp: 2026-12-12T15:53:13.426228+00:00
- actor: claude-code
  id: 01m9nfn9dar1w15pk6vcyc5d7h
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD: engine 2 findings (ChangeFeed.swift:461, ChangeLogBoundTests.swift:37) plus 3 by hand (ChangeLogBound.swift:70 set() keeps the old run alive in moveSubscribers; ChangeLogBoundTests.swift:75 feed-level coverage lost; line length at ChangeFeed.swift:109, ChangeLogBound.swift:82, ChangeLogRestartTests.swift:19). Checked and sound: keep() runs inside ChangeLog.append/changes under the log actor before append returns, so appended() never settles over an uncounted kept change; replay counts before arm; stale-generation calls are no-ops; README and divergence no longer mention the leak; no dead code (advance(to:) has no callers left).
    - next: implementer fixes the open items, then re-review.
  timestamp: 2026-12-12T15:59:01.034343+00:00
- actor: claude-code
  id: 01m9nfnm5jwa9y6pdpgp1dfcbw
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — SubscriberPosition/PositionRun, SubscriberPositionTests, resume tests hold with holdRead, README + divergence §60
    - test: green — root 2225 tests (4 known issues), IntegrationTests 2
    - commit: 2657988b (pushed)
    - review: findings — ChangeFeed.swift:461, ChangeLogBoundTests.swift:37, ChangeLogBound.swift:70 (generation not bumped in set(_:)), ChangeLogBoundTests.swift:75 (no feed-level tests), line length ChangeFeed.swift:109, ChangeLogBound.swift:82, ChangeLogRestartTests.swift:19
  timestamp: 2026-12-12T15:59:12.050371+00:00
- actor: claude-code
  id: 01m9ng31yq64b2qw47qwgvd6y1
  text: |-
    ### implement - changed
    - 1 ChangeFeed.subscribers(ownedBy:) takes an optional owner; liveSubscribers calls it.
    - 2 ChangeLogBoundTests.read(after:of:filteredBy:ownedBy:) is the one helper; subscribeKeepingNothing removed.
    - 3 SubscriberPosition.set bumps generation. RED first: two new SubscriberPositionTests (run replaced by set does not deliver / does not arm) failed with the bump removed, green with it.
    - 4 Feed-level tests (ChangeLogBoundTests): kept change holds the log until its event; replay-kept change holds; owner finish and reader cancel each release the cursor (log drops). Needed a stall: new RelayObserver protocol (prevailing test-observer pattern) with ChangeFeed.init(observingRelaysWith:) and a beforeEachEvent hook in SubscriberRelay; test RelayHold gates one owner. Mutation: with run.keep() removed, the two hold tests fail (RESYNC_REQUIRED); restored.
    - 5 Lines over 120 fixed in the three named files and the other Swift files the commit touched (ChangeCursorTests, ChangeLogBoundTests, QuerySnapshotTests); none over 120 in changed Swift files now.
    - Root suite 2231 tests passed (4 known issues pre-existing), IntegrationTests 2 passed, no Kanban warnings.
  timestamp: 2026-12-12T16:06:32.151134+00:00
- actor: claude-code
  id: 01m9ng5ym7ft1j54bkxee0j679
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD: 0 findings (2 refuted). All 5 prior items verified fixed and checked: liveSubscribers now calls subscribers(ownedBy: nil); read(after:of:filteredBy:ownedBy:) generalized; SubscriberPosition.set bumps generation, with two SubscriberPositionTests; four feed-level tests via RelayObserver/RelayHold (gate.waitForArrival, no sleeps); long lines wrapped, no line over 120 in changed Swift files. RelayObserver hook: optional, nil is a no-op, same pattern as BoardLoadObserver. No dead code found by hand.
    - next: none
  timestamp: 2026-12-12T16:08:07.047906+00:00
- actor: claude-code
  id: 01m9ng67efv1280b8yc70g4pgw
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — generation bump in SubscriberPosition.set, feed-level tests with RelayObserver hook, shared helpers, long lines wrapped
    - test: green — root 2231 tests (4 known issues), IntegrationTests 2
    - commit: f7f4b727 (pushed)
    - review: clean — 0 findings; task done
  timestamp: 2026-12-12T16:08:16.079016+00:00
position_column: done
position_ordinal: ffffa380
title: 'A subscriber with a narrow filter holds the change log: advance its cursor over the changes that its filter leaves out'
---
Found while porting ^w7qcgdy (divergence.md §60). The cursor of a subscriber (SubscriberPosition) moves only with an event that its stream gets, and ChangeLog delivers to a subscriber only the changes that its filter keeps (the `where:` closure gets the event, not its cursor). So a subscriber whose filter leaves out each change holds the cursor of its start, and the bounded change log keeps every change after it until the subscriber leaves: unbounded growth for as long as such a subscriber lives (the gap that the bound was to close, for one filtered client).\n\nNeeded: advance the cursor of each live subscriber over the changes that its filter excludes, at each append (the feed knows the filter result of each change: ChangeFeed.startRelay's closure and ChangeFilter.applied), in order with the deliveries of its stream (a change that the filter keeps but the relay has not yet yielded must still hold). Test: a subscriber with a filter that keeps nothing lets the log drop (a resume from before the changes gives RESYNC_REQUIRED) with no other subscriber and no read in flight. Then drop the 'narrow filter holds' bullet of divergence.md §60 and README 'Watch changes', and the holder in the tests (ChangeLogBoundTests.holdCursor, ChangeCursorTests.holdLog) needs another way to hold a cursor (for example a subscriber that has a filter that keeps each change and that the test does not read: its position moves at the yield, so use a read hold, ChangeFeed.holdRead(at:)).\n\nDepends on ^w7qcgdy.\n\n## Review Findings (2026-12-12 09:53)\n\n> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified.\n\n- [x] `Sources/FoundationModelsKanban/Observe/ChangeFeed.swift:461` `reuse/reuse` — `liveSubscribers` repeats the lock-and-open-state guard of `subscribers(ownedBy:)` but without the owner filter. The existing function is a near-match that was not extended, so the same `state.withLock` / `.open` pattern now appears twice in the class. Parameterize the existing lookup so the owner is optional (`nil` returns all subscribers), then have `liveSubscribers` call it. Or extract a single private accessor over the open subscriber table that both functions use.\n- [x] `Tests/FoundationModelsKanbanTests/Observe/ChangeLogBoundTests.swift:37` `reuse/reuse` — `subscribeKeepingNothing(of:)` duplicates the body of the existing `read(after:of:)` helper in the same file, differing only in the filter and the owner. The near-match was written as a parallel copy instead of being generalized, so the two helpers can drift apart. Generalize `read(after:of:)` to take the filter text and owner, with defaults `nil` and `readerOwner`, and have `subscribeKeepingNothing` call it with `noBoardChange` and `narrowOwner`. Alternatively, keep both as one-line wrappers over a single parameterized helper.\n- [x] `Sources/FoundationModelsKanban/Observe/ChangeLogBound.swift:70` `correctness/stale-run` — `SubscriberPosition.set(_:)` resets `held`, `newest`, `pending` and `isArmed` but leaves `generation` unchanged, so it does not retire the run that came before. `ChangeFeed.moveSubscribers(ownedBy:to:)` calls `set` on the new feed while the old `SubscriberRelay` still reads the old feed's log (it stops only at `relay.start` inside `startRelay`). An old-run `delivered(at:)` between `set` and `beginRun()` passes the generation check, stores a cursor of the old log's epoch in `held`, and `settle()` can then never move it (`isAtOrBefore` gives nil across epochs), so the moved subscriber's position never advances in the new feed. Make `set` bump `generation` (as `beginRun()` does) so a run that `set` replaced neither counts nor delivers, and add a SubscriberPositionTests case: a run begun before `set` that calls `delivered(at:)` or `keep()` after `set` moves nothing.\n- [x] `Tests/FoundationModelsKanbanTests/Observe/ChangeLogBoundTests.swift:75` `tests/coverage-lost` — this commit deletes `oldLiveCursorKeepsLaterChanges` (a live subscriber's cursor keeps the later changes) and `lastSubscriberLeavingDropsEachChange` (a subscriber that leaves releases its cursor), and the replacements are `SubscriberPositionTests`, which call `keep()`, `appended(through:)` and `delivered(at:)` by hand. No test at feed level proves that the wiring holds: that `ChangeFeed.append` calls `appended` for each live subscriber after each log append, that `startRelay`'s closure calls `run.keep()` for a change that the filter keeps (so a subscriber with a keeping filter whose relay has not delivered yet holds the log), that a subscriber that leaves releases its cursor, and that a replay of a resume with a kept change holds the cursor until the relay read it. Remove either call from the feed and every test still passes except the narrow-filter test. Add feed-level tests for each of these (a subscriber with a keeping filter holds the log until its event; a leaving subscriber lets the log drop; a resume whose replay has a kept change holds), using the signals the existing feed tests use, no waiting.\n- [x] `Sources/FoundationModelsKanban/Observe/ChangeFeed.swift:109` `clarity/line-length` — the added doc lines run to 157 characters (the file wraps at 120). Re-wrap the paragraph. The same cause is on `Sources/FoundationModelsKanban/Observe/ChangeLogBound.swift:82` (121 characters: the `guard isArmed, pending == 0, ...` line of `settle()`) and `Tests/FoundationModelsKanbanTests/Observe/ChangeLogRestartTests.swift:19` (125 characters: the doc line that names `holdLog(on:boardAt:)`). Wrap each at 120.\n