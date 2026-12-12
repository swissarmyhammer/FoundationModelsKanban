---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9hs3nm35azc6w7a8sw6z997
  text: |-
    Research (worktree FoundationModelsKanban-lanes/rewrite-gate-app, read only in the sibling repos).
    - All runs go through `KanbanGraph.respond` and `startSubscription`, both with `rules: .kanban`. The operation tool sends constant documents to the same `execute`. `catalogGroup.endpoint` gives the KanbanGraph itself. No endpoint wrapper of Kanban exists in Multitool 0d7d35bd or ACPAgent a8047616.
    - The card's example `{ task(id:) }` is not exact: `Query.task` is a root field at 0d432e23, so the two rule sets read it the same. The real bypass is a root field that only `Board` has (`columns`, `nextTask`, `next`, ...), and a Kanban alias of an argument or a verb.
    - Extras 96d8a91c: `NameRewrite.swift`, `GraphQLNameRules.swift`, `GraphQLRun.swift` are equal to the branch pin 3fe31726. `RawNewlineRepair` is internal.
    - GraphQLSwift has `OverlappingFieldsCanBeMergedRule` commented out. It has `UniqueArgumentNames` and `UniqueInputFieldNames`, so two names that the rewrite makes equal fail validation.
  timestamp: 2026-12-11T05:27:11.747658+00:00
- actor: claude-code
  id: 01m9hsf0e6qgsvt8gx3zvncayw
  text: |-
    Red (remote, filter `KanbanGateTests|GateProbeTests`): `Test run with 9 tests in 2 suites failed after 0.393 seconds with 21 issues.` Each failure is the expected one. Probe results (temporary file, deleted):
    - A variable default (`query($id: ID! = "…") { task(id: $id) }`): the gate gives the rule check the arguments `{}`, and the engine reads the task. The fault is in Extras (`GraphQLRootFields.argumentValues` does not read the defaults).
    - An integer literal that does not fit in Int: `GraphQLRootFields.select` throws, `GraphQLGate.check` uses `try?` and gives no denial for the WHOLE document, with no check. The fault is in Extras. In this schema the `Priority` scalar accepts such a literal (ID refuses it), so it is a full bypass of the Kanban endpoint. A red test for it is in `KanbanGateTests`; the fix in this package makes `Priority` refuse a number that the gate cannot read.
    - The remote Mac m5u1 was held by an exclusive run for the second run (status 73); waited, no local build.
  timestamp: 2026-12-11T05:33:23.270340+00:00
- actor: claude-code
  id: 01m9ht6kfq049cbhzxqvybr9s8
  text: |-
    ### implement — changed
    - evidence: commit 91163522 on `rewrite-gate-app`, pushed. Red: `✘ Test run with 9 tests in 2 suites failed after 0.393 seconds with 21 issues.`; red for the number literal: `✘ Test run with 59 tests in 2 suites failed after 0.357 seconds with 4 issues.` Full: `✔ Test run with 2181 tests in 186 suites passed after 74.687 seconds.` No pin moved.
    - added beyond the card: the `Priority` scalar refuses a number literal that the gate cannot read (a full gate bypass, shown by a probe).
    - composer (Multitool 0d7d35bd, by reading): it does not read the `nameRules` of a group endpoint. Its package documents have canonical names, so `.kanban` changes nothing in them. A reserved alias through the group is refused by the kanban endpoint at delegation; the other groups of the call still run.
    - tunnel (ACPAgent a8047616, by reading): no change of code needed. A root field that only Board has is now checked as `Query.board` (`show board`); for an external viewer it follows that mark (before: EXTERNAL_CLIENT_NOT_ALLOWED). A Kanban verb mutation now goes to the rules (before: UNMARKED_MUTATION).
    - open, not in this package: (1) Extras `GraphQLGate.check` fails open when `GraphQLRootFields.select` throws; (2) the gate does not read variable defaults; (3) by reading only: `SelectionWalk.nestedFields` recurses with no end on a fragment cycle through a field, before validation; (4) by reading only: Multitool 0d7d35bd `FilesGraph`, `SnapshotsGraph`, `SessionsGraph`, `MCPServersGraph` and ACPAgent a8047616 `SettingsGraph`, `ModelsGraph` run with `Self.rules` and declare no `nameRules`, the same fault as fault 1.
    - next: the independent security review of the branch.
  timestamp: 2026-12-11T05:46:16.439995+00:00
- actor: claude-code
  id: 01m9htk7hkxq79t1adfab19s99
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — nameRules is .kanban, reserved key refused, Priority number refusal
    - test: green — "Test run with 2181 tests in 186 suites passed after 74.687 seconds."
    - commit: 91163522 (rewrite-gate-app, pushed; NOT cleared)
    - review: findings — the gate returns nil after a validator early stop (T1 list/object literal for Priority, T2 unknown directive argument) plus a too-large integer; 1e999 gives a check no arguments; a check reads a literal that does not run
  timestamp: 2026-12-11T05:53:10.195082+00:00
- actor: claude-code
  id: 01m9htw1s69xtwa1mwn1bgy9v1
  text: |-
    Research for the review findings (read only: Extras 3fe31726, GraphQL 4.4.0).
    - `ValidationContext`, `Visitor` and `validate(schema:ast:rules:)` are public. So the endpoint can run its own rule over the whole document with the type walk of the library, and that rule never returns `.break`.
    - `Map.encode` writes each number as a `Double`, so the gate also rounds an integer that a `Double` cannot hold (2^53 + 1). `Map.encode` fails on `.undefined` in a list and on a number that is not finite; then `argumentsJSON` is `{}`.
    - `PriorityValue.parseValue` accepts each variable value, also infinity, so a variable reaches the same `{}` hole.
    - `GraphQLGate` runs `select` before validation; `SelectionWalk.nestedFields` has no stop for a fragment cycle. The endpoint must call `select` only on a document that passes validation.
    - The public schema has no `@oneOf` input and no `JSON` input position. `Priority` is the only scalar that takes a list or an object literal.
    - The marks of Kanban are on root fields only.
    Plan: after the rewrite, when the library validation passes, (1) run a full rule (unknown argument, unknown input field, literal of the wrong type, missing required input field, number the gate cannot hold) over the whole document, (2) check the numbers of `variables`, (3) run `GraphQLRootFields.select` as the gate does, refuse when it throws or when arguments do not encode, (4) refuse when a variable default supplies an argument that the gate reads.
  timestamp: 2026-12-11T05:57:59.206099+00:00
- actor: claude-code
  id: 01m9hvgd1scb5d4gd6gh96tfb0
  text: |-
    ### implement — changed
    - evidence: commit 23475b92 on `rewrite-gate-app`, pushed. No pin moved. Red: `✘ Test run with 25 tests in 3 suites failed after 1.780 seconds with 50 issues.` and, after two corrected cases, `✘ Test run with 1 test in 1 suite failed after 0.297 seconds with 15 issues.` Green (filtered): `✔ Test run with 76 tests in 4 suites passed after 6.908 seconds.` Full: `✔ Test run with 2188 tests in 187 suites passed after 134.043 seconds.`
    - the fix: `GraphQL/GateReading.swift`, called by `KanbanGraph.refusal` for execute and subscribe. A validation rule of the package reads the whole document and never returns `.break`; then the numbers of `variables`; then `GraphQLRootFields.select` as the gate does. New code `UNCHECKABLE_DOCUMENT`. `checkedNumber` is gone: the rule covers each number. `Priority` refuses a list and an object, literal and variable.
    - newly refused although it ran before: an unknown directive argument; a list or object `Priority` value; an integer that a `Double` cannot hold exactly (for example 9007199254740993), also in `variables`; a variable default that gives a field argument when `variables` has no value (also `= null`).
    - the "Checked and found correct" line "No legitimate document that ran before is now refused" is no longer true for the list above. divergence.md §49 says it.
    - one case of the default test was not covered by the findings: a default that is not readable passed validation only when the early stop is in a fragment definition before the operation.
    - not tested: the red of the case "a variable with no value in a list" (added with the code); the catch of a failed `select` has no test, because no known document that validates makes it fail after the earlier checks.
    - still open, other packages: the list "Not closable here". With root-only marks, the overlap does not run a root field that the gate did not see.
    - next: review.
  timestamp: 2026-12-11T06:09:06.105724+00:00
- actor: claude-code
  id: 01m9hvgyz90c3w2q19sfsh6qts
  text: 'implement of iteration 2: commit 23475b92 (pushed), "Test run with 2188 tests in 187 suites passed after 134.043 seconds." The endpoint refuses with UNCHECKABLE_DOCUMENT what the gate cannot read faithfully. The second security review runs now.'
  timestamp: 2026-12-11T06:09:24.457988+00:00
- actor: claude-code
  id: 01m9hwgxwgg2bc1bqncesrrpx4
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — the endpoint refuses what the gate cannot read faithfully (UNCHECKABLE_DOCUMENT)
    - test: green — "Test run with 2188 tests in 187 suites passed after 134.043 seconds."
    - commit: 23475b92 (pushed)
    - review: findings — no bypass of a coordinate found; the new read in the endpoint can hang (nested fragment spreads, 41 s) and overflow the stack (70 fragments), the variable-default check is quadratic, and divergence.md §49 does not name literal coercion
  timestamp: 2026-12-11T06:26:51.920666+00:00
- actor: claude-code
  id: 01m9hwsewqffg6cmg562gm9vph
  text: |-
    Research for the 00:24 findings (read only: Extras 3fe31726 and local branch `gate-defaults` 7d5cdcb, GraphQL 4.4.0, notes and decisions in /tmp/sah-shared).
    - The coordinator's requirement: use the family's one table of Extras (`GraphQLDocumentCeiling`, `GraphQLDocumentText`, `GraphQLDocumentShape` on `gate-defaults`): 1 MiB and 15,000 tokens (graphql-java), selection depth 30 with a spread as a level and value depth 10 (measured), codes `DOCUMENT_TOO_LARGE` and `GRAPHQL_VALIDATION_FAILED` (cycle).
    - The depth bound does not bound the expansion: within depth 30, three spreads per level give some 10^5 to 10^6 fields, and the engine runs them for real data. The same table has `maximumExpandedSize` = 100,000 (graphql-java `DEFAULT_MAX_FIELDS_COUNT`); take it too.
    - `GraphQLRootFields.select` adds nothing that one walk of the field nodes cannot check: ties, an operation, numbers (already checked), and JSON form (only a variable with no value in a list, or a variable value with such a list).
    - `RawNewlineRepair` lets a quoted string go over a line break, so the text scan must not end a string at a line break (the Extras scan does: there the repair would hide the brackets after it).
    - `GateReading.literalFault` prints each literal before it knows of a fault: the printer of the engine is exponential in the value depth.
    - Documents of this repo, of KanbanViewKit, and of the skill doc: brace depth 7 or less (about 12 with the fragments of KanbanViewKit); all far below 15,000 tokens.
  timestamp: 2026-12-11T06:31:31.479419+00:00
- actor: claude-code
  id: 01m9hxy866m6x1mcg4rn7qw5es
  text: |-
    ### implement — changed
    - evidence: commit 2a281b8c on `rewrite-gate-app`, pushed. No pin moved. No .kanban file on the branch.
    - red (old code): `✘ Test run with 6 tests in 1 suite failed after 636.402 seconds with 15 issues.` (the 636 s are the 700 variables with a default, on the old code). The 70-fragment chain alone: the test process `exited with unexpected signal code 4`.
    - green (filtered): `✔ Test run with 84 tests in 5 suites passed after 6.341 seconds.` Full: `✔ Test run with 2196 tests in 188 suites passed after 94.844 seconds.`
    - the fix: `GraphQL/DocumentCeiling.swift` runs first in `refusal(of:)` (text scan `DocumentTextScan`, variable depth, depth walk `DocumentShape`, one memo for each fragment, cycle by a visited set). `GraphQL/GateFieldReads.swift` replaces the call to `GraphQLRootFields.select`: each field one time, no recursion over selections. `literalFault` prints a value only when it has a fault. ReservedResponseKeys reads the parsed document and does not follow spreads.
    - ceilings (the table of Extras, `gate-defaults` 7d5cdcb): 1 MiB, 15,000 tokens, selection depth 30 (a spread is a level), value depth 10, and also its 100,000 expanded fields: depth 30 does not bound the expansion, and the engine runs each expanded field.
    - item 4: divergence.md §49 "What a check sees". Nothing more is refused. `checkGetsWrittenLiteral` pins it; it passed with no code change, by design.
    - difference from the Extras scan: a quoted string here goes over a line break, because `RawNewlineRepair` of this pin does the same before the parse. A scan that ends the string there can be passed with a line break in a string. Extras `gate-defaults` has no repair, but a back-port to a revision with the name rewrite (gate-defaults-app) needs this.
    - still open, not in this card: the Extras gate itself hangs or crashes on these documents before the endpoint. The engine of GraphQL 4.4.0 still has faults within the ceilings or beside them, which Extras bounds and this branch does not (by reading Extras, not run here): a document that ends inside a string escape, `schema { }` as a definition, an empty string for an enum variable (process ends); many unknown names, many errors in a long document, a large variable that many fields read, deep introspection lists (slow).
    - next: review.
  timestamp: 2026-12-11T06:51:37.030764+00:00
- actor: claude-code
  id: 01m9hxywz5d2p03zrsb2cwknxq
  text: 'implement of iteration 3: commit 2a281b8c (pushed), "Test run with 2196 tests in 188 suites passed after 94.844 seconds." The ceilings of the Extras table apply before any walk, and the endpoint has its own linear read in place of GraphQLRootFields.select. The third security review runs now.'
  timestamp: 2026-12-11T06:51:58.309412+00:00
- actor: claude-code
  id: 01m9jg5pgd55wmrc1bcjr4prng
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — family ceilings, linear read of the document
    - test: green — "Test run with 2196 tests in 188 suites passed after 94.844 seconds."
    - commit: 2a281b8c (pushed)
    - review: findings — 7 crash or hang inputs (equal operations, `\u` escape at the end, schema definition, nested introspection, large variable read by many fields, many/long unknown names, ceiling counts a different rewrite). Property 1 (no field runs unseen) holds.
  timestamp: 2026-12-11T12:10:15.437574+00:00
- actor: claude-code
  id: 01m9jg75nszw81b2xtyae5d29m
  text: 'Coordinator (swissarmyhammer-4e, 2026-12-11): 2a281b8c goes to the app now, with the 7 crash/hang findings open; ACPAgent takes it. When the card is clean, send the coordinator the clean id; it becomes a second small pin.'
  timestamp: 2026-12-11T12:11:03.737396+00:00
- actor: claude-code
  id: 01m9jhppp82bpn9zr60fb01n8r
  text: |-
    ### implement — stuck
    - evidence: commit f2111393 on `rewrite-gate-app`, pushed. No pin moved. No .kanban file on the branch. Red (old code): `✘ Test run with 4 tests in 1 suite failed after 5.124 seconds with 11 issues.`; the three crash filters ended the test process (`Fatal error: Duplicate keys of type 'HasSelectionSet' were found in a Dictionary.`, `Swift/StringUTF8View.swift:228: Fatal error: String index is out of bounds`, `*** Program crashed: Aborted`). Full: `✔ Test run with 2204 tests in 189 suites passed after 121.110 seconds.`
    - done and checked: items 1, 2, 3, 4, 7 of the 01:05 review.
    - open, a decision is needed: items 5 and 6. The family bounds are in, but a case of each still takes seconds (note under each item). 5: 100 fields x 10,000 ids is inside the Extras bound, 13 s. 6: the name rewrite of Extras 3fe31726 runs before the count, 14,000 wrong names take 20 s.
    - also open, not a finding: 400 aliased introspection reads with 2 lists each take 8 s and give 11 MB (bounded by tokens and fields only). By reading, not run: the validation errors are cut to 100, but runtime errors of a run still read the whole text for each location.
    - divergence.md §49 lists each new refusal. The app's 10 board documents and its changes subscription meet no new refusal (scratch run, deleted).
    - next: decide 5 and 6, then review.
  timestamp: 2026-12-11T12:37:01.256206+00:00
- actor: claude-code
  id: 01m9jjx5dj4ymfdbj2avfenc23
  text: |-
    ### finish iteration 4 — findings
    - implement: stuck — 5 of 7 fixed; 2 slow cases have no limit with a named source
    - test: green — "Test run with 2204 tests in 189 suites passed after 121.110 seconds."
    - commit: f2111393 (pushed), sent to the coordinator and ACPAgent
    - review: findings — no bypass, no crash; 3 new slow cases (large string in a variable ^gfp091g, many wrong keys in a variable ^240awrz, aliased introspection reads)

    STUCK: the open items are slow cases only. Decision of the coordinator (2026-12-11): slow cases stay open for the app line; no number is invented. The card stays in review.
  timestamp: 2026-12-11T12:58:01.522140+00:00
- actor: claude-code
  id: 01m9n54y82bbsvhkzj50pvrf7y
  text: |-
    ### closed as obsolete (2026-12-12)
    This card's work lives only on branch rewrite-gate-app, which the user decided is not needed (items 6 and 7 of the inventory: the rewrite gate, ReservedResponseKeys, UnknownDirectiveArguments). The branch is archived as tag archive/rewrite-gate-app (c55ad59f) and its local branch and worktree are removed. Nothing of it is on main. Decision relayed by the coordinator (swissarmyhammer-4e).
  timestamp: 2026-12-12T12:55:19.554725+00:00
position_column: done
position_ordinal: ffff9b80
title: 'security: on the app''s pin 0d432e23 the gate checks a different document than the engine runs (branch rewrite-gate-app)'
---
The app (TestudoApp) pins Kanban 0d432e23 with FoundationModelsExtras 96d8a91c. This work is a branch `rewrite-gate-app` from 0d432e23. It does NOT merge to main: main has no name rewrite since 371ca9b4.

## The faults (found by reading, 2026-12-10)
1. The engine rewrites each document with `GraphQLNameRules.kanban` (`Tool/KanbanGraph.swift`, `respond` and `subscribe` with `rules: .kanban`). `GraphQLGate.check` rewrites with `endpoint.nameRules`, and `KanbanGraph` declares no `nameRules`, so the gate gets `.standard`. The gate checks a different document than the engine runs. Example: `{ task(id: …) { … } }` is an unmarked `Query.task` to the gate, so no rule check sees it, and the engine runs it as `board { task }`. An argument that the Kanban alias table renames reaches a rule check under the name that the caller wrote.
2. The root move adds the alias `_kanbanRoot0` (`KanbanVerbs.rootMoveKey`, Extras `NameRewrite.swift` `containerKey`). A caller can write the same alias, so the run document has one response key with two different fields. The engine runs only the first field name with the merged selections.

## Wanted
- [x] Red test first for each fault, through `GraphQLGate.check` with a `GraphQLFieldCheck` that records or denies, and through the run.
- [x] The gate sees the same rewrite as the engine: `KanbanGraph` gives `.kanban` as its `nameRules`.
- [x] A caller document that uses a response key or alias with the reserved prefix `_kanbanRoot` (in an operation or a fragment) is refused with a coded error, before any field runs, for execute and for subscribe.
- [x] Full test suite green on the remote Mac.
- [x] One independent security review of the branch.

## Not in this card
The general overlap (a caller writes one key for two fields, with no rewrite) is the gate fix of Extras and ACPAgent.

## Review Findings (2026-12-10 23:52)

Range `0d432e23..91163522`. Each item below was proved with a scratch test on m5u1 (the scratch file is deleted). The test used a `RecordingFieldCheck` that denies the operation of the field, then `KanbanGraph.execute`.

Cause of all three: `ValuesOfCorrectTypeRule` of GraphQL 4.4.0 returns `.break` (lines 27 and 35) when it finds a list literal or an object literal at a position that is not a list or an input object. In `visitInParallel`, `.break` stops that rule for the REST OF THE DOCUMENT. When the position accepts the literal, no error is reported, so the document runs and no later literal is validated. The engine then reads a bad literal as `null` (`valueFromAST` catches the error of `parseLiteral`), and it ignores an unknown input field.

Two documents start this:
- (T1) a list or object literal for `Priority`: `addTask(input: { title: "t", priority: [] })`. `PriorityValue.parseLiteral` accepts it.
- (T2) an unknown argument on a directive of an inline fragment or a fragment spread: `... @include(if: true, x: {}) { … }`. No validation rule reports it. This needs no `Priority`.

- [x] **A number that the gate cannot read still turns the whole gate off.** `Sources/FoundationModelsKanban/GraphQL/PriorityInput.swift` (`checkedNumber`) refuses such a number only in `Priority`, and only while literal validation runs. After T1 or T2, an integer that does not fit in `Int` at ANY position makes `valueFromASTUntyped` throw in `GraphQLRootFields.select`; `GraphQLGate.check` has `try?` and gives `nil`. No rule check runs, and the external-viewer, person-only and child-run rules are also skipped (same early return). Proved:
  - `mutation { ... @include(if: true, x: {}) { trashTask(input: { id: "<task>", junk: 99999999999999999999999 }) { id trashedAt } } }`: check denies `trash task`; gate gives `nil`, check got no work, the task went to the Trash.
  - `mutation { a: addTask(input: { title: "t", priority: [] }) { id } addColumn(input: { name: "Sneak" }) { id } b: addTask(input: { title: "u", priority: 99999999999999999999999 }) { id } }`: check denies `add column`; gate gives `nil`; all three fields ran. This goes through the `Priority` refusal of this branch.
  - `{ ... @include(if: true, x: {}) { board(id: 99999999999999999999999) { name } } }`: check denies `show board`; the read ran.
  Fix in this branch: in the same pre-run step as the reserved keys (`KanbanGraph.refusal(of:)`), refuse each integer literal that does not fit in `Int` and each float literal that is not finite, at EVERY position of the document (all operations and fragment definitions, field arguments, directive arguments, object and list items, variable defaults). Do not depend on the validation of the engine for this.
- [x] **A float that is not finite still gives a rule check no arguments.** After T2, `mutation { ... @include(if: true, x: {}) { trashTask(input: { id: "<task>", junk: 1e999 }) { id trashedAt } } }` gives the check the work `trash task {}` (the JSON encoder fails, so Extras sends `{}`), and the engine trashes the real task. A rule that matches on the `id` does not match. The refusal of the item above closes this.
- [x] **The literal validation of the engine can be turned off, so a rule check reads a value that does not run.** After T1 or T2, a literal of a wrong type is not refused: the engine runs the field with `null` (so with the default), and the gate gave the check the written value. Proved: `addColumn(input: { name: "Other", order: 99999999999999999999999 })` after T2 made the column; by the same path, a wrong literal for `board` or `column` runs on the default while the check reads the written one. Fix in this branch: close T1 and T2 before the run, for example refuse a list or object literal in `PriorityValue.parseLiteral` (then the engine reports an error and runs nothing; this changes the documented "compact JSON form"), or find it in the pre-run step; and refuse an unknown directive argument in the pre-run step. A pre-run step that runs the literal checks itself over the whole document is also correct.

Also correct in the same change: add red tests for T1 and T2 through the gate and the run (`unreadableNumberIsRefused` tests only a document in which validation is not cut off, so it does not prove "no field of the document runs"); correct the claim in `divergence.md` §49 ("A number that the gate cannot read") and in the doc comment of `checkedNumber`.

### Checked and found correct
- `nameRules` is `.kanban`, and both `schema.respond` and `schema.subscribe` use the same property. `execute` and `subscribe` each go through `refusal(of:)` before a board is read.
- The reserved-key check covers each operation and fragment definition at all depths. The rewrite keeps the response key of the caller, so no other spelling of the key reaches the run document.
- Duplicate arguments, input fields, fragment names and operation names are refused by separate validation rules, which the `.break` does not stop.
- No legitimate document that ran before is now refused: only the `_kanbanRoot` prefix and the unreadable `Priority` numbers are new refusals. The gate now lets Kanban-verb mutations run (before: `UNMARKED_MUTATION`) and now applies the `show board` rules to moved root reads, as wanted.
- Multitool `0d7d35bd` (`GraphQLComposition/`, read only, not run): the package document keeps the inner aliases, directives and arguments, and the pre-pass gives the same text to `GraphQLGate.check` and to the endpoint. So the reserved-key refusal works through the composer, and T1, T2 also pass through it. The fix in the endpoint closes the run for that path too.
- The tests of this branch ran against Extras `3fe31726` (`Package.resolved`), not `96d8a91c`. `GraphQLRootFields.select` is read the same in both.

## Not closable here (other packages)
- Extras: `GraphQLGate.check` fails open (`try?` gives `nil` on any error of `select`).
- Extras: `argumentsJSON` gives `{}` when the encoder fails (also for an `.undefined` item in a list, which a variable with a default value gives).
- Extras: the gate does not read the default of a variable, and gives the raw value of a variable, not the coerced value.
- Extras and ACPAgent: overlapping fields with one response key.
- Extras (by reading, not run): `SelectionWalk.nestedFields` has no stop for a fragment cycle through a nested field; the gate runs before validation, so such a document can overflow the stack.
- GraphQLSwift/GraphQL 4.4.0: `ValuesOfCorrectTypeRule` returns `.break` where `.skip` is correct; `KnownArgumentNamesRule` does not report an unknown directive argument outside a field. Each endpoint of each package and the composer have this.

## Review Findings (2026-12-11 00:24)

Second independent security review, range `0d432e23..23475b92`. No document was found in which a field runs that the gate (with `.kanban` rules) did not see under its real coordinate, except the coercion forms below that are in Extras. The new read of the endpoint adds three ways to hang or crash it. Each was proved with a scratch test on m5u1, debug build (the scratch file is deleted).

- [x] **A small document with nested fragment spreads hangs the endpoint (exponential).** `Sources/FoundationModelsKanban/GraphQL/GateReading.swift` (`faultOfGateRead`) calls `GraphQLRootFields.select`, and `SelectionWalk.nestedFields` of Extras expands each fragment again below each nested field. Document: `{ board { tasks { items { ...F0 } } } }` with `fragment F<i> on Task { a: dependsOn { ...F<i+1> } b: blockedBy { ...F<i+1> } }` for i below n, and `fragment F<n> on Task { title }`. It is valid, and the engine answers it with two empty lists. Measured `KanbanGraph.execute`: n=12 (918 bytes) 0.9 s, n=14 2.8 s, n=16 11.6 s, n=18 (1356 bytes) 41 s; each two more fragments cost four times as much, in time and in memory. Validation alone takes 5 ms. The endpoint did not walk this before this branch. `refusal(of:)` runs on the actor, so each other call of the session view waits. Fix: before `select`, make one linear pass over the selected operation (one result for each fragment, kept) that counts the fields after expansion, and refuse a document above a fixed limit with `UNCHECKABLE_DOCUMENT`. Red test first.
- [x] **A chain of about 70 fragments crashes the process (stack overflow in the new read).** The same call recurses once for each nested field level, through each spread. With `fragment F<i> on Task { dependsOn { ...F<i+1> } }`: n=60 runs; at n=70 (3.3 KB) `GraphQLRootFields.select` ends the process with signal 10, while the rewrite and `validate` of the same document pass. In a first run, n=100 passed `validate` and then killed the process in `KanbanGraph.execute`. Fix: the same pass also gets the depth after expansion; refuse a depth above a limit that is well below the crash depth (a debug build crashes between 60 and 70). Red test first.
- [x] **The check of variable defaults is quadratic.** `GateReading.swift` (`faultOfGateRead`, the `defaulted` chain) reads the whole document again for EACH variable with a default and no value. `query($v0: Boolean = true … $vN: Boolean = true) { a0: __typename @include(if: $v0) … }`, no variables: 100 variables 0.48 s, 400 variables 7.8 s, 1600 variables (96 KB) 116 s. With the values given, the same 1600 take 0.9 s. Fix: read one time with `null` for ALL these variables; only when that read differs, find the one name for the message. Red test or timing bound.
- [x] **`divergence.md` §49 "Not in this change" is not complete.** It names the coercion fault only for the value of a variable. A LITERAL has it too (proved: `trashColumn(input: { id: 5 })` gives the check `trash column {"id":5}` and trashes the column `5`; `addTask(input: { title: "t", tags: "one" })` gives the check the string `"one"` and runs a list). Say so there.

### Tried, and the property holds
- 3fe31726 and 96d8a91c: `NameRewrite.swift`, `GraphQLRun.swift`, the endpoint protocol and the name rules do not differ. `GraphQLGate.swift` differs only by the input selections of a mark; the keys that the gate reads are a superset of what runs, so `updateTask` keeps each operation when in doubt. The tests of the branch did not run against 96d8a91c.
- Operation selection: the gate takes the first match and the engine the last, but duplicate operation, fragment, argument, input field and variable names are refused by rules that do not stop early. Anonymous operation with an `operationName`: both give none.
- Fragment cycles: the read of the endpoint runs only after `validate` passes, and `NoFragmentCyclesRule` is not stopped by the `.break`.
- `@skip`/`@include`: the gate reads each field. Introspection fields run no work. One response key for two fields: the engine runs one of the fields that the gate saw, and all marks are on root fields.
- Reserved keys: the rewrite keeps each response key of the caller.
- No refusal of a legitimate document was found beyond the list of §49.

### Not closable here (added to the list above)
- Extras: the coercion fault also for literals (an `Int` for an `ID`, one value for a list).
- Extras: `SelectionWalk.nestedFields` has the exponential expansion and the stack overflow above also with no cycle. A host that calls `GraphQLGate.check` first hangs or crashes in the gate before the endpoint can refuse; the fix of this card protects only the endpoint.

## Review Findings (2026-12-11 01:05)

Third independent security review, range `0d432e23..2a281b8c`. Property 1 holds: no document was found in which a field runs that the gate did not see under its real coordinate with its real arguments. Property 2 does not hold. Each item below was proved with a scratch test of `KanbanGraph.execute` on m5u1, debug build (the scratch files are deleted). Each crash ran in an exit test.

- [x] **A document of 30 bytes with equal operations ends the process.** `{a}` written 10 times: SIGTRAP, "Duplicate keys of type 'OperationDefinition' were found in a Dictionary". Also 50 times, `{board{name}}` 200 times, and `query q{board{name}}` 200 times. Written 2 times, it gave the normal error in this run. Cause: `OperationDefinition` of GraphQL 4.4.0 hashes by identity and compares by content, and `ValidationContext` keys a dictionary with it; `validate` in `GraphQL/GateReading.swift` (`fault`) runs on the document. Fix in this branch: before each `validate`, refuse a document with two operations of one name, or with an anonymous operation beside another operation. Red test first.
- [x] **A document that ends inside a `\u` escape ends the process.** `{a(x:"\u` (8 bytes) and `{a(x:"\u00`: SIGTRAP. The lexer of GraphQL 4.4.0 (`readString`) reads past the end of the text, in the rewrite of `DocumentCeiling.admittedDocument`. (`{a(x:"\` gives the normal parse error.) Fix: `DocumentTextScan.skipString` refuses a `\u` escape that the text ends in, before any parse. Extras c4841c74 has this refusal (`unfinishedEscape`). Red test first.
- [x] **A document with a schema definition ends the process.** `schema { query: Query }`, with or without an operation, and `extend schema { query: Query } { board { name } }`: SIGABRT. (`schema { }` gives a parse error; a type definition gives the normal validation error.) Fix: after the parse, refuse each definition that is not an operation or a fragment, before any `validate`. Extras c4841c74 has this refusal (`notExecutable`). Red test first.
- [x] **A small introspection document hangs the endpoint (exponential).** `{ __type(name: "Node") { possibleTypes { interfaces { possibleTypes { interfaces { … name } } } } } }`: 5 levels 0.34 s and 314 KB of response, 6 levels 1.8 s and 1.9 MB, 7 levels (264 bytes) 11 s and 11 MB. Each level costs about six times as much, and the depth ceiling of 30 permits 14 levels. Fix: a ceiling on the introspection lists that one path nests, as Extras c4841c74 has (2). The introspection query of graphql-js (it runs now, 0.06 s) must still run. Red test first.
- [ ] **A large variable that many fields read hangs the endpoint.** `query($v: [ID!]!) { a0: nodes(ids: $v) { __typename } … }`: 100 fields and 10,000 items (a document of 3.5 KB) took 20 s; 200 fields and 50,000 items (7 KB) took 177 s. The variables have a depth ceiling and no size ceiling. Fix: bound the values of the variables, and the values times the fields that read them (Extras c4841c74, `variablesTooLarge`). Red test or counted bound.
  NOT CHECKED (f2111393): the Extras bound is in (`variablesTooLarge`), so 200 fields with 50,000 items is refused. The other case of this item, 100 fields with 10,000 items, is inside that bound (1,000,100 reads of 1,148,576) and still takes 13 s (m5u1, debug). No limit with a named source refuses it. A lower number needs a decision.
- [ ] **Many wrong names hang the endpoint.** Unknown root fields: 1,000 (6 KB) 3.9 s, 4,000 (27 KB) 18 s, and the token ceiling permits about 15,000. 1,000 unknown fields after a comment of 1 MB took 13 s (the engine reads the whole text again for the location of each error, and the answer holds each error). One unknown name of 100,000 bytes took 6 s, and the byte ceiling permits ten times that. Fix: bound the number and the bytes of the names that the schema does not have, before `validate` (Extras c4841c74, `tooManyWrongNames`, and at most 100 errors in an answer). Red test or counted bound.
  NOT CHECKED (f2111393): the Extras bounds are in (100 names, 1,024 bytes, before `validate`; 100 errors), so each case of this item is refused, and the cost of `validate` and of the error locations is gone. But the name rewrite of Extras 3fe31726 reads each name before the endpoint can know which names are wrong: 4,000 names still take 7 s, the 14,000 that the token ceiling permits take 20 s, and one name of 1 MB takes 6 s (m5u1, debug). No limit with a named source can be applied before the rewrite without refusing forgiving names that run now. The fix is in Extras (or the strict mode of c4841c74, which has no rewrite).
- [x] **The fields-and-values ceiling counts a different document than the engine runs.** `DocumentCeiling.admittedDocument` gives `DocumentShape` the rewrite with `.standard` rules; the engine rewrites with `.kanban`, which also writes a JSON-array string out as a list at a field that only a Kanban alias names. `mutation { addTask(input: { title: "t", labels: "[\"\",…]" }) { id } }` with 150,001 items (750 KB) passed the ceiling of 100,000 and reached the resolver (3.9 s). Fix: count the values of the rewrite that the engine runs, or count the items of such a string. Red test first.

### Tried, and holds
- Property 1: `GateFieldReads` against `GraphQLRootFields.select` of 96d8a91c. The walk reads each field that the gate reads, and more (the gate skips a field whose parent type it does not know). `select` throws on the arguments only for a number that `wholeDocumentRule` refuses; the JSON encoder fails only for an undefined list item or a number that is not finite, and both are covered. Operation and fragment selection are the same.
- Text scan against the lexer and `RawNewlineRepair`: strings, block strings, escapes, and line breaks agree. The repair and the lexer differ only after a control byte in a comment, where the parser stops with an error.
- Boundaries: 30/31 selection sets, 10/11 value levels, 15,000/15,001 tokens, 1,048,576/1,048,577 bytes: the first passes, the second is refused.
- Legitimate documents: the ten query documents of KanbanViewKit run (and its `changes` subscription starts with no refusal), the introspection query of graphql-js runs, and the suite `KanbanSkillTests` passes.
- An empty string for an enum variable does not crash this endpoint: no input position of the schema takes an enum, so validation or `UNCHECKABLE_DOCUMENT` refuses the document first. An empty key in an input variable gives the normal error.

### Not closable here (added to the lists above)
- GraphQLSwift/GraphQL 4.4.0: the Hashable fault of `OperationDefinition`; `readString` reads past the end; a schema definition ends `validate` or the run; `getLocation` reads the whole text for each error; `lexicalDistance` takes memory in the product of the two name lengths.
- Extras 96d8a91c: `GraphQLGate.check` has no ceiling and runs before the endpoint, so (by reading) a text that crashes the parser or the walk crashes the gate first.
- Extras c4841c74 (by reading `GraphQLDocumentRefusal`, not run): no refusal names equal operations.

## Review Findings (2026-12-11 06:57)

Fourth independent security review, range `2a281b8c..f2111393`. Property 1 holds: the new code only refuses a call, or gives the first 100 errors of a document that does not validate; it runs no field that the gate did not see. Property 2 does not hold. The times are from scratch tests of `KanbanGraph.execute` on m5u1, debug build, one run each (the scratch file is deleted).

- [ ] **A large string in a variable that many fields read is not counted, and hangs the endpoint.** `query($v: [ID!]!) { a0: nodes(ids: $v) { __typename } … }` with ONE string of 1,000,000 bytes in `$v`: 100 fields (a document of 3.5 KB) took 18 s; 1,000 fields (36 KB) took 183 s. The call is not refused: `VariableReadSizes` counts a string as 1 value for each length, so this is 2,000 reads of 1,148,576. A longer string takes a longer time. This also makes the reason on the item "A large variable that many fields read" not complete: 13 s is not the largest time inside the limits. Fix: count the bytes of the strings of the variables, times the places that read them, against a limit with a source (for example `maximumBytes`, "at most one read for each byte"). Red test or counted bound.
- [ ] **Many wrong keys in a variable hang the endpoint, and the token ceiling does not limit them.** `mutation($input: AddTaskInput!) { addTask(input: $input) { id } }` (65 bytes) with unknown keys `x0`, `x1`, … in `$input`: 10,000 keys took 10.6 s, 40,000 took 43 s, 100,000 took 110 s. Then the call is refused with "more than 100 names". The name rewrite (`rewrittenFields` of Extras 3fe31726) reads each key before `WrongNames` and `VariableReadSizes` run, and the variables have no limit before the rewrite. The reason on the item "Many wrong names" is correct for names in the document only: "the 14,000 that the token ceiling permits take 20 s" is not a limit for keys of a variable, and `divergence.md` §49 says the same. Fix in this branch: before the rewrite, count the keys of the objects in the variables and refuse above a limit with a source (for example the token ceiling, 15,000). Red test or counted bound.
- [ ] **Many aliased introspection reads hang the endpoint, and no card item records it.** `{ a0: __schema { types { fields { type { fields { name } } } } } a1: … }`: 400 aliases (20 KB) took 8.2 s and gave 10.7 MB. The token ceiling permits about two times as many (850 aliases are refused). `divergence.md` §49 states the case ("400 take 8 s and give 11 MB"), and no limit refuses it. Fix: limit the introspection reads of one call, or get a decision from a person and record it here.

### Checked and found correct
- The five items that f2111393 checked off are closed. Equal operations and operation names: refused before each `validate`, also through the raw-newline repair. Duplicate variable names and fragment names (equal and different, used and not used) give the normal errors. Escapes: 36,096 truncated and random documents (block strings, `\u` escapes, non-ASCII bytes, SDL text) went through `execute` with no crash. Definitions: `extend type`, directive, scalar, enum, input, union, interface, and `extend schema` are refused. Introspection: the walk of the run document also counts the fields that the rewrite renames in a fragment. Ceilings: counted on the run document.
- An empty string for an enum variable of type `__TypeKind` gives no crash: the definition goes out as unused, or validation refuses the position.
- No new refusal of a legitimate document was found beyond `divergence.md` §49. The documents of `BoardDocuments` of KanbanViewKit 94441cad (11 calls and the `changes` subscription) run with no refusal.
- `KanbanDocumentFaultTests`, `KanbanDocumentCeilingTests`, and the gate suites: 30 tests pass at f2111393.
- Reason on "A large variable that many fields read": the count (1,000,100 reads of 1,148,576) and the time (15 s in this run) are correct; see the first new item for what it does not cover.