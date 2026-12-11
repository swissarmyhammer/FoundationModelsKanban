---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jpp79wsf577ycr1vf8254y
  text: 'Multitool (2026-12-11): main f39e175591920efac4bd7a2d286d42ab40cfc600 gates each group with `endpoint(nil).executableSchema` and pins Extras 2c23d200. It is tried now on `main` in place of the known-issue marks. It does not compile with c2d9f075 until CodeContext passes `executableSchema` (their ^8b60n0y).'
  timestamp: 2026-12-11T14:04:08.380715+00:00
- actor: claude-code
  id: 01m9jq82a84z11vyc670af16fm
  text: 'CodeContext (2026-12-11): main e40dea65d0d529e5ee46bc12d3a44edf54b9aaf9 (code 639b7b3) works with Extras c2d9f075. Still needed: the Multitool id that compiles with c2d9f075 (foundationmodelsmultitool-6d sends it).'
  timestamp: 2026-12-11T14:13:53.096653+00:00
- actor: claude-code
  id: 01m9jqktpnfn0dgjtbv4rhpz91
  text: 'UNBLOCKED (2026-12-11): Multitool main 3529723d1308238ae1fdb595744b19d4a5041edf takes Extras c2d9f075 and CodeContext e40dea65 (their full run: 5740 passed, 1 known).'
  timestamp: 2026-12-11T14:20:18.517615+00:00
- actor: claude-code
  id: 01m9jr1mvgr55374mbdv29vsgt
  text: 'Implementation (2026-12-11): pins Extras c2d9f075, Multitool 3529723d, CodeContext e40dea65 (root); Extras c2d9f075 (IntegrationTests). No other pin moved; FolderWatch stays 0a41fca1. `schemaOnlyGroup()` now makes a `SchemaOnlyGraphQLEndpoint` with `executableSchema: publicSchema.schema.schema` (built in Swift); the private `SchemaOnlyKanbanEndpoint` and `import GraphQL` of that file are gone. Extras 2c23d200..c2d9f075 changes only: the `executableSchema:` parameter (no default), the documentation of that rule, and a new check in `GraphQLSchemaOnlyGroupCheck` (the SDL of the executable schema must be the SDL of the group), which `SchemaOnlyGroupTests` runs and passes. divergence.md §51 and §54 are corrected. No known-issue mark names ^tg05zz5. No new test: a refactor with no change of behaviour, covered by `SchemaOnlyGroupTests` and `GateExecutableSchemaTests`. Remaining: push and send the id (second box), not done by this step.'
  timestamp: 2026-12-11T14:27:51.280411+00:00
- actor: claude-code
  id: 01m9jr1wxrtwpaxjxrjn7fk222
  text: |-
    ### implement — changed
    - evidence: commit 2922195a. Root `swift test` (m5u1, exit 0): "━ Test run with 2195 tests in 198 suites passed after 77.358 seconds with 4 known issues." (the 4 are the `withKnownIssue` tests of the time limits in TestGateTests and FolderEventWaitTests). `swift test --package-path IntegrationTests` (m5u1, exit 0): "✔ Test run with 2 tests in 2 suites passed after 0.369 seconds." Each build also printed "warning: missing creator for mutated node" for mlx-swift_Cmlx.bundle of the mlx-swift dependency.
    - next: review; then push and send the id to ACPAgent and the coordinator.
  timestamp: 2026-12-11T14:27:59.544482+00:00
- actor: claude-code
  id: 01m9jr3jb1fs58mhh43wrzrzag
  text: |-
    ### review — clean

    Range 79f60ea3..b7e61e00 (code 2922195a), checked by hand. No `review` op, no build, no test.

    - Schema: `schemaOnlyGroup()` gives `publicSchema.schema.schema` of `PublicSchema()`. With no extension this is the one shared Swift-built schema. A view with no extension runs its resolvers on the same schema (`runSchemaCall`).
    - Gate: the new endpoint has the same name, version, scope, SDL, executable schema, marks and name hints as the removed wrapper. The Extras type itself refuses `execute` and `subscribe` with `STORE_NOT_BOUND`, and it has its own `storedResponseCount`. Extras 2c23d200..c2d9f075 changes in `Sources` only the `executableSchema:` parameter, documentation, and one more check of `GraphQLSchemaOnlyGroupCheck`.
    - Pins: root `Package.resolved` moved Extras (c2d9f075), Multitool (3529723d) and CodeContext (e40dea65). `IntegrationTests/Package.resolved` moved Extras only. No other line moved.
    - Docs: divergence.md §51 and §54 agree with Extras c2d9f075 and Multitool 3529723d (`ComposedGraphQLSchema.runningSchemas` reads `group.endpoint(nil).executableSchema`).
    - Dead code: the private wrapper and `import GraphQL` of that file are gone. No reference to `SchemaOnlyKanbanEndpoint` stays in `Sources`, `Tests`, `IntegrationTests/Tests`, README.md or divergence.md.
    - Test evidence (from the implement step, not run again): "Test run with 2195 tests in 198 suites passed after 77.358 seconds with 4 known issues."; IntegrationTests 2 passed.

    Remaining, so the card is not done: push, and send the id to ACPAgent and the coordinator (second box).
  timestamp: 2026-12-11T14:28:54.241570+00:00
- actor: claude-code
  id: 01m9jr3zdbwvh60wwyjn2q9c1m
  text: |-
    ### finish iteration 1 — clean
    - implement: changed — Extras c2d9f075, Multitool 3529723d, CodeContext e40dea65; private wrapper removed
    - test: green — "Test run with 2195 tests in 198 suites passed after 77.358 seconds with 4 known issues."; IntegrationTests 2 passed
    - commit: 2922195a, b7e61e00 (pushed); id sent to the coordinator and ACPAgent
    - review: clean
  timestamp: 2026-12-11T14:29:07.627087+00:00
position_column: done
position_ordinal: ffff8f80
title: pin Extras c2d9f075 with a CodeContext that compiles with it, and remove the private schema-only wrapper
---
From the push of ^7xcvjv4 (coordinator, 2026-12-11). Kanban `main` pins Extras 2c23d200 and Multitool f39e1755, which gates each group with `endpoint(nil).executableSchema`. So the 23 composed-surface failures are gone, and no test was marked as a known issue.

Waits for: CodeContext main that compiles with Extras c2d9f075, and a Multitool main that pins c2d9f075 (the coordinator tells them).

## Wanted
- [x] Pin Extras c2d9f075 (or newer), Multitool and CodeContext. Give the schema-only endpoint `executableSchema:` and remove the private wrapper.
- [ ] Full suite green, push, send the id to ACPAgent (foundationmodelsacpagent-24) and the coordinator.