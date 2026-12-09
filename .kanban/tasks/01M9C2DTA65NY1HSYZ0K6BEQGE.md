---
assignees:
- claude-code
position_column: doing
position_ordinal: '80'
title: 'PRIORITY: each field of the kanban group has its declared operation mark'
---
From the coordinator (2026-12-08), PRIORITY: ACPAgent's lane K (the `graphql` mount) cannot merge without it. Since Rules 520c262 the gate sends each mutation field with NO operation mark to the rule check with EVERY action fact (change, delete, network, send, delegate), so `secrets-out` runs the judge model on each person's edit (3–7 s, refused when the judge is not loaded). Kanban's endpoint has no marks today (`GraphQLFieldMarks.none`).
DO: return `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:)` (Extras 1fa4cfb or newer; the feed mark in 4f4165f) from the endpoint's `fieldMarks`, with a rename map where a field's operation has another name, and a declared GraphQL-only operation for each field that has no tool operation; so that NO root field, no feed (`changes`/`kanbanChanged`) and no field that gives content is left without a mark.
Tests: the group check reports no unmarked field; a plain edit (update, tag, rename, move) has the fact `change` and no `network` or `send`; a delete (trash, emptyTrash) has its fact; a field that gives content has its read operation.
Then send the main id to foundationmodelsacpagent-76 and swissarmyhammer-f0 with "each field of kanban has a mark", or the list of fields that cannot have one yet and why.