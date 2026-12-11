---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h4v9yym405ragyt2mmxk5y
  text: |-
    Research (HEAD fa6a7960):

    - Already gone: `LoadRecorder.waitForLoadStart()` waits at the local `TestGate` of the test target, and each async wait of that gate now ends at `FolderEventWait.timeLimit` with an issue. So a missed load start records an issue, the test releases the hold, and it does not hang. Only its docs still say "no time limit". The same holds for each wait at a local `TestGate` (all `waitForArrival` calls in PlaceRaceTests, UnheldBoardTests, BoardFolderProofTests; `ReadHold`; `WatchStepGate`; `HeldConsumer`).
    - Still open: `FolderWatchTestSupport.TestGate.waitForArrival()` (FolderWatch 3421ef56) has NO time limit; only a cancel ends it. KanbanHostTests uses it in `loadStartsWhileWatcherStartWaits` and `overlappingScansStartEachPlaceOneTime` with no limit (`hostHoldsOneStream` already wraps it in `withinTimeLimit`).
    - Still open: `await task.value` / `.result` in the held-start tests (KanbanHostTests, PlaceRaceTests, UnheldBoardTests) have no second end, and calls made while the start is held (`host.release`, `host.retire`) too. Existing bounded helpers: `HostTasksTests.requireValue/requireEnd/requireClose`.
    - Note: `FolderEventWait.withinTimeLimit` cannot bound `await task.value` (the task group waits for the child, and that await ignores the cancel). `ReadmeExamplesTests.cancelEndsLoopOfFolderStream` has this defect.
    - Watch tests with unbounded stream reads: BoardFolderChangesTests `cancelStopsWatcher`, `hostCloseEndsStream`. BoardWatcherTests, BoardWatchTests, BoardFolderProofTests, ScanRecorder and UnreadableBoardRecorder waits are already bounded.
  timestamp: 2026-12-10T23:33:06.142455+00:00
- actor: claude-code
  id: 01m9h52m0k5yapg6eeyt7yqqr5
  text: |-
    Implementation:

    - New test helper `FolderWatchTestSupport.TestGate.requireArrival(of:at:within:)` (FolderEventWait.swift): the wait at a FolderWatch gate with `FolderEventWait.timeLimit`. New test in FolderEventWaitTests (RED: no member `requireArrival`).
    - `loadStartsWhileWatcherStartWaits`: bounded arrival wait, `requireValue` for the session, `requireClose` for the host. `waitForLoadStart()` already had its second end (the limit of the local gate); the docs now say so and the gate has a name. The hold is released before each await that needs the watcher.
    - `overlappingScansStartEachPlaceOneTime`: the same. `hostHoldsOneStream` was already bounded; it now uses the helper.
    - `closedEngineDoesNotWaitForMovedConsumer`: the poll with no deadline is replaced by `requireValue(of: adoption)`.
    - PlaceRaceTests (3 held-start tests) and UnheldBoardTests (3 held-start tests): each task result, each call made while the start is held, and the host close have a limit.
    - BoardFolderChangesTests `cancelStopsWatcher`, `hostCloseEndsStream`; ReadmeExamplesTests `cancelEndsLoopOfFolderStream` (its limit did not work: it wrapped `await task.value`); ScanCacheTests `startTwoCalls` poll.
    - No new number, no new sleep. Waits outside this scope are on a new card.
  timestamp: 2026-12-10T23:37:05.811400+00:00
- actor: claude-code
  id: 01m9h52nfrbbfedq9x8pbgay4n
  text: |-
    ### implement — changed
    - evidence: 9 files under Tests/FoundationModelsKanbanTests — CrossRepo/ScanCacheTests.swift, Observe/BoardFolderChangesTests.swift, Observe/FolderEventWait.swift, Observe/FolderEventWaitTests.swift, ReadmeExamplesTests.swift, Tool/KanbanHostTests.swift, Tool/PlaceRaceTests.swift, Tool/StreamEndSignal.swift, Tool/UnheldBoardTests.swift
    - next: test
  timestamp: 2026-12-10T23:37:07.320655+00:00
- actor: claude-code
  id: 01m9h52pnf4xggmjsfty2cp2sd
  text: |-
    ### test — green
    - evidence: `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all SAH_REMOTE_HOST=m5u1.local /tmp/sah-build-remote swift test`, exit 0: "Test run with 2178 tests in 194 suites passed after 71.015 seconds with 4 known issues." (the 4 known issues are the expected ones of `withKnownIssue` tests: 3 in TestGateTests, 1 in the new test)
    - next: commit
  timestamp: 2026-12-10T23:37:08.527594+00:00
- actor: claude-code
  id: 01m9h52tvedg9hmmmfb9z6bxjk
  text: |-
    ### commit — changed
    - evidence: b5a90ff2 on main (not pushed)
    - next: review
  timestamp: 2026-12-10T23:37:12.814734+00:00
- actor: claude-code
  id: 01m9kajwx7gk0j7wyjvarhtfke
  text: |-
    ### review — clean
    - evidence: range fa6a7960..a43b2550 (b5a90ff2), read by hand, no build, no review engine.
    - Second end: each held-start wait ends by a limit. FolderWatch gates use `requireArrival(of:at:within:)`. Local `TestGate` waits end at `TestGate.limit`. Task results, the host close, `release` and `retire` use `HostTasksTests.requireValue/requireEnd/requireClose`. `waitForLoadStart()` has its second end in the local gate (named "the start of a file load").
    - Named source: the limit is `FolderEventWait.timeLimit` (60 s, documented with task ^4p9q125). `TestGate.limit`, `ends(_:)` and `requireArrival` default to it. The only short limit is `FolderEventWaitTests.shortLimit`, a named constant of the tests of the wait.
    - No duplicates: one new helper per kind (`requireArrival`, `requireRelease` used twice). The old inline `withinTimeLimit` blocks were replaced by the helper.
    - Release before await: `loadStartsWhileWatcherStartWaits` and `overlappingScansStartEachPlaceOneTime` release the FolderWatch gate before the task await, and keep `defer { release() }` for a thrown `requireArrival`.
    - Other held-start tests (KanbanHostTests, PlaceRaceTests, UnheldBoardTests, BoardFolderChangesTests): the remaining `waitForArrival()` calls are on local gates with a limit.
    - Docs: the changed doc comments match the code (`waitForLoadStart`, `StreamEndSignal`, `requireArrival`). The new test proves the gate issue at the limit.
    - Left out by order: the unlimited waits of card ^c8sf799.
  timestamp: 2026-12-11T19:51:50.951939+00:00
- actor: claude-code
  id: 01m9kak6etyk06hq89nw2fa0vg
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — requireArrival, requireValue, requireEnd, requireClose in 9 test files
    - test: green — "Test run with 2178 tests in 194 suites passed after 71.015 seconds with 4 known issues."
    - commit: b5a90ff2, a43b2550 (pushed with main e2d1b42b)
    - review: clean — by reading; card in done
  timestamp: 2026-12-11T19:52:00.730369+00:00
position_column: done
position_ordinal: ffff9380
title: 'Test loadStartsWhileWatcherStartWaits: a second end for waitForLoadStart'
---
From FolderWatch's owner (2026-12-09): `KanbanHostTests.loadStartsWhileWatcherStartWaits` hung once in `await recorder.waitForLoadStart()`, which waited for the watcher that a held start blocked (the start runs on the FolderWatcher actor queue at FolderWatch ≤ 3256d473/bffb8f4), while the test still held the TestGate. FolderWatch will soon end a held TestGate when the test lets go of it, but that alone does not save this test. Do: release the hold BEFORE any await that needs the watcher, and give `waitForLoadStart()` a second end of its own (for example the end of the load task or the stop of the host), so a missed event fails the test instead of hanging it. No sleep or time limit without a named source. Check the other held-start tests (KanbanHostTests and the watch tests) for the same shape.