---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9av7y7d5gz83577g1wgxnrw
  text: 'Extras'' check of the golden SDL against the unified namespace (2026-12-08): (1) `board` on `tasks`, `task`, `searchTasks` and `changes` is an optional scope, which is allowed. It is already optional on main ba1c250 (`board: String`, no value = the current board), so no change. (2) The group needs `emptyTrash(input: EmptyTrashTasksInput!)`: T2 adds `emptyTrash`, and ^n15s6zr renames its input. (3) `diagnostics`: only if the task noun has that column. It does not, so there is no field. `trashTasks`/`restoreTasks` and the board, column, actor, comment and tag fields stay as non-standard fields of the kanban group.'
  timestamp: 2026-12-08T12:49:47.757073+00:00
- actor: claude-code
  id: 01m9az86e1jnyrfpsnjdta5z78
  text: 'RELEASED by the coordinator (2026-12-08), as ONE additive change AFTER pages8 (wrkxh0c). Extras origin/main b801a92 has `GraphQLCatalogGroup`, `GraphQLCatalogGroupProviding`, `with(endpoint:)` (the HOST completes the group of a folder endpoint with its session map), the standard `cursor`, and `NamePosition.groupField`. Follow the pilot, Marketplaces 8c23274: the standard fields inside the group; Kanban''s own fields keep their names; optional scope arguments (`board`) are allowed; the feed is `kanbanChanged`. The endpoint, the tool and the goldens stay as they are (additive only). Send Extras (foundationmodelsextras-4c) and swissarmyhammer-f0 each thing that does not fit. The other step 3 tasks stay HELD.'
  timestamp: 2026-12-08T13:59:50.465331+00:00
position_column: todo
position_ordinal: 8d80
title: 'Tool surface 1: the kanban group of the unified namespace'
---
Part of ^b1bzgpy. The Kanban schema becomes the group `kanban` of the one endpoint (Extras `docs/SHARED-SURFACES.md` main 035050d, "The unified namespace"), with the standard operation names inside the group. Record new schema goldens only here.
Depends on: step 3 of the coordinator (HELD), and the ids of step 1 (Extras additive pieces).