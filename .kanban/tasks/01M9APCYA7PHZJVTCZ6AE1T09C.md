---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9apf1h6tevgx7e2gewxce9x
  text: 'Coordinator (2026-12-08): the input aliases of the shared noun table (for example `removeColumn` for `trashColumn`) are not stored forms. They STAY: a model sends them, and the contract names them. The plan of this card is accepted.'
  timestamp: 2026-12-08T11:26:17.638290+00:00
- actor: claude-code
  id: 01m9b6636e6ay3q9364w3p7fp8
  text: |-
    Step 1, the audit (2026-12-08, on main 0e07acd). REMOVE (the user's rule; no question needed):
    - A1–A3 the old `files` count form of a transaction line: `TransactionFiles.count` (Events/Event.swift:181-226, the Int decode and encode), the count check in Events/TransactionCheck.swift:57-66, and a line with no `files` (TransactionCheck.swift:58 `case nil`): a commit line always records the list now (Tool/Commit.swift:1089). Tests: EventTests:145, :167; TransactionCheckTests:43-48, :233, :242, :251, :325, :336; fixtures that write events without files must record files. A4 doc: divergence.md:576, :581, :671-672, :1466.
    - B1 the `~N` suffix ids (Tags/TagID.swift:16-20, :41-49, :137-152): only an old-rule id can hold the encoded key of another key. B2 the one-key order (TagID.swift:52-104, Model/Graph.swift tagSlotsByKey): two tags with one key come only from old ids; with B1 gone a key maps to one id. B5 the virtual-tag-named real tag filter (Search/NodeSearchItem.swift:154-171). B4 the doc and schema text for B1/B2/B5 (README.md:532-551, SKILL.md:227, :360, SchemaDescription+Mutations.swift:783, golden :1641). Tests: TagCompareRuleTests (oldCSharpID fixture and its tests), TagLookupTests :93-:105, :152, VirtualTagSlugTests:37-39. Tell KanbanViewKit at the merge: no suffix ids, no tie order.
    - D1 plan.md:500-505 (an old property name is read); no code. F1 ReservedSlugTests:206-235 and TagSlug.swift:86-87 doc. E1 wording only ("an old board" in BareBoard.swift:63, divergence.md:1052).
    KEEP: B3 `tag/<id>` decoding (it is the current ref form, input forgiveness); C1 IncompatibleBoard (a guard that refuses the Rust product's folders; it reads nothing; removing it lets Swift write into Rust folders); D2 `unknownProperties` (tolerance of NEWER lines, not old ones).
    Step 2 (one lane) after the step 3 first-half lane, to keep the merges simple.
  timestamp: 2026-12-08T16:01:01.646707+00:00
position_column: todo
position_ordinal: 8b80
title: Remove each reader, alias or fix for an old stored form
---
The user's decision (2026-12-08): "again, there is no need for backward compatibility". Find each place in Sources that reads, aliases or fixes an OLD STORED form (on-disk files: event log lines, node files, board files, tag/column ids, old marker forms, old ref forms, migrations, doctor fixes for old data) and remove it, with its tests and doc text. Docs say only what the code does now.

Out of scope: input aliases of the GraphQL API and the tool (for example `removeColumn` for `trashColumn`, the verb aliases of the noun table). They are not stored forms; they come from the shared Extras noun table.

Do this after lanes T2, tags2 and pages8 are on main, to keep the merges simple. Step 1: an audit list (file:line, what old form, why) on this card. Step 2: remove them in one lane.