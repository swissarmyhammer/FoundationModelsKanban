---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h3fqmwx9sx67vry85j0xat
  text: |-
    ### implement — changed
    - No pin moved. Extras 6614ca1 (73 commits after f5d5f82) has `GraphQLPage.searchObjectType(of:itemType:noun:)` and `searchTypeDefinition(itemType:noun:)`.
    - `TaskSearchPage` is now `GraphQLPage.searchObjectType(of: TaskHit.self, itemType: "TaskHit", noun: "Task")`. The Swift struct `TaskSearchPage` is gone: the resolvers give `SearchRowPage<TaskHit>`.
    - `Page` of Extras cannot drop an item and keep its cursors, so `TaskSearch.page` no longer drops a hit after the search. It gives the registry `visible:` (only the tasks of the view), then maps the page.
    - Client view: names, field order, types, and nullability do not change. Only descriptions change: the type and `items`, `nextCursor`, `unknownKeys`, `total`. `rows` does not change. The type description is Kanban's own ("One page of a search of the tasks, the best match first."), because the shared `items` text does not say that the best match is first.
    - Test: `listPageTypesAreTheSharedPageType` now covers `TaskSearchPage` (RED: misfits == ["TaskSearchPage"]; then GREEN). README: the "searchTasks is the exception" text is gone. Golden `Tests/Fixtures/kanban.graphql` updated.
    - New card ^nr783hb: the shared texts of `total` and `unknownKeys` possibly do not agree with the search of the registry (read in its source, not tested).
    - files: README.md, Sources/FoundationModelsKanban/GraphQL/{QueryResolvers,Schema,SchemaDescription+Types,TaskRootFields}.swift, Sources/FoundationModelsKanban/Search/TaskSearch.swift, Tests/Fixtures/kanban.graphql, Tests/FoundationModelsKanbanTests/GraphQL/SchemaDescriptionTests.swift
  timestamp: 2026-12-10T23:09:18.364488+00:00
- actor: claude-code
  id: 01m9h3fs9n2esge35c9qxh9em1
  text: |-
    ### test — green
    - evidence: `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all SAH_REMOTE_HOST=m5u1.local /tmp/sah-build-remote swift test`, exit 0: "Test run with 2171 tests in 194 suites passed after 61.826 seconds with 3 known issues." The 3 known issues are the `withKnownIssue` blocks of TestGateTests. No compiler warning.
    - note: the first start gave exit 73 (m5u1 held by an exclusive run, so no test ran); the command was sent again when the Mac was free.
    - next: commit
  timestamp: 2026-12-10T23:09:20.053739+00:00
- actor: claude-code
  id: 01m9h3fyz5pm6e29hkwt8wewqc
  text: |-
    ### commit — changed
    - evidence: a583e477 feat(graphql): make TaskSearchPage the shared search page type of Extras (^rvhax8p). Not pushed.
    - next: review
  timestamp: 2026-12-10T23:09:25.861922+00:00
position_column: doing
position_ordinal: '80'
title: TaskSearchPage uses the shared Extras search page type
---
Follow-up of ^f3ph34a. Extras main f5d5f82 (2026-12-08): `GraphQLPage.searchObjectType(of:itemType:noun:)` and `searchTypeDefinition(itemType:noun:)` take an optional `noun` that names the page type apart from the item type: `searchObjectType(of: TaskHit.self, itemType: "TaskHit", noun: "Task")` gives `TaskSearchPage` with `items: [TaskHit!]!`. Pin Extras f5d5f82 or later, move TaskSearchPage to it (keep rows, total, unknownKeys as the shared type gives them; no copy of Extras code), extend the test listPageTypesAreTheSharedPageType to cover it, update README ("searchTasks is the exception" goes), record the golden if texts change, and give KanbanViewKit and TestudoApp the exact SDL lines.