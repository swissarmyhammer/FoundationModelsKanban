---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bgxv9d1nshyz66r1a2thfv
  text: |-
    ### implement — changed
    - evidence: lane/step3 18b8706. EmptyTrashInput → EmptyTrashTasksInput (Swift type and GraphQL name, no alias); golden SDL, README, SKILL.md, divergence §42. Rule 7 of Extras 376065e accepts it (endpoint check []). Send the id to testudoapp-a4 and kanbanviewkit-15 at the merge.
    - next: review.
  timestamp: 2026-12-08T19:08:45.741155+00:00
depends_on:
- 01M9980GJCFXQK52G9V36R4BNK
position_column: done
position_ordinal: ffed80
title: 'Tool surface 3: rename EmptyTrashInput to EmptyTrashTasksInput'
---
Part of ^b1bzgpy. The convention `EmptyTrash<Nouns>Input` of the unified namespace. Update the golden SDL and KanbanViewKit's lines.
Depends on: ^36r4bnk (T2 on main), and step 3 (HELD).