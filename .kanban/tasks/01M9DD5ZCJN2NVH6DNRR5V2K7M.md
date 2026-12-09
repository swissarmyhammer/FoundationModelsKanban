---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ddm9pkd1a7xf7w51m4pys7
  text: |-
    Research (lane/unload, rebased on 54dd0cf5). Design:
    - The host keeps a set of holders (session views, by ObjectIdentifier) for each engine object. The lookups engine(ofSessionBoardAt:) / relatedEngine(...) add the holder in the same actor turn as the table lookup, so no unload can come between the lookup and the hold. After a wait for a load task, the host checks that the engine is still the loaded one; else it looks up again (a new load).
    - A view holds its current board and each related board (relatedBoards) from its first use until close(). Hold == registered: close() releases; a later call or subscription of the view holds again until the next close. close() ends the subscriptions of the view, so an open subscription always is in a holding view.
    - In-flight work: the view counts its running work (calls through runningOnBoard, and publish rounds). A close during work releases when the last work ends. Each write runs inside a call, so no write is in flight on an engine whose holder set is empty.
    - Unload (holder set empty and engine is the loaded one): in ONE actor turn the engine leaves `engines` and its bareBoardWatches entry; then the watches stop. A new session after that turn loads a new engine. The engine stops with stop(), not end(): a release can come inside a serial gate (publish round), and end() waits for the consumer task that can wait for that gate (deadlock).
    - Kept as is: place watches, knownFolders (path-ref records), unloadableBoards, boardChanges(inFolder:) feeds (own watcher, stops at the stream end) -- they are not per engine.
    - Old test closeOfViewKeepsBoard asserted the old behavior (stays loaded after the last view); replaced by BoardUnloadTests.
  timestamp: 2026-12-09T12:49:35.955845+00:00
position_column: doing
position_ordinal: '8280'
title: A board unloads, with its watches, when its last session view closes
---
Defect from TestudoApp (2026-12-09), with evidence: `KanbanHost.shared` keeps every board it loads, and its watches, until the process ends (KanbanHost.swift:16-17; :458 `engines[identity] = .loaded(engine)`; removals only on a failed load :466, a moved folder `retire` :504, or the process-wide `close()` :1257). Each board keeps its BoardWatcher on `.kanban/` (BoardEngine.swift:247) and, for a board outside git, a `watchGitInit` watch of its parent folder (KanbanHost.swift:1040, `bareBoardWatches`). `KanbanGraph.close()` (KanbanGraph.swift:379) only unregisters the view. Measured in the app's root run (3364 tests): live graphs ≤ 53, but the host's watched folders climb in a line 11 → 266 → 378 → 655 → 756 (362 boards, ~2 folders each), never removed; with FSEvents' per-parent directory descriptors this reaches ~20,000 descriptors and a stdio MCP spawn fails (EMFILE above OPEN_MAX 10,240). The real app grows the same way over a long day.
Do: a board unloads (its engine leaves `engines`, its BoardWatcher and bare-board/git-init watch stop) when the last session view that holds it closes. Count the views of each engine (also the views that hold it as a RELATED board through cross-board refs, if a view keeps related engines). A board that a change feed (`boardChanges`/subscription) still uses stays until that feed ends. A board with a write in flight unloads after the write. A test: open and close N boards (with and without git) and find the host's watched-folder count (watchedFolderChanges / the fake's started paths) back at its start; a test that a second view of the same board keeps it loaded until both close; and that a reopened board loads again. Then send the commit to TestudoApp (its StubKanbanHandler then closes its graph in deinit).