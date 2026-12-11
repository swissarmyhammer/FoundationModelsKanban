---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9htkpgn005md32nwmevcy95
  text: 'Extras (foundationmodelsextras-4c, 2026-12-10): the running gate fix takes both triggers as tests. The new gate has no `{}` fallback for arguments that do not encode (it refuses) and no `try?`. They backport it to the app line too. Check what Kanban still needs after their ids arrive.'
  timestamp: 2026-12-11T05:53:25.525275+00:00
- actor: claude-code
  id: 01m9hx3txhk7gr4haspqerrkqs
  text: 'Extras (2026-12-11): the gate findings are closed on Extras main c4841c74f6c8e00ff0702f2f72e2e51da632e935. Read /tmp/sah-shared/extras-gate-fix-c4841c7.md. A gate made from SDL alone refuses addTask/updateTask without a priority, so the endpoint must give `executableSchema`. One fault is closed only at the gate: `respond` with no gate can still run a document that the engine stopped validating, so Kanban must check its direct door. The pin move on main is part of this card (after the step 5 window).'
  timestamp: 2026-12-11T06:37:11.473576+00:00
- actor: claude-code
  id: 01m9jg5qhrnbbwb12xfnmt837m
  text: 'From the third review of ^d75n0yn: GraphQL 4.4.0 crashes the process on `{a}` repeated 10 times (30 bytes, SIGTRAP), on a document that ends inside a `\u` escape (`{a(x:"\u`), and on a `schema { query: Query }` definition (SIGABRT); many unknown names are slow. By reading, `main` uses the same library, so check these on `main` too.'
  timestamp: 2026-12-11T12:10:16.504403+00:00
- actor: claude-code
  id: 01m9jk65cweyqqh3mvw800r356
  text: 'Extras (2026-12-11): the equal-operations crash was real on Extras main (every door that validates) and is fixed in Extras main 2c23d2006987e871c00cb588a2efa89b07745b4a. Take this id (or newer) when this card moves the pin, and check Kanban''s direct door too.'
  timestamp: 2026-12-11T13:02:56.412866+00:00
- actor: claude-code
  id: 01m9jk72xkqs8exfs7zwdxkddv
  text: 'Coordinator (swissarmyhammer-4e, 2026-12-11): pin Extras 2c23d2006987e871c00cb588a2efa89b07745b4a on main now (security). It refuses at the door repeated operations and duplicate operation or fragment names. Source break: GraphQLDocumentRefusal has three new public cases (an exhaustive switch must add them). In the same move, bring the gate fixes of f2111393 to main where they are not there. Run, push, send the coordinator the id.'
  timestamp: 2026-12-11T13:03:26.643585+00:00
- actor: claude-code
  id: 01m9jmjxhykm13d67yw0ybffwy
  text: 'Coordinator (swissarmyhammer-4e, 2026-12-11): URGENT, before the measurements. On the one endpoint `sah`, the new Extras gate refuses kanban add task and update task when an optional custom-scalar input is left out (ACPAgent, lane/step5, 3 of 937 security tests): the gate reads defaults from SDL alone unless the group gives an executable schema. In the pin move to Extras 2c23d200, the Kanban graph gives `executableSchema` (as Agents a53507ae and CodeContext 440a8308 `CodeContextGraph.executableSchema`), with a test that add task and update task with each optional custom-scalar input left out pass the gate. Send the main id to ACPAgent (foundationmodelsacpagent-24) and the coordinator.'
  timestamp: 2026-12-11T13:27:22.942475+00:00
- actor: claude-code
  id: 01m9jnndape0wshxe4q8bkmzn2
  text: 'Extras (2026-12-11): pin main c2d9f075c203922c78cb608a37266e8e04229e5a (newer than 2c23d200). BREAKING: `SchemaOnlyGraphQLEndpoint.init` requires `executableSchema:`: the schema that the resolvers run on, built in Swift (`api.schema.schema`), never `buildSchema(source:)`. The live endpoint gives the same one.'
  timestamp: 2026-12-11T13:46:13.207001+00:00
- actor: claude-code
  id: 01m9jpef3tcmytsctpba2fkxvj
  text: |-
    Work of 2026-12-11 on main.

    Red on pin 076bc6ae (EarlyStopGateTests + DirectDoorFaultTests): `✘ Test run with 5 tests in 2 suites failed after 127.114 seconds with 25 issues.` Faults that main had: {a}×10 and a named query ×200 (SIGTRAP), a text that ends in \u (SIGTRAP), schema definition and extension (SIGABRT), 70 fragments (SIGILL), through execute and subscribe; no limit for nested spreads, introspection, a large variable, wrong names, wrong variable keys; a check got no or other arguments for 1e999, a variable that is not finite, and a variable default. The huge-integer cases were already denied at 076bc6ae.

    With Extras 2c23d200 alone all of these are green: no GateReading code was copied. The rewrite faults and the reserved keys do not exist on main. Main has no door without the gate (execute and subscribe run GraphQLGate.check first). Still open (Extras): validate stops early, so an unknown input field after it is dropped and a wrong literal is null (the check sees what runs); slow cases on m5u1 debug: 100 fields × 10,000 ids 12.7 s, 100 fields × one 1 MB string 21.5 s, 400 aliased introspection reads 8.3 s and 10.7 MB.

    executableSchema: red `✘ Test run with 9 tests in 3 suites failed after 0.473 seconds with 8 issues.` Now on KanbanGraph and on the schema-only endpoint (a private wrapper, because SchemaOnlyGraphQLEndpoint at 2c23d200 has no such parameter).

    Did not work: pin Extras c2d9f075 (coordinator). Build error in CodeContext `CodeContextGraph+Group.swift:369: missing argument for parameter 'executableSchema' in call`. When CodeContext (and Multitool, which has the same call on f70ff92d) move, replace SchemaOnlyKanbanEndpoint with `SchemaOnlyGraphQLEndpoint(..., executableSchema:)`.

    Blocker: Multitool (984ead5b and f70ff92d) builds each group's gate schema from group.sdl, so Kanban's executableSchema does not reach the `graphql` tool or `sah`. 23 issues in KanbanSkillTests (19), CodeModeTests (3), ReadmeExamplesTests (1). Decision needed: wait for Multitool + CodeContext, or mark those as known issues. (An SDL change `priority: Priority = null` was not tried: it changes the public SDL and Extras gives no SDL for a null input default.)

    One changed behaviour in a test: a wrong key in an input variable now gets GATE_CANNOT_CHECK from the gate, with no list of fields (NameWithNoMatchTests).
  timestamp: 2026-12-11T13:59:54.234261+00:00
- actor: claude-code
  id: 01m9jpexfx1r3sxams2meamfvd
  text: |-
    ### implement — stuck
    - evidence: commit a0622570 on main (local, not pushed). Red: `✘ Test run with 5 tests in 2 suites failed after 127.114 seconds with 25 issues.` (pin 076bc6ae) and `✘ Test run with 9 tests in 3 suites failed after 0.473 seconds with 8 issues.` (executableSchema). Full: `✘ Test run with 2195 tests in 198 suites failed after 65.918 seconds with 27 issues (including 4 known issues).` IntegrationTests: `✔ Test run with 2 tests in 2 suites passed after 0.279 seconds.`
    - next: a person decides on the 23 composed-surface issues (Multitool reads group.sdl) and on the pin of Extras c2d9f075 (CodeContext does not compile with it).
  timestamp: 2026-12-11T14:00:08.957850+00:00
- actor: claude-code
  id: 01m9jpfj36r8vx1c6egtm7xh61
  text: |-
    ### finish iteration 1 — stuck
    - implement: stuck — Extras 2c23d200 pinned, `executableSchema` given by the live graph and the schema-only group
    - test: red — "Test run with 2195 tests in 198 suites failed after 65.918 seconds with 27 issues (including 4 known issues)."; IntegrationTests 2 passed
    - commit: a0622570, 7d42fe37 (local, NOT pushed)
    - review: not run

    Blocked on other packages: Multitool must gate each group with the endpoint's `executableSchema` (984ead5b and f70ff92d use the SDL), which causes the 23 failures; CodeContext 440a8308 and Multitool f70ff92d do not compile with Extras c2d9f075. The coordinator and Multitool were told.
  timestamp: 2026-12-11T14:00:30.054297+00:00
- actor: claude-code
  id: 01m9jpfmhf4g19nhwjxn53yv6r
  text: 'Multitool (foundationmodelsmultitool-6d, 2026-12-11): the fix is in work (per-group gate uses `group.endpoint(nil).executableSchema`; pin moves to Extras c2d9f075); in its full run, not on main yet. They send the id. Give that endpoint the schema built in Swift (`api.schema.schema`), never `buildSchema(source:)`. CodeContext must also compile with c2d9f075 before this pin can move to it.'
  timestamp: 2026-12-11T14:00:32.559382+00:00
- actor: claude-code
  id: 01m9jpxkse5vhhn1mmftthzyen
  text: 'Coordinator (2026-12-11, relayed while the known-issue marks were in work): Multitool f39e175591920efac4bd7a2d286d42ab40cfc600 gates each group with `endpoint(nil).executableSchema` and pins Extras 2c23d200. Only the Multitool pin moved (root Package.resolved; the nested IntegrationTests package does not pin Multitool). CodeContext stays at 352dbeb7: Multitool does not force it, and the resolved file on the build Mac is equal to the local one. All of the 23 pass, so NO known-issue mark was added. Result: `━ Test run with 2195 tests in 198 suites passed after 64.050 seconds with 4 known issues.` (the 4 were there before). divergence.md §51 now says what is true. README.md and the skill needed no change.'
  timestamp: 2026-12-11T14:08:10.542885+00:00
- actor: claude-code
  id: 01m9jpxz16jk0y1w14qkaxk50v
  text: |-
    ### implement — changed
    - evidence: commit 9225cee0 on main (local, not pushed). `━ Test run with 2195 tests in 198 suites passed after 64.050 seconds with 4 known issues.` Files: Package.resolved, divergence.md, .kanban records.
    - next: push (coordinator); Extras c2d9f075 is ^tg05zz5.
  timestamp: 2026-12-11T14:08:22.054854+00:00
- actor: claude-code
  id: 01m9jqg68mef37k76afc5wq5vc
  text: |-
    ### implement — changed
    - evidence: Tests/FoundationModelsKanbanTests/Tool/EarlyStopGateTests.swift. `deniedFieldStopsCall` now asserts `denial?.code == DenyingFieldCheck.denialCode`. All 9 cases pass: the gate refuses none of them by itself, so no case states a code of the gate (the doc of `calls` says this). The comments of the two findings are correct now, and so are the other comments of the file that said more or other than the code does (`stop`, `task`, `calls`, `unknownInputField`, the helper `denial`, which runs with the unknown-caller rule off, and `DenyingFieldCheck`). No separate red run: the one full run is the only run. `━ Test run with 2195 tests in 198 suites passed after 66.792 seconds with 4 known issues.`
    - next: push (coordinator); Extras c2d9f075 is ^tg05zz5.
  timestamp: 2026-12-11T14:18:19.284782+00:00
- actor: claude-code
  id: 01m9jqgd268fs5961n6gj9a4ct
  text: Commit 995f8238 on main (local, not pushed) holds the fix of the two findings of 2026-12-11 08:10. The card stays in doing.
  timestamp: 2026-12-11T14:18:26.246845+00:00
- actor: claude-code
  id: 01m9jqnqffc58e9b67yw3pf706
  text: |-
    ### review — clean
    - evidence: commit 653a3fdf (local, not pushed). The suite comment now says that the direct door runs its own gate, with no check of a host, for a root model run. This agree with `KanbanGraph.execute` (`gateRefusal`, `checks: []`, `refusesUnknownCaller: true`) and with `KanbanGraphTests.execute` (`TestCaller.asModelRun`). No other sentence of the file claims "no gate" or "no check". `✔ Test run with 3 tests in 1 suite passed after 0.110 seconds.` (m5u1, `--filter EarlyStopGateTests`; comment-only change). The reviewer asked only for this sentence; the implementer verified the diff against the finding.
    - next: push (coordinator); Extras c2d9f075 is ^tg05zz5.
  timestamp: 2026-12-11T14:21:20.751773+00:00
- actor: claude-code
  id: 01m9jqp4r7bdfad45e3j6px83z
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — pins pushed (4231b895), then the two test findings and one comment
    - test: green — "Test run with 2195 tests in 198 suites passed after 66.792 seconds with 4 known issues."
    - commit: 995f8238, 653a3fdf (pushed, main 79f60ea3)
    - review: clean — card in done; the Extras c2d9f075 pin is on ^tg05zz5
  timestamp: 2026-12-11T14:21:34.343889+00:00
position_column: done
position_ordinal: ffff8e80
title: 'security: on main too, a GraphQL validator early stop plus an unreadable number turns the gate off'
---
Found by the security review of ^d75n0yn (2026-12-10) on the app line. By reading, `main` uses the same GraphQL library (4.4.0) and the same fail-open gate, so it has the same hole. It is NOT proved on `main` yet.

GraphQL 4.4.0 `ValuesOfCorrectTypeRule` returns `.break` where `.skip` is correct, so after a list or object literal for a custom scalar (`priority: []`), or an unknown directive argument on a fragment (`... @include(if: true, x: {})`), it checks no later literal. Then an integer too large for `Int` makes `GraphQLGate.check` return nil (allow), and `1e999` gives a rule check no arguments.

## Wanted
- [x] Red tests on `main` with a denying `GraphQLFieldCheck`. (`EarlyStopGateTests`, red on pin 076bc6ae; green on 2c23d200.)
- [x] Bring the endpoint fix of ^d75n0yn (branch `rewrite-gate-app`) to `main`, without the parts that exist only for the name rewrite. (Each finding was tested on `main`: Extras 2c23d200 closes each fault that `main` had, so no endpoint code was copied. Slow cases stay open, see the comments.)
- [x] If Extras closes this in the gate first, say which parts Kanban still needs. (Only `executableSchema`, see the comments.)

## The urgent requirement (comment of 2026-12-11 13:27)
- [x] Pin Extras 2c23d200; the Kanban graph and the schema-only group give `executableSchema`; add task and update task with no `priority` pass the gate of the group (`GateExecutableSchemaTests`).
- [ ] Pin Extras c2d9f075 in place of 2c23d200. Moved to ^tg05zz5: FoundationModelsCodeContext does not compile with it.
- [x] The full test suite is green. (Multitool pin f39e1755 gates each group with `executableSchema`; no known-issue mark.)

## Review Findings (2026-12-11 08:10)
Security review by reading of 25329f6e..4231b895. No finding blocks the push. Both findings are in test code and can follow.

- [x] `Tests/FoundationModelsKanbanTests/Tool/EarlyStopGateTests.swift` `deniedFieldStopsCall` (can follow; does not block the push): the test asserts only `#expect(denial != nil)`. A refusal that the gate gives by itself (`GATE_CANNOT_CHECK`, `DOCUMENT_TOO_LARGE`, `GRAPHQL_VALIDATION_FAILED`) passes it, also when the check of the host never gets the field. Thus the test does not prove its title "A rule that denies the field stops the call", or the sentence of divergence.md §51 "a check that denies the field stops the call". `DenyingFieldCheck.denialCode` is never asserted. Assert the code of the denial: `DenyingFieldCheck.denialCode`. Where the gate refuses a case by itself, state that code in the case, so that each case says which of the two it proves.
- [x] `Tests/FoundationModelsKanbanTests/Tool/EarlyStopGateTests.swift` doc comments (can follow; does not block the push): two comments say what the code does not do. (a) `EarlyStopCall.taskMark` says "The place in a document, a variable, or `deniedArgument` where the test puts the id", but the test replaces the mark only in the document and in `deniedArgument`, not in `variables`. (b) The suite comment says "Each test runs the gate as a host runs it, with a check that denies the operation of one field", but `checkGetsTheArgumentsThatRun` uses a check that denies nothing, and `doorRunsWithoutTheUnknownInputField` runs the direct door with no check of a host.

## Review Findings (2026-12-11 08:19)
Review by reading of 4231b895..c8c890d3 (test commit 995f8238). The two findings of 08:10 are fixed. One new finding in the text that this commit added.

- [x] `Tests/FoundationModelsKanbanTests/Tool/EarlyStopGateTests.swift:41` (suite comment): "``doorRunsWithoutTheUnknownInputField()``: the direct door of the endpoint runs, with no gate and no check." The code does not do this. The test calls `ColumnActorTests.respond`, which calls `KanbanGraphTests.execute`, which calls `graph.execute` in `TestCaller.asModelRun`. `KanbanGraph.execute` runs `GraphQLGate.check` through `gateRefusal` before it runs the document, with `checks: []` and `refusesUnknownCaller: true` (divergence.md §51, "The doors" and "The call of the gate"). Thus the gate runs; only a check of a host is absent. Say that: the direct door runs its own gate, with no check of a host, for a root model run.