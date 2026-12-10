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
- actor: claude-code
  id: 01m9h3mqcg3rzza28yq839z0pe
  text: |-
    ### review — findings
    - evidence: `review sha 9b15f314..30c06c6c`: the engine gave 0 findings (1 refuted). The check by hand gave 3 findings: Schema.swift:1220 (text of `unknownKeys`), Schema.swift:1220 (text of `total`), SchemaDescription+Types.swift:357 ("best match first").
    - SDL: correct. `TaskSearchPage` keeps each name, type, nullability, and the field order. Only descriptions change.
    - `visible:`: correct. The search sees only the live tasks of the view, so a task in the Trash or out of the filter cannot show. With no concurrent call, the results do not change. With a concurrent call, the page is now full, and `total` and `unknownKeys` count only the tasks of the view. The cursors do not change, because `visible` is not part of the cursor fingerprint.
    - dead code: none found. The four removed description constants and the removed struct have no references.
    - no build on this Mac. The test evidence is the earlier test record (2171 tests passed).
    - next: implement. Correct the three findings (card ^nr783hb is about the first two).
  timestamp: 2026-12-10T23:12:01.936828+00:00
- actor: claude-code
  id: 01m9h3n6dr3a8sa2wq0c5np6k9
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 8 files
    - test: green — 2171 tests in 194 suites passed, 3 known issues
    - commit: a583e477, 30c06c6c
    - review: findings — GraphQL/Schema.swift:1220 (unknownKeys text untrue), Schema.swift:1220 (total text untrue), GraphQL/SchemaDescription+Types.swift:357 (order text untrue)
  timestamp: 2026-12-10T23:12:17.336015+00:00
- actor: claude-code
  id: 01m9h447nfjg6m4ct4aab06hsb
  text: |-
    ### implement — changed
    - unknownKeys (code now agrees with the shared text): `TaskSearch.sharedPage(of:isFirst:)` keeps the keys only on an empty first page, sorted (`Page.withUnknownKeys`). Keys of the query stay: a key:value term of the query is a filter key; the text of `Board.searchTasks`, README, and divergence §42 say so.
    - total (code now agrees with the shared text, "Null when it cannot"): first page unchanged; a later page gives null. A count of all matches there needs a second search. `SearchCursor.place` of the registry is internal, so Kanban cannot count the given matches from the cursor.
    - order (text now agrees with the code): the texts of `TaskSearchPage`, `Board.searchTasks`, the operation `search tasks`, README, and divergence §42 say the two orders.
    - Note: `Page` of Extras has no public way to remove `total` and does not show its cursors. Kanban builds the later page with `cursor(afterShowing:)`; the cursor after the last item of the last page is not readable by any caller, so it is empty.
    - No conflict with Extras.
    - ^nr783hb: both of its acceptance criteria are met (tests in `TaskSearchTests`). The card was not moved.
    - files: README.md, divergence.md, Sources/FoundationModelsKanban/GraphQL/SchemaDescription+Types.swift, Sources/FoundationModelsKanban/Search/TaskSearch.swift, Sources/FoundationModelsKanban/Tool/KanbanToolOperations.swift, Tests/Fixtures/kanban.graphql, Tests/FoundationModelsKanbanTests/Search/TaskSearchTests.swift
  timestamp: 2026-12-10T23:20:30.127476+00:00
- actor: claude-code
  id: 01m9h449e3dxrx357c4pedkqwm
  text: |-
    ### test — green
    - evidence: `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all SAH_REMOTE_HOST=m5u1.local /tmp/sah-build-remote swift test`, exit 0: "Test run with 2177 tests in 194 suites passed after 70.802 seconds with 3 known issues." The only warnings are the known mlx-swift one and the backtrace-on-crash lines that `SWIFT_BACKTRACE` causes.
    - RED before the code change: `--filter TaskSearchTests`, 29 tests, 4 issues (the 4 new behaviour assertions); the two order tests passed, which proves the order fact. The output was cut with `tail`, so the 4 failure lines were not read; the run was not repeated.
    - next: commit
  timestamp: 2026-12-10T23:20:31.939336+00:00
- actor: claude-code
  id: 01m9h44fcpzk3k26h9yhpetgw5
  text: |-
    ### commit — changed
    - evidence: 6b257ed8 fix(search): make the TaskSearchPage texts of unknownKeys, total, and order true (^rvhax8p). Not pushed.
    - next: review
  timestamp: 2026-12-10T23:20:38.038915+00:00
position_column: doing
position_ordinal: '80'
title: TaskSearchPage uses the shared Extras search page type
---
Follow-up of ^f3ph34a. Extras main f5d5f82 (2026-12-08): `GraphQLPage.searchObjectType(of:itemType:noun:)` and `searchTypeDefinition(itemType:noun:)` take an optional `noun` that names the page type apart from the item type: `searchObjectType(of: TaskHit.self, itemType: "TaskHit", noun: "Task")` gives `TaskSearchPage` with `items: [TaskHit!]!`. Pin Extras f5d5f82 or later, move TaskSearchPage to it (keep rows, total, unknownKeys as the shared type gives them; no copy of Extras code), extend the test listPageTypesAreTheSharedPageType to cover it, update README ("searchTasks is the exception" goes), record the golden if texts change, and give KanbanViewKit and TestudoApp the exact SDL lines.

## Review Findings (2026-12-10 17:09)

> Scope: `review sha 9b15f314..30c06c6c` — reviewed the diffs only. The engine gave 0 findings (6 files reviewed; `.kanban/`, README.md, and the golden not reviewed). The items below come from the check by hand, against the source of the registry at e71698c and of Extras at 6614ca1.

- [x] `Sources/FoundationModelsKanban/GraphQL/Schema.swift:1220` `hand/description-matches-code` — The new schema text of `TaskSearchPage.unknownKeys` is not true: "The filter keys that no item of the list has, sorted. Empty unless a filtered first page is empty." The code gives `SearchPage.unknownKeys` of the registry with no change. These are the keys of the query and of the filter, in the order of the query, not sorted. The registry calculates them for each page, also for a page with items and for a page after the first page (for example the query `login || project:x`). Make `searchTasks` agree with the text, with a test for two unknown keys and for a page with items, or change the shared text in Extras and move the pin. The same statement is in README.md in the paragraph about pages. Card ^nr783hb records this problem.
- [x] `Sources/FoundationModelsKanban/GraphQL/Schema.swift:1220` `hand/description-matches-code` — The new schema text of `TaskSearchPage.total` is not true: "The count of the items that match the request, when the list can count them with no extra read. Null when it cannot." On a page after the first page, the registry removes the items of the earlier pages before it counts, so `total` is the count of the matches of this page and of the pages after it (the doc comment of `SearchPage.total`). Make `total` the count of all matches on each page, with a test that reads the second page, or change the text. README.md ("on each page") and divergence.md section 42 (`total`) make the same claim. Card ^nr783hb records this problem.
- [x] `Sources/FoundationModelsKanban/GraphQL/SchemaDescription+Types.swift:357` `hand/description-matches-code` — The new type text "One page of a search of the tasks, the best match first." is not true for a query with no plain word and no phrase, for example `#bug`. Such a query has no ranking text, so the registry gives the tier `listing`: the newest `updated` first, then the id. Change the text so that it says the two orders. The text of `Board.searchTasks` also says "the best match first": correct the cause there too if it is in the same file.
