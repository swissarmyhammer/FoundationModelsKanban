---
position_column: todo
position_ordinal: '80'
title: Task search uses the one search of the registry
---
## Context

Decision of the user (2026-12-06): search is general. FoundationModelsMetadataRegistry has the one query syntax and the one search, and it works the same for each noun. No noun has a query parser, a key list or a filter of its own. The purpose of a general metadata registry is that search does not work differently for each noun.

The metadata of an item is general: its YAML metadata (each key and value), `name`, `description`, `tags`, and the dates `created` and `updated`. A `key:value` term of a query matches the metadata key of the item, whatever the noun is. A noun adds nothing to the syntax: it only gives the metadata of its items to the registry.

The contract is the section "The search" of `TestudoApp/features/catalog-contract.md` (TestudoApp, newest `main`). Read it before you start.

General rules: no caller breaks; `search(intent:limit:)` and an item with no metadata work as before. Make each test deterministic. Write file content in ASD-STE100 Simplified Technical English.

## What

- Each task item gives its metadata to the registry: `name` (the title), `description`, `tags`, `created`, `updated`, and the facts `column`, `assignee` and `project`.
- Each search of the tasks, in the tool and in the endpoint, gives the text of the query to `search(query:…)` of the registry with `SearchQuery`. It does nothing more with the text.
- An old call with plain words gives the same items as before.
- The filter expression of `list tasks` (`#tag`, `@assignee`, `$project`) is an older second syntax. Send the coordinator a proposal for how it becomes the one syntax with no broken caller, before code.

## Tests

- A phrase, an exclusion, `#tag`, a `key:value` term of the metadata and a date range in a search of the tasks.
- The tool and the endpoint give the same items for the same query.

## Rules

- This package writes no query parser, no key list and no filter after the search. If a case looks special, do not write code for it: send it to the coordinator (session `swissarmyhammer-92`), who gives it to the registry session as a general rule.
- Do this after FoundationModelsMetadataRegistry has pushed its tasks Search 1 to Search 3; the coordinator sends the commit id.