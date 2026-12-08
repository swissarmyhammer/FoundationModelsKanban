---
assignees:
- claude-code
position_column: todo
position_ordinal: '8880'
title: 'KanbanViewKit: BoardModel.tagSlug(of:) changes to the one tag rule of Extras'
---
From ^3nj9ye9 (Tags: one compare rule for each noun). The card says KanbanViewKit's own copy of the old slug rule, `BoardModel.tagSlug(of:)` (Sources/KanbanViewKit/Model/BoardModel+TaskVerbs.swift), changes in the same step. The lane of ^3nj9ye9 works only in FoundationModelsKanban (sibling repositories are read-only for it), so this part is not done there.

- Replace `tagSlug(of:)` with `TagKey.normalized(_:)` / `TagKey.isSame(_:as:)` of FoundationModelsExtras (7babcca or later).
- Compare a member with the tag name by key, not with the tag id (an old tag `C#` has the id `c`; a new tag's id is the percent-encoded key, `c++` -> `c%2B%2B`, with a `~2` suffix on a collision).
- Pin FoundationModelsKanban at the commit of ^3nj9ye9.