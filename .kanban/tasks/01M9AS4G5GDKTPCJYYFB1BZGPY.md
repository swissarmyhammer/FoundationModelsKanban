---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asaq0axqjvqgnq29sv3v4z
  text: '2026-12-08: the coordinator accepted the tool plan (Extras docs/SHARED-SURFACES.md main 035050d, part 9 the order). Split into six tasks: ^3wdfva9 (group), ^z2tke57 (exposure and marks), ^n15s6zr (EmptyTrashTasksInput), ^1qmv827 (group check), ^66wzwkh (remove KanbanOperationTool and run kanban), ^22c7wgr (docs). All wait for step 3, which is HELD. None starts now.'
  timestamp: 2026-12-08T12:16:21.514782+00:00
- actor: claude-code
  id: 01m9b2r31kr4bj6vsw8hemsqcv
  text: 'STEP 3 FIRST HALF RELEASED (coordinator, 2026-12-08 ~09:00 CST; /tmp/sah-shared/STEP3-first-half.md). Extras step 1 is complete on origin/main cd1567f: pin it or newer. To main, after pages8 (^wrkxh0c) and the registry step (^36r4bnk), in one lane: ^3wdfva9 the group (GraphQLCatalogGroupProviding, form `.catalog`, `kanbanChanged` and `cursor`, no enable/disable fields, a mutation that takes nothing has no argument, standard names keep standard meanings; example Marketplaces 8c23274); ^1qmv827 the group check `GraphQLCatalogGroupConformance.problems(group:tool:noun:columns:exceptions:operations:hostMakesKey:)` BESIDE the old check until step 4; the standard `search` uses the registry''s `searchPage` when the registry sends its id (`Page.init` public since Extras c92d66f); ^n15s6zr EmptyTrashInput → EmptyTrashTasksInput, a break: send the main id to testudoapp-a4 and kanbanviewkit-15; marks from the field view only if they change nothing for a model today. On a BRANCH only (push, do not merge): ^z2tke57 `exposure: .graphQL` on each kanban operation (an empty model view is legal, Extras 3161337 `hasModelOperations`), and any mark that hides an operation. ^66wzwkh stays HELD. A new requirement of the OLD check on the tool side is not built during the hold: it is a named known issue on the step 5 card. Send each main id and branch id to swissarmyhammer-f0; send Extras each thing of the type or the check that does not fit.'
  timestamp: 2026-12-08T15:00:57.011762+00:00
position_column: todo
position_ordinal: 8c80
title: The tool surface of 2026-12-08
---
The user's decision (2026-12-08), from TestudoApp `features/catalog-contract.md` on main 1e06c3fd, the section "How a tool is offered to a model". Each operation declares its exposure (GraphQL, tool, or both; there is no default). Kanban is in the list "GraphQL only": a model gets NO kanban tool operation. A model reaches the board through the one `graphql` tool of Multitool (the unified endpoint, with introspection and a generated map).

The operations of the `kanban` tool (KanbanOperationTool) on main ba1c250, and their marks:
- list tasks: GraphQL only
- show task: GraphQL only
- search tasks: GraphQL only
- add task: GraphQL only
- edit task: GraphQL only
- trash task: GraphQL only
- restore task: GraphQL only
- tag task: GraphQL only
- untag task: GraphQL only
- run kanban: goes away; Multitool's `graphql` tool runs the documents
- empty trash (held on branch lane/T2-tool, not on main): GraphQL only; that branch does not merge

The work for Kanban, in the steps that the coordinator releases:
1. Mark the exposure of each Kanban operation as GraphQL, by the shared declaration of Extras (after the design "The unified namespace" in Extras `docs/SHARED-SURFACES.md`).
2. Move the Kanban fields into the Kanban group of the unified namespace, with the standard operation names of the group. Record new schema goldens only at that step.
3. Remove KanbanOperationTool and its tests and docs. KanbanTool stays only if the unified endpoint needs it to mount the Kanban schema.
4. Update README.md and SKILL.md: a model uses the board through `graphql`.

Do nothing before the coordinator says go. The hold on new tool operations stays. The work behind the endpoint goes on.