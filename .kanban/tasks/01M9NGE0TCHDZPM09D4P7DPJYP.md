---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ngrcc06damj4sqcxc4qvh0
  text: |-
    ### implement — changed
    - MetadataRegistry pinned d6b497e (coordinator update) in both Package.resolved files; Package.swift unchanged (branch main).
    - The pin brought a break outside Kanban code: FoundationModelsMultitool 60147f3 used TargetVisibility. Moved its pin to origin/main 646fd33 (no TargetVisibility there); IntegrationTests does not list Multitool.
    - Doc comment in Observe/ChangeFilter.swift now names SearchQuery.unknownKeys(in:parents:). No other use of the removed names in Sources, Tests, README, divergence.md, Documentation.
    - swift build --build-tests complete; root suite 2231 tests/200 suites passed (4 known issues, existing); IntegrationTests 2 tests passed. Only warning is SwiftPM "missing creator for mutated node" (mlx-swift_Cmlx.bundle), none from Kanban.
  timestamp: 2026-12-12T16:18:10.944309+00:00
- actor: claude-code
  id: 01m9ngstxr3f7tascm1dt0723s
  text: |-
    ### review — clean
    - review sha HEAD~1..HEAD: 0 findings (ChangeFilter.swift reviewed; Package.resolved files have no validator).
    - Both Package.resolved pin MetadataRegistry d6b497e (descendant of 9608dfa; matches .build/checkouts HEAD); Multitool 646fd33 only in root file (IntegrationTests does not list it), matches checkout.
    - No canSeeTarget/TargetVisibility/visible(to:) in Sources, Tests, README, divergence, Documentation, nor in the pinned Registry or Multitool Sources (only card text in .kanban).
    - ChangeFilter.swift comment is true: public SearchQuery.unknownKeys(in:parents: = []) exists in SearchTextTest.swift of the pinned registry.
    - Card comment states why Multitool moved (60147f3 used TargetVisibility).
    - next: none
  timestamp: 2026-12-12T16:18:58.616521+00:00
- actor: claude-code
  id: 01m9ngt2639txa8fq9jdyxn0b2
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — MetadataRegistry d6b497e, Multitool 646fd33 (60147f3 used TargetVisibility), ChangeFilter.swift comment
    - test: green — root 2231 tests (4 known issues), IntegrationTests 2
    - commit: 50aeec97 (pushed)
    - review: clean — 0 findings; task done
  timestamp: 2026-12-12T16:19:06.051237+00:00
position_column: done
position_ordinal: ffffa580
title: Pin MetadataRegistry 9608dfa (canSeeTarget / TargetVisibility are gone) and fix the stale comment in Observe/ChangeFilter.swift
---
From the coordinator (swissarmyhammer-4e, 2026-12-12): FoundationModelsMetadataRegistry main is 9608dfa; `canSeeTarget`, `TargetVisibility` and `SearchMetadata.visible(to:)` are gone there. Kanban pins 571be00. Kanban uses neither name in code (only a doc comment in Observe/ChangeFilter.swift near line 74 mentions one): grep Sources, Tests, README, divergence to confirm. Move the pin in Package.resolved (and IntegrationTests/Package.resolved if it lists it) to 9608dfa, fix every break and every text that still names the removed API, run the full root suite and IntegrationTests green with zero Kanban warnings. Then card ^rg58gv7 (needs trashGroup in MetadataRegistry) follows when that package sends its id.