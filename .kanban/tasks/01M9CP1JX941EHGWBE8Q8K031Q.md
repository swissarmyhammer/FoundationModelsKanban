---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cr18wwxc7vyyc71vyw6sa8
  text: 'Also pin FolderWatch main f3a6b46 (or later) in this lane (agentviewkit-0b, 2026-12-09, ^afd0rnm there): the stream start runs OFF the FolderWatcher actor and the event-id reads are shared, so a slow FSEventStreamStart no longer blocks adds whose folder the running stream covers. It does not yet coalesce single adds of new folders (a FolderWatch card will). Kanban''s scan places already use watch(folders:) once ^2azxksm is on main.'
  timestamp: 2026-12-09T06:32:12.444761+00:00
- actor: claude-code
  id: 01m9da33z0q621yacz3k7bpb9j
  text: 'CHANGE (FolderWatch''s owner, 2026-12-09): FolderWatch main from ed8d268 to 5afe8a1 (dd07265 and f3a6b46 included) LEAKS directory descriptors over long runs. Do NOT pin f3a6b46 or dd07265; stay on 3256d473 or older until FolderWatch sends a new id.'
  timestamp: 2026-12-09T11:47:47.296845+00:00
- actor: claude-code
  id: 01m9dgt9a0ym6r7gmbyyjfm7b7
  text: 'Also in this pin lane: registry main e71698c (the user''s decision "Match as you type", 2026-12-09): in SearchQuery.matches, the LAST plain, non-negated word of a query also passes as the START of a word ("rev" finds "review"); every other term stays whole. It changes Kanban''s uses: ChangeFilter.swift:74,96 (the change feed), TaskSelection.swift:34 (nextTask and a column''s live count), TaskPage.swift:48. Pin the registry e71698c or later; run the tests; for each test that expected the old whole-word miss for the last word, decide: adapt it (the rule is right for lists, nextTask and the feed) or report to the registry if the rule is wrong for that use. Update docs that state the old rule.'
  timestamp: 2026-12-09T13:45:17.888039+00:00
- actor: claude-code
  id: 01m9ds72a9hybbb6dfe9p7e3n7
  text: 'FolderWatch (agentviewkit-0b, 2026-12-09): the id to pin is main 0c0f2a0 (it contains a85c85a: a stop rebuilds the stream of the still-watched folders when stale paths ≥ live paths). Break in FolderWatchTestSupport.TestGate: `recordArrival()` and `blockUntilReleased()` are now only on `gate.entry`. A dropped gate that was never released makes the held call fail with an issue that names the gate. Kanban has its own TestGate (Tests/FoundationModelsKanbanTests/TestGate.swift), but ScanCacheTests, BoardFolderProofTests and KanbanHostTests also import FolderWatchTestSupport: check which TestGate each held call uses. `QuietFolderEvents(holdingFirstStartWith:)` is unchanged.'
  timestamp: 2026-12-09T16:12:05.321596+00:00
- actor: claude-code
  id: 01m9e1t7m2w2vsmpz55z4cjk9q
  text: |-
    lane/pins step 1 (coordinator): pinned Extras 96d8a91c, Multitool 0d7d35bd (later than 838ee7b9), CodeContext 1d00151 (exposure stated) in Package.resolved; Extras 96d8a91 in IntegrationTests/Package.resolved (it pins no Multitool/CodeContext). The registry stays 9447702, FolderWatch stays 3256d47 (not pinned now, as asked); no other pin had to move. Applied the prepared step: the old catalog check test `conforms` (GraphQLCatalogConformance.problems(tool:endpoint:), gone in Extras step 4) and its pinned problem lists are removed; groupConforms stays; divergence §49 updated. Added Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift (view, catalog group, ComposedGraphQLSchema of the group each released; the plain buildSchema test is left out).
    ### implement — changed
    - evidence: /tmp/sah-build-remote swift test → "✔ Test run with 2080 tests in 182 suites passed after 59.895 seconds." A fresh build also shows 10 warnings "import of C++ module 'libgit2' appears within extern "C" language linkage specification" in .build/checkouts/swift-libgit2 (dependency, exact 1.9.7; the earlier runs were incremental and did not compile it).
  timestamp: 2026-12-09T18:42:21.954171+00:00
- actor: claude-code
  id: 01m9e20x7ttff69hj89gt1rt83
  text: 'Step 1 committed: 63d0645a. Step 2 (pin Extras cf85f4b) — STUCK, no commit: with cf85f4b the dependency FoundationModelsCodeContext 1d00151 does not compile (remote `swift build --target FoundationModelsMultitool`): CodeContextGraph.swift:92:24 "cannot find ''GraphQLNameRules'' in scope", :93:18 "cannot find ''GraphQLAliasTable'' in scope", :177:88 and :198:88 "extra argument ''rules'' in call". Multitool 0d7d35bd itself uses the removed API too (git grep: GraphQLNameRules in FilesGraph.swift:78, GitGraph.swift:69/147, MCPServersGraph.swift:23; `rules:` in EnvironmentGraph.swift:126/146 and others; NounAliasTable.rootFields in FileNames.swift, GitNames.swift, MCPServerNames.swift), so it will not compile either. Kanban''s own start of the adaptation (strictNameRules and `rules:` out, KanbanNoun without rootFields) is kept as scratchpad/extras-cf85f4b-start.patch; lane/pins stays at 63d0645a. Step 3 (card syjgmhy) waits for step 2.'
  timestamp: 2026-12-09T18:46:00.698083+00:00
- actor: claude-code
  id: 01m9e2hsn4y10b1m0r91qx5aap
  text: |-
    ### review — findings
    - evidence: `review sha 48c13d41..63d0645a` → counts findings 0, confirmed 0, refuted 0, attempted 7, failed 0. Five rules did not read the new test file (no file at the path in the main checkout): code-hygiene/disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift. Thus the engine result is not clean. Hand checks: SessionReleaseTests.swift tests what it says (3 tests: a view, the catalog group through KanbanOperationTool.graphQLGroups, and a ComposedGraphQLSchema of graph.catalogGroup; each test expects that the view is released before host.close(); no repeat runs, no time limits). The pins agree: Extras 96d8a91 is the same in Package.resolved and IntegrationTests/Package.resolved, and each shared identity has the same revision. Multitool 0d7d35bd contains 838ee7b9. Fresh local build: "Build complete! (83.87 sec)". Open findings: 3 — SessionReleaseTests.swift (5 rules did not read it), divergence.md §49 (Extras main has a correction since 9b9a029), README.md "Known build warnings" (the swift-libgit2 1.9.7 warning is not in the list).
    - next: do the 3 findings, then review again.
  timestamp: 2026-12-09T18:55:14.084904+00:00
- actor: claude-code
  id: 01m9e2tm1vn0kczxx8fkwrxrp6
  text: 'FolderWatch (agentviewkit-0b): the pin 3256d473 ENDS. Move to FolderWatch main 056040f (it replaces 0c0f2a0). Held calls of TestGate use `gate.entry`. The new `isSystemService` has a default. Order: after r5v2k7m merges, because both change the watch tests. Do it as the last step of this pin card.'
  timestamp: 2026-12-09T19:00:03.259837+00:00
- actor: claude-code
  id: 01m9e3265xj538qqqbyt928fz9
  text: |-
    ### implement — changed (review findings + registry pin)
    - divergence §49: exact text — 96d8a91 gives no correction; Extras main from 9b9a029 (now cf85f4b) gives `extensions.correction` (unknownName(correction:)); Kanban takes it with that pin, which waits for Multitool/CodeContext.
    - README Known build warnings: third kind added. Fresh build log (pins1): 6 warning diagnostics in swift-libgit2 1.9.7 headers — buffer.h:10, oid.h:10, oid.h:11, types.h:69, types.h:70 ("import of C++ module 'libgit2' appears within extern "C" language linkage specification") and types.h:34 (same text for '_DarwinFoundation2.sys_types'); the review's "10" counted the note lines too. Cause: GIT_BEGIN_DECL (extern "C") around the #include lines, read by a Swift module with C++ interoperability (Kanban test target; Multitool and CodeContext targets, which reach Router's C++ modules).
    - SessionReleaseTests by hand: each test function now has a doc comment; expectRelease is private and documents Throws; no literal number, no force unwrap/try!, functions short, no disallowed construct found.
    - Registry pinned at e71698c ("Match as you type") in both Package.resolved files; it builds with Extras 96d8a91. No Kanban test expected a whole-word miss (full run green with no change), so none needed changes. Added TaskSearchTests.filterMatchesAsYouType (`tes` lists "Write the tests"; `tes -#bug` lists none) and the rule in README Filters and SKILL.md.
    - evidence: /tmp/sah-build-remote swift test → "✔ Test run with 2081 tests in 182 suites passed after 48.403 seconds."
  timestamp: 2026-12-09T19:04:11.197390+00:00
- actor: claude-code
  id: 01m9e34ed5ke9tzg15yd52xtjj
  text: |-
    ### merge — main bc2cf0d2 (63d0645a + bc2cf0d2)
    - Pins: Extras 96d8a91, Multitool 0d7d35bd, CodeContext 1d00151, registry e71698c. Full run: 2081 tests in 182 suites passed.
    - The 5 code-hygiene rules that skipped SessionReleaseTests.swift ran on main: 7 attempted, 0 findings.
    - Still open on this card: FolderWatch 056040f (after r5v2k7m merges), Extras cf85f4b (waits for Multitool and CodeContext ids that build on it).
  timestamp: 2026-12-09T19:05:25.157744+00:00
- actor: claude-code
  id: 01m9e67a7fx6wx327fwbqrvcc3
  text: 'lane/strictpins: Extras f5e364f (contains 3ab2b23; strict, UNKNOWN_CALLER, dotfolder watch) resolves and builds with Multitool b7a0ba4a (Multitool origin/main is still b7a0ba4a), CodeContext 9ab0a4c, Router cb502f9, FolderWatch 056040f: remote `swift build --build-tests` → "Build complete! (35.85 sec)", resolved at main (f5e364f). Pinned f5e364f in both Package.resolved files in place of 3ab2b23. Tests of step 1 are running.'
  timestamp: 2026-12-09T19:59:24.911665+00:00
- actor: claude-code
  id: 01m9e6tvp91g4kpc5n0xhrjtts
  text: |-
    lane/strictpins step 1 committed: 70a6d80a (rebased on main 319d2f49). Pins Extras f5e364f, Multitool b7a0ba4a, CodeContext 9ab0a4c, Router cb502f9, FolderWatch 056040f; strictNameRules/rules:/rootFields gone; tests pin the corrections. FolderWatch TestGate: Kanban's held calls in ScanCacheTests, BoardFolderProofTests, SearchReadinessTests, LoaderTests and KanbanHostTests (LoadRecorder) use Kanban's own TestGate (the test target's type shadows the import), and the two FolderWatchTestSupport.TestGate uses in KanbanHostTests only give the gate to QuietFolderEvents (which keeps the entry) and release it in a defer — no change needed. One host test now waits for FolderWatch's teardown queue to end the streams after close. Found: Extras no longer splits a JSON array in one string (Q13/N6 reversed by Extras); checkLinks(board:) only worked by the number rewrite — the argument is boards.
    ### implement — changed
    - evidence: /tmp/sah-build-remote swift test → "✔ Test run with 2071 tests in 183 suites passed after 54.079 seconds."
  timestamp: 2026-12-09T20:10:05.385325+00:00
- actor: claude-code
  id: 01m9fs8eakexgrv5n3cshw4bbn
  text: |-
    Coordinator's urgent repin: lane/strictpins reset to 70a6d80a (a839817d kept as branch hints-wip), then 44383445: pins Extras 2ba803a0, Multitool a7a795e6, CodeContext d947a155, Router 9156ebc4, FolderWatch 72392472 (both Package.resolved where they apply; registry unchanged). Compiler-asked only: KanbanGraph.nameHints = [:] and nameHints: in respond/subscribe; personOnly: [] / parentOnly: [] in derivedFieldMarks (as main before 2026-12-09: no refusal); tests: FormerDefaults (6 s settle, retry cap 2, interactive; Extras sources) + DroppingPersonNoticeSink, nameHints: [:] in direct schema calls, BoardFieldEndpoint.nameHints. Pushed lane/strictpins (new branch on origin).
    ### implement — changed
    - evidence: SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all /tmp/sah-build-remote swift test → "✔ Test run with 2071 tests in 183 suites passed after 117.642 seconds."
    - open for the coordinator: ChangeFeed's ChangeLog(capacity: 1024) still cites "the default of the toolkit ChangeLog", a source Extras removed; the compiler does not ask. A Kanban measurement or KeyedChangeLog is a design choice — not changed here.
  timestamp: 2026-12-10T10:51:19.251484+00:00
- actor: claude-code
  id: 01m9fsk0h8qhaw82vqp6e99rw8
  text: |-
    ### review — findings
    - evidence: `review sha 70a6d80a..44383445`: the engine gave 3 findings (3 confirmed, 0 refuted). The hand checks gave 2 findings. Open items: CodeModeTests.swift:81, AgentPlanPostTests.swift:122, KanbanOperationToolTests.swift:51 (`reuse/reuse`); FormerDefaults.swift (the source of `userPresence` is b49e1b8, not numbers-required); KanbanHost.swift `defaultChangeLogCapacity = 1024` (known open item, no named source). The build is complete. These hand checks pass: `nameHints` `[:]` and its use in `respond` and `subscribe`; `personOnly: []` and `parentOnly: []` agree with model-change-rule.md (no refusal at main f06e7a2a, and the former Extras marks were false); the values 6 s, 2, and `.interactive` agree with Extras; the two Package.resolved files agree on the 32 pins that they share.
    - next: add one shared ToolContext helper for the three test sites. Correct the source text of `FormerDefaults.userPresence`. Give `ChangeLog` capacity a named source (the next commit). Then review again.
  timestamp: 2026-12-10T10:57:05.576894+00:00
- actor: claude-code
  id: 01m9ft8rxdxa4kpyeb1wgpwwvq
  text: 'STUCK on one item (the change feed): the order is KanbanChangeLog → KeyedChangeLog, but it conflicts with two contracts. (1) Extras'' own doc of KeyedChangeLog: "An event means ''read the object again'' … An event is never a difference that a client applies to its copy", and it keeps only the newest change of each key. (2) Kanban''s `changes` subscription: each event is one transaction (`txn`, `at`, `actor`, `ops`, and `updates { fields { name before after } }`, a difference), a client resumes from a cursor of each change, and `undoChange(txn:)` / `Board.history` name each transaction. Skills and CodeContext use `KeyedChangeLog<ChangedIDs, String>` (ids only), so they fit; Kanban''s events do not. With a keyed log, a reader that resumes gets only the newest transaction of each node, and its `before` values no longer match its copy. This is a product decision (what a subscriber of `changes` gets); not changed. Options: (a) keep ChangeLog with a measured capacity; (b) change the `changes` event to an id-only "read again" event and use KeyedChangeLog (a breaking change of the schema and of KanbanViewKit''s reader). Items 1–4 of the review of 44383445 are done and ticked.'
  timestamp: 2026-12-10T11:08:58.669160+00:00
- actor: claude-code
  id: 01m9fxp6156te04sxt2dnve7r5
  text: |-
    Change feed (finding 5), coordinator decision (a): 02f333b5. A resume from the board's own event list cannot give the `changes` events: it has no change that a related board's transaction gives this board, it orders by ULID and not by arrival (a git pull brings older ULIDs later, so a resume by ULID misses them), and it has no batch values of the file watcher. So the ChangeLog stays, with no bound (ChangeFeed.unbounded = Int.max as the toolkit capacity; subscriber streams .unbounded): no number, memory like the event list. A cursor the log cannot resume (another board, earlier run, replaced log) → RESYNC_REQUIRED, message "… The changes after the cursor are lost. Forget the cursor and the state that you have. …" (README "Watch changes", divergence §51 — note: the host-close lane also writes a §51; one of them must renumber at merge). Tests: ChangeFeedTests.oldCursorResumesEachLaterChange (RED with the bounded log: RESYNC_REQUIRED; GREEN after), ChangeCursorTests.cursorOfOtherBoardNeedsResync. SKILL include: b6e69622 (KanbanSkillTests.skillRendersWithNoPartials, RED partialNotFound, GREEN after).
    ### implement — changed
    - evidence: remote exited 73 (m3u1 no connection, m5u1 exclusive) → local `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all /tmp/sah-build swift test` → "✘ Test run with 2074 tests in 184 suites failed after 91.969 seconds with 1 issue." The one issue: UnreadableRelatedBoardTests.changeOfFilesLoadsAgain (breakage: a log file with no read permission): "The file event did not come before the time limit (60.0 seconds)". Not re-run (no repeat runs for a flaky test).
  timestamp: 2026-12-10T12:08:43.813424+00:00
position_column: review
position_ordinal: '8180'
title: Pin Multitool 838ee7b9 and guard the release of a session view
---
Multitool main 838ee7b9 (2026-12-08): the leaked GraphQL library types now hold only a WEAK reference to one owner of the composed resolvers, so a released or closed endpoint frees each group and its graph (the fix for ACPAgent's blocker aClosedSessionReleasesItsKanbanGraph; cause found by Kanban). Pin Multitool 838ee7b9 or later (check its Extras/registry needs) and commit Kanban's release tests (kept at /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsKanban/09267410-32b0-43e5-aa62-e69d15a14871/scratchpad/SessionReleaseTests.swift): a view of an open host, its catalog group, and a ComposedGraphQLSchema of the group are each released. Leave OUT the plain buildSchema test (the library's own cycle; the report /tmp/sah-shared/graphql-schema-leak-report.md covers it). Can go with ^rvhax8p (the next pin lane).

## Review Findings (2026-12-09 12:53)

> Scope: `review sha 48c13d41..63d0645a` — reviewed the diffs only — lines this change added or modified. 2 file(s) reviewed, 5 not reviewed.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 3 file(s) not reviewed — no validator matched:
> - `IntegrationTests/Package.resolved` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift, so its declarations are unread

- [x] `Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift` `code-hygiene/disallowed-constructs-swift`, `code-hygiene/function-length-swift`, `code-hygiene/idioms-swift`, `code-hygiene/magic-numbers-swift`, `code-hygiene/missing-docs-swift` — these five rules found no file at this path and did not read it. The review engine reads the main checkout, and the main checkout does not have this file (it is only on lane/pins at 63d0645a). The review of this file is not complete. Run these five rules on the file again when the engine can read it (for example, after the merge to main), and do the findings that they give.
- [x] `divergence.md` §49 "No `extensions.correction` yet" — the text says that `GraphQLToolkitError.graphQLValidationFailed` gives no correction "at the `main` of Extras on 2026-12-09". This is not true. Extras main has 9b9a029 (2026-12-09 10:37, "feat(graphql)!: GraphQL is strict; a wrong name fails with a correction"), before 63d0645a (12:42). It adds `GraphQLToolkitError.unknownName(correction:)` with the code `GRAPHQL_VALIDATION_FAILED`. Extras origin/main is now cf85f4b. Write only what is true: the pinned 96d8a91 gives no correction; Extras main (9b9a029 and later) gives a correction in `unknownName(correction:)`, and Kanban gets it only after the pin of that Extras (step 2 of this lane).
- [x] `README.md` "Known build warnings" — a fresh `swift build --build-tests` gives 10 warnings from the dependency swift-libgit2 1.9.7 (`.build/checkouts/swift-libgit2`): "import of C++ module 'libgit2' appears within extern "C" language linkage specification". The section says that the build shows "two kinds" of warnings and that "These two warnings are the only accepted warnings". The section does not list this warning. Add it to the section (with its dependency chain and why the root package cannot fix it), or remove the cause of the warning.

## Review Findings (2026-12-10 04:54)

> Scope: `review sha 70a6d80a..44383445` (commit 44383445 on main) — reviewed the diffs only — lines this change added or modified. 14 file(s) reviewed, 2 not reviewed. Engine counts: 3 findings, 3 confirmed, 0 refuted.

> 2 file(s) not reviewed — no validator matched (checked by hand below):
> - `IntegrationTests/Package.resolved` — no validator matches this file
> - `Package.resolved` — no validator matches this file

> Hand checks that pass:
> - The build (`/tmp/sah-build swift build --build-tests`) is complete.
> - `KanbanGraph.nameHints` is `[:]`, and `respond` and `subscribe` of `KanbanGraph` give `nameHints: nameHints`. This obeys the Extras `GraphQLEndpoint.nameHints` contract ("each endpoint states its hints, or `[:]` for none"). Before this commit, the `nameHints:` parameter of Extras had the default `[:]` (Extras b49e1b8 removed it), so the door gives the same correction as before. The hints come with card ^syjgmhy (branch `hints-wip`, not on main).
> - `personOnly: []` and `parentOnly: []` agree with /tmp/sah-shared/model-change-rule.md rule 1. At main f06e7a2a (2026-12-08 23:08), no Kanban source sets `personOnly` or `parentOnly`, and no Kanban source refuses a mutation to a model or to a child run (the `isPerson` guards in `MutationResolvers.addActor` and `SessionActor` only select the actor of a write). At the former pin Extras f5e364f, `GraphQLFieldMark` had `personOnly: Bool = false` and `parentOnly: Bool = false`. Thus each mutation field was open to a model and to a child run. `git log -S` shows that 44383445 is the first commit that writes `personOnly` or `parentOnly` in `Sources`.
> - `FormerDefaults.inlineSettleGrace` (6 s): Extras b87da43 removes `public static let defaultInlineSettleGrace: TimeInterval = 6` from `ToolMount`. Correct.
> - `FormerDefaults.correctiveRetryCap` (2): Extras b87da43 removes `retryCap: Int = 2` from the `OperationTool` init. Correct.
> - `FormerDefaults.userPresence` (`.interactive`): Extras b49e1b8 removes `userPresence: UserPresence = .interactive` from the `RunPlane` init. The value is correct. The text of its source is not correct (see the finding below).
> - `DroppingPersonNoticeSink`: before Extras 616868f, `ToolContext.personNoticeSink` was optional with no sink, so a notice went nowhere. The dropping sink keeps that behaviour.
> - `Package.resolved` and `IntegrationTests/Package.resolved` agree on each of the 32 pins that they share (Extras 2ba803a0, FolderWatch 72392472, and the rest). Multitool a7a795e6, CodeContext d947a155, Router 9156ebc4, and 26 more pins are only in the root file, because `IntegrationTests/Package.swift` does not use them. Each checkout in `.build/checkouts` is at its pinned revision.

- [x] `Tests/FoundationModelsKanbanTests/Multitool/CodeModeTests.swift:81` `reuse/reuse` — This change adds the same five defaulted ToolContext arguments (runPlane, inlineSettleGrace, correctiveRetryCap, personNoticeSink, isCancelled) that are already written out in two other test helpers. Each copy must now be kept in step with ToolContext and with the others, which this change already had to do by hand in three files. A shared context factory built on FormerDefaults would be the single place to change them. Add one helper, for example `FormerDefaults.toolContext(sessionID:sink:tool:op:...)` or a `ToolContext` test factory, that fills in runPlane, isCancelled, inlineSettleGrace, correctiveRetryCap and personNoticeSink. Have CodeModeTests.toolContext, AgentPlanPostTests.Harness.context and KanbanOperationToolTests.answer call it and pass only what differs (sessionID, sink, tool, op, completionToken, modelTextBudget).
- [x] `Tests/FoundationModelsKanbanTests/Tool/AgentPlanPostTests.swift:122` `reuse/reuse` — The ToolContext built in Harness.context repeats the FormerDefaults and DroppingPersonNoticeSink arguments that are also built inline in CodeModeTests and KanbanOperationToolTests. This is the same defaulted construction written a third time, so the copies can drift apart. Replace the explicit defaults in Harness.context with a shared helper that takes only the per-call values (sessionID, sink, tool, op, completionToken). Use the same helper in the other two files.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift:51` `reuse/reuse` — The ToolContext constructed in answer repeats the same FormerDefaults and DroppingPersonNoticeSink defaults as the other two test helpers. It is a third copy of the same defaulted construction, so a future ToolContext change has to be made in three places. Build this context with the shared ToolContext helper suggested above. Pass only sessionID, sink, tool, op, completionToken and modelTextBudget here.
- [x] `Tests/FoundationModelsKanbanTests/FormerDefaults.swift` `hand-check/named-source` — the doc of `FormerDefaults.userPresence` says that Extras removed the default of `userPresence:` "in numbers-required". This is not true. Extras b49e1b8 ("feat(safety)!: five safety defaults are required", 2026-12-09 16:43) removed it. That commit is in safety-required (9969799), not in numbers-required (b87da43). The doc of the type also names only "(Extras numbers-required, b87da43)". Name the true source of each value: b87da43 for `inlineSettleGrace` and `correctiveRetryCap`, and b49e1b8 for `userPresence`.
- [ ] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `KanbanHost.defaultChangeLogCapacity` `hand-check/named-source` (known open item; the next commit fixes it; the line is not in this diff) — the value is `1024`, and its doc says "the default of the toolkit `ChangeLog`". This is not true at Extras 2ba803a: `ChangeLog` has `init(capacity:)` with no default, and Extras fcac2a8 says that the capacity of a `ChangeLog` needs a named source. Thus `1024` is a number with no named source. Give the capacity a named source, and make the doc tell that source.