---
assignees:
- claude-code
position_column: todo
position_ordinal: a580
title: 'security: on the app''s pin 0d432e23 the gate checks a different document than the engine runs (branch rewrite-gate-app)'
---
The app (TestudoApp) pins Kanban 0d432e23 with FoundationModelsExtras 96d8a91c. This work is a branch `rewrite-gate-app` from 0d432e23. It does NOT merge to main: main has no name rewrite since 371ca9b4.

## The faults (found by reading, 2026-12-10)
1. The engine rewrites each document with `GraphQLNameRules.kanban` (`Tool/KanbanGraph.swift`, `respond` and `subscribe` with `rules: .kanban`). `GraphQLGate.check` rewrites with `endpoint.nameRules`, and `KanbanGraph` declares no `nameRules`, so the gate gets `.standard`. The gate checks a different document than the engine runs. Example: `{ task(id: …) { … } }` is an unmarked `Query.task` to the gate, so no rule check sees it, and the engine runs it as `board { task }`. An argument that the Kanban alias table renames reaches a rule check under the name that the caller wrote.
2. The root move adds the alias `_kanbanRoot0` (`KanbanVerbs.rootMoveKey`, Extras `NameRewrite.swift` `containerKey`). A caller can write the same alias, so the run document has one response key with two different fields. The engine runs only the first field name with the merged selections.

## Wanted
- [ ] Red test first for each fault, through `GraphQLGate.check` with a `GraphQLFieldCheck` that records or denies, and through the run.
- [ ] The gate sees the same rewrite as the engine: `KanbanGraph` gives `.kanban` as its `nameRules`.
- [ ] A caller document that uses a response key or alias with the reserved prefix `_kanbanRoot` (in an operation or a fragment) is refused with a coded error, before any field runs, for execute and for subscribe.
- [ ] Full test suite green on the remote Mac.
- [ ] One independent security review of the branch.

## Not in this card
The general overlap (a caller writes one key for two fields, with no rewrite) is the gate fix of Extras and ACPAgent.