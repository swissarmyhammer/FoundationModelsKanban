---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gd2xd22rzwt24c73tkkc4g
  text: 'State (2026-12-10): parts 1 and 2 are done on main (the field-view check gives no problems; the safety-required break is in 44383445: marks personOnly: [] and parentOnly: []). Part 3 is NOT done: Kanban''s rows in /tmp/sah-shared/model-change-table.md (append only), with the output of GraphQLCatalogGroupConformance.modelChanges(of:), per /tmp/sah-shared/model-change-rule.md. I moved it to done by mistake and back.'
  timestamp: 2026-12-10T16:37:49.602365+00:00
position_column: todo
position_ordinal: 9f80
title: Extras safety-required break and the field-view check for the kanban group
---
From Extras (2026-12-09):
1) The field-view check (Extras branch `window` 213c738, card ewcqmbs): an operation of the field view (`.graphQL`/`.both`) that no field of the group runs is a problem. Run the group-check test on that branch and send Extras the problems, or "none". This comes after the security and watcher work.
2) The safety break (branch `safety-required`, 19dcc69): no default for RunPlane(userPresence:), GraphQLGate.check(isChildRun:), GraphQLTool.init(checks:), API.respond/subscribe(nameHints:), CatalogTags.write/untag(check:). A MUTATION mark states `personOnly:` and `parentOnly:`. Kanban's lines: /tmp/sah-shared/extras-safety-breaks.md.
3) The table /tmp/sah-shared/model-change-table.md: `personOnly: true` and `parentOnly: true` are the default for a mutation; `false` only with a one-line reason. Add Kanban's rows before Kanban merges its side, with the output of `GraphQLCatalogGroupConformance.modelChanges(of:)` beside them. The marks of what a model may change on a board are the user's call where the table does not decide.