---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9aw50y528w569e50d7wm5bg
  text: 'Coordinator (2026-12-08), for step 3 (skills): `Documentation/kanban/SKILL.md` in the new form: a model uses `graphql`, group `kanban`; no `tools.kanban.*`, no `runKanban`. Each example is a GraphQL document that this card RAN against the endpoint (record the run in the card). The skills repository has a draft branch `tool-surface` (0c1f7ac). When this card is on Kanban main, send the main id to swissarmyhammer-f0, who copies the file whole to `skills/kanban/SKILL.md` on that branch. No start before the step 3 release.'
  timestamp: 2026-12-08T13:05:40.805210+00:00
depends_on:
- 01M9ASAB1N4XTZP9W1T3WDFVA9
- 01M9ASAHRT1JQSMVSXW66WZWKH
position_column: doing
position_ordinal: '8180'
title: 'Tool surface 6: the skill document and README say a model uses graphql, group kanban'
---
Part of ^b1bzgpy. Documentation/kanban/SKILL.md and README.md: a model reads and changes the board through the `graphql` tool, group `kanban`; examples are GraphQL documents of the group. No text about the old tool operations.
Depends on: Tool surface 1 and 5 (step 3, HELD).