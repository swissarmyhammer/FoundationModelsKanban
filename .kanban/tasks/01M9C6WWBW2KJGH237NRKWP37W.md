---
assignees:
- claude-code
position_column: todo
position_ordinal: '9680'
title: Build the field-mark table of the kanban endpoint once, not on each read
---
Review finding 2 of ^k6beqge: `KanbanGraph.fieldMarks` builds the whole table (a new KanbanOperationTool, a group, the derive) on each read, and the gate reads it on each request. The table is the same for each graph. A stored `let` on the actor cannot be set, because the build needs `self` (the tool's descriptors come only from `KanbanOperationTool(graph: self)`, and a group needs an endpoint closure). Options (from the implementer): A) `nonisolated(unsafe) private(set) var`, set once at the end of each init; B) let a tool describe its operations with no graph (KanbanToolContext holds an executor), and build the table before self; C) the host builds it once and passes it in. Prefer a form with no `unsafe`: B, or ask Extras for a public way to make descriptors without a tool. Measure first: give the cost of one read, to decide if it matters.