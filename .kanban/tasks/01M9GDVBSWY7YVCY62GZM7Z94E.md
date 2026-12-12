---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ndeacfzv6jj3afyewf4rk0
  text: |-
    ### implement — changed
    - Card check: nothing obsolete. The board gate, direct-door gate and per-loop cancel points do not touch this path; the behaviour is `followMovedRelatedBoard` passing `KanbanHostClosedError` up (card text accurate).
    - Test: `HostCloseWorkTests.subscriptionOnMovedRelatedBoardStaysOpenUntilClose`. A subscription of the view on the related board; round held, board moved, close started, round released; a held call of a third view keeps the close from stopping engines. Order recorded: "held call released" must come before "subscription ended" (the stream ends only when the close stops the engines). No sleeps; waits are TestGate/requireEnd with FolderEventWait limit.
    - Shared setup extracted into `MovedRoundFixture`; `movedRelatedBoardInRoundAtCloseIsKept` now uses it (same behaviour).
    - Red: test passed at once, so I broke `followMovedRelatedBoard` (closed error forgets the board instead of throwing): new test failed (order.events mismatch), as did the existing kept-board test. Restored; Sources has no diff.
    - divergence.md §53: "not checked" line replaced by the new test.
    - Full root suite: 2202 tests passed, 4 known issues (before), 0 failures; IntegrationTests: 2 passed. No Kanban warnings (only SwiftPM "missing creator ... mlx-swift_Cmlx.bundle").
  timestamp: 2026-12-12T15:20:15.503159+00:00
- actor: claude-code
  id: 01m9ndfshp51g0pqpsjpqt0z5e
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD, counts findings 0, confirmed 0, refuted 0 (HostCloseWorkTests.swift reviewed; divergence.md has no validator). MovedRoundFixture used at two call sites (no dead code, checked by hand). Divergence §53 "not checked" line replaced by the new test's description.
    - next: moved to done
  timestamp: 2026-12-12T15:21:03.798108+00:00
- actor: claude-code
  id: 01m9ndfzym3nap9fh4wy8wsvs7
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — HostCloseWorkTests.swift (new test + MovedRoundFixture), divergence §53; red against a deliberate break, then restored
    - test: green — root 2202 tests (4 known issues), IntegrationTests 2
    - commit: ffd24a9b (pushed)
    - review: clean — 0 findings; task done
  timestamp: 2026-12-12T15:21:10.356910+00:00
position_column: done
position_ordinal: ffffa080
title: 'Test: a subscription on a moved related board stays open until the host close ends it'
---
From the round-4 review of ^tz2k7k4 (items R4/N1): the test movedRelatedBoardInRoundAtCloseIsKept proves the view keeps the related board and (after the rebase) that the held round logs nothing. It does not prove that a subscription of the view on that board stays open until the close ends it. The lane said this check is not small; divergence §53's test list says it is not checked. Add the test (a fake events service, gates with named limits), then remove the "not checked" line from §53.