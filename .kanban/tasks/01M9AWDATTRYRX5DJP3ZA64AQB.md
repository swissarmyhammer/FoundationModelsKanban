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
- actor: claude-code
  id: 01m9axwjhar9rxgq56d1g5vkkr
  text: |-
    Picked up in worktree FoundationModelsKanban-lanes/T2 (branch lane/external, on main dd8b30b). Research:
    - Extras pin: Package.swift takes Extras by `branch: "main"`; the pin is the revision in Package.resolved (as in b521295). Extras GitHub main is now 91276b7, past 25d493e, so `swift package update` is wrong: set the revision in Package.resolved to 25d493e3b7ac and ran `swift package resolve` (resolved at main (25d493e)). New since fcc36a2: 67aeb60 (K2: list takes filter; its page must have unknownKeys), 273f324 (one mutation result rule, no problem text changes), f71c31f (shared alias corrective in the tool resolver), 25d493e (A0: no external refusal check; GraphQLViewer trust defaults to userDevice; GraphQLFieldMark(operation:)).
    - Kanban uses of `.external`: only BoardReach (GraphQL/BoardReach.swift). Callers: BoardStore.reach (Schema.swift: replace(with:), resolution(ofBoardNamed:) -> ownBoardResolution, listedViews, reachableTargets), collectBoards (CollectBoardsField.swift), KanbanGraph (execute, subscribe, respond, startSubscription, runCall guard, SchemaRun.reach), CommitSession.run/runReading (Commit.swift).
    - Errors thrown only by the ownBoard paths: KanbanError.unreachableBoard(reference:) (ownBoardResolution), .unreachableBoards(field:) (checkReachesOtherBoards); code UNREACHABLE_BOARD; message helper ownBoardCorrection. Rows: KanbanErrorTests (two message tests), EndpointConventionTests (two rows).
    - KanbanViewerFixture (in ViewerReachTests.swift) is also used by ViewerActorTests and KanbanEndpointTests: its userDevice viewer must move to a file that stays.
    - Docs: README external viewer paragraph; plan.md §4.4 code list and the UNREACHABLE_BOARD rule; SKILL.md and divergence.md have no external-viewer text.
  timestamp: 2026-12-08T13:36:01.066380+00:00
- actor: claude-code
  id: 01m9ayfxp7nqjfzy52evbh1nbf
  text: |-
    BLOCKER: the Extras pin 25d493e does not build with any FoundationModelsMultitool on GitHub.
    - Extras 5bf1fa5 "feat(sessions)!: the session Trash replaces the archive" (an ancestor of 25d493e) removes `SessionState.archived` and `SessionDirectoryEvent.archived`.
    - Kanban's Multitool pin cb801b6 fails: SessionsAddressReader.swift:50 "type 'SessionState?' has no member 'archived'", SessionsGraphChanges.swift:74 "type 'SessionDirectoryEvent' has no member 'archived'".
    - Tried: Multitool main 3485afd (pins Extras 89eb784, which is before 5bf1fa5) with MetadataRegistry a97bf90: the same two errors. Multitool main is now b642344d and still uses `.archived`. No Multitool branch adapts to 5bf1fa5.
    - A pin before 5bf1fa5 does not work either: A0 (the default trust, GraphQLFieldMark(operation:)) is after it.
    - Kanban cannot fix it (other repos are read-only). Multitool must adopt Extras 5bf1fa5 on its main first; then pin that Multitool main here.
    State in the worktree (not committed): Package.resolved has Extras 25d493e (Multitool and MetadataRegistry back at cb801b6 and bd8a9a2). The source change is done but not compiled: BoardReach.swift and ViewerReachTests.swift removed; KanbanError.unreachableBoard(reference:), .unreachableBoards(field:), code UNREACHABLE_BOARD, ownBoardCorrection, BoardStore.reachArgument, ownBoardResolution(of:) removed; listedViews/reachableTargets/otherTargets no longer throw; the reach parameters of BoardStore.init, CommitSession.run/runReading, KanbanGraph respond/startSubscription and SchemaRun removed; the conformance test passes no ownAccess; viewers use GraphQLViewer(clientId:) with no trust (KanbanEndpointTests.client replaces KanbanViewerFixture); README and plan.md §4.4 updated. code_context callgraph had no call edges (no sourcekit-lsp), so grep and the compiler are the check.
  timestamp: 2026-12-08T13:46:35.079413+00:00
- actor: claude-code
  id: 01m9ayfzhnq7kbyjqa22sqce4h
  text: |-
    ### implement — stuck
    - evidence: `/tmp/sah-build swift build --build-tests` fails in .build/checkouts/FoundationModelsMultitool (SessionsAddressReader.swift:50, SessionsGraphChanges.swift:74: no member 'archived') with Extras 25d493e; the same with Multitool main 3485afd. No commit, no push.
    - next: Multitool adopts Extras 5bf1fa5 on main; then pin it with Extras 25d493e in lane/external, build, run the full suite, commit.
  timestamp: 2026-12-08T13:46:36.981841+00:00
- actor: claude-code
  id: 01m9aygy2hbzh8s1g1nm6jdq1x
  text: 'BLOCKED (2026-12-08): the work is written (lane/external f5e2dd0, local; not built, not pushed). Extras 25d493e comes after 5bf1fa5, which removed `SessionState.archived` and `SessionDirectoryEvent.archived`, and Multitool main b642344d still uses them. Asked foundationmodelsmultitool-29 for a Multitool main on Extras >= 25d493e. Then pin both, build, run the full suite, commit, push, review, merge, tell Extras "no use left", and send the main id to swissarmyhammer-f0.'
  timestamp: 2026-12-08T13:47:08.241516+00:00
- actor: claude-code
  id: 01m9ayh1qmnbpna8h44wkv0h8r
  text: 'Multitool (2026-12-08): its lane moves Multitool to Extras 25d493e, Router 89fdc87d and registry 66ab5ff, and adopts the session Trash (it fixes the two `.archived` uses). It is in its last step (merge, full run, push); Multitool sends the main id. Then pin Multitool and registry 66ab5ff (or what that Multitool main needs) together with Extras 25d493e.'
  timestamp: 2026-12-08T13:47:11.988658+00:00
- actor: claude-code
  id: 01m9az7x91eh7r2qv4ysgnw1jk
  text: 'Unblocked (2026-12-08): Multitool main 57198880 is on Extras 25d493e, Router 89fdc87d and registry 66ab5ff, and builds with the session Trash. Multitool says it breaks nothing (alias spellings and one added GraphQL field only). The lane rebases on main 96de5b6, pins these, builds, and runs the full suite.'
  timestamp: 2026-12-08T13:59:41.089187+00:00
- actor: claude-code
  id: 01m9b0j67xny39338w5a71md7j
  text: |-
    ### implement — changed
    - Unblocked by the coordinator. Rebased on main 96de5b6. Pins: Extras 25d493e, Multitool 57198880, MetadataRegistry 66ab5ff, Router 89fdc87d (checked in .build/checkouts after resolve).
    - Build fix: test files on main used ViewerReachTests.errorCodes(of:); the helper moved to NameRewriteTests.errorCodes(of:).
    - Registry 78b1a3b: SearchQuery.matches(_:defaultQuery:) now always adds not:trashed. BoardQuery.matches(showingTrash: true) now calls SearchQuery.matches(_:) (no Trash default). This fixed BoardQueryTests.doneTag and HistoryTests.historyTagFilterKeepsOnlyDelete. K2 needed no change (TaskPage has unknownKeys).
    - evidence: `/tmp/sah-build swift test`: "Test run with 2148 tests in 182 suites passed after 71.486 seconds with 1 known issue." (TaskPageTests.rootSearchConforms stays a known issue). Commits 10d3c3f (pins + BoardQuery), 2fcda54 (remove the external client); pushed lane/external.
    - next: review.
  timestamp: 2026-12-08T14:22:46.525156+00:00
- actor: claude-code
  id: 01m9b0zw5ep61p5r0hr4rtedhj
  text: |-
    ### review — clean
    - evidence: engine `review sha 96de5b6..2fcda54` (main checkout): 0 findings, 0 confirmed, 2 refuted, 35 attempted; 26 files reviewed. Package.resolved, README.md and plan.md had no validator, so I checked them by hand:
      - Pins in Package.resolved and .build/checkouts: Extras 25d493e3b7ac, Multitool 57198880bf6a, Router 89fdc87dd39b, MetadataRegistry 66ab5ff03b4c.
      - BoardQuery.matches(_:showingTrash:): when it shows the Trash, it uses `SearchQuery.matches(_:)` (registry: no default, `hidesTrash: false`). So `!#DONE` can match a tombstone (BoardQueryTests.doneTag), and the history and change feed keep TASK TRASHED (HistoryTests.historyTagFilterKeepsOnlyDelete; ChangeFilter `showingTrash: update.kind == .trashed`, purged). The default path uses `matches(_:defaultQuery:)` with `not:trashed`, so the Trash stays hidden unless the query names `trashed`.
      - BoardReach.swift, ViewerReachTests.swift, unreachableBoard/unreachableBoards, UNREACHABLE_BOARD and ownBoardCorrection are gone. The only viewers are `GraphQLViewer(clientId: "mac")` and `GraphQLViewer(clientId: "mac", actor:)`, with no trust.
      - In Sources, Tests, README.md, plan.md and divergence.md, a grep for external/ownBoard/UNREACHABLE/BoardReach finds no text on the old rule. The hits that remain are about other things: "real external system", the actor id `external/abc`, and "own board" in the local-ref sense.
      - README now says "There is one kind of connection: a client with a valid token has full access. A call with a viewer and a call with no viewer reach each board." The UNREACHABLE_BOARD code and its paragraph are gone from plan.md §4.4.
    - next: merge lane/external, tell foundationmodelsextras-4c "no use left", and send the main id to swissarmyhammer-f0.
  timestamp: 2026-12-08T14:30:14.958541+00:00
position_column: done
position_ordinal: ffe780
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