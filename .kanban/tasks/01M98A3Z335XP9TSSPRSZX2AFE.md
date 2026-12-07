---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98mytfxepd93yzee34ayr59
  text: |-
    Extra work for this card. Coordinator, 2026-12-07; do it after the review of c208f01, together with the move to Extras 024af16, when Extras pushes it.

    - Extras 024af16: `GraphQLNameRules.standardVerbSynonyms` maps `delete`, `rm` and `del` to `remove`; before, the map went the other way. The `NameMatcher` tries the alias table before each guess. In the contract, `remove` is the standard verb.
    - Rename the mutations:
      - `deleteColumn` → `removeColumn`
      - `deleteActor` → `removeActor`
      - `deleteChecklistItem` → `removeChecklistItem`
      - `deleteComment` → `removeComment`
      - `deleteTag` → `removeTag`

      Each old `delete*` name stays as a table alias of its field. The tool operations change the same way: `remove column` and so on, with `delete` as an alias. Then a written `rmTag` or `delComment` reaches its field again.
    - `KanbanNameRules.swift:24`, `"archive": "delete"`: `archiveTask` no longer reaches `removeTask`. The coordinator expects no alias, because an archive is a different fact from a remove. Check whether a caller depends on it: KanbanViewKit has `archiveTasks`, but that is a Swift verb that sends the delete document. Report the result.
    - `deleteTask` now reaches `removeTask` by its alias, and no longer `deleteTasks`, so our work-around can go.
    - Send KanbanViewKit the exact old and new names: input types such as `DeleteColumnInput` → `RemoveColumnInput`, from a search of its origin/main.
  timestamp: 2026-12-07T16:21:28.701136+00:00
- actor: claude-code
  id: 01m98qyg2fr844b4t9zjygv090
  text: |-
    DECISION of the coordinator (2026-12-07) for this card: option A, with one change.

    - A NEW public type `KanbanOperationTool` in FoundationModelsKanban is THE tool named `kanban` that a host mounts.
      - Catalog operations: `list tasks`, `show task`, `search tasks` (alias `find`), `add task`, `edit task`, `remove task`, `tag task`, `untag task`.
      - `run kanban` runs a GraphQL document (`query`, `variables`, `operationName`).
    - ACPAgent deletes its own `KanbanOperationTool` and mounts ours, in one step with our push. `sessionToolFactory(host:)` stays in ACPAgent.
    - `KanbanTool` stays as the library type for a GraphQL document (a `GraphQLEndpointTool`). It is no longer what the docs and the code-mode tests show as `tools.kanban`.
      - README, SKILL.md and the code-mode tests show `tools.kanban({ op: "list tasks", … })` and `tools.kanban({ op: "run kanban", query })`.
      - Keep one small test that `KanbanTool` still works as a plain GraphQL tool.
      - Rule of the user: no old forms, and the skills must tell what really happens. Send the coordinator the lines of the skills repository texts that change; the coordinator edits that repository.
    - `edit task` with `column` moves the task to the end of that column.
    - `edit task` takes `addTags` and `removeTags`, and NO `tags`. A tag in both lists is refused. `tag task` and `untag task` make the same change, with the tags given by name.
    - Pin: Extras 9d67fef. Each operation that is not read-only declares its facts; `remove task` is `.delete`.
    - Tests: `GraphQLCatalogConformance` and `OperationMarkCheck` for each catalog operation, and the field marks for the mutations.
    - With the push, send ACPAgent and KanbanViewKit the exact lines.
    - Also in this card (see the comment above): the remove* rename of Extras 024af16, which 9d67fef includes.
  timestamp: 2026-12-07T17:13:43.759937+00:00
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