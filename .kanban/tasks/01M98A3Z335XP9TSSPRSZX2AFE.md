---
assignees:
- claude-code
position_column: todo
position_ordinal: '8480'
title: 'Tool: one OperationTool with list, show, search, add, edit, remove task and run kanban'
---
Card 5 of the accepted design of the task operations (coordinator, 2026-12-07). Audit facts: ^g9wkhsx. It waits for the third audit of the coordinator, which decides what stays in `run kanban` (for example `assignTask`, `tagTask`, `completeTask`, `rejectTask`, `copyTask`, `moveTask` and the bulk forms).

- FoundationModelsKanban gives one `OperationTool` named `kanban` with the Operation types of Extras and `SchemaFusion.fuse`: `list tasks`, `show task`, `search tasks` (alias `find`), `add task`, `edit task`, `remove task`, and `run kanban`, which moves here from FoundationModelsACPAgent with the same op string.
- Each catalog operation makes one GraphQL document and runs it on the same `KanbanGraph`.
- `limit` defaults to 10, and the result has `nextCursor`. The `ModelTextBudget` cut applies.
- Read marks: the list, show and search operations are read-only. The first sentences of the writes are in the design message.
- Tests: `GraphQLCatalogConformance` with the stated exceptions of card 3, and `OperationMarkCheck`.
- `edit task` with `column` moves the task to the end of the column.

#contract