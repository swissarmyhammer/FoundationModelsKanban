---
assignees:
- claude-code
position_column: doing
position_ordinal: '8180'
title: Scan-place watches stop when no session uses that place (keep the index, check again at next use)
---
ACPAgent's leak check (its card y022hpv, 2026-12-10): after a session closes, HostKanban.shared still watches that session's folders: `<folder>/.kanban`, `<repo>/.kanban` and `<folder>`. In an app that runs for days, each folder a session ever opened stays watched.

What is already true on main b88428be (card r5v2k7m, "keep in memory, stop watching"): a board's `.kanban/` watcher and a bare board's git-init watch stop when no session VIEW holds the board — but only after the view's `close()`. A view that is never closed keeps its boards watched. First check: does ACPAgent's session tool factory (KanbanOperationTool.sessionToolFactory / its session close) call `close()` on the KanbanGraph view? If not, that alone explains `<folder>/.kanban` and `<repo>/.kanban`.

What is NOT released: the scan-place watches (`placeWatches`, `locator.places(around: root)`), and the folders a path ref named (`knownFolders`) and boards that could not load. They end only at the host's close().

Do (the same pattern as the user's ruling for boards: keep in memory, stop watching): count the sessions that use each scan place (each place of `places(around:)` of a session's root); at zero, stop the place's watch and keep the index; at the next use, start the watch first, then check the place again (rescan only what changed, or rescan the place) before the index is read. The same for path-ref folders and unloadable boards, if they belong to a session. Test: open and close N sessions on one folder; the watched folders (and the route count on the shared watcher) go back to their start, and a folder created while unwatched is found at the next use.