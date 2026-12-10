---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9h4pknpqmvk1rqpjkwh6acg
  text: |-
    ### review — clean
    - evidence: `review sha 30c06c6c..641b2dcd` gave 0 findings (7 tasks, 0 failed). The work is in commits 6b257ed8 and c417c748, under ^rvhax8p. The engine did not review README.md, Tests/Fixtures/kanban.graphql, or divergence.md, because no validator matches them. I read the applicable text of README.md and kanban.graphql by hand.
    - Criterion 1 (`total`) is met.
      - Code: Sources/FoundationModelsKanban/Search/TaskSearch.swift:128-137. A later page has no `total`.
      - Test: Tests/FoundationModelsKanbanTests/Search/TaskSearchTests.swift:577-594. The first page gives the count of all matches. The second page has items and its `total` is null.
      - Schema text: Tests/Fixtures/kanban.graphql:190 and :825. README.md:664-669.
    - Criterion 2 (`unknownKeys`) is met.
      - Code: TaskSearch.swift:128-130. Only an empty first page keeps the keys. `Page.withUnknownKeys` of FoundationModelsExtras (revision 6614ca16) sorts them and removes duplicates.
      - Order test: TaskSearchTests.swift:536-546.
      - Presence tests: TaskSearchTests.swift:518-525 (key of the query), :527-534 (key of the filter), :551-558 (a page with tasks has no keys), :560-575 (an empty later page has no keys).
      - Schema text: kanban.graphql:190 and :820. README.md:669-672.
    - I did no local build. The caller reports that the full suite passed (2177 tests).
    - next: none. The card moves to done.
  timestamp: 2026-12-10T23:30:32.246471+00:00
position_column: done
position_ordinal: ffff8c80
title: 'searchTasks: the page texts of total and unknownKeys do not agree with the search of the registry'
---
Found during ^rvhax8p, from a read of the registry source at e71698c. No test showed it yet.

`TaskSearchPage` now has the field texts of the shared page type of FoundationModelsExtras. The search of the registry (`MetadataSearcher.searchPage`) possibly does two things that these texts do not say:

- `unknownKeys`: `SearchPage.unknownKeys` of the registry gives the keys "in lower case and in the order of the query". The shared text says "sorted. Empty unless a filtered first page is empty."
- `total`: `SearchPage.total` of the registry is "the count of the matches of this page and of each page after it". The shared text and README.md say that the count is of all the matches, on each page.

Work: write a test for a second page of a search and for a search with two unknown keys. Then correct the behaviour (in Kanban or in the registry) or the texts.

## Acceptance Criteria
- [x] A test shows the value of `total` on the second page of `searchTasks`, and it agrees with the schema text and README.md.
- [x] A test shows the order and the presence of `unknownKeys` of `searchTasks`, and it agrees with the schema text and README.md.