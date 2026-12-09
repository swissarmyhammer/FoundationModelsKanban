---
assignees:
- claude-code
depends_on:
- 01M9DQCPS3F9SP544CJ44Q6605
position_column: todo
position_ordinal: '9880'
title: Declare the name hints of the kanban group (after Extras ^gqbkfyb lands)
---
Extras card gqbkfyb adds `GraphQLCatalogGroup(..., nameHints: [String: String])`, default `[:]`. The key is "<TypeName>.<wrongName>" and the value is the real name. `Query` and `Mutation` mean the group's own root fields. A hint only adds the real name to the correction of a validation error. It never rewrites a document.

Pairs: Task.description→body, Task.labels→tags, Task.label→tags, Task.status→column, Task.state→column, AssignTaskInput.assignee→actor (check the real input type name), Mutation.done→completeTask, Mutation.createBoard→initBoard, Mutation.newBoard→initBoard, Mutation.removeTask→trashTask, Mutation.deleteTask→trashTask.

Wait for the Extras commit id and the final key form. Then pin it, declare the hints in KanbanGraphGroup, add tests that each hint shows in the correction, and update the docs. This depends on 44q6605.