---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9aw50y528w569e50d7wm5bg
  text: 'Coordinator (2026-12-08), for step 3 (skills): `Documentation/kanban/SKILL.md` in the new form: a model uses `graphql`, group `kanban`; no `tools.kanban.*`, no `runKanban`. Each example is a GraphQL document that this card RAN against the endpoint (record the run in the card). The skills repository has a draft branch `tool-surface` (0c1f7ac). When this card is on Kanban main, send the main id to swissarmyhammer-f0, who copies the file whole to `skills/kanban/SKILL.md` on that branch. No start before the step 3 release.'
  timestamp: 2026-12-08T13:05:40.805210+00:00
- actor: claude-code
  id: 01m9dbt3x4rrvndk8jd2tgkbzv
  text: |-
    ### implement — changed
    - evidence: bc190d98 on lane/toolsurface. Documentation/kanban/SKILL.md: a model uses the `graphql` tool, group `kanban`; no tools.kanban, no run/runKanban; 33 ```graphql documents, each with a ```json part of its response. KanbanSkillTests RAN each document in skill order with Multitool's UnifiedGraphQLTool (session bound) on one git board, actor `agent`: 11 tests passed, and in the full suite (2174 passed). README sections 3 and 4 (graphql tool, tools.graphql) with tests. Found: through the group, a wrong name or a removed Rust parameter gives GRAPHQL_VALIDATION_FAILED (no extensions.rewrites, no REMOVED_PARAMETER); the skill says so.
    - next: after merge to main, send the main id to swissarmyhammer-f0 for skills/kanban/SKILL.md.
  timestamp: 2026-12-09T12:17:49.476214+00:00
- actor: claude-code
  id: 01m9dbt7awxhhg1bmwy0zbbr9a
  text: 'Correction to the step record above: the skill has 25 ```graphql documents, not 33.'
  timestamp: 2026-12-09T12:17:52.988271+00:00
depends_on:
- 01M9ASAB1N4XTZP9W1T3WDFVA9
- 01M9ASAHRT1JQSMVSXW66WZWKH
position_column: done
position_ordinal: fff880
title: 'Tool surface 6: the skill document and README say a model uses graphql, group kanban'
---
Part of ^b1bzgpy. Documentation/kanban/SKILL.md and README.md: a model reads and changes the board through the `graphql` tool, group `kanban`; examples are GraphQL documents of the group. No text about the old tool operations.
Depends on: Tool surface 1 and 5 (step 3, HELD).