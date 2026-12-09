---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9e2121sa8f9dynsg4zxwnj8
  text: 'Read for lane/pins. Key forms from Extras cf85f4b (GraphQLNameCorrection): "<Type>.<wrong>" for a field or input field, "<Type>.<field>.<wrong>" for an argument; GraphQLCatalogGroup(nameHints:) with Query/Mutation as the group''s own roots (composedNameHints maps them to the group''s root types); API.respond/subscribe take nameHints: too. Note for the work: in the group the task mutations have their verb as the name (for example `complete`, not `completeTask`), so a hint value under Mutation in the group must be the group''s field name, and the endpoint''s direct respond needs its own map with the endpoint names. Blocked: the pin of cf85f4b does not build (CodeContext 1d00151 / Multitool 0d7d35bd use the removed GraphQLNameRules; see ^q8k031q).'
  timestamp: 2026-12-09T18:46:05.625833+00:00
depends_on:
- 01M9DQCPS3F9SP544CJ44Q6605
position_column: todo
position_ordinal: '9880'
title: Declare the name hints of the kanban group (after Extras ^gqbkfyb lands)
---
Extras card gqbkfyb adds `GraphQLCatalogGroup(..., nameHints: [String: String])`, default `[:]`. The key is "<TypeName>.<wrongName>" and the value is the real name. `Query` and `Mutation` mean the group's own root fields. A hint only adds the real name to the correction of a validation error. It never rewrites a document.

Pairs: Task.description→body, Task.labels→tags, Task.label→tags, Task.status→column, Task.state→column, AssignTaskInput.assignee→actor (check the real input type name), Mutation.done→completeTask, Mutation.createBoard→initBoard, Mutation.newBoard→initBoard, Mutation.removeTask→trashTask, Mutation.deleteTask→trashTask.

Wait for the Extras commit id and the final key form. Then pin it, declare the hints in KanbanGraphGroup, add tests that each hint shows in the correction, and update the docs. This depends on 44q6605.