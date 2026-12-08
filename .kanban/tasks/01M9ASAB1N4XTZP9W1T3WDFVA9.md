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
- actor: claude-code
  id: 01m9be5y115apvqxfyq4b5fxn9
  text: 'Research (2026-12-08, lane/step3 in the T2 worktree). Pins: Extras 8bb3376 (has cd1567f, c92d66f, b801a92, 3161337), registry 7dcd617 (after d13c18c), FolderWatch 33b82eb; Multitool 57198880 builds with them (`swift build --build-tests` remote: "Build complete!"). The pinned Extras has NO (packageField, verb, noun) declaration of an extra field (card ^z9vrm1n is not on main; `ModelOperationName` is not built either), NO `omittedInputs:`, and NO shared `SearchRow`. So: the extra fields keep the package names (no `move` for `moveTask` yet), `trashExceptions` stays, and unified search part 2 is not done. Kanban has no field marks today (`GraphQLFieldMarks.none`): a table from the field view would change the gate (the external-viewer rule and the rule denials), so no marks in this half. A collision to send to Extras: with the group-noun rule, `moveTask` (move, task) and `moveTasks` (move, tasks) both give `move`.'
  timestamp: 2026-12-08T18:20:44.961267+00:00
- actor: claude-code
  id: 01m9be6gcz1btrgrc55gzcjhc4
  text: 'Extras main 99f06b8 (the golden window, 2026-12-08): take it at this pin, in ONE commit with the goldens. (1) The model form of KanbanOperationTool shows the SHORT op form for the `task` noun; the `op` text is "The operation to perform: its verb, with its noun when the noun is not the noun of the tool." (2) `total: Int` (nullable) on each page type; hand-built page types in GraphQL/Schema.swift add it. (3) The group declares each extra field as (packageField, verb, noun). Sent to the step 3 lane.'
  timestamp: 2026-12-08T18:21:03.775233+00:00
- actor: claude-code
  id: 01m9bgxr6156ej3zcy8at9g7t4
  text: |-
    ### implement — changed
    - evidence: lane/step3 18b8706 (pushed). Pins Extras 376065e, registry 7b6da5a, FolderWatch 33b82eb; Multitool 57198880 builds. Group kanban: owner FoundationModelsKanban, form catalog, noun task, declared extra fields (move, complete, assign, unassign, tag, untag, copy, reject; moveTasks/trashTasks/restoreTasks state no verb), searchTasks on registry searchPage with page.map(\.item), total on each page type. No field marks (Kanban has none; a table would change the gate). Unified search part 2 NOT done: the registry has no SearchHit.row(noun:) at 7b6da5a (Extras SearchRow is there). Full suite local: "✘ Test run with 2181 tests in 185 suites failed after 107.860 seconds with 1 issue." — the issue is BoardFolderProofTests (card ^87c0hvr), not in this diff.
    - next: review; the exposure half on branch lane/step3-exposure.
  timestamp: 2026-12-08T19:08:42.561725+00:00
- actor: claude-code
  id: 01m9bm2beae60phmpscfvg2xf3
  text: 'Registry main 1acf5ae (2026-12-08): `SearchHit.row(noun:) -> SearchRow` (title = the name key, else the first non-blank line, else the id; snippet; matched keys), with the revert 0dc87ee; needs Extras 376065e or later. Unified search part 2 goes into lane/step3: `rows: page.items.map { $0.row(noun: "tasks") }` and `total: page.total`.'
  timestamp: 2026-12-08T20:03:39.082426+00:00
- actor: claude-code
  id: 01m9bmnpaj3fpep8t3ev53q9mw
  text: |-
    ### implement — changed (follow-up)
    - evidence: lane/step3 1c1826d (Extras 5078c03), 968eb71 (registry 0dc87ee), 3b199d3 (registry 1acf5ae; unified search part 2: TaskSearchPage.rows: [SearchRow!]! from SearchHit.row(noun: "tasks"), total from searchPage; SearchRowType maps the shared SearchRow with id as NodeID, because addUnifiedSearchTypes() needs a ToolkitID scalar named ID and the board has its own ID scalar; SearchRowTypeTests compares the SDL with GraphQLUnifiedSearch.typeDefinitions()). Remote: "✔ Test run with 2184 tests in 186 suites passed after 33.231 seconds." Exposure branch rebased: 96164c4 (graphQLGroup "kanban", known issue gone), "✔ Test run with 2187 tests in 186 suites passed after 35.467 seconds."
    - next: review.
  timestamp: 2026-12-08T20:14:12.818852+00:00
- actor: claude-code
  id: 01m9bmv3nzdxz13tk07c5wgsk5
  text: 'FolderWatch main 564c0b9 (after 33b82eb; agentviewkit-0b, 2026-12-08): fixes a start cost (~N² path resolutions on the one serial queue) that made TestudoApp''s root run time out. No API change. Pin it in place of 33b82eb with the fixes of the review of this lane.'
  timestamp: 2026-12-08T20:17:10.335744+00:00
- actor: claude-code
  id: 01m9bn1t5cs0zh81hd8813vxme
  text: |-
    ### review — findings
    - evidence: worktree T2 `/tmp/sah-build swift build --build-tests` "Build complete! (25.93 sec)". Engine `review sha 08573b5..3b199d3` from the main checkout: counts findings 1, confirmed 1, refuted 1 (the code-hygiene tool rules found no file at the four new files, because the main checkout is at 08573b5). Release-rule check of the worktree files: 4 findings. Open: TaskPageTests.swift:275 (searchRows passes on an empty result); TaskSearch.swift doc line of 190 characters; KanbanOperationToolTests.emptyTrashInputName does not check the rename; SKILL.md and README.md do not say that SearchRow.snippet is always null; no record that Multitool 57198880 builds at Extras 5078c03 + registry 1acf5ae + FolderWatch 33b82eb.
    - release rules that pass: pins in Package.resolved (Extras 5078c03, registry 1acf5ae, FolderWatch 33b82eb); group (owner, .catalog, noun task, kanbanChanged, cursor, declared extra fields, moveTasks/trashTasks/restoreTasks with no verb, board/boards/viewer/checkLinks keep names, no enable/disable/remove/diagnostics); additive (root fields not renamed; KanbanOperationTool keeps its operations); searchPage with PageList("searchTasks", [board key]), rows from SearchHit.row(noun: "tasks"), total; SearchRowType texts and types equal UnifiedSearch.swift of Extras 5078c03, and SearchRowTypeTests compares the printed AST with descriptions, so it guards the copy; group check beside the old check with omittedInputs (restoreTask / restore, trashID, reason); trashExceptions gone; EmptyTrashTasksInput with no alias; total on each page type from ListPaging (items.count of the whole list); virtualTags short check, only the covered own tests removed; the gate of ^87c0hvr makes the test exact (one expected stamp), with no sleep and no time limit of its own (it uses the shared FolderEventWait limit of firstChange).
    - next: implement the 5 open items on lane/step3, then review again.
  timestamp: 2026-12-08T20:20:49.964032+00:00
- actor: claude-code
  id: 01m9bpwtdt56qt4j4gqsm0rxyd
  text: |-
    ### implement — changed (review findings)
    - evidence: lane/step3 a406ff3 (the 5 findings; FolderWatch 564c0b9) and 3e42b79 (Extras 90ad26f: addUnifiedSearchTypes(rowID: \SearchRow.nodeID), SearchRowType.swift removed, SearchRowTypeTests compares all four shared types; registry af52c8f). Build at the final pins (Extras 90ad26f, registry af52c8f, FolderWatch 564c0b9, Multitool 57198880): "Build complete! (41.72 sec)". Full suite: "✔ Test run with 2184 tests in 186 suites passed after 31.621 seconds." Exposure branch rebased: 5070433, "✔ Test run with 2187 tests in 186 suites passed after 37.799 seconds." All five findings ticked.
    - next: review again.
  timestamp: 2026-12-08T20:53:03.546903+00:00
- actor: claude-code
  id: 01m9bpxj7z4dsxbb95kk7hb7p1
  text: 'On main at 3e42b79 (fast-forward of lane/step3 on 08573b5: 18b8706, 1c1826d, 968eb71, 3b199d3, a406ff3, 3e42b79). Full run (remote Mac): 2184 tests in 186 suites passed, 0 known issues. Review: 5 findings, all fixed. Pins: Extras 90ad26f, registry af52c8f, FolderWatch 564c0b9; Multitool 57198880 builds with them ("Build complete!"). The Kanban copy of SearchRow is gone (Extras `addUnifiedSearchTypes(rowID:)`). TaskSearchPage is still Kanban''s own type: Extras 0dbdaec has a shared search page type: see ^f3ph34a. The exposure half is on lane/step3-exposure 5070433 (not merged; 2187 tests passed).'
  timestamp: 2026-12-08T20:53:27.935324+00:00
position_column: done
position_ordinal: ffeb80
title: 'Tool surface 1: the kanban group of the unified namespace'
---
Part of ^b1bzgpy. The Kanban schema becomes the group `kanban` of the one endpoint (Extras `docs/SHARED-SURFACES.md` main 035050d, "The unified namespace"), with the standard operation names inside the group. Record new schema goldens only here.
Depends on: step 3 of the coordinator (HELD), and the ids of step 1 (Extras additive pieces).

## Review Findings (2026-12-08 14:16)

> Scope: `review sha 08573b5..3b199d3` (lane/step3: 18b8706, 1c1826d, 968eb71, 3b199d3) — reviewed the diffs only — lines this change added or modified. 16 file(s) reviewed, 5 not reviewed. The engine ran from the main checkout (main 08573b5); the worktree T2 is another checkout. So the tool rules of code-hygiene (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) found no file at the four new files (`Sources/FoundationModelsKanban/GraphQL/SearchRowType.swift`, `Sources/FoundationModelsKanban/Tool/KanbanGraphGroup.swift`, `Tests/FoundationModelsKanbanTests/GraphQL/SearchRowTypeTests.swift`, `Tests/FoundationModelsKanbanTests/Tool/KanbanGroupTests.swift`) and did not judge them.

> 5 file(s) not reviewed — no validator matched: `Documentation/kanban/SKILL.md`, `Package.resolved`, `README.md`, `Tests/Fixtures/kanban.graphql`, `divergence.md`. The release-rule check below reads them.

- [x] `Tests/FoundationModelsKanbanTests/GraphQL/TaskPageTests.swift:275` `test-integrity/no-test-cheating` — The searchRows test compares `rows` to `items` with `#expect(... == ...)` but never requires that `itemIDs` is non-empty. If the query matches nothing, both sides are `[]` and the test passes without checking the row mapping at all. This is a trivial assertion that holds on an empty result, so it cannot catch a regression where rows are wrongly dropped. Add `#expect(!itemIDs.isEmpty)` (or `#require(!itemIDs.isEmpty)`) before the comparison, so the test proves the rows match a non-empty set of items. (a406ff3: `try #require(!itemIDs.isEmpty)`)

Release-rule check (/tmp/sah-shared/STEP3-first-half.md and the lane brief), against the worktree files at 3b199d3:

- [x] `Sources/FoundationModelsKanban/Search/TaskSearch.swift` (doc comment of the search page function) — the edit put a line of 190 characters ("`search` field of a catalog group. It also gives the row of the unified search of each item, and the total. The filter only tests: ..."). The paragraph is not wrapped to the 120-column width of the file. Wrap the whole paragraph again. (a406ff3)
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift` `emptyTrashInputName` — the test only checks that no diagnostic line of the group check names `EmptyTrashInput`. It also passes when the schema has no `EmptyTrashTasksInput`, so it does not check the rename that its name states. Assert on the SDL of the endpoint: `Mutation.emptyTrash(input:)` has the type `EmptyTrashTasksInput!`, and the SDL has no type `EmptyTrashInput`. (a406ff3: the test reads the SDL)
- [x] `Documentation/kanban/SKILL.md` (Filters: "A page of `searchTasks` also gives `rows` ... `snippet` ...") and `README.md` (search: "the shared `SearchRow { id noun title snippet matchedKeys }`") — `TaskSearch` calls `searchPage(..., snippet: nil)`, and `SearchHit.row(noun:)` of registry 1acf5ae sets `snippet` from the snippet of the hit, so `SearchRow.snippet` is always null for a task. The docs do not say this. State in both documents that `snippet` is always null on the board. (a406ff3: README, SKILL.md, divergence.md and the doc comment say it)
- [x] Pins — the record of the build of Multitool 57198880 (comment of 18b8706) is at Extras 376065e and registry 7b6da5a. 1c1826d, 968eb71, and 3b199d3 move the pins to Extras 5078c03 and registry 0dc87ee / 1acf5ae, and no record says that Multitool 57198880 still builds with Extras 5078c03, registry 1acf5ae, and FolderWatch 33b82eb. Build it with those pins and record the result line. (a406ff3 at Extras 5078c03, registry 1acf5ae, FolderWatch 564c0b9: "Build complete! (28.19 sec)"; 3e42b79 at the final pins Extras 90ad26f, registry af52c8f, FolderWatch 564c0b9: "Build complete! (41.72 sec)")