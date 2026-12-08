---
assignees:
- claude-code
position_column: todo
position_ordinal: '9180'
title: 'Tool surface 5: remove KanbanOperationTool and run kanban'
---
Part of ^b1bzgpy. Remove KanbanOperationTool (the 9 task operations and `run kanban`) with its tests and docs. A model uses Multitool's `graphql` tool, group `kanban`. Delete the branch lane/T2-tool (the held `empty trash` operation). Keep KanbanTool only if the one endpoint needs it to mount the schema.
Depends on: step 3 (HELD), and Multitool's `graphql` tool (step 2) on its main.