---
assignees:
- claude-code
position_column: todo
position_ordinal: '9980'
title: The direct door of KanbanGraph runs the gate (UNKNOWN_CALLER fails closed)
---
Coordinator, 2026-12-09 (/tmp/sah-shared/direct-endpoint-gate.md): a package endpoint that a host calls DIRECTLY must run the gate too. The user's rule: the gate fails closed for what it cannot resolve.

Now: `KanbanGraph.execute` (Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:277, :299, and the internal :328 that both reach) runs NO `GraphQLGate.check`. Only the composed `sah` endpoint gates. The app calls KanbanGraph directly for a person's board edits.

Do:
- The internal execute (:328), the one path of the doors, runs `GraphQLGate.check(..., refusesUnknownCaller: true)` (Extras main 2dc506a or later) with the graph's field marks, before any resolver runs. Check the subscribe door too.
- A test of the four origins on ONE mutation through the DIRECT door: a person with a viewer, a root model run, a child run, an unknown caller. Only the unknown caller gets `UNKNOWN_CALLER`, and nothing is applied (the board is unchanged).
- Docs: README and divergence.md say what the direct door checks.

Point 3 of the note is already true: the three public inits (BoardLocator(searchRoots:), KanbanOperationTool(graph:), KanbanHost(watchingWith:)) take no optional safety value with a default.

Needs Extras ≥ 2dc506a: after the strict-pins lane (Extras f5e364f).