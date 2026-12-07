---
assignees:
- claude-code
position_column: done
position_ordinal: ffda80
title: 'Endpoint: root fields tasks, task and searchTasks with board; the task noun table; removeTask with the alias deleteTask'
---
Card 3 of the accepted design of the task operations (coordinator, 2026-12-07). Audit facts: ^g9wkhsx.

- Add the root query fields `tasks(board, filter, first, after)`, `task(board, id)` and `searchTasks(board, query, filter, first, after)`. Each one reads the board that `board` names (no value: the current board) and gives the same result as the field of `Board` with the same name. The fields of `Board` stay.
- Add one `NounAliasTable` for the noun `task` from `NounAliasTable.makeCatalog`, and give it to `GraphQLNameRules.kanban` (`nouns:`). `name` is an alias of `title`, not of `id`, the same as for a session. The task has no `diagnostics` query.
- Rename the mutation `deleteTask` to `removeTask`, with the input `RemoveTaskInput`. `deleteTask` stays only as an alias in the table. `deleteTasks` and `undeleteTask` do not change.
- Remove our own aliases `topK`, `pageSize`, `count` and `size` of `first` (decision of the coordinator, 2026-12-07). `limit` stays, because the tool uses it.
- The conformance test (`GraphQLCatalogConformance`) needs the tool. It goes into card 5, with these stated exceptions: the host makes the key; no `layer`, `enabled`, `content`, `path` or `diagnostics`; the kanban endpoint keeps its own access rules.
- Update the golden schema, README, `Documentation/kanban/SKILL.md` and divergence.md.

Tests first: a root `tasks`, `task` and `searchTasks` give the same data as the `Board` fields, also with `board`; `deleteTask`, `createTask`, `editTask`, `listTasks`, `getTask` and `showTask` reach their fields; `topK` is no longer an alias.

#contract