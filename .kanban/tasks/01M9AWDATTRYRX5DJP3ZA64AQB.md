---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9awe864fsxvy6s1pxwdyf1w
  text: 'Coordinator correction (2026-12-08): do NOT start before Extras says by name that its A0 is on main. Extras'' catalog conformance still requires each mutation to refuse an external client; A0 removes that first. Pin that Extras main in this card.'
  timestamp: 2026-12-08T13:10:43.140937+00:00
- actor: claude-code
  id: 01m9awkhmgvxaha90fc4c8cftp
  text: 'Extras main 25d493e (2026-12-08): A0 (25d493e) is on main: the conformance no longer requires the external refusal. Use `GraphQLFieldMark(operation:)` and `GraphQLViewer(clientId:…)` with no `trust`. K2 (67aeb60) is also in it: the filter check, and `unknownKeys: [String!]!` on the page of a list with a filter. Pin Extras 25d493e in this lane. READY to start; it waits only for disk (136 GiB now): it starts in the worktree of the first lane that merges.'
  timestamp: 2026-12-08T13:13:36.656836+00:00
position_column: todo
position_ordinal: '9380'
title: 'Remove the external client: a valid token has full access'
---
The user's decision (2026-12-08, through the coordinator): the "external client" concept goes ("that's a nonsense concept, and a nonsense rule"). There is one kind of connection: a valid token has full access. No alias, no migration.

STEP A (now; it breaks no package): remove each use of `GraphQLViewer.trust == .external` in Kanban, and what exists only for it:
- Sources/FoundationModelsKanban/GraphQL/BoardReach.swift: `BoardReach` (`.ownBoard` exists only for `.external`), and its callers (`readsRelatedBoards`, `checkReachesOtherBoards(for:)`);
- the errors that only `.ownBoard` gives (`unreachableBoard(reference:)`, `unreachableBoards(field:)`, and their codes), if nothing else gives them;
- Tests/FoundationModelsKanbanTests/CrossRepo/ViewerReachTests.swift, and the rows in the error tests and the golden SDL;
- README.md (~line 210), and any SKILL.md or divergence.md text on the external viewer.
The Extras type stays until each package is done. Then tell foundationmodelsextras-4c "no use left" by name, and send the main id to swissarmyhammer-f0.

Start when the disk is above 150 GiB, or in the worktree of a lane that has merged.