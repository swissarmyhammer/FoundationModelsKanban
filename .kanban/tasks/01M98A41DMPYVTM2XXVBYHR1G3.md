---
assignees:
- claude-code
position_column: todo
position_ordinal: '8580'
title: Measure the tool tokens before and after, and update the documents of the task operations
---
Card 6 of the accepted design of the task operations (coordinator, 2026-12-07).

- Measure the tokens of the tool description and schema before and after card 5, with `ModelTextBudget.countTokens` of a session model. Before (characters, 2026-12-07): description 3,930 characters (695 words), schema JSON 810 characters.
- Update README, `Documentation/kanban/SKILL.md`, divergence.md and the tool description.

#contract