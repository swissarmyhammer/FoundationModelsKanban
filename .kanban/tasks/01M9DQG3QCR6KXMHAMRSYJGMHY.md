---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9e2121sa8f9dynsg4zxwnj8
  text: 'Read for lane/pins. Key forms from Extras cf85f4b (GraphQLNameCorrection): "<Type>.<wrong>" for a field or input field, "<Type>.<field>.<wrong>" for an argument; GraphQLCatalogGroup(nameHints:) with Query/Mutation as the group''s own roots (composedNameHints maps them to the group''s root types); API.respond/subscribe take nameHints: too. Note for the work: in the group the task mutations have their verb as the name (for example `complete`, not `completeTask`), so a hint value under Mutation in the group must be the group''s field name, and the endpoint''s direct respond needs its own map with the endpoint names. Blocked: the pin of cf85f4b does not build (CodeContext 1d00151 / Multitool 0d7d35bd use the removed GraphQLNameRules; see ^q8k031q).'
  timestamp: 2026-12-09T18:46:05.625833+00:00
- actor: claude-code
  id: 01m9e7rw1mtwa0en80qgj1cd4y
  text: |-
    ### implement — changed (lane/strictpins step 2)
    - KanbanGraph.nameHints in KanbanGraphGroup.swift, given to GraphQLCatalogGroup(nameHints:): Task.description→body, Task.labels/Task.label→tags, Task.status/Task.state→column, AssignTaskInput.assignee→actor (the real input type), and on the group's roots Mutation.done→complete, Mutation.createBoard/newBoard→initBoard, Mutation.removeTask/deleteTask→trash (the GROUP's field names).
    - Test: Tool/KanbanNameHintTests (each of the 11 hints through the `graphql` tool: one error, extensions.correction with exactly one "Did you mean" that names the real name). RED seen first (local filtered run: 11 cases, 15 issues, no hint); GREEN after (local filtered run: passed).
    - Direct endpoint call: KanbanGraph.execute → respond passes no nameHints, so it gives no hint (the endpoint's root names differ from the group's); no second map added, as asked. Docs: README, SKILL.md, divergence §49 ("Far in spelling: the name hints of the group").
    - evidence: /tmp/sah-build-remote swift test → "✔ Test run with 2072 tests in 184 suites passed after 90.433 seconds."
  timestamp: 2026-12-09T20:26:28.788792+00:00
- actor: claude-code
  id: 01m9e9w00ddb5tcxdtydha8bzn
  text: |-
    ### review — findings
    - scope: review sha 319d2f49..a839817d (commits 70a6d80a and a839817d, lane/strictpins; cards ^q8k031q, ^44q6605, ^syjgmhy).
    - evidence: the build is complete. The engine gave 0 findings (1 refuted). Five code-hygiene rules found no file at KanbanNameHintTests.swift; their scripts ran on the worktree file by hand and gave no finding. The filtered test run gave 91 tests in 6 suites passed. The hand checks gave 6 findings: KanbanHostTests.swift (the wait after close is a sleep with no limit), NameWithNoMatchTests.swift (the count of "Did you mean" is <= 1, not exact), divergence.md §20 (a JSON array in one string is still a list), divergence.md §36/§38/§48 (GraphQLNameRules still told as code that works), plan.md §4.4/§5.4/§8/§11 (the name rewrite), divergence.md §49 Tests (no KanbanNameHintTests).
    - pass: no removed API left in Sources or Tests; each hint key and value matches the SDL and has a test; the pins agree in both Package.resolved files.
    - next: correct the 6 findings on lane/strictpins, then review again.
  timestamp: 2026-12-09T21:03:08.301667+00:00
depends_on:
- 01M9DQCPS3F9SP544CJ44Q6605
position_column: review
position_ordinal: '8280'
title: Declare the name hints of the kanban group (after Extras ^gqbkfyb lands)
---
Extras card gqbkfyb adds `GraphQLCatalogGroup(..., nameHints: [String: String])`, default `[:]`. The key is "<TypeName>.<wrongName>" and the value is the real name. `Query` and `Mutation` mean the group's own root fields. A hint only adds the real name to the correction of a validation error. It never rewrites a document.

Pairs: Task.description→body, Task.labels→tags, Task.label→tags, Task.status→column, Task.state→column, AssignTaskInput.assignee→actor (check the real input type name), Mutation.done→completeTask, Mutation.createBoard→initBoard, Mutation.newBoard→initBoard, Mutation.removeTask→trashTask, Mutation.deleteTask→trashTask.

Wait for the Extras commit id and the final key form. Then pin it, declare the hints in KanbanGraphGroup, add tests that each hint shows in the correction, and update the docs. This depends on 44q6605.

## Review Findings (2026-12-09 14:44)

> Scope: `review sha 319d2f49..a839817d` (commits 70a6d80a and a839817d on lane/strictpins; cards ^q8k031q, ^44q6605, ^syjgmhy) — reviewed the diffs only — lines this change added or modified. 22 file(s) reviewed, 10 not reviewed. Engine counts: 0 findings, 0 confirmed, 1 refuted.

> 4 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 4 file(s)

> 6 file(s) not reviewed — no validator matched (checked by hand below):
> - `Documentation/kanban/SKILL.md`, `IntegrationTests/Package.resolved`, `Package.resolved`, `README.md`, `Tests/Fixtures/kanban.graphql`, `divergence.md`

> The rules `code-hygiene/disallowed-constructs-swift`, `code-hygiene/function-length-swift`, `code-hygiene/idioms-swift`, `code-hygiene/magic-numbers-swift`, and `code-hygiene/missing-docs-swift` found no file at `Tests/FoundationModelsKanbanTests/Tool/KanbanNameHintTests.swift` (the engine reads the main checkout). By hand: each rule script ran on the worktree file and gave no finding (exit 0). Each script reported a defect on a known bad file, so the scripts work.

> Hand checks that pass: the build (`swift build --build-tests`) is complete. No `GraphQLNameRules`, `nameRules`, `strictNameRules`, or `NounAliasTable.rootFields` is left in `Sources` or `Tests` (`rootFields` in `KanbanGroupTests` is a local name of `rootFieldNames(of:)`, not the removed API). Each key of `KanbanGraph.nameHints` names a real type and wrong name, and each value is a real name: `Task` has `body`, `tags`, and `column`; `AssignTaskInput` has `actor`; the group has `complete`, `initBoard`, and `trash`. `KanbanNameHintTests` tests each of the 11 hints. The pins of the shared packages are the same in `Package.resolved` and `IntegrationTests/Package.resolved` (Extras f5e364f, FolderWatch 056040f, registry e71698c, and the rest). Multitool b7a0ba4a, CodeContext 9ab0a4c, and Router cb502f9 are only in the root file, because `IntegrationTests/Package.swift` does not use them. A filtered run (`KanbanNameHintTests|NameRewriteTests|NameWithNoMatchTests|KanbanHostTests|ListInStringTests|EmptyTrashTests`) gave "Test run with 91 tests in 6 suites passed".

- [ ] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift` `hand-check/wait` — after `await host.close()`, the test waits for `events.runningCount == 0` with `EventLogTests.waitUntil`. That helper loops on `Task.sleep(for: retryPause)`, and its doc says "The wait has no deadline". Thus the test waits by a sleep, not by a gate, and it has no named limit. Wait for the end of the FolderWatch teardown with a gate (a signal when the stream ends), or give the wait a named limit and fail the test when the limit is reached.
- [ ] `Tests/FoundationModelsKanbanTests/GraphQL/NameWithNoMatchTests.swift` `hand-check/correction-count` — `validationCorrection(of:naming:)` checks `questionCount(in: correction) <= 1`. This accepts zero "Did you mean" sentences for a near name. The case `id` in place of `ids` in `trashTasks` and `restoreTasks` (in `oldMutations`) is a near name, but the test does not check that its correction asks one "Did you mean \"ids\"". The no-match tests (`zzz`) do not check the count at all. Give each case its exact count: one "Did you mean" with the real name for a near name, and zero for a name with no near name.
- [ ] `divergence.md` §20 "`id` is `[ID!]!`, and it is forgiving" — the text still says "A JSON array in one string is a list (Q13)" and lists input aliases of `id` (`ids`, `tasks`, `taskIds`, `refs`, `uris`, `keys`). This is not true now: a JSON array in one string is one item, and no alias is read. §49 does not name §20 in its list of the sections that it corrects. Correct §20, or add §20 to that list in §49. Also mark Q13 ("DECIDED: Yes, as Rust does") as reversed by §49.
- [ ] `divergence.md` §36, §38, and §48 — the text still names the removed `GraphQLNameRules` as code that works: §36 "`GraphQLNameRules.kanban` reads it"; §38 "`GraphQLNameRules.kanban` reads the aliases …"; §48 "`GraphQLNameRules.kanban` gives no removed parameters", "Still reached by the rules of Extras. Three former names still reach a field", "`removeTask` or `deleteTask`, which still work only by the table of Extras", and the tests `oldNameOfExtrasGivesRewrite` and `NameMatcherTests`, which are gone. These sentences are not true at Extras f5e364f. Correct them, or make the list of §49 name each statement that §49 corrects (the steps of the name matcher of Extras, not only "an alias, a verb synonym, a query verb, or a root field").
- [ ] `plan.md` — the text still names the removed name rewrite: §8 "the name rewrite with the kanban `GraphQLNameRules`"; §4.4 the code `AMBIGUOUS_NAME` and "after the name rewrite in §4.5"; §5.4 "Run the name rewrite (§4.5)"; §8 "the toolkit name rewrite"; §11 "Forgiving names (§4.5) … Each rewrite is in `extensions.rewrites`". §49 corrects only plan.md §4.5 and §12 (items 14, 16, 19, and 21). Correct these sections, or add them to the list of §49.
- [ ] `divergence.md` §49 "Tests." — the list does not name `KanbanNameHintTests` (each of the 11 hints through the `graphql` tool gives one "Did you mean" with the real name). The bullet "Far in spelling: the name hints of the group" names no test either. Add the test to the list.