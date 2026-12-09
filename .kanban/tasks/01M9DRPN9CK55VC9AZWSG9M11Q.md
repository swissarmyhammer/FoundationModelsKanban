---
assignees:
- claude-code
depends_on:
- 01M9DD5ZCJN2NVH6DNRR5V2K7M
position_column: todo
position_ordinal: '9980'
title: 'One watcher for each process: the host gets the app''s FolderWatcher (named break)'
---
The user's decision (2026-12-09, through the coordinator): ONE shared FolderWatcher for each app process. The Router found that `KanbanHost.shared` makes its own `FolderWatcher()`, which is one of four FSEvents streams in an app.

Shape:
- Remove `KanbanHost.shared`.
- Add `public init(watchingWith: FolderWatcher)` to KanbanHost; keep the configuration defaults inside it.
- `KanbanGraph.init(... watchingWith:)` loses its default, so the value is required.
- The product makes no `FolderWatcher()` of its own. Tests make their own watcher.
- Update the docs (README, SKILL.md if needed, divergence.md) and each doc comment that names `shared`.

This is a named break for ACPAgent and TestudoApp. Build it on branch break/one-watcher. Merge it to main only in the watcher window that the coordinator gives. Then send the id to ACPAgent, TestudoApp, KanbanViewKit and the coordinator.

Depends on r5v2k7m, because both change KanbanHost.