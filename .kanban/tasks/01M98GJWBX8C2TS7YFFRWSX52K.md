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
position_column: todo
position_ordinal: '8880'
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