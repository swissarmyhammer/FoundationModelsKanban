---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bx9x8xrr3vvc51ff6zqb7e
  text: 'Also in this lane (registry, 2026-12-08, the coordinator''s decision): `SearchRow.noun` is the SINGULAR noun of the tool''s noun table: use `row(noun: "task")`, not "tasks" (Extras doc and registry 9447702). Pin the registry 9447702 or later, change the call, the tests and the docs that state "tasks", and tell KanbanViewKit and TestudoApp (a SearchRow.noun value changes).'
  timestamp: 2026-12-08T22:45:03.901651+00:00
position_column: todo
position_ordinal: '9580'
title: 'Pin Extras 0b60d48 or later: person message and correction of toolkit errors'
---
Extras main 0b60d48 (2026-12-08, a NAMED BREAK of exact texts; the coordinator decided no window): `GraphQLToolkitError.subscriptionNotInTool(hint:)`.message is now the person text "Live updates aren’t available here.", and the old text "The tool does not run a subscription. <hint>" is its `correction` (GraphQL `extensions.correction`). The same split for `notFound`: message "There’s no <kind> “<id>”.", the old text is the correction. A tool answer renders `error.toolAnswer`.
At the next Extras pin: fix Tests/FoundationModelsKanbanTests/GraphQL/KanbanErrorTests.swift:~590 (assert `.correction` or the person message), find each other assertion of the old texts, check that Kanban's tool answers use `error.toolAnswer`, and update docs that quote the texts. Tell KanbanViewKit and TestudoApp if a Kanban error they read changes.