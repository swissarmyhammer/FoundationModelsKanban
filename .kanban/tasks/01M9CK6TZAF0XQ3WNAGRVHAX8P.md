---
assignees:
- claude-code
position_column: todo
position_ordinal: '9480'
title: TaskSearchPage uses the shared Extras search page type
---
Follow-up of ^f3ph34a. Extras main f5d5f82 (2026-12-08): `GraphQLPage.searchObjectType(of:itemType:noun:)` and `searchTypeDefinition(itemType:noun:)` take an optional `noun` that names the page type apart from the item type: `searchObjectType(of: TaskHit.self, itemType: "TaskHit", noun: "Task")` gives `TaskSearchPage` with `items: [TaskHit!]!`. Pin Extras f5d5f82 or later, move TaskSearchPage to it (keep rows, total, unknownKeys as the shared type gives them; no copy of Extras code), extend the test listPageTypesAreTheSharedPageType to cover it, update README ("searchTasks is the exception" goes), record the golden if texts change, and give KanbanViewKit and TestudoApp the exact SDL lines.