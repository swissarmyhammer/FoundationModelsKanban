---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cb3e5wt1nmn3r1yp1tfxv8
  text: 'Picked up in worktree FoundationModelsKanban-lanes/kbwatchfolders (branch lane/watchfolders). Pin: FolderWatch bffb8f4 (by hand in Package.resolved). Research: the only caller of KanbanHost.watch(_ places:) is scanOutcome, which must have the watchers armed BEFORE the scan reads: FolderWatch gives no proof batch to a second watch of a folder that is live already, and a sink gets no event before its stream starts, so a change between the scan read and the arm would be lost while isWatching(key) marks the index current. Thus the scan keeps its await. Fake: QuietFolderEvents.startCount counts the stream starts; N new places with N watch(_:) calls give N starts, one watch(folders:) gives 1.'
  timestamp: 2026-12-09T02:46:11.900997+00:00
- actor: claude-code
  id: 01m9cfrar3z9rhxr2d6f6tha02
  text: |-
    Implementation landed: commit 23c5d600 on lane/watchfolders (pushed). RED: the count test gave startCount 4 for 4 places. GREEN: 1. Changes: BoardWatcher.watchers(watching:in:) and StartedWatcher.started(watching:in:) wrap FolderWatcher.watch(folders:); KanbanHost.watch(_:) gives all new places to one start (startPlaceWatches → keepWatches → makePlaceWatches); the single makePlaceWatch/startPlaceWatch are gone. Failure choice: all or nothing, so no place of the list has a watcher, one swift-log warning per place with the error of the list, and the next scan tries again. Wait choice: the scan still awaits the start (race: no event before the start, no proof batch for a folder that is live already). The other single-folder starts stay.

    ### implement — changed
    - evidence: 5 files — Package.resolved, Sources/FoundationModelsKanban/Observe/BoardWatcher.swift, Sources/FoundationModelsKanban/Tool/BoardEngine.swift, Sources/FoundationModelsKanban/Tool/KanbanHost.swift, Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift; full suite: "✔ Test run with 2186 tests in 187 suites passed after 35.661 seconds."; local `/tmp/sah-build swift build --build-tests`: Build complete
    - next: /review
  timestamp: 2026-12-09T04:07:30.819693+00:00
- actor: claude-code
  id: 01m9cg6n4hmtwp8sw1htpz6yhx
  text: |-
    ### review — findings
    - evidence: engine `review sha b37823b5..23c5d600`: 0 findings (7 attempted). Hand checks: 6 findings — KanbanHost.swift watch(_:) doc (x2: "waits until each watcher runs" is false on a failed start; "armed" is not STE), KanbanHost.swift keepWatches(ofPlaces:) doc (STE sentence), KanbanHostTests.swift (no failed-list-start test, no overlapping-lists test, scanPlacesStartOneStream does not check the paths of the one start). Checked and correct: only the FolderWatch pin changed (564c0b9 → bffb8f4); one watch(folders:) per new-place list; placeWatchStarts is set for every path before the first suspension, so overlapping lists start each place once and a waiter awaits the in-flight Task, which runs keepPlaceWatch before it ends; close during a list start: keepPlaceWatch ends each started watch (isClosed); BoardWatcher.watchers / StartedWatcher.started / makePlaceWatches have one throw point (watch(folders:), all or nothing) and no throw after it, so no partial set; failed list: one warning per place, no watcher, the entry is cleared, the next call scans again; the scan still awaits the start; places(around:) dedups by canonical path, so no duplicate in a list. Count test: 4 places (parent + 3 search roots); implementer RED gave 4 starts, so it can fail. Local `/tmp/sah-build swift test --filter "KanbanHostTests|ScanCacheTests"`: 37 tests in 2 suites passed.
    - next: implementer fixes the 6 items, then /review again
  timestamp: 2026-12-09T04:15:20.209102+00:00
position_column: review
position_ordinal: '80'
title: Start the watches of the scan places with one watch(folders:) call
---
FolderWatch main 3256d47 (2026-12-08, the coordinator's release item): a caller that awaits `watcher.watch(folder)` for each folder IN TURN makes each call rebuild the shared event stream on the one FolderWatcher actor, so starts wait under load. The new call `watch(folders: [URL])` rebuilds the stream once for the whole list, all or nothing.
Kanban has such a loop: Sources/FoundationModelsKanban/Tool/KanbanHost.swift:749 `watch(_ places: [URL])` awaits `startPlaceWatch(of:)` (→ makePlaceWatch → StartedWatcher → BoardWatcher.init → `folderWatcher.watch(directory)`) for each scan place in turn.
At the next FolderWatch pin (3256d47 or newer): start the watches of all new places with ONE `watch(folders:)` call (keep the per-place start-dedup and the close checks), and do not make a call await a watch where it can arm in the background (a watch error is a swift-log diagnostic, as now). Add a count test with the fake watcher: N places give 1 call. Check the other single-watch callers (BoardFolderFeed.start, StartedWatcher in BoardEngine, makeParentWatch, makeKnownFolderWatch): they watch one folder each, so they stay.
Behind work that another package waits for.

## Review Findings (2026-12-08 22:07)

> Scope: `review sha b37823b5..23c5d600` (lane/watchfolders) — reviewed the diffs only. Engine: 0 findings (7 attempted, 0 failed; `Package.resolved` had no validator). The items below come from the hand checks that the coordinator asked for.

- [ ] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `watch(_:)` doc — "waits until each watcher of the places runs" is not true when a start fails (this call's list start, or the in-flight start of another call that it waits for): then no watcher runs and the call returns. Write what the call does: it waits until the start of the watcher of each place ends.
- [ ] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `watch(_:)` doc — "a scan that ran while its watchers armed" uses "arm", which is not an ASD-STE100 word. Use "start" ("a scan that ran while its watchers started"). Remove "arm" from all docs and comments of the change.
- [ ] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `keepWatches(ofPlaces:)` doc — "When it fails, no place of the list has a watcher, also a place that a start of its own could watch." is not an STE sentence (the "also …" part has no verb of its own). Write it as two sentences, for example: "When it fails, no place of the list has a watcher. This is also true for a place that a start of its own can watch."
- [ ] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift` — no test covers the failed list start: with `QuietFolderEvents(refusingStarts: true)` (or `refuseLaterStarts()`), a scan of N places gives no place a watcher, the index is not current (`isWatching` false), and a later `currentScanIndex` scans again and tries the start again. Add this test.
- [ ] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift` — no test covers two scans with overlapping place lists while the first list start is held (`QuietFolderEvents(holdingFirstStartWith:)`): each shared place must start one time, the second call must wait for the held start and then see its watcher, and its new places must start in one more start. Add this test.
- [ ] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift` `scanPlacesStartOneStream` — the test checks only `events.startCount == 1`; it passes also when the one start watches fewer places than the scan has. Also expect that the one start holds the paths of all `host.locator.places(around: place.app)` (`events.startedPaths`).