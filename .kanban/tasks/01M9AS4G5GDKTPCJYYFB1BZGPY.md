---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asaq0axqjvqgnq29sv3v4z
  text: '2026-12-08: the coordinator accepted the tool plan (Extras docs/SHARED-SURFACES.md main 035050d, part 9 the order). Split into six tasks: ^3wdfva9 (group), ^z2tke57 (exposure and marks), ^n15s6zr (EmptyTrashTasksInput), ^1qmv827 (group check), ^66wzwkh (remove KanbanOperationTool and run kanban), ^22c7wgr (docs). All wait for step 3, which is HELD. None starts now.'
  timestamp: 2026-12-08T12:16:21.514782+00:00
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