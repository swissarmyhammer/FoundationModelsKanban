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
- actor: claude-code
  id: 01m9b9bkwmam93jb25as3t3m9b
  text: 'Registry main d13c18c (2026-12-08), for point 3 of the step 3 first half: e747f4b `searchPage(query:filter:first:after:list:snippet:visible:canSeeTarget:) -> Page<SearchHit<Item>>` is the ONE form of the standard `search` field (coordinator decision); use `page.map(\.item)`; `list: PageList` is required (PageList("searchTasks", parts: [boardID])); a bad cursor throws SearchCursorMismatch (INVALID_CURSOR). It needs Extras c92d66f or later. c4c2a82 (breaking) removes search(intent:limit:), Match, Match.score, Match.signals (Kanban had no caller on 719fc3e). d498023 adds SearchHit.matchedKeys and SearchPage/SearchGroupPage.total. Do it in the step 3 lane, which pins Extras cd1567f or later and registry d13c18c or later; check that the Multitool pin still builds with them.'
  timestamp: 2026-12-08T16:56:28.308752+00:00
- actor: claude-code
  id: 01m9ba3cvyqeycbxwns7y2n42n
  text: 'Unified search, PART 2 (accepted by the coordinator; from the registry, 2026-12-08): the standard `search` page of the kanban group also gives `rows: [SearchRow!]!` (one for each item, the same order) and `total: Int!`, from the registry helper `SearchHit.row(noun:)` and the page total. `SearchRow { id, noun, title, snippet, matchedKeys }` is ONE shared type of Extras (part 1), so the Multitool composer merges it into the root `search(query!, first, nouns, after): SearchResult { sections, unknownKeys }`. Wait for the registry and Extras ids before this part.'
  timestamp: 2026-12-08T17:09:27.550993+00:00
- actor: claude-code
  id: 01m9babhb9fb2k80qgza400dc3
  text: 'Pin also FolderWatch main 33b82eb in this lane (agentviewkit-0b, 2026-12-08: a restart of the shared stream keeps the marker error of a folder that is not live; no API change; no Kanban code change expected). Tell agentviewkit-0b the Kanban main id.'
  timestamp: 2026-12-08T17:13:54.281502+00:00
- actor: claude-code
  id: 01m9baha1218xe9mabvt6qv5gh
  text: 'Extras design part 4 (main 9f6710a, 2026-12-08): inside a group, a non-standard field whose noun IS the group''s noun drops the noun when the rest is a verb of the noun table. Kanban declares `task` as its group noun (answered to Extras): `moveTask` → `move`, `completeTask` → `complete`; `addColumn`, `trashTag`, `addComment` keep their noun; `board`, `boards`, `viewer`, `checkLinks` keep their names. The endpoint does NOT change. At the pin after Extras card ^z9vrm1n, the group declares each extra field as (packageField, verb, noun). Wait for the Extras id.'
  timestamp: 2026-12-08T17:17:03.394283+00:00
- actor: claude-code
  id: 01m9banbjp7harerbad4kzk0em
  text: 'Extras (2026-12-08): `trashTasks`/`restoreTasks` (bulk, a LIST) would shorten to the standard `trash`/`restore`, but they are not the standard one-item fields: declare them with NO short form; they keep `trashTasks` and `restoreTasks`. The same for any extra field whose short form would equal a standard name (`moveTasks` is fine: `move` is not standard).'
  timestamp: 2026-12-08T17:19:16.054662+00:00
position_column: todo
position_ordinal: 8d80
title: 'Tool surface 1: the kanban group of the unified namespace'
---
Part of ^b1bzgpy. The Kanban schema becomes the group `kanban` of the one endpoint (Extras `docs/SHARED-SURFACES.md` main 035050d, "The unified namespace"), with the standard operation names inside the group. Record new schema goldens only here.
Depends on: step 3 of the coordinator (HELD), and the ids of step 1 (Extras additive pieces).