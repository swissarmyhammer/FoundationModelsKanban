---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99xjazpn5ha0m3wd7wpwcav
  text: '2026-12-08: sent to kanbanviewkit-15, with the exact lines, the endpoint behavior changes, and the pin (FoundationModelsKanban d20ab0c or later). This card closes when the kit reports that its change is in.'
  timestamp: 2026-12-08T04:11:11.222422+00:00
- actor: claude-code
  id: 01m9a15schbdvd84ck89vgvt7r
  text: 'Done by KanbanViewKit: its main is 8476b67 (the merge of c819bfe), tested with our ba1c250: 921 unit tests, and the full hosted run 724 passed, 0 failed. Its three questions are on the new card about tag lookup.'
  timestamp: 2026-12-08T05:14:14.289215+00:00
position_column: done
position_ordinal: ffe480
title: 'KanbanViewKit: BoardModel.tagSlug(of:) changes to the one tag rule of Extras'
---
From ^3nj9ye9 (Tags: one compare rule for each noun). The card says KanbanViewKit's own copy of the old slug rule, `BoardModel.tagSlug(of:)` (Sources/KanbanViewKit/Model/BoardModel+TaskVerbs.swift), changes in the same step. The lane of ^3nj9ye9 works only in FoundationModelsKanban (sibling repositories are read-only for it), so this part is not done there.

- Replace `tagSlug(of:)` with `TagKey.normalized(_:)` / `TagKey.isSame(_:as:)` of FoundationModelsExtras (7babcca or later).
- Compare a member with the tag name by key, not with the tag id (an old tag `C#` has the id `c`; a new tag's id is the percent-encoded key, `c++` -> `c%2B%2B`, with a `~2` suffix on a collision).
- Pin FoundationModelsKanban at the commit of ^3nj9ye9.