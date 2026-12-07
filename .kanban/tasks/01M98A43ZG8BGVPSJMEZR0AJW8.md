---
assignees:
- claude-code
position_column: todo
position_ordinal: '8680'
title: Remove translateFilter, the filter agent and its model from the endpoint
---
Decision of the user (2026-12-07, by the coordinator): "i just want to type words in a box and have it treated as a filter. i want the filter language to be shared and generic". No model translates a sentence into a filter.

- Remove the query `translateFilter`, its types, the filter agent, its model, its name check and its tests and documents.
- KanbanViewKit removes its path now (its own session).

#contract