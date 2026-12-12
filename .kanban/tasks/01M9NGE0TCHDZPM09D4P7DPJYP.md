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
position_column: doing
position_ordinal: '8180'
title: Pin MetadataRegistry 9608dfa (canSeeTarget / TargetVisibility are gone) and fix the stale comment in Observe/ChangeFilter.swift
---
From the coordinator (swissarmyhammer-4e, 2026-12-12): FoundationModelsMetadataRegistry main is 9608dfa; `canSeeTarget`, `TargetVisibility` and `SearchMetadata.visible(to:)` are gone there. Kanban pins 571be00. Kanban uses neither name in code (only a doc comment in Observe/ChangeFilter.swift near line 74 mentions one): grep Sources, Tests, README, divergence to confirm. Move the pin in Package.resolved (and IntegrationTests/Package.resolved if it lists it) to 9608dfa, fix every break and every text that still names the removed API, run the full root suite and IntegrationTests green with zero Kanban warnings. Then card ^rg58gv7 (needs trashGroup in MetadataRegistry) follows when that package sends its id.