---
assignees:
- claude-code
position_column: todo
position_ordinal: '8380'
title: 'Endpoint pages: searchTasks, Column/Actor/Tag.tasks, history and timeline in pages of 10'
---
Card 4 of the accepted design of the task operations (coordinator, 2026-12-07). Audit facts: ^g9wkhsx. It waits for the Extras page type (see card 2).

- `searchTasks`: `first` is optional, with the default of `ListPaging.defaultSize`.
- `Column.tasks`, `Actor.tasks` and `Tag.tasks` are lists of the noun `task`: they give `TaskPage(filter, first, after)`.
- `Board.history` gives `ChangePage(filter, since, first, after)`, newest first; `after` gives the older changes, and `since` stays the lower limit.
- `Task.timeline` gives `TimelinePage(first, after)`.
- KanbanViewKit must change in the same cutover: the `Board` query reads `columns { tasks { items … } nextCursor }` and follows the cursor or sends its own count; `Task.timeline` reads `items` and `nextCursor`.

#contract