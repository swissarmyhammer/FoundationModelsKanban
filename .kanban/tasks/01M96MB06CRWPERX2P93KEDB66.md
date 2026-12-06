---
position_column: todo
position_ordinal: '80'
title: Task search uses the general query and fields
---
## Context

Decision of the user (2026-12-06): the query syntax of a search and the fields `name`, `description` and `tags` are general concepts. They belong in FoundationModelsMetadataRegistry, not in the code of one noun. Today only the session search has a query syntax: Multitool parses it (`Capabilities/Sessions/SessionSearchQueryParser.swift`, `SessionSearchQuery.swift`), and ACPAgent filters the matches after the ranking (`Search/TranscriptSearchFilter.swift`). The registry has only `search(intent:limit:)` and reads each item as one opaque text (`SearchableMetadata.renderBlock()`). Skills, agents, rules and kanban tasks give the raw text to it.

The contract is the section "The search" of `TestudoApp/features/catalog-contract.md`. Read it before you start.

General rules: no caller breaks; `search(intent:limit:)` and an item with no declared field work as before. Make each test deterministic. Write file content in ASD-STE100 Simplified Technical English.

## What

- A task item declares `name` (the title), `description`, `tags`, `date`, and the facets `column`, `assignee` and `project`.
- The task search parses the query with `SearchQuery` of the registry, with the domain keys `column`, `assignee`, `project`. The existing filter expression of `list tasks` (`#tag`, `@assignee`, `$project`) keeps its meaning; say in the task how the two fit together, and send the coordinator the design before code.

## Tests

- A phrase, an exclusion and `#tag` in a task search.

Do this after FoundationModelsMetadataRegistry has pushed its tasks Search 1 to Search 3; the coordinator sends the commit id. #search-consistency