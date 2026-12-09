---
assignees:
- claude-code
position_column: todo
position_ordinal: '9580'
title: Start the watches of the scan places with one watch(folders:) call
---
FolderWatch main 3256d47 (2026-12-08, the coordinator's release item): a caller that awaits `watcher.watch(folder)` for each folder IN TURN makes each call rebuild the shared event stream on the one FolderWatcher actor, so starts wait under load. The new call `watch(folders: [URL])` rebuilds the stream once for the whole list, all or nothing.
Kanban has such a loop: Sources/FoundationModelsKanban/Tool/KanbanHost.swift:749 `watch(_ places: [URL])` awaits `startPlaceWatch(of:)` (→ makePlaceWatch → StartedWatcher → BoardWatcher.init → `folderWatcher.watch(directory)`) for each scan place in turn.
At the next FolderWatch pin (3256d47 or newer): start the watches of all new places with ONE `watch(folders:)` call (keep the per-place start-dedup and the close checks), and do not make a call await a watch where it can arm in the background (a watch error is a swift-log diagnostic, as now). Add a count test with the fake watcher: N places give 1 call. Check the other single-watch callers (BoardFolderFeed.start, StartedWatcher in BoardEngine, makeParentWatch, makeKnownFolderWatch): they watch one folder each, so they stay.
Behind work that another package waits for.