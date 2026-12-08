---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9apf1h6tevgx7e2gewxce9x
  text: 'Coordinator (2026-12-08): the input aliases of the shared noun table (for example `removeColumn` for `trashColumn`) are not stored forms. They STAY: a model sends them, and the contract names them. The plan of this card is accepted.'
  timestamp: 2026-12-08T11:26:17.638290+00:00
position_column: todo
position_ordinal: 8b80
title: Remove each reader, alias or fix for an old stored form
---
The user's decision (2026-12-08): "again, there is no need for backward compatibility". Find each place in Sources that reads, aliases or fixes an OLD STORED form (on-disk files: event log lines, node files, board files, tag/column ids, old marker forms, old ref forms, migrations, doctor fixes for old data) and remove it, with its tests and doc text. Docs say only what the code does now.

Out of scope: input aliases of the GraphQL API and the tool (for example `removeColumn` for `trashColumn`, the verb aliases of the noun table). They are not stored forms; they come from the shared Extras noun table.

Do this after lanes T2, tags2 and pages8 are on main, to keep the merges simple. Step 1: an audit list (file:line, what old form, why) on this card. Step 2: remove them in one lane.