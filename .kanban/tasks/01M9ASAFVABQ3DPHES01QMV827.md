---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bcnz4y9gy5p041z02w665f
  text: 'Extras (2026-12-08): the trash check and the group check will take `omittedInputs: [GraphQLCatalogOmittedInput(field:input:reason:)]`, for example (`restoreTask`, `trashID`, "A node has one copy in the Trash, so a trash id selects nothing."). A stated omission removes the "has no input field trashID" problem; one that the endpoint DOES have, or one with no reason, is a problem. When Extras sends the id: pin it, state the omission there, and remove Kanban''s own `KanbanOperationToolTests.trashExceptions` filter.'
  timestamp: 2026-12-08T17:54:33.246825+00:00
position_column: todo
position_ordinal: '9080'
title: 'Tool surface 4: move the conformance tests to the group check'
---
Part of ^b1bzgpy. The tests that use the shared page and trash checks today move to the group check of Extras.
Depends on: step 3 (HELD), the ids of step 1 (Extras). Step 4 of the coordinator (Extras drops the old check) comes after this.