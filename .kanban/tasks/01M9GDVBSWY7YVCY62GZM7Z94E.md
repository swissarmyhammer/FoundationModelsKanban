---
assignees:
- claude-code
position_column: todo
position_ordinal: a080
title: 'Test: a subscription on a moved related board stays open until the host close ends it'
---
From the round-4 review of ^tz2k7k4 (items R4/N1): the test movedRelatedBoardInRoundAtCloseIsKept proves the view keeps the related board and (after the rebase) that the held round logs nothing. It does not prove that a subscription of the view on that board stays open until the close ends it. The lane said this check is not small; divergence §53's test list says it is not checked. Add the test (a fake events service, gates with named limits), then remove the "not checked" line from §53.