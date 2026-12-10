---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ftet749scwme4rh57qsdqr
  text: 'Order (KanbanViewKit, 2026-12-10): kit main (the package form, before its step 5) calls the graph directly with viewer nil in its demo and end-to-end tests, so a kit main that pins this card''s commit fails. Kit branch step5-kanban-group has no direct call (all through `sah` with a viewer). So this card merges AFTER kit step 5 is on kit main, or the coordinator gives the window.'
  timestamp: 2026-12-10T11:12:16.612062+00:00
- actor: claude-code
  id: 01m9ftsn2tcbkwefezb6h3bmva
  text: |-
    Research (lane/gate, worktree kbgate, Extras 2ba803a0, Multitool a7a795e6):
    - Extras `GraphQLGate.check(query:variables:operationName:endpoint:schema:viewer:checks:groupPaths:isChildRun:refusesUnknownCaller:nameHints:)`; `isChildRun`, `refusesUnknownCaller`, `nameHints` have no default. The unknown-caller rule reads `viewer == nil && !isChildRun && ToolContext.current == nil` and refuses only MUTATION root fields; a query and a subscription field pass ("a feed only reads the changes").
    - `GraphQLGateSchema(schema:)` / `(endpoint:)`: built one time; a schema that does not build refuses each call with GATE_CANNOT_CHECK.
    - Multitool `PackageDoorGate.gateRefusal` is the pattern for a direct door: `checks: []`, `isChildRun: ToolContext.current?.parentSessionID != nil`, `refusesUnknownCaller: true`, the endpoint's `nameHints`, denial -> `responseJSON()`; subscribe gives `.single(refusal)`. Extras `GraphQLTool.call` states isChildRun the same way.
    - Kanban: both public execute doors reach the internal `execute(…, viewer:, postingPlansTo:)`; KanbanToolContext also calls it. subscribe(4-arg) is the one subscribe path.
    - About 400 test call sites run with no viewer and no context, most through `KanbanGraphTests.execute` and a few suite helpers; queries pass the gate, mutations will get UNKNOWN_CALLER.
    - A child ToolContext: `ToolContext.childSite(...)` + `ToolMounting.makeWrapped(tool:site:configuration: .synchronous)` with a tool that reads ToolContext.current (Multitool's WorkLeaseFixtures.makeChild).
  timestamp: 2026-12-10T11:18:11.802794+00:00
- actor: claude-code
  id: 01m9fx6gme072yymvtercjjyw5
  text: |-
    Implementation landed on lane/gate (uncommitted while the full suite runs):
    - KanbanGraph: `gateSchema` (one GraphQLGateSchema from the public schema at init); private `gateRefusal(of:variables:operationName:viewer:)` calls `GraphQLGate.check(…, endpoint: self, schema: gateSchema, viewer:, checks: [], isChildRun: ToolContext.current?.parentSessionID != nil, refusesUnknownCaller: true, nameHints:)`; the internal execute returns the denial before `writeActor`/board load; subscribe returns `.single(refusal)` before `host.register`.
    - RED was 4 failing (unknown caller on execute and subscribe, board read-back, call count); GREEN 8/8.
    - Discovery: the gate now gives the parse/validation errors, so they are final at the door: no `locations`; an engine error that names no wrong name has message "This request can’t be run." and the engine text in `extensions.correction`; a parse failure gives no BOARD_UNREADABLE warning of a related board (no board loads). Four tests updated for this (AddUpdateTaskTests.timeInputIsRefused, RejectTaskTests.missingCommentWritesNothing, NameWithNoMatchTests.oldInputTypeGivesValidationError, UnreadableRelatedBoardTests parse test); divergence §51 records it.
    - A subscription field of an unknown caller passes the gate (Extras rule 3: a feed changes nothing); the subscribe test sends the mutation through the subscribe door.
    - Test callers: `TestCaller` (person viewer, root run, child run via ToolContext.childSite + ToolMounting.makeWrapped). `KanbanGraphTests.execute`, `ViewerActorTests.execute`, `KanbanOperationToolTests.answer` run as a root model run; README examples run as the README person.
    - IntegrationTests: the lane folder `kbgate` gives the root package identity `kbgate`, so `swift test --package-path IntegrationTests` cannot resolve product FoundationModelsKanban there (folder-name identity); verified from a copy named FoundationModelsKanban. The integration package now depends on the Extras product (already pinned 2ba803a) for `GraphQLViewer`.
  timestamp: 2026-12-10T12:00:10.382544+00:00
- actor: claude-code
  id: 01m9fy6s3x5wkqh6g07fdnfnde
  text: |-
    ### implement — changed
    - evidence: commit ab243fab on lane/gate (pushed, not merged). Full suite (remote m3u1): `✔ Test run with 2079 tests in 184 suites passed after 68.458 seconds.` Integration package (from a copy named FoundationModelsKanban, because the folder name `kbgate` is the root identity): `✔ Test run with 2 tests in 2 suites passed`; IntegrationTests/Package.resolved unchanged. No warning in Sources or Tests. An earlier local full run had one timeout of ScanCacheTests.newRepoFolderIsFound (an FSEvents wait of 60 s at load average 42); it passed in the first full run, alone, and in the remote run.
    - 16 files: Sources/FoundationModelsKanban/Tool/KanbanGraph.swift, README.md, divergence.md (§51), Tests/.../TestCaller.swift (new), Tests/.../Tool/DirectDoorGateTests.swift (new), KanbanGraphTests, ViewerActorTests, KanbanOperationToolTests, BoardMutationTests, ReadmeExamplesTests, AddUpdateTaskTests, RejectTaskTests, NameWithNoMatchTests, UnreadableRelatedBoardTests, IntegrationTests/Package.swift, IntegrationTests CrossRepoDependencyTests.
    - next: /review. Merge order per the earlier comment: after KanbanViewKit step 5 is on kit main, or when the coordinator gives the window.
  timestamp: 2026-12-10T12:17:47.645721+00:00
- actor: claude-code
  id: 01m9fynpm62477mw330g6w37zm
  text: |-
    ### review — findings
    - evidence: `review sha 9847ed15..ab243fab` gives 5 findings (5 confirmed, 2 refuted). The hand check gives 2 more findings, in README.md. Findings: Tests/FoundationModelsKanbanTests/ReadmeExamplesTests.swift:241; Tests/FoundationModelsKanbanTests/Tool/DirectDoorGateTests.swift:37, :115, :126, :138; README.md (the text of the changed errors is not there); README.md (the gate paragraph does not say that a subscription of an unknown caller starts). The gate is correct on each door: it runs before each board load and each resolver. isChildRun is the same as Multitool PackageDoorGate. The init builds one GraphQLGateSchema. Sources has no bypass. The build with tests is complete. The two new test files pass swiftlint and swift format lint by hand.
    - next: Do the 7 open items on the card. Then do a review of the new commit.
  timestamp: 2026-12-10T12:25:56.614189+00:00
- actor: claude-code
  id: 01m9fz66dgdezqw0418g8vz200
  text: |-
    ### implement — changed
    - evidence: commit 71c246a5 on lane/gate (pushed, not merged), on top of ab243fab. 7 of 7 review items ticked. Filtered run (DirectDoorGateTests, ReadmeExamplesTests, DocumentationTests): `✔ Test run with 27 tests in 3 suites passed after 0.410 seconds.` Full suite REMOTE with SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all: `✔ Test run with 2079 tests in 184 suites passed after 81.659 seconds.` No warning in Sources or Tests.
    - files: README.md, Tests/FoundationModelsKanbanTests/ReadmeExamplesTests.swift, Tests/FoundationModelsKanbanTests/Tool/DirectDoorGateTests.swift.
    - note: the coordinator renumbers divergence §51 at the merge (three lanes add §51); the code comments and tests name §51.
    - next: /review.
  timestamp: 2026-12-10T12:34:57.072876+00:00
position_column: done
position_ordinal: fffe80
title: The direct door of KanbanGraph runs the gate (UNKNOWN_CALLER fails closed)
---
Coordinator, 2026-12-09 (/tmp/sah-shared/direct-endpoint-gate.md): a package endpoint that a host calls DIRECTLY must run the gate too. The user's rule: the gate fails closed for what it cannot resolve.

Now: `KanbanGraph.execute` (Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:277, :299, and the internal :328 that both reach) runs NO `GraphQLGate.check`. Only the composed `sah` endpoint gates. The app calls KanbanGraph directly for a person's board edits.

Do:
- The internal execute (:328), the one path of the doors, runs `GraphQLGate.check(..., refusesUnknownCaller: true)` (Extras main 2dc506a or later) with the graph's field marks, before any resolver runs. Check the subscribe door too.
- A test of the four origins on ONE mutation through the DIRECT door: a person with a viewer, a root model run, a child run, an unknown caller. Only the unknown caller gets `UNKNOWN_CALLER`, and nothing is applied (the board is unchanged).
- Docs: README and divergence.md say what the direct door checks.

Point 3 of the note is already true: the three public inits (BoardLocator(searchRoots:), KanbanOperationTool(graph:), KanbanHost(watchingWith:)) take no optional safety value with a default.

Needs Extras ≥ 2dc506a: after the strict-pins lane (Extras f5e364f).

## Review Findings (coordinator, review of ab243fab)

- [x] 1) ReadmeExamplesTests.swift:241 addSecondBug(on:) copies addFirstTask(on:): one helper with the query as a parameter.
- [x] 2) DirectDoorGateTests.swift:37 CallCounter: use the existing CallRecorder.
- [x] 3) DirectDoorGateTests.swift:115: the person test must READ THE BOARD BACK and find the new task (a silently dropped write must fail it).
- [x] 4) DirectDoorGateTests.swift:126: the root-run test must READ THE BOARD BACK and find the new task.
- [x] 5) DirectDoorGateTests.swift:138: the child-run test must READ THE BOARD BACK and find the new task.
- [x] 6) README: the GRAPHQL_VALIDATION_FAILED paragraph must say what divergence §51 says (no `locations`; "This request can't be run." with the engine's text in extensions.correction when no wrong name is named; no board warnings for a refused document).
- [x] 7) README gate paragraph: say a subscription from an unknown caller still starts (Extras gates only mutations).