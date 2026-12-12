---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9asaq0axqjvqgnq29sv3v4z
  text: '2026-12-08: the coordinator accepted the tool plan (Extras docs/SHARED-SURFACES.md main 035050d, part 9 the order). Split into six tasks: ^3wdfva9 (group), ^z2tke57 (exposure and marks), ^n15s6zr (EmptyTrashTasksInput), ^1qmv827 (group check), ^66wzwkh (remove KanbanOperationTool and run kanban), ^22c7wgr (docs). All wait for step 3, which is HELD. None starts now.'
  timestamp: 2026-12-08T12:16:21.514782+00:00
- actor: claude-code
  id: 01m9b2r31kr4bj6vsw8hemsqcv
  text: 'STEP 3 FIRST HALF RELEASED (coordinator, 2026-12-08 ~09:00 CST; /tmp/sah-shared/STEP3-first-half.md). Extras step 1 is complete on origin/main cd1567f: pin it or newer. To main, after pages8 (^wrkxh0c) and the registry step (^36r4bnk), in one lane: ^3wdfva9 the group (GraphQLCatalogGroupProviding, form `.catalog`, `kanbanChanged` and `cursor`, no enable/disable fields, a mutation that takes nothing has no argument, standard names keep standard meanings; example Marketplaces 8c23274); ^1qmv827 the group check `GraphQLCatalogGroupConformance.problems(group:tool:noun:columns:exceptions:operations:hostMakesKey:)` BESIDE the old check until step 4; the standard `search` uses the registry''s `searchPage` when the registry sends its id (`Page.init` public since Extras c92d66f); ^n15s6zr EmptyTrashInput → EmptyTrashTasksInput, a break: send the main id to testudoapp-a4 and kanbanviewkit-15; marks from the field view only if they change nothing for a model today. On a BRANCH only (push, do not merge): ^z2tke57 `exposure: .graphQL` on each kanban operation (an empty model view is legal, Extras 3161337 `hasModelOperations`), and any mark that hides an operation. ^66wzwkh stays HELD. A new requirement of the OLD check on the tool side is not built during the hold: it is a named known issue on the step 5 card. Send each main id and branch id to swissarmyhammer-f0; send Extras each thing of the type or the check that does not fit.'
  timestamp: 2026-12-08T15:00:57.011762+00:00
- actor: claude-code
  id: 01m9nd28qhh8z8tassmcmyavak
  text: |-
    2026-12-12 STEP 3 DECISION: KanbanOperationTool is KEPT (the card allows it: "KanbanTool stays only if the unified endpoint needs it to mount the Kanban schema"). Steps 1, 2, 4 were verified done on main 5804e370; the one step 4 leftover (SKILL.md "operation mark with its facts" sentence, a leftover of the removed marks, card ^rvt0rq1) is fixed; grep of README, Documentation and Sources finds no other text about operation marks or facts.

    Evidence (read-only sibling repos, main trees of 2026-12-12):
    - Multitool CAN mount a group without a tool in principle: public `Capability` (Surface/Capability.swift) has a `graphQLGroups` default that a custom conformer may override, and `GraphQLCatalogGroupProviding` (Extras GraphQL/GraphQLEndpointTool.swift:19) says "a value that is not a tool can conform too". But no built-in mount does it: `withOperationTool(noun:tool:)` (Multitool Surface/MultiToolBuilder+Capabilities.swift:325) takes `any OperationDescribing`, and OperationToolCapability (Surface/OperationToolCapability.swift) reads the groups from that tool.
    - ACPAgent (FoundationModelsACPAgent) REQUIRES the type, for the one session mount of the board:
      * Sources/FoundationModelsACPAgentKanban/KanbanOperationTool+Session.swift:7 `extension KanbanOperationTool` (the `noun` constant at :9 and `sessionToolFactory`), :42 `tool = try KanbanOperationTool(graph: graph)`, :44 `SessionOperationMount(noun: noun, tool: tool)`.
      * Sources/acp-agent/AgentComposition.swift:310 `sessionToolFactories: [try KanbanOperationTool.sessionToolFactory]`.
      * Sources/FoundationModelsACPAgent/SessionToolFactory.swift:130 the mount is typed `tool: any GraphQLEndpointTool & OperationDescribing` (a Tool, built over the session graph), and Tools/CatalogMounts.swift:111 mounts it with `builder.withOperationTool(noun: mount.noun, tool: mount.tool)`. Agent/GraphQLDocumentGuard.swift:124 reads `(tool as? any GraphQLEndpointTool)?.graphQLEndpoints.first`. A plain constant and `KanbanGraph.catalogGroup` cannot fill that mount.
      * Package.resolved pins Kanban 1f6e59e5 (main); removing the type would break the next pin.
    - TestudoApp also names it: Sources/TestudoKit/State/AppAgent.swift:504 `[KanbanOperationTool.sessionToolFactory]`; Tests/TestudoKitTests/KanbanToolTests.swift:65 `KanbanOperationTool.noun`.
    - Kanban itself: KanbanGraph.endpointName = KanbanOperationTool.toolName (Tool/KanbanGraph.swift:274), the `GraphQLCatalogGroupProviding` conformance (Tool/KanbanGraphGroup.swift:157), and the Multitool tests (Tests/.../Multitool/CodeModeTests.swift:58) mount through it.
    So the dependents are ACPAgent (session mount, needs a `GraphQLEndpointTool & OperationDescribing` value to hand to `withOperationTool`) and TestudoApp (via ACPAgent's factory). The tool has no model operation (exposure .graphQL), so a model sees no `kanban` tool: only the mount needs it. Removal is possible only after ACPAgent changes SessionOperationMount to take a group (or a Capability) and drops KanbanOperationTool+Session.swift; that is a change in a sibling repo (read-only for this lane), so step 3 is SETTLED as "kept" until then.
  timestamp: 2026-12-12T15:13:40.593449+00:00
- actor: claude-code
  id: 01m9nd3ynr5cnt9dp3ywvkfpv5
  text: |-
    ### implement — changed
    - evidence: Documentation/kanban/SKILL.md (removed the operation-mark/facts sentence); step 3 decision recorded in the comment above (KanbanOperationTool kept: ACPAgent session mount and TestudoApp need it). Root swift test: 2201 tests in 198 suites passed (4 known issues), 0 Kanban warnings. IntegrationTests: 2 tests in 2 suites passed.
    - next: /review
  timestamp: 2026-12-12T15:14:35.832826+00:00
- actor: claude-code
  id: 01m9nd5a09tz9ss7sy3sx6trn6
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD: engine 0 findings (SKILL.md matched no validator; .kanban excluded by .reviewignore). Manual check: SKILL.md sentence removed correctly, README has no mark/facts text, but divergence.md section 47 "Kept, and why" still says "the operation marks of the root fields name them (§45)" while §45 says marks are removed. The card comment of 2026-12-12 states the decision (steps 1, 2, 4 done; step 3 kept with file:line reasons), so a reader can close it once the divergence sentence is fixed.
    - next: fix divergence.md section 47, then /review
  timestamp: 2026-12-12T15:15:20.201798+00:00
- actor: claude-code
  id: 01m9nd5hr3v5gzjmjmbnkq7gex
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — SKILL.md leftover removed; step 3 settled as KEEP KanbanOperationTool
    - test: green — root 2201 tests / 198 suites (4 known issues), IntegrationTests 2
    - commit: 6bb8c9a8 (pushed)
    - review: findings — divergence.md:1583 (§47 "Kept, and why" says the operation marks name the root fields (§45), but §45 removed them; also check the claim that the old catalog-contract check still runs list tasks/show task)
  timestamp: 2026-12-12T15:15:28.131945+00:00
- actor: claude-code
  id: 01m9nd6nraqv4qsb05fpeh2sye
  text: |-
    ### implement — changed
    - evidence: divergence.md §47 "Kept, and why" now names the operations by the exposure `.graphQL` (§46), no mark; the old catalog check does not exist in code (only GraphQLCatalogGroupConformance in KanbanOperationToolTests.groupConforms), so the `perform(_:)` run claim is dropped. Same stale "old check" text fixed in §42 "The checks" and §46 "The checks". README/SKILL.md have no operation mark/fact text (grep hits are unrelated words).
    - next: review
  timestamp: 2026-12-12T15:16:05.002140+00:00
- actor: claude-code
  id: 01m9nd7m7gsc5tw2zewcz50bg7
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD: engine 0 findings (divergence.md matches no validator; .kanban excluded). By hand: prior finding (§47 "Kept, and why") is fixed and checked [x]: the bullet now names the operations by the exposure `.graphQL` (§46) and states no mark; the old catalog check claim is dropped, matching code (only GraphQLCatalogGroupConformance in KanbanOperationToolTests.groupConforms; §49 "The catalog contract" says the old check is removed). §42 and §46 "The checks" corrected the same way. grep of divergence.md, README.md, SKILL.md finds no sentence that describes operation marks/facts as present (§45 states they are removed; other hits are unrelated words: gate/serial gate, "facts of a board", "facts that you did not expect").
    - next: none; moved to done
  timestamp: 2026-12-12T15:16:36.208558+00:00
- actor: claude-code
  id: 01m9nd7vehz08shndmg6t6f8bq
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — divergence.md §42, §46, §47 corrected
    - commit: ac87c9b9 (pushed)
    - review: clean — 0 findings; task done. Steps 1, 2, 4 done; step 3 kept (KanbanOperationTool is the mount of ACPAgent and TestudoApp; evidence on the card)
  timestamp: 2026-12-12T15:16:43.601549+00:00
position_column: done
position_ordinal: ffff9f80
title: The tool surface of 2026-12-08
---
The user's decision (2026-12-08), from TestudoApp `features/catalog-contract.md` on main 1e06c3fd, the section "How a tool is offered to a model". Each operation declares its exposure (GraphQL, tool, or both; there is no default). Kanban is in the list "GraphQL only": a model gets NO kanban tool operation. A model reaches the board through the one `graphql` tool of Multitool (the unified endpoint, with introspection and a generated map).

The operations of the `kanban` tool (KanbanOperationTool) on main ba1c250, and their marks:
- list tasks: GraphQL only
- show task: GraphQL only
- search tasks: GraphQL only
- add task: GraphQL only
- edit task: GraphQL only
- trash task: GraphQL only
- restore task: GraphQL only
- tag task: GraphQL only
- untag task: GraphQL only
- run kanban: goes away; Multitool's `graphql` tool runs the documents
- empty trash (held on branch lane/T2-tool, not on main): GraphQL only; that branch does not merge

The work for Kanban, in the steps that the coordinator releases:
1. Mark the exposure of each Kanban operation as GraphQL, by the shared declaration of Extras (after the design "The unified namespace" in Extras `docs/SHARED-SURFACES.md`).
2. Move the Kanban fields into the Kanban group of the unified namespace, with the standard operation names of the group. Record new schema goldens only at that step.
3. Remove KanbanOperationTool and its tests and docs. KanbanTool stays only if the unified endpoint needs it to mount the Kanban schema.
4. Update README.md and SKILL.md: a model uses the board through `graphql`.

Do nothing before the coordinator says go. The hold on new tool operations stays. The work behind the endpoint goes on.

## Review Findings (2026-12-12 09:20)

> Scope: `review sha HEAD~1..HEAD`. The engine matched no validator for `Documentation/kanban/SKILL.md`; the checks the task named were run by hand.

- [x] `divergence.md` section 47 "Kept, and why" (the bullet that begins "**Kept, and why.**") — it says "the operation marks of the root fields name them (§45)". Section 45 of the same file says the operation marks are removed, and the removed code (`fieldMarks`, `KanbanFieldOperations`) is gone, so no operation mark names the nine GraphQL-only operations. The same sentence ends "the old check of the catalog contract reads their parameters and runs `list tasks` and `show task` with `perform(_:)` until step 4" — check that this old check still exists, and drop or correct it if not. The check of this task is that no text about marks or facts is left in README, SKILL.md or divergence. Reword the bullet so that the exposure `.graphQL` (§46) is what names the operations, and so that it states no mark.
