---
assignees:
- claude-code
position_column: todo
position_ordinal: a380
title: 'searchTasks: the page texts of total and unknownKeys do not agree with the search of the registry'
---
Found during ^rvhax8p, from a read of the registry source at e71698c. No test showed it yet.

`TaskSearchPage` now has the field texts of the shared page type of FoundationModelsExtras. The search of the registry (`MetadataSearcher.searchPage`) possibly does two things that these texts do not say:

- `unknownKeys`: `SearchPage.unknownKeys` of the registry gives the keys "in lower case and in the order of the query". The shared text says "sorted. Empty unless a filtered first page is empty."
- `total`: `SearchPage.total` of the registry is "the count of the matches of this page and of each page after it". The shared text and README.md say that the count is of all the matches, on each page.

Work: write a test for a second page of a search and for a search with two unknown keys. Then correct the behaviour (in Kanban or in the registry) or the texts.

## Acceptance Criteria
- A test shows the value of `total` on the second page of `searchTasks`, and it agrees with the schema text and README.md.
- A test shows the order and the presence of `unknownKeys` of `searchTasks`, and it agrees with the schema text and README.md.