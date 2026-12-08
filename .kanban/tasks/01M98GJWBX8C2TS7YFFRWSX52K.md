---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98xtt2jt5d2qzv0ekpt82j2
  text: |-
    Coordinator, 2026-12-07: this card is NEXT after card 5 (^szx2afe), before cards 6 and 8.

    - Read ^82cjrrr as a possible PRODUCT defect, not only a test fault. In a run, the change with the stamp of a write did not come in 71 s, so a subscriber of a board can miss a change for an unlimited time ("the board shows old data"). FolderWatch and AgentViewKit had the same picture today:
      - a watch that was never proved and never failed (a timer that did not start again after one order of events);
      - a read that ran before the watch was armed.
    - FolderWatch `main` 19fddd1:
      - `watch` comes before the first read, and each batch reads again;
      - `.live`, `.eventsLost`, `.markerRefused` and `.folderAppeared` read all;
      - `GivenFolderEvents` is for tests;
      - `waitingForFolder` is for a board folder that does not exist yet.
    - Write FIRST the test that the old code must fail: a write whose file event is lost, or comes before the watch is armed, and the subscriber still gets the change (from the proof batch).
    - Examples to read: AgentViewKit `StatusLineModel` and `StatusLineWatchTests`, Skills b8536c0, Rules 08335bf.
    - Open point: FolderWatch has no default grouping latency yet; a measurement at low load decides it. Keep our 0.05 s, with a comment that names that open point.
  timestamp: 2026-12-07T18:56:34.386094+00:00
- actor: claude-code
  id: 01m98zqwam5emyv4zshjhdxh4m
  text: |-
    Update from the coordinator (2026-12-07): use FolderWatch `main` d221fb6.

    - `FolderWatcher()` works with `FolderWatcher.defaultGroupingLatency`: 22 ms, from a stored measurement. The value can change, so use it only by its name.
    - Our 0.05 s goes away. The kit or the host gives the one watcher (a `FolderWatcher` parameter). A watcher that Kanban makes itself is `FolderWatcher()`.
    - This replaces the earlier note "keep our 0.05 s with a comment".
  timestamp: 2026-12-07T19:29:55.540855+00:00
- actor: claude-code
  id: 01m99cajcnf8wwavscqkx5fxjd
  text: |-
    Lane C (worktree lanes/C, branch lane/rwsx52k) picked up the card. Research:
    - FolderWatch origin/main 6473c56 is the pin. Public: FolderWatcher(events:groupingLatency:clock:logger:) with default `defaultGroupingLatency`, watch(_:) -> WatchedFolder(folder, changes: AsyncStream<FolderChanges>), states/stateChanges(), static eventPath(of:)/folderURL(ofEventPath:), FolderWatchState (+ waitingForFolder), FolderMarkerFailure, FolderWatchError; test support GivenFolderEvents/QuietFolderEvents/GivenClock/TestGate.
    - The package BatchSink puts the watched folder (FSEvents form, end slash) into the paths when compareReason != nil; a second watch of a folder that is live already gets NO .live batch (markerTargets skips live paths, the stream does not change). So compareEachFile() is not redundant for BoardEngine (async-let load runs with the watch) nor for the host (git read before the watch).
    - Kanban receivers compare with URL.canonicalPath (realpath + no /private), which already matches the FSEvents form; WatchedPlace keeps a realPath that FolderWatcher.eventPath(of:) replaces.
    - Kanban's own test TestGate has waitUntilReleased() and an arrival wait over EventLogTests.waitUntil; it is a general test helper (not a watcher copy), so it stays; the package TestGate is used where a fake needs it.
    - Public Kanban types that are copies: FolderWatchState, FolderMarkerFailure (both move to FolderWatch).
  timestamp: 2026-12-07T23:09:50.869552+00:00
- actor: claude-code
  id: 01m99cyp9jr80g5jvgbwj65nkt
  text: 'Implementation written (not yet built): Kanban FolderWatch/ folder removed; BoardWatcher wraps a WatchedFolder (batches: AsyncStream<FolderChanges>, compareEachFile yields [watched.folder] with .eventsLost); `FolderChanges.paths(comparingEachFileOf:)` reads compareReason and appends the receiver''s own URL of the watched dir; BoardWatch and BoardFolderFeed are the two readers of the reason; KanbanHost(configuration:watchingWith:) + public `folderWatcher`, `shared` uses `FolderWatcher()`; HostConfiguration.folderEvents removed; WatchedPlace.realPath -> eventPath from FolderWatcher.eventPath(of:). Tests: shared test watcher `FolderWatcher.testHosts` over `GivenFolderEvents.shared` (extensions in Tests/.../Observe/SharedFolderEvents.swift); per-test watchers `FolderWatcher(events:)` for own fakes. Point 5 choice: keep watch -> load -> compare everywhere (a second watch of a live folder gets no .live batch; the feed''s first compare is also its first iCloud conflict check of each file, which runMerge tests rely on).'
  timestamp: 2026-12-07T23:20:50.226024+00:00
- actor: claude-code
  id: 01m99gyv2stb07gy8bpd8zqnt2
  text: |-
    ### implement — changed
    - evidence: lane/rwsx52k 0257b51 (pushed; subject says work in progress, but it holds the whole change). Pin FolderWatch 6473c56. `swift build --build-tests` clean (no warning in Kanban sources); filtered `swift test --filter 'BoardWatcherTests|BoardFolderChangesTests|BoardFolderProofTests|BoardWatchTests|KanbanHostTests|CanonicalPathTests|TestFolderRootTests|ScanChangeTests|ScanCacheTests|CollectBoardsTests|BoardSnapshotTests|KanbanGraphTests|FolderEventWaitTests|ManifestTests'`: 169 tests in 14 suites passed.
    - IntegrationTests/Package.resolved: the folderwatch pin was added by hand, because `swift package resolve --package-path IntegrationTests` fails in a worktree folder named `C` (its path dependency `..` gets the identity `C`). Its originHash is not updated; the main checkout's resolve updates it.
    - next: full run by the main session after the merge, then /review.
  timestamp: 2026-12-08T00:30:49.433586+00:00
- actor: claude-code
  id: 01m99hhd9cf187jga04dg8acda
  text: |-
    ### review — findings
    - evidence: `review sha c3273e9..0257b51` (counts: 5 findings, 5 confirmed, 3 refuted; 2 of the 5 dropped because they are on `FolderWatchState.swift`, a file that the commit deletes — the MCP review runs in the main checkout, not in lanes/C). 6 open items: BoardWatcherTests.swift:81, KanbanHostTests.swift:442, KanbanHostTests.swift:459 (engine); BoardWatcher.swift:119, BoardWatcher.swift:17, KanbanHost.swift:1270 (checks the coordinator asked for).
    - checks that passed: one `FolderWatcher()` in `KanbanHost.shared` with the default latency by name, no Kanban number for the latency; no watcher code of Kanban's own remains (FolderWatch/ folder and fakes gone, no FolderStreams/BatchSink/EventRouter name in Sources or Tests); order watch -> load -> compare kept in BoardEngine, BoardFolderFeed, path-ref and bare-board watches; `close()` ends only the watches of the host (test closeKeepsWatchesOfOtherHost); each removed test rule maps to a FolderWatch test, or to a Kanban test (letter case: BoardWatcherTests.otherLetterCaseGetsEvents; load-before-proof: BoardFolderProofTests.changeBeforeProofIsFound), except the recent-id rules, which the package dropped on purpose; the tests use fakes and the named FolderEventWait limit.
    - IntegrationTests/Package.resolved: the pin matches the root pin (6473c56). A stale originHash does not fail a build: SwiftPM resolves again and rewrites the file. CI (swissarmyhammer/workflows swift-ci.yaml) runs plain `swift build --build-tests` / `swift test`, with no `--force-resolved-versions`. Resolve in the main checkout after the merge and commit the file if it changes.
    - next: fix the 6 items, then /review again.
  timestamp: 2026-12-08T00:40:57.900718+00:00
- actor: claude-code
  id: 01m99nmpjgpzbdr5sg3qwa1rgw
  text: |-
    ### implement — changed
    - evidence: lane/rwsx52k cc7499b, one commit on origin/main 1bf7c36 (rebased over 41da86a lane B and 1bf7c36 Trash names; no conflict; lane B's changes(afterBoardPaths:) logic and its tests kept, its tests already on the package fake). Filtered run (BoardFolderProofTests, BoardFolderChangesTests, BoardStampTests, BoardWatcherTests, BoardWatchTests, KanbanHostTests, CanonicalPathTests, TestFolderRootTests, ScanChangeTests, ScanCacheTests, CollectBoardsTests, BoardSnapshotTests, KanbanGraphTests, FolderEventWaitTests, ManifestTests): 181 tests in 15 suites passed; build has no warning in Kanban sources.
    - Findings: (1) true, FolderWatch BatchSink.swift:34 adds the folder; `paths(comparingEachFileOf:)` removed, receivers use `batch.paths`; test replaced by `compareBatchHoldsWatchedDirectory` (a `.live` batch from GivenFolderEvents, `log.holdsBoardDirectory` finds its last path). (2) `repeatedEventAppliesOnce` (engine, BatchRecorder) and `repeatedEventGivesOneChange` (feed); a sentinel after the two events is the gate (batches are serial). (3) one generic `hasBatch(in:holding:)` over a `ChangedPathBatch` protocol. (4) `SharedWatcherHosts` helper. (5) HostConfiguration doc corrected.
    - next: full run by the main session, then /review.
  timestamp: 2026-12-08T01:52:40.016095+00:00
- actor: claude-code
  id: 01m99nwt6n0tck83bshfzvwgkg
  text: |-
    ### commit — changed
    - evidence: on main at cc7499b, a fast-forward from 1bf7c36: "refactor(observe)!: the board watch uses the FolderWatch package, one watcher for each process". It is one squashed commit with the 6 findings of the review of 0257b51, all fixed: the shared rule of FolderWatch's `BatchSink` in place of our `paths(comparingEachFileOf:)`; tests that a repeated path gives one change; one `hasBatch` helper; one `SharedWatcherHosts` helper; the `HostConfiguration` doc.
    - full run in the lane worktree at cc7499b: 2071 tests in 177 suites passed. The count is lower than before because Kanban's own watcher tests are gone; FolderWatch covers those rules.
    - `IntegrationTests/Package.resolved`: a resolve in the main checkout gives no change.
    - next: done.
  timestamp: 2026-12-08T01:57:05.877551+00:00
position_column: done
position_ordinal: ffe180
title: Use the FolderWatch package in place of Sources/FoundationModelsKanban/FolderWatch/
---
Request of the coordinator (2026-12-07). Do it after the pages (cards 2, 4) and the tool (card 5).

The shared folder watcher is a package of its own: `swissarmyhammer/FolderWatch` (private, `origin/main` c72aa20, 36 tests, each through a seam). `.package(url: "git@github.com:swissarmyhammer/FolderWatch.git", branch: "main")`, products `FolderWatch` and `FolderWatchTestSupport`.

API: `FolderWatcher(events:groupingLatency:clock:logger:)`, where `groupingLatency` is REQUIRED (our 0.05 s has no measurement: say that in the code); `watch(_:) -> WatchedFolder` with `changes: AsyncStream<FolderChanges>`; `FolderChanges { paths, compareReason }` with `.live`, `.eventsLost`, `.markerRefused`; the states; the seam `FolderEventService`; the fakes `GivenFolderEvents`, `QuietFolderEvents`, `GivenClock` and `TestGate` in the test support.

Differences from our code:
- A batch tells WHY it asks for a compare. Our receivers now take the folder itself in the paths as "compare all"; each receiver must read `compareReason`.
- There is no list of recent event ids, so a path can come two times. We said that no receiver gives a wrong result.
- The paths have the FSEvents form (`/private/var/...`). Use `FolderWatcher.eventPath(of:)` to compare.

Work:
- Replace our five files and their tests with the package.
- Keep the `KanbanHost` API for the state of each watched folder.
- Take a `FolderWatcher` as a parameter, so that a host can share one.

## Review Findings (2026-12-07 18:31)

> Scope: `review sha c3273e9..0257b51` — reviewed the diffs only — lines this change added or modified. 33 file(s) reviewed, 4 not reviewed.

> 4 file(s) not reviewed — no validator matched:
> - `IntegrationTests/Package.resolved` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Observe/SharedFolderEvents.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Observe/SharedFolderEvents.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Observe/SharedFolderEvents.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Observe/SharedFolderEvents.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Observe/SharedFolderEvents.swift, so its declarations are unread

> Note of the reviewer: the MCP `review` tool runs in the main checkout, not in the worktree `lanes/C` (the `sah tool review` CLI cannot run review ops). It read the diff of c3273e9..0257b51 from git, but it read the files from the main checkout, which is at c3273e9. Thus the tool rules above did not read `SharedFolderEvents.swift`, and the engine gave two items on `Sources/FoundationModelsKanban/FolderWatch/FolderWatchState.swift:56` and `:59` (`code-hygiene/dead-code-swift`, assign-only `owner` and `group`). The commit deletes that file, so those lines are not added or modified lines of the change, and the written rule of the diff ops (report findings only on the lines the change added or modified) drops them. The three engine items below are on lines of 0257b51 (checked in the worktree).

- [x] `Tests/FoundationModelsKanbanTests/Observe/BoardWatcherTests.swift:81` `duplication/duplication` — The new `hasBatch(in:holding:)` overload for `AsyncStream<FolderChanges>` repeats the body of the existing `hasBatch(in:holding:)` at line 67 almost verbatim. Both wrap `FolderEventWait.value` around a `batches.contains` check, use the same wait label "a batch that holds the changed file", and test with `Self.batch(..., holds: file)`. They differ only in the element type and in reading `batch.paths`. A later change to the wait label, the time-limit handling, or the matching rule would have to be made in both copies. Make one generic helper that takes the batch element's path accessor, for example `hasBatch<Batch>(in batches: AsyncStream<Batch>, paths: (Batch) -> [URL], holding file: URL)`, and have both overloads call it. Or have the `FolderChanges` overload reuse the existing `[URL]` overload by mapping `batch.paths` to the stream it passes in. Keep the shared wait label in one place.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift:442` `reuse/reuse` — `hostsShareOneStream` repeats the setup of `closeKeepsWatchesOfOtherHost` line for line: two temporary folders, a fixture written into each, one shared `FolderWatcher`, two hosts made with it, and an engine opened on each board. That is a parallel copy of the same near-match that the second test should have extended or shared through one helper. Extract a `makeTwoHostsSharingWatcher()` helper that returns the two boards, the shared events, and the two hosts, and call it from both tests. Each test keeps only its own assertions.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift:459` `reuse/reuse` — `closeKeepsWatchesOfOtherHost` is the second copy of the two-host shared-watcher setup described above, and it also rebuilds the expected folder key by hand. A helper for the setup would remove that duplicate. Share the setup through the helper proposed for line 442, leaving this test to assert only the watched folders that remain after `firstHost.close()`.

Findings of the points that the coordinator asked the reviewer to check:

- [x] `Sources/FoundationModelsKanban/Observe/BoardWatcher.swift:119` `card/no-copy-of-FolderWatch` — `FolderChanges.paths(comparingEachFileOf:)` appends the watched folder to each batch with a reason. FolderWatch already does that: `BatchSink.receive` puts the watched folder at the end of each batch whose `compareReason` is not `nil` ("When compareReason is not nil, the last path is the watched folder itself", `FolderChanges.paths`). The receivers already match that FSEvents-form folder (`EventLog.holdsBoardDirectory` and `BoardFolderReader` compare by `canonicalPath`; `WatchedPlace` keeps `eventPath`). So the extension copies a rule of FolderWatch, each batch with a reason holds the directory two times, and no receiver uses the reason itself: the reason is turned back into a path. The test `compareReasonGivesWatchedDirectory` (BoardWatcherTests.swift) builds `FolderChanges(paths: [file], compareReason: .live)`, a batch that FolderWatch never gives. Let each receiver read `compareReason` (compare each file when it is not `nil`), and remove the second copy of the folder.
- [x] `Sources/FoundationModelsKanban/Observe/BoardWatcher.swift:17` `card/duplicate-path` — The card says that no receiver gives a wrong result when a path comes two times (FolderWatch keeps no list of recent event ids; FolderWatch `FolderRouteTests` "An event id that comes two times gives two batches"). The docs of each receiver now say so (BoardFolderChanges.swift:235, BoardEngine.swift:858, KanbanHost.swift:551, :790, :936, :1034), but no Kanban test gives the same path in two batches and checks the result: for example, a `boardChanges(inFolder:)` subscriber gets one change, not two, and a session view gets one published change. The old tests of the recent-id list were removed with no test of the new rule on the Kanban side. Add a test through `GivenFolderEvents` that gives the event of one changed file two times and checks that each receiver gives one change.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1270` `card/stale-doc` — The doc of `HostConfiguration` still says that a test can change "the FSEvents calls". This change removed `HostConfiguration.folderEvents`; the folder watcher is now the `watchingWith:` parameter of `KanbanHost.init`. Remove "and the FSEvents calls" from that doc.