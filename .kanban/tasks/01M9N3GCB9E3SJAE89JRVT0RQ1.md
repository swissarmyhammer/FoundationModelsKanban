---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3jg3tzj9wncecf3dkfzpa
  text: |-
    ### Scope added (2026-12-12, user's words relayed by the coordinator)
    The tools run IN PROCESS; there are no rogue network calls. Remove all "fake security" in Kanban: while doing this card, look once through all of Kanban for anything else that defends the board's tool or endpoint against its own caller (viewer or caller checks, person-only, child-run) and remove it too. STAYS: concurrency control (serial gates), the transaction check, the incompatible-board check, basic cancel. Report what was removed with line counts and the main commit id to swissarmyhammer-4e.
  timestamp: 2026-12-12T12:27:46.682392+00:00
- actor: claude-code
  id: 01m9n4x4kabmwp9x4tjrxppkbn
  text: |-
    ### Audit to use (coordinator, 2026-12-12)
    Read /tmp/sah-shared/audit/FoundationModelsKanban.md (15 findings, 12 unsure, about 705 source lines) and compare it with the inventory above. The user's test: a HARD-CODED worry about what a local, in-process tool might be asked to do goes (the direct-door gate, field marks, operation facts that exist only for rule checks, executableSchema for the gate, per-loop cancel points). Attribution is not a refusal and STAYS (the viewer mapped to the write actor of a change, so the board says who changed a card). Decide the 12 unsure rows by the same test; tell the coordinator (swissarmyhammer-4e) only about one that cannot be decided. Report lines removed, the main commit id, and how many commits main is ahead of origin.
  timestamp: 2026-12-12T12:51:03.914985+00:00
- actor: claude-code
  id: 01m9n6pj9tc2qyx346a7ayz5zx
  text: |-
    ### Extras id arrived (foundationmodelsextras-be, 2026-12-12)
    FoundationModelsExtras main 8a4acc7 (pushed; also f97faee, dbc711d). Breaking removal, no shims; pin Kanban to 8a4acc7 and fix the break. REMOVED public names: GraphQLGate, GraphQLGateSchema, GraphQLFieldCheck, GraphQLFieldWork, GraphQLUnresolvedFieldWork, GraphQLFieldDenial (+codes EXTERNAL_CLIENT_NOT_ALLOWED, CHILD_RUN, PERSON_ONLY, UNMARKED_MUTATION, GATE_CANNOT_CHECK, UNKNOWN_CALLER), GraphQLRootKind/RootField/NestedField/RootFields, GraphQLFieldMark/FieldMarks/FieldOperation/InputSelection, derivedFieldMarks, GraphQLCatalogGroup.fieldMarks, GraphQLCatalogGroupConformance.modelChanges(of:), GraphQLCatalogConformance.operationFieldProblems + GraphQLOperationException; GraphQLEndpoint.executableSchema/.fieldMarks; SchemaOnlyGraphQLEndpoint.executableSchema/.fieldMarks and init params; GraphQLTool.init loses checks: and nameHints:; GraphQLDocumentRefusal cases tooManyBytes/tooManyTokens/tooManyFields/variablesTooLarge/introspectionTooDeep/tooManyWrongNames/valueTooLargeToPrint/checkFailed (kept: tooDeep, unfinishedEscape, notExecutable, duplicate names, anonymousOperationNotAlone, fragmentCycle, oneOfWithNoKey, emptyEnumValue, cancelled; strict names stay); GraphQLViewer.Trust/.trust/trust:, requireMutationAccess(for:), GraphQLToolkitError.externalClientReadOnly, ChangeLogAudience, ChangeLogCursorSeal (KeyedChangeLog.cursor is a plain property; changes(after:limitedTo:) lost audience); PathConfinement; TemplateEngine.Trust and render(trust:); StenciledDotfolderStack.checkSyntax lost in: layer; QuarantinedText, SpanBuilder; InMemorySessionDirectory.LoopGuards; ElicitationRequest.sensitive and friends (failureText(sensitive:) -> failureText, validationFailure(of:sensitive:) -> validationFailure(of:)); OperationFact, OperationArgumentNames, AppParameterDeclaration, OperationDefinition.facts/appParameters, AnyOperation.facts/appParameters, OperationDescriptor.declaredFacts/facts/appParameters, OperationParameterDescriptor.names, ParamMeta.names, macro arguments @Operation(facts:appParameters:) and @OperationParam(names:). NEW: a cancelled task ends a GraphQL call as CANCELLED; a cancelled query or introspection returns at once; a mutation or subscription is never abandoned. STAYS: PersonNotice, OperationLookup, OperationRuleDenial, MountSite.admitting, UserPresence, ToolContext.parentSessionID, SandboxProbe, OperationMarkCheck.
    Do ^rvt0rq1 against this id: bump the pin, fix every break (remove Kanban's uses of the removed names, and the facts: / appParameters: / names: macro arguments), then the Kanban-side removals of the audit. Attribution (viewer mapped to the write actor) stays.
  timestamp: 2026-12-12T13:22:25.722426+00:00
- actor: claude-code
  id: 01m9nbhwxkq6h85t6btsb5f3n3
  text: |-
    ### implement: changed (not committed)
    **Pin (coordinator's update: fb7a866, not 8a4acc7).** Package.swift keeps `branch: "main"` for Extras: a `revision:` requirement fails ("foundationmodelsextras is required using two different revision-based requirements (<rev> and main)") because Multitool, CodeContext and others require Extras by branch, so the pin is the revision in Package.resolved (as before). Package.resolved and IntegrationTests/Package.resolved: Extras fb7a86656ede (both), CodeContext a5f57e13 (was e40dea65; the old one fails on GraphQLFieldMarks/GraphQLGateSchema), Multitool 3e76b7c3 (was 3529723d). All resolve (`swift package resolve` ok; the two files agree, ManifestTests rule).
    **What did NOT build: FoundationModelsMultitool 3e76b7c3 against Extras fb7a866.** Multitool still uses `@Operation(facts:)` / `OperationFact` (32 files; first errors: MCPServersToolOperations.swift:287 and :357 "cannot find 'OperationFact'", "extra argument 'facts' in macro expansion"; then MCPServerNames.swift:36 "AddMCPServer has no member 'verb'"). So the root TEST target (links Multitool) does not build until Multitool moves to the new Extras. The library target builds with zero warnings. IntegrationTests (nested package, links no Multitool): `swift test --package-path IntegrationTests` green, 2 tests, no warnings.
    **Verification of everything else:** in a scratch copy of the repo (scratchpad, not in the repo) with the Multitool dependency and the 7 test files that import Multitool or need them (CodeModeTests, ReadmeExamplesTests, KanbanSkillTests, KanbanNameHintTests, AppHostCountTests, ManifestTests, SessionReleaseTests, GraphQLEngineTests...) left out: full suite 2148 tests in 190 suites passed, 4 known issues (the existing TestGate/FolderEventWait time-limit tests), zero warnings. The left-out tests are NOT run: KanbanSkillTests had a compile break (`render(trust: .untrusted)`, Extras removed Trust) which I fixed by reading, not by building.
    **Removed (git diff --stat HEAD, without .kanban): 33 files; +183/-1507.** Sources +22/-329: KanbanFieldOperations.swift deleted (-178), KanbanGraph.swift (gateRefusal, gateSchema, fieldMarks, deriveMarks seam, executableSchema, both calls in execute/subscribe, UNKNOWN_CALLER docs), KanbanGraphGroup.swift (derivedFieldMarks, fieldMarks arg of group(), marks/executableSchema of schemaOnlyGroup; `group(marks:sdl:endpoint:)` is now `group(sdl:endpoint:)`), KanbanToolOperations.swift (six `facts: [.change]`), KanbanOperationTool.swift and PatchSchema.swift (comments). Tests +131/-1060: deleted DirectDoorGateTests, DirectDoorFaultTests, EarlyStopGateTests, GateExecutableSchemaTests, KanbanFieldMarksTests, ModelChangesTests, the `facts` test of KanbanOperationToolTests, and TestCaller's rootRun/asModelRun/childRun/ContextReadingTool (TestCaller keeps only the person viewer); new BoardFixture.swift (57 lines: the helpers of DirectDoorGateTests that the cancel and snapshot tests use). Docs +24/-112: README (caller paragraph, gate/limits paragraphs, field marks bullet, schema-only bullet), divergence §45 and §51 rewritten as removal notes, §42/§46/§47/§54/§58/§59 lines. Grep of Sources/Tests/README/divergence/plan for every removed name: none left (card history in .kanban untouched).
    **Behaviour changes the tests show (tests updated):** errors of a document that does not validate now come from the engine: they have `locations`, and a required-field error has the engine message instead of "This request can't be run." + correction (AddUpdateTaskTests, RejectTaskTests, NameWithNoMatchTests); a document that does not parse now loads the board, so a related-board warning is in the response (UnreadableRelatedBoardTests); with the engine's own cancel a cancelled mutation document starts no later field (CancelledDocumentTests expect pointCount == cancel point, not field count).
    **The 12 unsure rows (the test: a hard-coded worry about what an in-process tool is asked goes; attribution, concurrency, data integrity, resource management stay):**
    1 COLUMN_NOT_EMPTY: stays (data integrity: no orphaned tasks), no caller is defended against.
    2 STORE_NOT_BOUND of schemaOnlyGroup: stays ("could not": the group has no store; the Extras endpoint refuses).
    3 Path refs (no containment): stays, nothing to remove (owner decision, no guard exists).
    4 Lock file mode 0o644: stays (ordinary default).
    5 Board key drops user/port: stays (identity normalization, not secret handling).
    6 exposure `.graphQL` on every operation: stays (surface choice; the model view is empty by design, §46/§47).
    7 UNDO_CONFLICT with `force: true`: stays (data integrity with an override).
    8 Public host reads with no caller notion: stays (in-process Swift API, no check exists).
    9 heldRoundCount = 16: stays (memory bound, resource management).
    10 Name hints: stays (help text; the wrong name still fails; strict names stay in Extras).
    11 Scan one level down: stays (scope of discovery).
    12 Second live host logs a warning: stays (process set-up, concurrency).
    Also from the 15 findings: 6 (empty personOnly/parentOnly), 7 (executableSchema), 3 (child-run flag), 4, 5 (marks, facts, declared operations), 8 (ceilings comment) went with the gate; 9 attribution stays; 10-13 (slug `board`, virtual tag names, emptyTrash NOT_PURGEABLE, Trash search corrective) are data-model rules, stay; 14 stays (App Sandbox); 15 (patch schema): stays, comment reworded: it no longer says "so that the model cannot write a patch directly", it says a patch is the format of a log line, not a board operation.
    **Cannot decide / for the coordinator:** (a) the root test target cannot build until Multitool (3e76b7c3 still on `facts:`) is on the new Extras; the full suite on the real repo is therefore not run, only the scratch copy above. (b) Kanban's direct `execute`/`subscribe` no longer pass through any crash door: Extras has GraphQLDocumentDoor.admit as the one public crash door; I did not add it (the card says remove defence, and the engine gets the document directly); say if the direct door should call it.
  timestamp: 2026-12-12T14:47:15.635783+00:00
- actor: claude-code
  id: 01m9nbv00s8mq7kh2a4c3a4n3w
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD, engine 0 findings (3 refuted); by-hand pass 3 findings: UnreadableRelatedBoardTests.swift:171 (function name parseFailureLoadsNoRelatedBoard states the opposite of the changed test), BoardFixture.swift:6 (type comment names two suites, used by four), KanbanOperationToolTests.swift:168 (isReadOnly of the nine operations no longer tested after the facts test went). No leftover of the removed names in Sources/Tests/IntegrationTests/README/divergence. BoardFixture helpers match the deleted DirectDoorGateTests helpers. Root TEST target build red is known and accepted: not raised.
    - next: implementer fixes the three items, then re-review.
  timestamp: 2026-12-12T14:52:13.721132+00:00
- actor: claude-code
  id: 01m9nbv8t0mngantr2ctzjhz4w
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — 33 files, +183/-1507; Extras fb7a866, CodeContext a5f57e13, Multitool 3e76b7c3
    - test: green in part — library zero warnings, IntegrationTests 2; scratch suite without Multitool-dependent tests 2148 passed; root test target red until Multitool moves to the new Extras (accepted)
    - commit: 9f30ee7a (pushed)
    - review: findings — UnreadableRelatedBoardTests.swift:171, BoardFixture.swift:6, KanbanOperationToolTests.swift:168
  timestamp: 2026-12-12T14:52:22.720347+00:00
- actor: claude-code
  id: 01m9nca2vp25bc0k69bd0cknxr
  text: |-
    ### Decision of the orchestrator (2026-12-12): Extras' crash door stays in Kanban's direct calls
    `GraphQLDocumentDoor.admit` (Extras fb7a866) is process-crash defence, not caller defence, so it stays. KanbanGraph.execute (the internal overload every public execute reaches) and KanbanGraph.subscribe(viewer:) now call a private `refusal(ofDocument:variables:operationName:)` FIRST, before `access(ofDocument:)` (which parses the text itself and traps on a cut-off `\u`), before `host.register`, and before any board load. A GraphQLDocumentRefusal comes back as a GraphQL error with its code (and correction) in `extensions`, sorted keys; `.cancelled` gives the same CANCELLED answer as any call cancelled before a commit; a document that only fails to parse passes the door so the engine answers it as before (UnreadableRelatedBoardTests unchanged in behaviour). Subscribe gets a one-response stream. Tests: CrashDoorTests (new), three real crash inputs (ten `{a}` operations, a text cut inside a `\u` escape, `schema{query:A}`) for execute and for subscribe, plus a valid document still runs. RED: before the change the suite died with `Fatal error: String index is out of bounds` (signal 5); GREEN after.

    ### implement: findings fixed (3 of 3)
    - UnreadableRelatedBoardTests: `parseFailureLoadsNoRelatedBoard` renamed `parseFailureGivesTheParseErrorAndTheRelatedBoardWarning` (no other stale name in the file).
    - BoardFixture: type comment now says what it is (a new empty repo with one task, and the helpers that add a task and read titles and error codes), no suite list.
    - KanbanOperationToolTests: new test `readOnly(op:isReadOnly:)`, three reads true, six changes false, in the form of the deleted `facts` test.

    ### Evidence
    Root test target: `swift build --build-tests` still fails only in FoundationModelsMultitool (OperationFact, 3e76b7c3), so the full suite ran in the scratch copy outside the repo (Multitool and the Multitool tests left out): 2152 tests in 191 suites passed, 4 known issues (TestGate/FolderEventWait time limits), zero warnings. One earlier full run had a single failure in PlaceRaceTests (60 s arrival timeout under load); PlaceRaceTests alone is green (12) and the second full run is green. Library `swift build`: zero warnings. IntegrationTests: 2 tests passed.
  timestamp: 2026-12-12T15:00:28.150703+00:00
- actor: claude-code
  id: 01m9ncdhpcjbxq3981rrf7pnwe
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD (464affbf), engine 0 findings (7 attempted). Prior 3 findings fixed. Crash door matches Extras API (GraphQLDocumentDoor.admit, GraphQLDocumentRefusal, same catch order as GraphQLRun.subscribe/GraphQLToolDoor.refusal). No dead code. CrashDoorTests prove their titles. 3 open findings, all docs made false by the change: divergence.md:1651 (§51 says execute/subscribe go straight to the engine), divergence.md:1652 (Stays list and Tests line omit the crash door), README.md:171 (no statement of the refusal).
    - next: implementer updates divergence §51 and README, then re-review.
  timestamp: 2026-12-12T15:02:21.644353+00:00
- actor: claude-code
  id: 01m9ncdty570t09mfb0vvgqvd4
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — 3 findings fixed; Extras crash door GraphQLDocumentDoor.admit on direct execute/subscribe; CrashDoorTests
    - test: green in part — scratch suite (no Multitool) 2152 passed, IntegrationTests 2; root test target red only because of Multitool 3e76b7c3 (accepted)
    - commit: 464affbf (pushed)
    - review: findings — divergence.md:1651, divergence.md:1652, README.md:171 (docs made false by the crash door)
  timestamp: 2026-12-12T15:02:31.109479+00:00
- actor: claude-code
  id: 01m9ncf0h9874ferh4b30v4sp2
  text: |-
    ### implement — changed
    - evidence: divergence.md §51 (new crash-door bullet, "engine answers the rest" bullet, Stays names the crash door, new Tests line for CrashDoorTests); README.md example 2 (new paragraph on the refusal, points to §51). Grepped README.md and divergence.md for other texts saying direct execute/subscribe skip a check or list what stays: none other.
    - next: /review
  timestamp: 2026-12-12T15:03:09.609318+00:00
- actor: claude-code
  id: 01m9ncsh2139px9232gfgh4eyr
  text: |-
    ### implement — changed (pin move)
    - Pins (Package.resolved, root): Multitool 3e76b7c3 -> 60147f3d65cb, CodeContext a5f57e13 -> a7b58c9c1c7c, Router 47f2703f -> 042b38a0 (transitive, as the coordinator named), Extras kept at fb7a86656ede. Done with `swift package update <names>` (each resolved at the main head, same as `git ls-remote`). Package.swift unchanged (branch: "main"). IntegrationTests/Package.resolved unchanged: it holds Extras fb7a86656ede (the same revision) and resolves; it lists no Multitool or CodeContext.
    - Breaks: none in Sources, Tests, README or divergence. A grep for InnerCall, `facts` and `snapshots` shows no use of the removed InnerCall facts or of the composed snapshot fields; no edit was needed beyond the pins.
    - Evidence: `swift build --build-tests` complete; `swift test` (root, full): 2201 tests in 198 suites passed, 4 known issues (the existing TestGate/FolderEventWait time-limit tests), 0 failures; CodeModeTests, ReadmeExamplesTests, KanbanSkillTests, KanbanNameHintTests, AppHostCountTests, ManifestTests, SessionReleaseTests, GraphQLEngineTests all ran and passed. `swift test --package-path IntegrationTests`: 2 tests passed. No compiler warning; the only warning line is SwiftPM's "missing creator for mutated node ... mlx-swift_Cmlx.bundle" build-system message (not from Kanban code).
    - Files: /Users/wballard/github/swissarmyhammer/FoundationModelsKanban/Package.resolved. No commit, no push; task stays in doing.
  timestamp: 2026-12-12T15:08:54.209269+00:00
- actor: claude-code
  id: 01m9nctymkx4d56fqgg3bcfb0k
  text: |-
    ### review — clean
    - evidence: review sha HEAD~2..HEAD: engine 0 findings (only Package.resolved, README.md, divergence.md changed; no validator matched). By hand: README.md example 2 states the crash-door refusal and points to §51; divergence.md §51 has the crash-door bullet, Stays bullet and CrashDoorTests Tests line; Package.resolved pins CodeContext a7b58c9c, Multitool 60147f3d, Router 042b38a0. The 3 older findings (08:55) are fixed in 464affbf: UnreadableRelatedBoardTests.swift renamed to parseFailureGivesTheParseErrorAndTheRelatedBoardWarning, BoardFixture.swift type comment rewritten, KanbanOperationToolTests.swift has the readOnly test for the nine ops; flipped to checked on the coordinator's instruction. All prior items checked.
    - next: none, task moved to done.
  timestamp: 2026-12-12T15:09:40.883616+00:00
- actor: claude-code
  id: 01m9ncv6f1h3c40wme9zejj0zj
  text: |-
    ### finish iteration 3 — clean
    - implement: changed — docs of the crash door (README example 2, divergence §51); pins Multitool 60147f3d, CodeContext a7b58c9c, Router 042b38a0, Extras fb7a866
    - test: green — root suite 2201 tests / 198 suites (4 known issues), IntegrationTests 2
    - commit: bc1e8966, 5804e370 (pushed)
    - review: clean — 0 findings; task done
  timestamp: 2026-12-12T15:09:48.897667+00:00
position_column: done
position_ordinal: ffff9d80
title: Remove the direct-door gate, field marks and executableSchema from main (user decision 2026-12-12)
---
User decision, relayed by the coordinator (swissarmyhammer-4e): rule grain is one event per call (a rule sees a whole `sah` call as one session lifecycle event); the per-field gate and field marks go in every package; the no-known-caller refusal goes too.

Remove from main: `gateRefusal`, the refusals UNKNOWN_CALLER / CHILD_RUN / PERSON_ONLY / UNMARKED_MUTATION, `fieldMarks` (KanbanGraphGroup.swift), `executableSchema`, and their tests (DirectDoorGateTests, GateExecutableSchemaTests, and what only they use). Remove the texts about them (README, divergence §51). Nothing replaces them here.

Waits on: Extras removes its gate API first and sends the names that disappear and its commit id; then pin to that id (break and fix). Do not start before that id arrives.

## Review Findings (2026-12-12 08:55)

> Scope: `review sha HEAD~1..HEAD` (commit 9f30ee7a). The engine reported 0 findings (3 refuted, 21 attempted). The findings below come from the by-hand pass the coordinator asked for: leftovers of the removed names, dead code, BoardFixture.swift, tests whose title proves nothing. No leftover of any removed name remains in Sources, Tests, IntegrationTests, README.md or divergence.md (the remaining "gate" words are the serial gate of the board and TestGate/SchemaBuildGate). The BoardFixture helpers are the unchanged helpers of the deleted DirectDoorGateTests (makeBoard, codes, titles, addTask), so they are correct. The changed `pointCount` assertions of CancelledDocumentTests were run by the implementer in the scratch copy (2148 tests green), so they stand.

- [x] `Tests/FoundationModelsKanbanTests/CrossRepo/UnreadableRelatedBoardTests.swift:171` `tests/title-proves-nothing` — the test `parseFailureLoadsNoRelatedBoard` keeps its old name, but this commit changed what it proves: the title and the new last assertion now say the call DOES load the related board (`expectUnreadableWarning`), and the old assertion (`extensions == nil`, no related board loaded) is gone. The function name states the opposite of the test. Rename it to say what it proves, for example `parseFailureGivesTheParseErrorAndTheRelatedBoardWarning`.
- [x] `Tests/FoundationModelsKanbanTests/Tool/BoardFixture.swift:6` `docs/stale-comment` — the type comment says this is "the board of the tests of the cancel and of the query snapshot". It is also used by `KanbanGraphTests` (addTask, codes) and `CrossRepoReadTests` (codes), which are neither. Rewrite the comment so it names the use (a new empty repo with one task, and the helpers that add a task and read the titles and the error codes) and no list of suites that goes stale.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift:168` `tests/lost-coverage` — the deleted test `facts` asserted two things: the facts of each operation (gone with `OperationFact`) and `descriptor.isReadOnly == (facts == [.read])`. The `isReadOnly` declaration still exists on all nine operations (`isReadOnly: true` on `list tasks`, `show task`, `search tasks`; none on the six that change), and the test `marks` cannot catch a wrong one: `readOnlyOperationsWithWriteVerb` finds only a read-only operation with a write verb, and `operationsWithNoFirstSentence` skips each read-only operation. Add a test that states `isReadOnly` for each of the nine op strings (the three reads true, the six changes false), in the form of the deleted `facts` test.

## Review Findings (2026-12-12 09:10)

> Scope: `review sha HEAD~1..HEAD` (commit 464affbf). The engine reported 0 findings (7 attempted). By-hand pass: the three prior findings are fixed (rename, BoardFixture comment, `readOnly` test). The crash door call matches the real Extras API (`.build/checkouts/FoundationModelsExtras`, `GraphQLDocumentDoor.admit(_:variables:operationName:schema:)`, `GraphQLDocumentRefusal`, `.cancelled`, `graphQLError`, `GraphQLError` for a parse failure passing through), and the same catch order as `GraphQLRun.subscribe` and `GraphQLToolDoor.refusal`. No dead code from the change. CrashDoorTests prove their titles: each crash input is refused with the code of its refusal for execute and for subscribe, and a valid document runs. The findings below are the documents that this change made false.

- [x] `divergence.md:1651` `docs/stale-text` — §51 says "`execute` and `subscribe` go straight to the engine." This commit puts `GraphQLDocumentDoor.admit` in front of the engine in both (`KanbanGraph.refusal(ofDocument:variables:operationName:)`), so the sentence is false. Rewrite the bullet: the direct calls admit a document through the crash door of Extras first (a document that ends the process in the engine: a text that ends inside a `\u` escape, a definition of a schema, an operation with no name beside another operation, and the other refusals of `GraphQLDocumentRefusal`) and answer a refusal with its code and correction in `extensions`, before any board load and with no write; `.cancelled` gives the CANCELLED answer of §58; a document that only does not parse passes the door and gets the engine's parse error. Say that this is a defence of the process, not of the caller.
- [x] `divergence.md:1652` `docs/stale-text` — the "Stays." bullet of §51 lists what stays at the direct door (serial gates, transaction check, incompatible-board check, basic cancel) and omits the crash door. Add it, and name `CrashDoorTests` (execute and subscribe refuse ten operations with no name, a text cut inside a `\u` escape, and `schema{query:A}`; a valid document still runs) in a Tests line of §51, as the other sections name their tests.
- [x] `README.md:171` `docs/missing-contract` — the text of example 2 says a GraphQL error does not throw and the response has it in `errors`, and describes cancel and the query snapshot, but says nothing of the refusal of a document that ends the process in the engine. State beside it that `execute` and `subscribe` refuse such a document with a coded error in `errors` (the code of `GraphQLDocumentRefusal`) before any board work, and point to divergence.md §51.
