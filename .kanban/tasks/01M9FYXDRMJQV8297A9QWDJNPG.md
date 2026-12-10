---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9fyympwavqnsfnz4hz9cykg
  text: |-
    ### cause — confirmed by FolderWatch (folderwatch-5a, the new owner) and agentviewkit-0b, by reading
    - A rebuild on a stop starts the new stream at `sinceNow`, not at the old stream's last event id. The router then drops each later group of the old stream. So an event as a PATH can be lost.
    - The cover by design: when the new stream proves each still-watched folder with its marker, each receiver gets ONE batch with `compareReason: .live`, which holds the watched folder.
    - Kanban's PRODUCT handles this: BoardWatch (BoardEngine.swift:876) gives each batch to the receiver, and a batch with a compareReason makes the receiver compare each file of the directory. So the app misses no change. A test that waits for one exact file path can wait past its limit, also because the `.live` batch comes only after the marker proof (slower under load).
    - FolderWatch fix in work: card "A stream rebuild starts at the old stream's last event id" (replays the gap). Pin it when it lands.
    - Kanban: unit tests that prove logic after a file event move to a fake events seam; a test that must use real FSEvents waits for the EFFECT (the board read), not one path.
    - Not verified by FolderWatch yet: that every still-watched folder gets a new marker on a remove-rebuild. If not, it is a FolderWatch bug.
  timestamp: 2026-12-10T12:30:49.564281+00:00
- actor: claude-code
  id: 01m9g1tpm6820eqhdne537wvbz
  text: |-
    ### second cause — the shared FAKE loses events too (2026-12-10)
    Most unit tests do not use real FSEvents: they share the fake `FolderWatcher.testHosts` over `GivenFolderEvents.shared` (FolderWatch test support). `give(changeAt:)` sends an event only to the streams that run at that moment, and a new stream does not replay older event ids (real FSEvents does). So an event given while the shared watcher has no running stream for the test's folder (another test swapped the stream, or the folder's watch has not started yet) is lost, and the wait runs to its 60 s limit. Seen in: ChangeCursorTests.watcherChangeIsAfterEarlierCursor, BoardWatcherTests.appearingBoardIsLoadedAndWatched, UnreadableRelatedBoardTests.changeOfFilesLoadsAgain, BoardWatcherTests.mergedLinesUpdateTaskAndHistory. Fix in each: its own GivenFolderEvents, and give the event only after its stream started (a gate). Class fix: every unit test that gives an event owns its fake, or the fake replays (asked FolderWatch).
  timestamp: 2026-12-10T13:21:06.182262+00:00
- actor: claude-code
  id: 01m9g1tzp2r019w1t0rfzxvjv5
  text: 'FolderWatch (folderwatch-5a): the fix is card 3yr7m0t. GivenFolderEvents will keep its given events and replay to a new stream each event after that stream''s sinceWhen under its paths, as FSEvents does; the rebuild fix (start at the old stream''s last event id) is tested through it. When its main id comes: pin it, and then the per-test fakes may go back to the shared fake if that is simpler. Until then, a fake per test.'
  timestamp: 2026-12-10T13:21:15.458977+00:00
- actor: claude-code
  id: 01m9g2jf6fdd4j6wv4aqvfvxpq
  text: 'Coordinator (2026-12-10): FolderWatch 3yr7m0t changes the protocol: `FolderEventService.startStream(watching:from:groupingLatency:on:delivering:)` with `from: FolderStreamStart` (`.now` or `.after(FSEventStreamEventId)`), no default. Each Kanban type that implements FolderEventService breaks at that pin (UnheldBoardTests'' fake in lane/unload, StreamEndSignal in lane/strictpins, and each fake of this card). Write the seam for the new form when the pin moves.'
  timestamp: 2026-12-10T13:34:05.007811+00:00
- actor: claude-code
  id: 01m9g36xqzda6zbmvq8ydqj757
  text: 'FolderWatch (folderwatch-5a): the open question is closed. On a remove-rebuild, each kept folder gets exactly one `.live` compare batch from the new stream (a new test on its branch stream-replay; it passed also on the code before the fix, so this is today''s behavior). So Kanban''s product is covered today. The fix (the rebuilt stream replays from the old stream''s last event; the fake replays as FSEvents) is in its full run; the main id follows.'
  timestamp: 2026-12-10T13:45:15.263627+00:00
- actor: claude-code
  id: 01m9g4rnfdq977295d85hcf8sv
  text: 'Coordinator: the same FolderWatch pin move (3yr7m0t, `startStream(from:)`) also adds a protocol requirement `func flush()` on `FolderEventStream` (the old stream is flushed before the new one starts after its last id). Each Kanban test type that implements a STREAM needs it: UnheldBoardTests.swift (on main and in the lanes) and StreamEndSignal.swift (lane/strictpins). Test code only; at the pin move.'
  timestamp: 2026-12-10T14:12:25.197842+00:00
- actor: claude-code
  id: 01m9gbzcn4g4c5phfwg30gdwq6
  text: |-
    ### unblocked — FolderWatch main 9f4e7d9 (2026-12-10)
    - A rebuilt stream starts after the last event that reached the router; FSEvents replays the gap as PATHS (duplicates can come).
    - GivenFolderEvents keeps its events and replays them to a new stream after its start id, sorted, on its queue (`log(_:)`, `giveLate(_:)`, `onHistory(_:)`).
    - `TestGate.waitForArrival()` ends on cancel and records "never arrived".
    - BREAKING: `startStream(watching:from:…)` with `FolderStreamStart`; new requirement `FolderEventStream.flush()`. Kanban's fakes that implement them: UnheldBoardTests.swift, StreamEndSignal.swift (now on main), OwnFolderEvents.swift, and each other fake service/stream in Tests.
    - Do: pin 9f4e7d9 (in the coordinator's window), add the two to each fake, and then the per-test fakes may go back to the shared one where simpler. Read FolderWatch's README paragraph on compare batches and check Kanban's handling.
    Order: after lane/extras379 and lane/close merge.
  timestamp: 2026-12-10T16:18:25.572077+00:00
- actor: claude-code
  id: 01m9gh65c05kt60c8nc9dr1xyp
  text: |-
    Lane lane/fwpin (worktree kbunload, made from origin/main b88428be). Commits: 31c98e04, the cherry-pick of lane/table e4cb9ad1 (ModelChangesTests; on its card's `.kanban` files, main's version kept), and 318a87ee.

    1) Pin: FolderWatch 72392472 -> 9f4e7d9 in Package.resolved and in IntegrationTests/Package.resolved (ManifestTests requires the same revision in both). Multitool stays 984ead5b: Multitool commits no Package.resolved, so no Multitool main pins a FolderWatch revision (also not its main 6867c24). Multitool's library builds against 9f4e7d9 in the full run.
    2) The breaking change: HeldStartFolderEvents (UnheldBoardTests.swift) and StreamEndSignal take `from start: FolderStreamStart` and pass it to QuietFolderEvents. Their streams (EndRecordingStream, SignallingStream) forward `flush()`. No other type in Sources or Tests implements FolderEventService or FolderEventStream. OwnFolderEvents was a wrapper around GivenFolderEvents, not an implementer.
    3) Back to the shared fake: each of these tests starts its watch before it gives its event, so the replay of a rebuilt stream makes the test deterministic. SessionBareFolder.make (the watch starts in KanbanHost.engine(ofSessionBoardAt:)), BareFolderRepo.make (KanbanHost.recordBoard awaits the watch of the parent folder), ChangeCursorTests.watcherChangeIsAfterEarlierCursor (the engine load starts the watch), and BoardWatcherTests.appearingBoardIsLoadedAndWatched (both watches started; the test checks activeWatch). Each is now the same as before its own-fake commit. Removed: OwnFolderEvents.swift, ScanRecorder.waitForChange(givenBy:), and the watchingWith: argument of ScanCacheTests.makeHost. Kept own fakes: HostCloseWorkTests.owningViewClosedDuringChangeRoundClosesHost (it checks the watched folders of its own watcher; GivenFolderEvents, given after the load), and the earlier per-test GivenFolderEvents (merged lines, unreadable board repair, the proof and folder-change tests), which are already simple.
    4) FolderWatch README, compare batches: Kanban matches. FolderChanges gives the watched folder as the last path of each compare batch. BoardWatch gives the paths to the receiver. For the engine, the board directory in the paths makes a full check (`CommitSession.apply(watchedPaths:)`, `isBoardDirectory`) and a scan of each file for conflicts. For the host watches, the folder gives the `.place` change. A path that comes two times reads nothing new (signatures). Existing tests: BoardFolderProofTests (lostEventComesWithProof, lostEventAfterProofComesWithLostEvents, changeBeforeProofIsFound). No code change.

    Not done (from the card text, not asked in this step): the list of the unit tests that wait for a real FSEvents event, and a move of them to IntegrationTests.

    ### implement — changed
    - evidence: remote filtered run of the touched suites: 138 tests / 13 suites passed except the owning-view test (shared watcher's watched folders), fixed with its own GivenFolderEvents (rerun HostCloseWorkTests: 9 / 9); full run 22 remote: 1 failure, ManifestTests (IntegrationTests/Package.resolved), fixed; full run 23 remote: 2134 tests / 190 suites passed, 2 known issues; pushed lane/fwpin 318a87ee
    - next: review of origin/main..318a87ee
  timestamp: 2026-12-10T17:49:30.368894+00:00
- actor: claude-code
  id: 01m9ghd5n2z6kvrz9abp5aw16k
  text: |-
    ### review — clean
    - evidence: `review sha b88428be..318a87ee` gives 0 findings (confirmed 0, refuted 0, attempted 7, failed 0). The engine did not read 2 files (Package.resolved, IntegrationTests/Package.resolved) and 5 code-hygiene rules did not read ModelChangesTests.swift. A check by hand of each of these gives no finding: both pins are FolderWatch 9f4e7d9 on main; swiftlint and `swift format lint` with the gate rules give no warning. The two fakes give the start point to the quiet service and call flush on the stream; the held-start fake still holds the start. The four tests on the shared fake start their watch before the event, and each wait has the named limit FolderEventWait.timeLimit. No product code changed. No local build (disk note 68).
    - next: merge lane/fwpin (318a87ee) to main, then run the full test suite.
  timestamp: 2026-12-10T17:53:20.034713+00:00
position_column: done
position_ordinal: ffff8580
title: Unit tests lose real FSEvents events on the shared test watcher (3 timeouts in 3 lanes)
---
Three unit tests timed out at the 60 s file-event limit in three different lanes on 2026-12-10, each in code the lane did not change:
- UnreadableRelatedBoardTests.changeOfFilesLoadsAgain (lane/strictpins, local, load high)
- ScanCacheTests.newRepoFolderIsFound (lane/gate, local, load average 42)
- BoardWatcherTests.mergedLinesUpdateTaskAndHistory (lane/unload, remote m3u1)
Each passes alone. All wait for a REAL FSEvents event through the shared test watcher `FolderWatcher.testHosts`.

Possible cause (not proven): FolderWatch 72392472 rebuilds the stream of the still-watched folders on a stop when stale paths ≥ live paths; an event between the old stream's end and the new stream's start may be lost. If so, that is a PRODUCT fault too (in the app, a board can miss a change while another folder's watch stops). Asked FolderWatch (agentviewkit-0b) whether a rebuild can lose events (FSEvents sinceWhen / event id should cover the gap).

Do: (1) get FolderWatch's answer; if it can lose events, it is a FolderWatch card, and Kanban pins the fix. (2) Kanban unit tests: each test that proves Kanban logic after a file event uses a fake events service (a seam) that delivers the event; real FSEvents only in IntegrationTests. List each unit test that waits for a real event, and move them.

## Review Findings (2026-12-10 11:49)

> Scope: `review sha b88428be..318a87ee` (lane/fwpin; 31c98e04, 318a87ee) — reviewed the diffs only. 10 file(s) reviewed by the engine, 2 not reviewed by the engine.

No findings. Engine counts: findings 0, confirmed 0, refuted 0, attempted 7, failed 0.

The engine did not read these items. They were checked by hand:
- `IntegrationTests/Package.resolved` and `Package.resolved` (no validator matches): both pin `folderwatch` on branch `main` at `9f4e7d9874adf1d44a3829a8e707246ce93f0673`. Both files are valid JSON. 9f4e7d9 is on FolderWatch `main` ("Merge stream-replay ... (^3yr7m0t)").
- `Tests/FoundationModelsKanbanTests/Tool/ModelChangesTests.swift` (the file is not on the main checkout, so `code-hygiene/disallowed-constructs-swift`, `function-length-swift`, `idioms-swift`, `magic-numbers-swift` and `missing-docs-swift` did not read it): swiftlint 0.65 with the gate rules (force_unwrapping, implicitly_unwrapped_optional, force_try, force_cast, unused_optional_binding, unowned_variable_capture, legacy_constructor, legacy_nsgeometry_functions, function_body_length 250, closure_body_length 250, no_magic_numbers [0, 1, -1, 100]) gives no warning. `swift format lint` with the seven idiom rules and AllPublicDeclarationsHaveDocumentation gives no warning.

Other checks by hand:
- The two fakes conform to the FolderWatch 9f4e7d9 protocol. `HeldStartFolderEvents.startStream(watching:from:…)` and `StreamEndSignal.startStream(watching:from:…)` give `start` to the quiet service. `EndRecordingStream.flush()` and `SignallingStream.flush()` call `stream.flush()`. `HeldStartFolderEvents` still holds the start (`held.arrival.recordArrival()`, `held.entry.blockUntilReleased()`) before the quiet start. No other `FolderEventService` or `FolderEventStream` conformer is in Sources, Tests or IntegrationTests. No reference to `OwnFolderEvents` or to `waitForChange(…givenBy:…)` stays.
- The four tests on the shared fake start their watch before the event: `BoardWatcherTests` (the first query loads the board; `BoardEngine.load` waits for `starting`; the moved watch is adopted only after `BoardWatcher(watching:)` returns, and the test reads `activeWatch == log.directory` before it writes and gives the file event), `ChangeCursorTests.watcherChangeIsAfterEarlierCursor` (the cursor query loads the board and starts its watch), `BareFolderRepo` in `PathRefCacheTests` and `SessionBareFolder` in `SessionGitInitTests` (`KanbanHost.scanOutcome` waits for `watch(places)` before the scan, so the parent folder is watched before the call returns). `FolderEventWait.value` gives the event through `GivenFolderEvents.shared` only after that. Each wait has the named limit `FolderEventWait.timeLimit` (`timeLimitSeconds = 60`).
- `HostCloseWorkTests.owningViewClosedDuringChangeRoundClosesHost` uses its own `GivenFolderEvents` and gives the event after the load returned, so the watch of the board runs.
- `ModelChangesTests` reads `KanbanGraph.schemaOnlyGroup()`, compares the count of the lines of `GraphQLCatalogGroupConformance.modelChanges(of:)` with the count of the `Mutation.` coordinates, and checks that each line ends with "a child run can too.". The file is the same as e4cb9ad1 on lane/table, where the run gave 42 lines (comment on ^13wswar). Extras 6614ca1 (the pin) has `modelChanges(of:)` and `GraphQLFieldMarks.coordinates`.
- No product code changed: the range changes no file in `Sources`, `IntegrationTests/Sources`, `IntegrationTests/Tests`, or a `Package.swift`.