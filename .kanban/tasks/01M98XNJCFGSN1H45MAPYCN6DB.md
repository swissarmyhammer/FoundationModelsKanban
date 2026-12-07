---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98xx9r621wj19bfrj24qw3v
  text: |-
    ### Decision of the user (2026-12-07): "Keep it as today" — option (b) is the final form
    - An external client can change the board of a session that it owns or started (`BoardReach.ownBoard`; the tunnel of ACPAgent checks the folder with `requireVisibleFolder`). Each mutation of the `kanban` endpoint accepts it.
    - Each mutation is a `GraphQLCatalogOwnAccess`, with the reason: "The kanban endpoint keeps its own access rules; an external client writes only to its own board (decision of the user, 2026-12-07)." The conformance test of card ^szx2afe (`KanbanOperationToolTests.conforms`) states it.
    - The limit of the rule has a test already: `ViewerReachTests.externalViewerIsRefused`. Each mutation case of `refusedCases` (for example `addTask` with a `board` field, and `collectBoards`), sent by an external viewer to a sibling board in each ref form, gives `UNREACHABLE_BOARD` and writes nothing there. `refusalDoesNotRevealBoard` shows that this refusal is the same as for a board that does not exist.
    - The coordinator states the exception in the contract.
  timestamp: 2026-12-07T18:57:55.974532+00:00
position_column: done
position_ordinal: ffde80
title: 'An external viewer can change a board through the kanban endpoint: all 42 mutations accept it'
---
A product and security choice of the USER (the coordinator asks the user). Found by `GraphQLCatalogConformance` in card ^szx2afe on 2026-12-07.

## Facts
- Each of the 42 mutations of the `kanban` endpoint accepts a viewer with the trust `external` and gives no `EXTERNAL_CLIENT_READ_ONLY`. This includes `addTask`, `updateTask`, `removeTask`, `undoChange`, `repairLinks` and `collectBoards`. A test sent each mutation as an external client: some ran with no error, and the others gave only an error of their input (`NOT_FOUND`, `INVALID_SLUG`, …), not a refusal.
- The catalog contract says: "Each mutation of the endpoint of a catalog noun refuses a viewer with the trust `external` with `EXTERNAL_CLIENT_READ_ONLY`. An endpoint that is not a catalog (`snapshots`, `kanban`) keeps its own access rules." The noun `task` is now a catalog noun, and its endpoint is the `kanban` endpoint.
- The reach rule of today (`BoardReach`): an external viewer reaches only the board of its working directory. It can read and change that board.
- Who writes as an external viewer today:
  - KanbanViewKit sends each query, mutation and subscription with `viewer: nil`, never `external` (fact from the coordinator, 2026-12-07).
  - `KanbanTool` sends `viewer: nil`.
  - An ACP client through the GraphQL tunnel of the host comes as `external`. Whether such a client writes the board today is not known; the coordinator asks ACPAgent.
- Card ^szx2afe step 4 keeps the behavior (option (b)): each mutation is a stated `GraphQLCatalogOwnAccess`, with the reason "the kanban endpoint keeps its own access rules (catalog contract)".

## Options
- (a) The `kanban` endpoint refuses each mutation for an external viewer with `EXTERNAL_CLIENT_READ_ONLY`, as each catalog endpoint does. An external client then only reads the board.
- (b) Keep the rule of today (the state after ^szx2afe).
- (c) Only the catalog task mutations (`addTask`, `updateTask`, `removeTask`) refuse an external viewer. The other mutations keep the rule of today.

#contract #security