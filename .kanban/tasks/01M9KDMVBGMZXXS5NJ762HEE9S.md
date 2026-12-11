---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9kegxx63e2wbnhe1zxtw8rb
  text: |-
    Research and first state (worktree rewrite-gate-app, read only in the sibling repos).
    - Extras 7786a2f8: `respond` and `subscribe` make the ceilings themselves (`GraphQLCallerDocument` in the name rewrite and in `admitted`), and refuse with `GraphQLDocumentRefusal` (codes DOCUMENT_TOO_LARGE, GRAPHQL_PARSE_FAILED for `\u`, GRAPHQL_VALIDATION_FAILED for equal operations, definitions, cycles). `GraphQLGate` fails closed (GATE_CANNOT_CHECK), reads the defaults and the coerced values with the engine (`GraphQLEffectiveArguments`), and needs `executableSchema`. So our copies DocumentCeiling, DocumentTextScan, DocumentShape, DocumentDefinitions, VariableReadSizes, WrongNames, GateFieldReads, GateReading and EngineDocument are removed; `KanbanGraph` gives `executableSchema` and keeps `nameRules = .kanban`.
    - Kept: ReservedResponseKeys (`_kanbanRoot`; Extras does not know the prefix) with its own parse of the caller's text, read only after the name rewrite of Extras took the text through its ceilings; `PriorityValue` refusing a list or an object (our scalar). The door still answers a refusal of Extras before the call waits for the gate of a board.
    - Compile check: the library builds with Extras 7786a2f8 (remote m5u1). The test target does NOT: CodeContext a2e2ca61 (macro `@Operation` now needs `exposure`) and Multitool 139264c3/d9c72594/070323e6 (use `GraphQLFieldWork.argumentsJSON`, removed). Ids needed: a CodeContext id and a Multitool id that build with Extras 7786a2f8 (the coordinator names them). Until then my test runs use a scratch copy of the branch without the Multitool dependency (2 test files out: ReadmeExamplesTests, CodeModeTests).
  timestamp: 2026-12-11T21:00:40.742779+00:00
- actor: claude-code
  id: 01m9kggnwjkrfj7feptc72d3ez
  text: |-
    ### implement — changed
    - evidence: commit 048f3e2b on `rewrite-gate-app`, pushed (no force, no .kanban file). Pins: Extras 7786a2f8 (also IntegrationTests/Package.resolved), Multitool 0d7d35bd, CodeContext 1d001515.
    - red (old sources, tests ported): `✘ Test run with 80 tests in 6 suites failed after 2.805 seconds with 15 issues.` (old code with the new Extras threw GraphQLDocumentRefusal out of its own rewrite, gave no executableSchema, and the gate refused addTask with no priority).
    - full: `✔ Test run with 2246 tests in 196 suites passed after 96.866 seconds.` (m5u1, a copy that is byte equal to the commit, with Multitool 0d7d35bd and CodeContext 1d001515).
    - CORRECTION to my first comment: a compile check says CodeContext a2e2ca61 (the pin of the branch) does not build with Extras 7786a2f8 (macro @Operation needs `exposure`), but Multitool 0d7d35bd + CodeContext 1d001515 build, tests included, and the full suite is green with them. The newer app ids of Multitool (d9c72594, 070323e6) use `GraphQLFieldWork.argumentsJSON` (removed in Extras), so they need a port: by reading, not compiled.
    - dropped: DocumentCeiling, DocumentTextScan, DocumentShape, DocumentDefinitions, VariableReadSizes, WrongNames, GateFieldReads, GateReading, EngineDocument, KanbanError.uncheckableDocument/documentTooLarge/fragmentCycle/unfinishedEscape/definitionNotExecutable/anonymousOperationNotAlone/repeatedOperationName, the test of the removed catalog check (`GraphQLCatalogConformance.problems(tool:endpoint:)`).
    - kept: ReservedResponseKeys (`_kanbanRoot`), the door (Extras' refusal is given before the call waits for a board gate), PriorityValue refusing a list or an object, nameRules .kanban, and a NEW rule UnknownDirectiveArguments (GraphQL for Swift reports an unknown directive argument nowhere and its literal check stops there; shown on the branch: `... @include(if: true, x: {}) { addColumn(Sneak) b: addTask(input: "t") }` made the column `Sneak` and answered with an error and no data; Extras card ^hjdtbtm does not close it). The gate of Extras lets such a document pass to the check, which sees the fields.
    - new executableSchema (the Graphiti schema `respond` runs); tests: gate takes addTask with no priority, subscription fields x bytes limit (2,500 fields refused, 100 start), the documents of KanbanViewKit 94441cad (10 queries + `changes`) are not refused, the gate check gets coerced values (`{"id":"5"}`, `["one"]`, Priority as text) or the gate refuses (GATE_CANNOT_CHECK / GRAPHQL_VALIDATION_FAILED).
    - lost cancel points (listed in divergence 50): text scan (addToken, measure), DocumentCeiling.nests, VariableReadSizes.size, WrongNames.unknownKeys and WrongNames.rule, DocumentDefinitions.check, GateReading.operation / numberFault / faultOfGateRead / wholeDocumentRule, GateFieldReads.init, DocumentShape.init (3 walks), and the points between the steps of EngineDocument and GateReading. A cancel in an Extras read is seen at the next point left (after the rewrite, in the response key read, in the directive rule), else at the first field start in the run (CANCELLED, count 0): never as allow.
    - still slow after the move (debug, m5u1, no cancel): 100 fields x 10,000 ids 20.9 s; 400 aliased __schema reads 13.8 s and 10.7 MB. Fixed by Extras ceilings: 4,000 / 14,000 unknown fields 0.2 / 0.3 s, one 1 MB name 0.6 s, 10,000 unknown keys 0.2 s, 1 MB string x 100 fields 0.1 s.
    - scratch note: the test runs on the branch used a copy; the real tree with the three pins ran the full suite, so no gap.
  timestamp: 2026-12-11T21:35:29.682088+00:00
- actor: claude-code
  id: 01m9khhe6rg0hkxvt7s1md0j3q
  text: |-
    ### review — findings (1 test finding, no hole in the source)
    Range 1b915804..048f3e2b, Extras 7786a2f8 read by `git show` (read only). Tests: scratch files written and deleted (`git status` has no non-.kanban change). Remote runs on m5u1: filtered `Test run with 81 tests in 6 suites passed`; second filtered `Test run with 87 tests in 7 suites passed`; full `Test run with 2246 tests in 196 suites passed after 48.574 seconds.`

    **(1) Faults of ^d75n0yn, closed by Extras 7786a2f8 or by the kept rules (code + test):**
    - T1 `priority: []` (and object, and a variable list/object): `PriorityValue.parseLiteral/parseValue` (kept) throw; the other scalars that take input (ID, String, Int, Boolean, Float) refuse a list or object in the library; `DateTime` and `JSON` are in no input position (`Tests/Fixtures/kanban.graphql`). Scratch: `trashTask(input: { id: [] })` and `{ id: {} }` after `addColumn`: `GRAPHQL_VALIDATION_FAILED`, log unchanged. Test: "a huge integer after a list literal for Priority".
    - T2 unknown directive argument on a fragment spread / inline fragment: `UnknownDirectiveArguments` (kept). Root cause read in GraphQL 4.4.0 `ValuesOfCorrectTypeRule`: `.break` after an object literal at a place with no type; the only such places with no other error are the unknown arguments of a directive of a spread or inline fragment. A field, operation, fragment definition and variable definition (no directive is allowed there) are refused by the engine (scratch, gate and endpoint).
    - huge int / `1e999` at any position, variable defaults, uncoerced values: `GraphQLLiteralCeiling`, `GraphQLEffectiveArguments` (the engine's own coercion), gate fails closed with `GATE_CANNOT_CHECK`. Tests: `literalHoles`, `seenDocuments`, `invalidDocuments`, `defaultedArguments`.
    - fragment cycle / chain / fan-out: `GraphQLDocumentShape.expandedSize` (memo, cycle). Tests: `oversizedCalls`, `longFragmentChainRunsNoField`, last case of `documentsTheEngineRefuses`.
    - equal operations, anonymous beside named, equal fragments, equal variables: `requireOneDefinitionForEachName`. Tests: `repeatedOperations`, `equalFragmentsDoNotEndTheProcess`; scratch without `stop`: all refused.
    - truncated `\u` escape: `GraphQLDocumentText.skipEscape`. Test: `unfinishedEscapes`.
    - schema / extend / type definitions: `notExecutable`. Test: `schemaDefinitions`.
    - nested introspection, large variable read by many fields, many wrong names and keys, raw line break vs depth scan: `introspectionTooDeep`, `requireVariableReads/requireTextReads`, `GraphQLWrongNameCount`, `repairing` before the scan. Tests: `slowCalls`, "31 selection sets after a string with a line break".
    - `ReservedResponseKeys` (kept): scratch `raw line break + _kanbanRoot1` gives `RESERVED_RESPONSE_KEY`, log unchanged.

    **(2) `UnknownDirectiveArguments`:** complete for the nodes that the engine's visitor reaches: every `Directive` node, also on spreads, inline fragments, operations, fragment definitions, fields, variable definitions (it has `schema.getDirective`, not the type walk). `@skip/@include(if: $v)` on field, spread and inline fragment run (scratch). An unselected operation with the fault is refused too (stricter than the gate, which lets the selected operation run: no field runs). A cancel: each node is a point, `.break` ends the walk, the point after the walk throws (test "A cancel in a rule that walks a document stops the walk of that rule"). A variable that nothing reads is taken out by the rewrite, with its directive.

    **(3) gate and engine:** the gate rewrites the RAW text with `endpoint.nameRules` and reads the rewritten text (`examinedFields`); the run does the same (`GraphQLRun.respond`/`subscribe`), with the same schema (`executableSchema` = `publicSchema.schema.schema` = the schema of the run), variables and operation rule (`Document.operation(named:)` = the engine rule). `refusal` parses `rewritten.text`, the text of the run. No difference found. The reserved key reads the caller's text; its keys are the response keys, which the rewrite keeps.

    **(4) door:** `execute` and `subscribe` of `KanbanGraph` refuse at the door (direct, no host gate): same refusals for a call and a subscription (scratch: subscription with a spread directive argument gives one refusal). Through a composer the endpoint is the same code; see (b3).

    **(5) cancel:** scratch with a task that is cancelled before the call, 6 documents (two mutations, a query, a document with a parse error, one with a reserved key, one with an unknown directive argument, one with two equal operations): the endpoint gives `CANCELLED` or its refusal, `mutationFieldsRan` 0, log unchanged. The gate (Extras, no cancel point) allowed 4 of them and read them fully; it never allows from an unread document. After the rewrite of Extras there is always a point (`checkPoint` after the rewrite, points in the read of the keys and in the rule). The only returns of `nil` before a point are a parse error and a tie of names: the run then gives that error, no field. No place found where a cancelled read gives "nothing found" and the call goes on.

    **(6) dropped cases:** no reference to `UNCHECKABLE_DOCUMENT`, `uncheckableDocument`, `documentTooLarge`, `fragmentCycle`, `unfinishedEscape`, `definitionNotExecutable`, `anonymousOperationNotAlone`, `repeatedOperationName` or the removed types in Sources, Tests or docs but the history of divergence.md §49/§50, which says they are removed. `KanbanErrorTests` passes.

    **(7) tests / app documents:** `KanbanAppDocuments.swift` equals `BoardDocuments` of KanbanViewKit 94441cad after the removal of comments and access words (diff of the normalised text: only the enum name, the `errorsMember` line and the added test types). `KanbanAppDocumentTests` (10 queries + `changes`) passes. One test does not prove its title: see the finding.

    **(b) holes in other packages (not for this branch):**
    1. Extras: no ceiling on the total work of the introspection. 450 aliases of `__schema { types { fields { args { type { name ofType { name ofType { name } } } } } } }` (42,643 bytes, below the ceilings) took 5.8 s and gave 5,100,200 bytes (debug, m5u1); 200 aliases 4.7 s, 2.3 MB. Maximum at 15,000 tokens is about 600 aliases. Known and left open by the coordinator (^gfp091g comment, "slow cases stay open").
    2. Extras: `RewrittenDocument.source` (the repaired text of the caller) is not public, so the endpoint runs the rewrite a second time with `.standard` for a text with a raw line break; a document of that kind with more than 100 names that only the rules of Kanban know is refused although it would run (divergence.md §49 says it). With `source` public, the endpoint would parse it and the second rewrite would go.
    3. Extras gate and host composers: the gate has no cancel point (it reads the document fully, then allows; the endpoint ends the call). A host that runs a check that waits (for example a permission question) must end it as a refusal on a cancel. The composers (Multitool, ACPAgent) do not read the `nameRules` of a group endpoint; the document that they send is canonical, so `.kanban` changes only the form of a value (a JSON text at a list place).
  timestamp: 2026-12-11T21:53:23.160938+00:00
- actor: claude-code
  id: 01m9khhvfn8vyfqbjkde7b7g4y
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — Extras 7786a2f8 on rewrite-gate-app; our copies dropped; UnknownDirectiveArguments kept
    - test: green — "Test run with 2246 tests in 196 suites passed after 96.866 seconds."
    - commit: 048f3e2b (pushed)
    - review: findings — KanbanGateReadTests.documentsTheEngineRefuses: all 9 documents contain `stop` (the unknown directive argument), which UnknownDirectiveArguments refuses first with the same code; the test does not prove that the engine rules refuse them. Source: no hole found.
  timestamp: 2026-12-11T21:53:36.757787+00:00
- actor: claude-code
  id: 01m9khvkqp0nm9yavfsf16vyp5
  text: |-
    ### implement — changed
    - commit c55ad59f on rewrite-gate-app (pushed): `documentsTheEngineRefuses` has no `stop`; test asserts codes are GRAPHQL_VALIDATION_FAILED and no message contains "has no argument"; new test `stopIsRefusedByTheEndpointRule` proves the `stop` start itself.
    - mutation: UnknownDirectiveArguments.first made to always return a "has no argument" fault -> engineRefusalStays failed (5 issues, "Expectation failed: rules.isEmpty"); source restored. The engine rules live in the GraphQL library, so they could not be switched off one by one here.
    - own pass: other tests of the file (literalHoles, seenDocuments, invalidDocuments) use `stop` on purpose and assert gate code or check work; KanbanGateTests, KanbanDocumentFaultTests, KanbanDocumentCeilingTests and PriorityInputTests have no directive with an unknown argument. No other weak case found.
    - full suite: Test run with 2247 tests in 196 suites passed after 72.655 seconds.
  timestamp: 2026-12-11T21:58:56.502011+00:00
- actor: claude-code
  id: 01m9khwqdah8kyp6r1ev3yk865
  text: |-
    ### review — clean

    Range 048f3e2b..c55ad59f. Checked by reading:
    - Only `Tests/FoundationModelsKanbanTests/Tool/KanbanGateReadTests.swift` changed. No Sources change.
    - The 9 documents of `documentsTheEngineRefuses` have no `stop`. The cases of `literalHoles`, `seenDocuments` and `invalidDocuments` are unchanged, as the earlier finding said.
    - The message of `UnknownDirectiveArguments` is `The directive "@x" has no argument "y"`. No engine or Extras source has this text, so the new assertion (no message with "has no argument") proves that the refusal does not come from that rule.
    - `stopIsRefusedByTheEndpointRule` proves the stop start: code `GateHole.invalid` and exactly one message with "has no argument".
    - The comments are true (the doc comments of `stop`, `unknownDirectiveArgumentText` and `documentsTheEngineRefuses`, and the test titles).
    - Full suite: 2247 tests in 196 suites passed.
  timestamp: 2026-12-11T21:59:33.034506+00:00
- actor: claude-code
  id: 01m9khwxdk5brkt8sc7s9wdtb3
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — the test of the engine refusals no longer hides behind `stop`
    - test: green — "Test run with 2247 tests in 196 suites passed after 72.655 seconds."
    - commit: c55ad59f (pushed on rewrite-gate-app)
    - review: clean — card in done
  timestamp: 2026-12-11T21:59:39.187625+00:00
position_column: done
position_ordinal: ffff9580
title: 'app line: take Extras gate-defaults-app 7786a2f8 on rewrite-gate-app and drop our copies of the ceilings and scans'
---
From Extras (foundationmodelsextras-be, 2026-12-11): `gate-defaults-app` = 7786a2f81b14a37e7d368b73f8c264683ad1eed2 (from 96d8a91c). It closes our reported faults (huge int/1e999, variable defaults, fragment cycle/fan-out/chain, equal operations, `\\u` escape, schema definitions, raw line break depth, uncoerced values, wrong-name and variable-key slowness, validate break). Branch `rewrite-gate-app` (now 1b915804) has our own copies of the ceilings and scans; they move to Extras' definition.

## Porting list from Extras
1. `GraphQLFieldWork.argumentsJSON` is REMOVED: `fieldArgumentsJSON` and `rootArgumentsJSON`, both required in init; nested-field rules read both.
2. `GraphQLRootFields.select(…rules:)` is async throws, one root per response key.
3. Each endpoint declares `nameRules` (also `.standard`) or non-canonical calls are denied.
4. `executableSchema` = `api.schema.schema` (without it add/updateTask without priority are refused).
5. New `GraphQLDocumentRefusal`, `cannotCheckCode`; `GraphQLNestedField.coordinate`.
6. Subscriptions over 1,048,576 fields x bytes are refused.
7. Our cancel points (card ^d6y9p5z) are NOT in Extras yet: Extras does the cancel card next, main first, then the app line, keeping our points. Until then keep the points of our copies where they stay.

## Wanted
- [ ] Branch rewrite-gate-app moves to Extras 7786a2f8 (and the Multitool and ACPAgent ids that the app line needs with it: ask the coordinator).
- [ ] Remove each of our copies that Extras' definition now covers (DocumentCeiling, DocumentTextScan, DocumentShape, DocumentDefinitions, VariableReadSizes, WrongNames, GateFieldReads, GateReading); keep our tests as the proof and port them to the new refusal codes; keep what Extras does not cover and say what.
- [ ] Security review (the property: no field runs that the gate did not see), full suite green, push the branch, send the id to the coordinator and ACPAgent.

## Review Findings (2026-12-11 15:55)
Review of 1b915804..048f3e2b (independent, by reading and by scratch tests that are deleted). Source: no hole found in the code of this branch. One finding in the tests:

- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanGateReadTests.swift`, test "A document that the engine refuses stays refused" (`documentsTheEngineRefuses`): each of its 9 documents holds `stop` (`... @include(if: true, x: {})`). `KanbanGraph.refusal` refuses `stop` first (`UnknownDirectiveArguments`) with the same code `GRAPHQL_VALIDATION_FAILED`, before the engine validates. So the test passes also when the engine rule of each document stops refusing it (UniqueArgumentNames, UniqueVariableNames, UniqueFragmentNames, UniqueOperationNames, KnownTypeNames, NoUndefinedFragments, NoFragmentCycles), and the title is not proved. Scratch run without `stop`: each of the 9 documents is refused with `GRAPHQL_VALIDATION_FAILED` (the engine alone, or the refusal of Extras for equal operations, equal fragments, equal variables and the cycle), so remove `stop` from each document (and the sentence "Each one also has ``stop``" in its doc comment, and the part of the doc comment of `stop` that says so), and assert that the refusal is not the rule of the directive arguments (for example: the message of the error does not contain "has no argument"). Check the whole file for the same cause: the cases of `literalHoles`, `seenDocuments` and `invalidDocuments` use `stop` on purpose and assert the check works or the code of the gate, so they stay.