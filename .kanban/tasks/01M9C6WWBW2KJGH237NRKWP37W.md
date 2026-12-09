---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cb8pg4p7f4ztj8mn6xbxjh
  text: |-
    Research (lane/marktable, worktree FoundationModelsKanban-lanes/kbmarktable):
    - Extras main is now 3fe3172; it contains c66f7ba (the gate DENIES an unmarked mutation, UNMARKED_MUTATION; the group check reports an unmarked query) and fada08f (`OperationDescriptor.descriptors(of:resolver:)` and `GraphQLCatalogGroup.derivedFieldMarks(toolName:descriptors:operations:)`: marks from descriptors, with no tool). 3fe3172 is only a docs commit on top of c66f7ba. Pin: 3fe3172.
    - With fada08f, the descriptors of KanbanOperationTool come from the operation types (static `operations` and `resolver`), with no graph. So the table needs no `self` for its operations.
    - The derivation still needs a GraphQLCatalogGroup value, and its init needs an endpoint closure. The derivation reads only standardFields, extraFields, declaredExtraFields, feeds and the noun (Extras GraphQLCatalogGroup+FieldMarks.swift `derivedFields`), never the endpoint and never the SDL. In the init of the actor, `self` cannot be captured before each stored property has a value, so the derivation group gets an endpoint closure that is never called (preconditionFailure). This removes the need for `nonisolated(unsafe)`.
    - Form: `public nonisolated let fieldMarks` on KanbanGraph, set one time in the init from a static `derivedFieldMarks(sdl:)`. A build seam (`derivingMarksWith`, default `derivedFieldMarks`) on the inits lets the test count the builds.
    - IntegrationTests/Package.resolved is behind the root pins on 6 packages (also before this lane); README says to copy the root pins there. Not in the scope of this card.
  timestamp: 2026-12-09T02:49:04.260625+00:00
- actor: claude-code
  id: 01m9cherv20cvvy4a8t7qykce0
  text: |-
    Implementation landed: ed48a00a on lane/marktable (pushed).
    - Measure: one read of the old fieldMarks took about 75 ms (temporary measurement test, removed).
    - RED: tableIsBuiltOnce gave builds.count → 15 for 5 reads each of fieldMarks, catalogGroup and graphQLGroups.
    - Form: `public nonisolated let fieldMarks` on KanbanGraph, set one time in the init from the static `derivedFieldMarks()`. No `nonisolated(unsafe)`. The descriptors come from the operation types (Extras fada08f); the derivation group has an endpoint closure that is never called (preconditionFailure) and an empty SDL, because the graph does not exist yet and the derivation reads neither.
    - What did not work: a seam closure that is not `@Sendable` fails to compile ("sending 'deriveMarks' risks causing data races") because the actor init takes it across isolation; the seam is a non-escaping `@Sendable () -> GraphQLFieldMarks`.
    - Pin: Extras 3fe3172 (holds c66f7ba).
    - Filtered GREEN: 62 tests in 4 suites passed. Full suite: "✔ Test run with 2186 tests in 187 suites passed after 49.444 seconds." Local `/tmp/sah-build swift build --build-tests`: Build complete, no warning in Sources or Tests. (After the full run, one doc comment of the test counter was reworded; no code change.)
    - Open, not in scope: IntegrationTests/Package.resolved is behind the root pins on 6 packages (before this lane too).

    ### implement — changed
    - evidence: 9 files — Package.resolved, README.md, divergence.md, Sources/FoundationModelsKanban/Tool/{KanbanGraph,KanbanGraphGroup,KanbanOperationTool,KanbanFieldOperations}.swift, Tests/FoundationModelsKanbanTests/Tool/{KanbanFieldMarksTests,KanbanGraphTests}.swift; commit ed48a00a
    - next: review (run in the worktree kbmarktable, which has a local .build)
  timestamp: 2026-12-09T04:37:14.722574+00:00
- actor: claude-code
  id: 01m9chn18nqgwfcm8ck0gjfc11
  text: |-
    ### review — clean
    - evidence: review sha b37823b5..ed48a00a (from the main checkout; the commit is in the shared git store) → counts findings 0, confirmed 0, refuted 0, attempted 7; 6 Swift files reviewed; Package.resolved, README.md, divergence.md matched no validator and were read by hand. Local `/tmp/sah-build swift test --filter 'KanbanFieldMarksTests|KanbanGroupTests'` in the worktree kbmarktable: "Test run with 19 tests in 2 suites passed"; tableIsBuiltOnce passed.
    - Hand checks, each with no finding:
      (a) Extras 3fe3172 (worktree .build/checkouts/FoundationModelsExtras, HEAD 3fe3172): `derivedFieldMarks(toolName:descriptors:operations:)` → `derivedFields` reads only standardFields, extraFields, feeds, and (in standardOperations/declaredExtraOperations) noun and declaredExtraFields. `GraphQLCatalogGroup.init` stores `sdl` and `endpoint` and reads neither. The temporary group is local to `KanbanGraph.derivedFieldMarks()`; only the GraphQLFieldMarks value leaves the function, so no path can call its endpoint.
      (b) Same marks: before, the descriptors were `operationTool.operationDescriptors` (= `OperationDescriptor.descriptors(of: operations, resolver: resolver)`, OperationTool.swift) + declarations; `OperationTool.init` stores `operations` and `resolver` unchanged. Now `KanbanOperationTool.descriptors` = `descriptors(of: Self.operations, resolver: Self.resolver)` with the same RunKanban map + the same declarations. `derivedFieldMarks(tool:)` only forwards to `(toolName: tool.name, descriptors: tool.operationDescriptors)`. The group has the same name/noun/fields/feeds. KanbanFieldMarksTests (plain edits, trash moves, deletes, reads, no unmarked field, table check) and KanbanGroupTests `group.fieldMarks == marks` pass.
      (c) One source: `KanbanOperationTool.init` passes `Self.operations` and `Self.resolver`; no other `AnyOperation(` list in Sources. `operationDescriptors` of the tool and of KanbanFieldOperations return the static descriptors.
      (d) 3fe3172 holds fada08f and c66f7ba (`git merge-base --is-ancestor`); 4aec169..3fe3172 = fada08f, f0b43fe, c66f7ba, 3fe3172 (docs only). Package.resolved diff: only the Extras revision line.
      (e) `group(marks:)` was internal; the only callers of `static group(marks:sdl:endpoint:)` are `derivedFieldMarks()` and `catalogGroup` (Sources, Tests, IntegrationTests searched). `fieldMarks` stays `public nonisolated` (var → let). No `nonisolated(unsafe)` in Sources or Tests.
      (f) README §3 and divergence §45 state the one build, the derivation group, the seam, and UNMARKED_MUTATION; the new comments are STE.
    - next: done
  timestamp: 2026-12-09T04:40:39.957724+00:00
position_column: done
position_ordinal: fff380
title: Build the field-mark table of the kanban endpoint once, not on each read
---
Review finding 2 of ^k6beqge: `KanbanGraph.fieldMarks` builds the whole table (a new KanbanOperationTool, a group, the derive) on each read, and the gate reads it on each request. The table is the same for each graph. A stored `let` on the actor cannot be set, because the build needs `self` (the tool's descriptors come only from `KanbanOperationTool(graph: self)`, and a group needs an endpoint closure). Options (from the implementer): A) `nonisolated(unsafe) private(set) var`, set once at the end of each init; B) let a tool describe its operations with no graph (KanbanToolContext holds an executor), and build the table before self; C) the host builds it once and passes it in. Prefer a form with no `unsafe`: B, or ask Extras for a public way to make descriptors without a tool. Measure first: give the cost of one read, to decide if it matters.