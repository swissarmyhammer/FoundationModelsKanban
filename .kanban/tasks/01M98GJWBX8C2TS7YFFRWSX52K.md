---
assignees:
- claude-code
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