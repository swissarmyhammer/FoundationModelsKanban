---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9d8zk6qbhtme80nb26w2pr8
  text: |-
    Research (2026-12-09, worktree FoundationModelsKanban-lanes/kbtoolsurface, branch lane/toolsurface rebased on main f06e7a2a; the exposure commit is now 334cebd9).
    - The type KanbanOperationTool cannot go now. ACPAgent main mounts it (`SessionOperationMount(noun:tool:)` needs `GraphQLEndpointTool & OperationDescribing`), and Multitool takes the group `kanban` of the `graphql` tool from that mount (`tool as? GraphQLCatalogGroupProviding`). Extras SHARED-SURFACES says the same: a tool with an empty model view is not mounted as a tool, and the mount takes only its group. So the smallest form stays: KanbanOperationTool with an empty model view, the endpoint, and the group.
    - The 9 task operations stay as GraphQL-only operations (exposure .graphQL) of the field view: the marks of the root fields come from them (KanbanFieldOperations.descriptors = KanbanOperationTool.descriptors + declarations), and the old check (GraphQLCatalogConformance, until step 4) reads their parameters and runs list/show with perform.
    - `run kanban` (RunKanban) has no field and no mark, so it goes.
    - KanbanTool (one GraphQL document as a model tool) is not needed to mount the schema: the mount is KanbanOperationTool. So KanbanTool and KanbanArguments go, as the card says.
    - The agent plan post (plan.md §7.3) came only from KanbanTool.call and the operations. Multitool's `graphql` runs in the task of the tool call (ToolContext.current is bound), so the endpoint call of KanbanGraph must read ToolContext.current to keep the post.
  timestamp: 2026-12-09T11:28:23.255746+00:00
- actor: claude-code
  id: 01m9da3657zgbnrv0fz3frpb1d
  text: 'Progress: removed RunKanban, KanbanTool, KanbanArguments, KanbanToolTests, KanbanArgumentsTests, the run-kanban tests, and the integration ModelVariablesTests (the integration package no longer links Extras). KanbanGraph.execute(...viewer:) now posts the agent plan to ToolContext.current (the graphql tool runs in the task of the call); the direct 3-arg execute posts nothing. Remote branch lane/T2-tool deleted (was b5212954). Discovery: a document of the group through Multitool''s graphql tool needs a bound ToolContext with a session, else SESSION_REQUIRED (scope sessionFolder). New card ^t8g968v for the CI metallib input that no model test needs now.'
  timestamp: 2026-12-09T11:47:49.543858+00:00
position_column: doing
position_ordinal: '80'
title: 'Tool surface 5: remove KanbanOperationTool and run kanban'
---
Part of ^b1bzgpy. Remove KanbanOperationTool (the 9 task operations and `run kanban`) with its tests and docs. A model uses Multitool's `graphql` tool, group `kanban`. Delete the branch lane/T2-tool (the held `empty trash` operation). Keep KanbanTool only if the one endpoint needs it to mount the schema.
Depends on: step 3 (HELD), and Multitool's `graphql` tool (step 2) on its main.