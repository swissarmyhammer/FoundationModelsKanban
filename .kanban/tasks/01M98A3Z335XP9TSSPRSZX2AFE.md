---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98mytfxepd93yzee34ayr59
  text: |-
    Extra work for this card. Coordinator, 2026-12-07; do it after the review of c208f01, together with the move to Extras 024af16, when Extras pushes it.

    - Extras 024af16: `GraphQLNameRules.standardVerbSynonyms` maps `delete`, `rm` and `del` to `remove`; before, the map went the other way. The `NameMatcher` tries the alias table before each guess. In the contract, `remove` is the standard verb.
    - Rename the mutations:
      - `deleteColumn` → `removeColumn`
      - `deleteActor` → `removeActor`
      - `deleteChecklistItem` → `removeChecklistItem`
      - `deleteComment` → `removeComment`
      - `deleteTag` → `removeTag`

      Each old `delete*` name stays as a table alias of its field. The tool operations change the same way: `remove column` and so on, with `delete` as an alias. Then a written `rmTag` or `delComment` reaches its field again.
    - `KanbanNameRules.swift:24`, `"archive": "delete"`: `archiveTask` no longer reaches `removeTask`. The coordinator expects no alias, because an archive is a different fact from a remove. Check whether a caller depends on it: KanbanViewKit has `archiveTasks`, but that is a Swift verb that sends the delete document. Report the result.
    - `deleteTask` now reaches `removeTask` by its alias, and no longer `deleteTasks`, so our work-around can go.
    - Send KanbanViewKit the exact old and new names: input types such as `DeleteColumnInput` → `RemoveColumnInput`, from a search of its origin/main.
  timestamp: 2026-12-07T16:21:28.701136+00:00
- actor: claude-code
  id: 01m98qyg2fr844b4t9zjygv090
  text: |-
    DECISION of the coordinator (2026-12-07) for this card: option A, with one change.

    - A NEW public type `KanbanOperationTool` in FoundationModelsKanban is THE tool named `kanban` that a host mounts.
      - Catalog operations: `list tasks`, `show task`, `search tasks` (alias `find`), `add task`, `edit task`, `remove task`, `tag task`, `untag task`.
      - `run kanban` runs a GraphQL document (`query`, `variables`, `operationName`).
    - ACPAgent deletes its own `KanbanOperationTool` and mounts ours, in one step with our push. `sessionToolFactory(host:)` stays in ACPAgent.
    - `KanbanTool` stays as the library type for a GraphQL document (a `GraphQLEndpointTool`). It is no longer what the docs and the code-mode tests show as `tools.kanban`.
      - README, SKILL.md and the code-mode tests show `tools.kanban({ op: "list tasks", … })` and `tools.kanban({ op: "run kanban", query })`.
      - Keep one small test that `KanbanTool` still works as a plain GraphQL tool.
      - Rule of the user: no old forms, and the skills must tell what really happens. Send the coordinator the lines of the skills repository texts that change; the coordinator edits that repository.
    - `edit task` with `column` moves the task to the end of that column.
    - `edit task` takes `addTags` and `removeTags`, and NO `tags`. A tag in both lists is refused. `tag task` and `untag task` make the same change, with the tags given by name.
    - Pin: Extras 9d67fef. Each operation that is not read-only declares its facts; `remove task` is `.delete`.
    - Tests: `GraphQLCatalogConformance` and `OperationMarkCheck` for each catalog operation, and the field marks for the mutations.
    - With the push, send ACPAgent and KanbanViewKit the exact lines.
    - Also in this card (see the comment above): the remove* rename of Extras 024af16, which 9d67fef includes.
  timestamp: 2026-12-07T17:13:43.759937+00:00
- actor: claude-code
  id: 01m98zm800a7qpf9k2rzdps6sk
  text: 'An error in a commit message: 57a68aa says "Full run passed", but its full run had one failure, the known stamp test of ^82cjrrr (83 s, under load). The other 2064 tests passed. The commit is not rewritten. Before each commit, I now read the result line of the run.'
  timestamp: 2026-12-07T19:27:56.416010+00:00
- actor: claude-code
  id: 01m990898ehbhx2acnr16prr92
  text: |-
    ## Review Findings (2026-12-07 13:22)

    > Scope: `review sha 3bdd216~1..d167edf` — reviewed the diffs only — lines this change added or modified. 53 file(s) reviewed, 14 not reviewed.

    > 10 file(s) not reviewed — excluded by an ignore rule:
    > - `.kanban/ (from .reviewignore)` — 10 file(s)

    > 4 file(s) not reviewed — no validator matched:
    > - `Documentation/kanban/SKILL.md` — no validator matches this file
    > - `Package.resolved` — no validator matches this file
    > - `README.md` — no validator matches this file
    > - `Tests/Fixtures/kanban.graphql` — no validator matches this file

    > ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
    > disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/GraphQL/DeleteChecklistItemMutation.swift, so its constructs are unread

    > ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
    > function-length-swift found no file at Sources/FoundationModelsKanban/GraphQL/DeleteChecklistItemMutation.swift, so its bodies are unread

    > ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
    > idioms-swift found no file at Sources/FoundationModelsKanban/GraphQL/DeleteChecklistItemMutation.swift, so its declarations are unread

    > ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
    > magic-numbers-swift found no file at Sources/FoundationModelsKanban/GraphQL/DeleteChecklistItemMutation.swift, so its literals are unread

    > ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
    > missing-docs-swift found no file at Sources/FoundationModelsKanban/GraphQL/DeleteChecklistItemMutation.swift, so its declarations are unread

    - [ ] `Sources/FoundationModelsKanban/GraphQL/TaskMutations.swift:137` `reuse/reuse` — The new `TagChange.slug(of:)` derives a tag slug by hand: it splits on `/`, takes the last segment, and calls `Slug.normalizedText`. The codebase already has the tag rule, and it is not this. `TagName(normalizing:)` gives the `.slug` of a tag name, and `resolver.tag(named:includingTombstones:)` resolves every accepted form, which includes the stored `tag/<slug>` form and the tag URI. The hand-written version also treats the `/` in a plain tag name such as `area/backend` as a path separator. The `tagName(of:)` doc says that a plain name with a `/` is a tag name, not a path. So the conflict check can miss a real conflict or report a false one, and it now has a second definition of the tag rule. Drop `slug(of:)`. Make the conflict check compare the resolved tags instead of the raw text. Resolve each `addTags` and `removeTags` name with the same `resolver.tag(named:includingTombstones:)` that `tagRefs` and `untag` use, then compare the resulting refs or tag names. The check then follows the one tag rule, with no separate parser.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:20` `swift/preconditions` — `let object = try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any] ?? [:]` treats a response that is not a JSON object as an empty response. Whatever the endpoint returned is lost, and the caller then sees a silent `NOT_FOUND`-style empty result. Assert and log when the cast fails, or throw a KanbanToolError with a clear code, instead of substituting an empty dictionary.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:91` `code-hygiene/magic-numbers-swift` — Magic numbers should be replaced by named constants.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:115` `swift/preconditions` — `let itemID = id(first) ?? ""` silently replaces a missing task id with an empty string. A task item without an id is unexpected, and the fallback hides that. The cut-item sentence then reads "Call show task with the id  for the whole task." and nothing is logged or asserted, so the defect is invisible to the author and in production. Make the missing id visible: `guard let itemID = id(first) else { assertionFailure("cut item has no id"); logger.error("a page item has no id; the cut sentence names no id"); return KanbanToolAnswer(page) }`, or keep the `""` default and add the assertion and log. Confidence is moderate: the endpoint selection always includes `id`, so this is defensive rather than a reachable bug.
    - [ ] `Tests/FoundationModelsKanbanTests/GraphQL/ErrorCoverageTests.swift:242` `reuse/reuse` — The invalidFilter test re-implements the error checks of `expectFailure` inline: the errors count of 1, the message, the path, and `extensions.code`. The helper already exists in this file and does the same checks. The root `tasks` field is non-null, so `data` is absent instead of NSNull, which is the only real difference. That is a near-match that should be extended, not copied, so the checks diverge over time. Parameterize `expectFailure` for the case where the field is absent from `data`, for example a variant that takes the expected message and path, or a flag for a non-null root field. Then call it from invalidFilter instead of repeating the assertions.
    - [ ] `Tests/FoundationModelsKanbanTests/Multitool/CodeModeTests.swift:80` `reuse/reuse` — The new `run(_:mounting:)` rebuilds the `MultiTool.Builder(mode: .open)` → `buildRegistry()` → `MultiTool(registry:).call(arguments: RunCodeArguments(code:))` chain that the existing `run(_:with:)` already performs. Only the builder step differs (`withOperationTool(noun:tool:)` instead of `addTool`). The near-match was not generalized, so two copies of the run pipeline now exist in this file. Factor the shared chain into one private helper that takes a closure applying the builder step (or a registry-building closure), and have both `run(_:with:)` and `run(_:mounting:)` call it. Each keeps only its own mounting call.
    - [ ] `Tests/FoundationModelsKanbanTests/Multitool/CodeModeTests.swift:129` `reuse/reuse` — `documentToolRunsScript` copies the whole assertion block of `scriptAddsReadsAndMoves` (the unwrapping, the `next`/`added`/`moved` checks, and the patch check). Only the mounted tool and the script differ. A near-match that is not extended means two copies of the same checks, which will diverge as the script changes. Move the shared checks into one helper that takes the script output and the expected task title, and call it from both tests. Each test keeps its own tool and script, which are the per-case data.
    - [ ] `Tests/FoundationModelsKanbanTests/Mutations/AddUpdateTaskTests.swift:362` `reuse/reuse` — addTagsInput is a parallel copy of removeTagsInput (line 370) and of the existing TaskOperationTests.tagsInput (TaskOperationTests.swift:265), which builds `tags: \(AddUpdateTaskTests.list(of:))`. All three build one `<field>: list` text and differ only in the field name. Three helpers that each reproduce the same shape means the list-of-tags input is written three ways in one suite. Replace the two helpers with one `static func tagsInput(_ field: String, _ tags: String...) -> String` returning `"\(field): \(list(of: tags))"`, and call it as tagsInput("addTags", ...) and tagsInput("removeTags", ...). Or make the existing TaskOperationTests.tagsInput take the field name.
    - [ ] `Tests/FoundationModelsKanbanTests/Mutations/AddUpdateTaskTests.swift:370` `reuse/reuse` — removeTagsInput repeats addTagsInput (line 362), which differs only in the field name. The pair is the parameterized shape written as two functions. Delete removeTagsInput and use one `tagsInput(_ field: String, _ tags: String...)` helper with the field name as a parameter, as in the suggestion for line 362.
    - [ ] `Tests/FoundationModelsKanbanTests/Mutations/AddUpdateTaskTests.swift:1010` `reuse/reuse` — updateTaskTagChangeKeepsOtherTags finds the last transaction of the task inline (`taskEvents.last` then `.txn`). That is the first step of lastTransactionPatches (line 405), which the same suite already has for this purpose. The test duplicates that lookup instead of calling the helper or a shared piece of it. Factor the `last txn` lookup into a helper, such as `lastTransaction(of:in:)`, that lastTransactionPatches and this test both call. Or compare tag events against the patches that lastTransactionPatches returns, so the test does not read the transaction itself.
    - [ ] `Tests/FoundationModelsKanbanTests/Mutations/TagMutationTests.swift:151` `reuse/reuse` — The new `updateTag(renaming:to:selecting:)` duplicates the capability of the existing `updateTag(naming:selecting:)` at line 166, which builds the same `updateTag` field with the same selection and the same `name:` input, differing only in the source tag (fixed to `bug` there). The existing function was not extended or made to delegate, so there are now two parallel builders for one mutation field that can drift apart. Make `updateTag(naming:)` a one-line delegate, `updateTag(renaming: bug, to: name, selecting: selection)`, or remove it and update its callers (for example line 543-ish call sites and `bugToDefectRenames` users) to call `updateTag(renaming:to:)`. That leaves one canonical builder for the `updateTag` field.
    - [ ] `Tests/FoundationModelsKanbanTests/Observe/ChangeBuilderTests.swift:370` `duplication/duplication` — `deleteDoneField` is a copy of `deleteAliceField` and `deleteBugField`, added in this change. All three bodies are one `CommentTests.nodeField("remove<X>", naming: <slug>)` call, and their doc comments repeat the same paragraph. The three differ only in the mutation name and the fixture slug. If the `nodeField` shape changes, all three copies must change in step. Replace the three functions with one parameterized helper, for example `static func removeField(_ mutation: String, naming slug: String) -> String`. Call it from the `running:` closures of the `removeColumn`, `removeActor` and `removeTag` cases, using `{ _ in removeField("removeColumn", naming: TaskOperationTests.doneSlug) }` and the matching forms. Delete the three copies.
    - [ ] `Tests/FoundationModelsKanbanTests/Observe/ChangeBuilderTests.swift:380` `duplication/duplication` — `deleteAliceField` repeats the `deleteDoneField` and `deleteBugField` pattern (one `nodeField` call per remove mutation, with the same doc-comment boilerplate). Only the mutation name and the slug differ, so the three functions are one function with two arguments. Fold `deleteAliceField` into one parameterized remove-field helper that takes the mutation name and the slug, and delete this copy.
    - [ ] `Tests/FoundationModelsKanbanTests/Observe/ChangeBuilderTests.swift:390` `duplication/duplication` — `deleteBugField` repeats the `deleteDoneField` and `deleteAliceField` pattern. It is a third copy of the same one-call remove-field helper that this change added. Fold `deleteBugField` into the same parameterized remove-field helper as the other two, and delete this copy.
    - [ ] `Tests/FoundationModelsKanbanTests/Observe/ChangeFilterTests.swift:144` `duplication/duplication` — The `removeColumn` step repeats the body of `deleteDoneField` in ChangeBuilderTests.swift, which this change also added. The step builds the same `CommentTests.nodeField(...)` call, differing only in the slug value, so this is one more copy of the remove-field pattern. Use the single parameterized remove-field helper proposed for ChangeBuilderTests.swift (taking the mutation name and the slug) in this step, so the call shape lives in one place.
    - [ ] `Tests/FoundationModelsKanbanTests/Observe/ChangeFilterTests.swift:145` `duplication/duplication` — The `removeTag` step with `TagMutationTests.bug` is verbatim the body of `deleteBugField` in ChangeBuilderTests.swift, which this change also added. The same tag removal is written out again instead of being shared. Call the shared remove-field helper, or the `deleteBugField` helper if it is kept, from this step instead of spelling out the `nodeField` call again.
    - [ ] `Tests/FoundationModelsKanbanTests/Tags/TagRenameToTombstoneTests.swift:49` `duplication/duplication` — `deleteTarget` builds `CommentTests.nodeField(MutationName.removeTag, naming: ...)`, the same remove-tag call that `deleteBugField` builds in ChangeBuilderTests.swift. Only the tag slug differs (`defect` here, `bug` there), so this is a value-only copy of the same pattern. Build the remove-tag field through the same parameterized remove-field helper that takes the mutation name and the slug, with `TagMutationTests.defect` as the argument.

    ### Hand review of the coordinator's check list (same range, changed lines only)

    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:18` `hand/plan-post` — The catalog operations run `graph.execute(query:variables:operationName:)`. That form sends `postingPlansTo: nil`. Thus `add task`, `edit task`, `remove task`, `tag task` and `untag task` do not post the ACP agent plan (plan.md §7.3). `run kanban` goes through `KanbanTool.call`, which sends `postingPlansTo: ToolContext.current`. Failing case: a host mounts `KanbanOperationTool` and runs `{"op": "add task", "title": "X"}` with a `ToolContext`. The engine writes the task, but the host gets no plan. The same write through `run kanban` posts the plan. Run the document with `viewer: nil, postingPlansTo: ToolContext.current`, as `KanbanTool.call` does. Add a test that a catalog write posts the plan.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:25` `hand/warnings` — `data(of:)` gives only `data`. It drops `extensions.warnings`. `KanbanTool` says that the agent sees each warning of the call (plan.md §4.4), and the tool must give the answer of the endpoint (catalog contract, rule 1). Failing case: two tasks have the title slug `fix-login-bug`. `{"op": "add task", "title": "A", "dependsOn": ["fix-login-bug"]}` uses the first task, and the endpoint gives `SHARED_TITLE_SLUG`. The tool answer has no warning, so the model does not know which task it got. The priority warning and the unreadable-board warning are lost in the same way. Give the warnings in the answer, and add a test for one warning of a write and one of a read.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:116` `hand/page-cursor` — The cut of a page of one item keeps the start of the JSON text (`ModelText.fitted` keeps a prefix). The keys are sorted, so `nextCursor` and `unknownKeys` come after `items`, and the cut removes them. The mark says only "Call show task with the id …". Failing case: `list tasks` with a room where the first task does not fit. The answer is the cut text with no cursor, so the model cannot read the second task or any later task. Keep `nextCursor` out of the part that is cut (for example, put it in the `readingRest` sentence or in the `beside:` text), and test that a cut page still gives a cursor that continues the list.
    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanToolContext.swift:80` `hand/page-measure` — The fit counts the tokens of `KanbanToolJSON.text` (no `\/`). The model reads a different text: `AnyOperation` encodes `KanbanToolAnswer` with `JSONEncoder` and `.sortedKeys` only, so each `/` becomes `\/`. The same applies at line 93 and line 116. At line 119 the cut answer is `.string(fitted.text)`, which is encoded as one JSON string, so each `"` also becomes `\"`, and the model gets a text that holds JSON (the doc of `KanbanToolAnswer` says that the tool does not do this). Failing case: a room of 400 and a one-item page that does not fit. `fitted` keeps about 400 characters by its count, but the answer text has one more character for each `"` and each `/` of that part, so it is larger than the room. Measure the text that the tool returns. In `oneTaskCut`, also check that the answer is not larger than the room.
    - [ ] `Sources/FoundationModelsKanban/GraphQL/TaskRootFields.swift:11` `hand/empty-page` — The comment says that the engine runs the call again, "so this empty page never reaches the caller". This is not true. `view(ofBoard:)` gives `nil` and records no request when the ref resolves to `.unreadable` (`RelatedBoards.board(resolvedAs:)` gives `nil` for `.unreadable`). Thus the engine does not run the call again. The same applies at line 38. Failing case: a related board `lib` with a broken log (the `.brokenLog` case of `UnreadableRelatedBoardTests`). `{ tasks(board: "<lib key>") { items { id } nextCursor } }` gives `{items: [], nextCursor: null}`. Before this change the field was `null`. With the tool, `{"op": "list tasks", "board": "<lib key>"}` gives an empty page, and the warning is dropped (see the `hand/warnings` item). So the model reads "this board has no tasks". Use `loadedView(ofBoard:)`, which is for "a field that must not give null with no error", or throw `.notFound(type: .board, …)` in the same way. Correct the two comments, and add a test with an unreadable related board.
    - [ ] `Sources/FoundationModelsKanban/GraphQL/TagMutations.swift:13` `hand/rename-doc` — The doc says that `renameTag` "did the same work" as `updateTag`. It did not. `RenameTagInput` had `board`, so a short ref (`from: "bug", board: "<lib key>"`) renamed a tag of a related board. `UpdateTagInput` has no `board`. `MutationBoard.holding(input.id)` reaches a different board only by a full tag URI. Failing case: a caller who used `renameTag(input: { from: "bug", to: "defect", board: "<lib key>" })` now writes `updateTag(input: { id: "bug", name: "defect" })`. This renames the tag of the current board, or gives `NOT_FOUND`. It does not rename the tag of `lib`. Write the limit in the doc and in the description of `UpdateTagInput.id`: a tag of a different board takes its full `kanban://<board-key>/tag/<slug>` URI.

    ### review — findings
    - evidence: `review sha 3bdd216~1..d167edf` — engine counts findings 17, confirmed 17, refuted 12, failed 0; hand review 6. Total 23 open: TaskMutations.swift:137; KanbanToolContext.swift:18, :20, :25, :80, :91, :115, :116; TaskRootFields.swift:11; TagMutations.swift:13; ErrorCoverageTests.swift:242; CodeModeTests.swift:80, :129; AddUpdateTaskTests.swift:362, :370, :1010; TagMutationTests.swift:151; ChangeBuilderTests.swift:370, :380, :390; ChangeFilterTests.swift:144, :145; TagRenameToTombstoneTests.swift:49.
    - next: correct each item; then run `/review ^szx2afe` on the fix commit. The card stays in `doing` (instruction of the coordinator).
  timestamp: 2026-12-07T19:38:53.070042+00:00
- actor: claude-code
  id: 01m991cyjgexbpxhvy7bakcccx
  text: |-
    ### Review fixes for 3bdd216..d167edf: the result for each finding
    Found by hand:
    - [x] `KanbanToolContext.swift:18`, catalog writes posted no plan: FIXED. `response(of:)` runs with `viewer: nil, postingPlansTo: ToolContext.current`, as `KanbanTool` does. Test: `writePostsPlan`.
    - [x] `:25`, the warnings were dropped: FIXED. An object answer gets the `extensions.warnings` in `warnings`. Test: `warningsReachAnswer` (`PRIORITY_IS_POSITION`).
    - [x] `:116`, a cut page lost `nextCursor`: FIXED. The answer of a cut item keeps `nextCursor` and `unknownKeys`, has no `items`, and has the cut item text in `cut`. Test: `oneTaskCut` follows the cursor to the next task.
    - [x] `:80/93/116/119`, the fit measured another text: FIXED. `KanbanToolJSON.text` is now the encoder of the operation tool (`JSONEncoder`, `.sortedKeys`). The cut counts the item as a JSON string beside the fixed rest. Test: `oneTaskCut` checks that the answer fits the room.
    - [x] `TaskRootFields.swift:11/:38`, an empty page for a board with no view: FIXED. The fields give `NOT_FOUND`, the rule of `loadedView(ofBoard:)`. Test in `UnreadableRelatedBoardTests`.
    - [x] `TagMutations.swift:13`, `renameTag` had `board`: FIXED. `UpdateTagInput` has `board` (`MutationBoard.holding(id, orNamed: board)`). Test: the `updateTag` case of the board-field table of `CrossRepoWriteTests`.
    Found by the engine:
    - [x] `TaskMutations.swift:137`, a hand-made tag rule: FIXED. `TagChange` uses `RefResolver.tag(named:includingTombstones:)` and the rename redirect (`Graph.tagRef(redirectedFrom:)`). Tests: `area/backend` vs `backend` is no conflict; a renamed tag, by its URI or its old name, is a conflict.
    - [x] `KanbanToolContext.swift:20`, a response that is not JSON: FIXED. It now throws `KanbanToolError`.
    - [x] `:91`, magic numbers: FIXED (`smallestPage`, `secondPage`).
    - [x] `:115`, a missing id became `""`: FIXED. The text then says "the id of the task".
    - [x] The 13 duplicated test helpers: FIXED, each one by one helper (`expectFailure(isNullable:)`, `script(calling:)`, `tagListInput`, `removeTag(_:selecting:)`, `fixedField`, `Step.fixedMutation`, …).
    Outside the diff:
    - [x] `divergence.md` 1336 and 1367: they now name `updateTag`. The line at 1351 is history, so it stays.
    - [x] `SKILL.md` Tags: `addTask` takes the first `tags`; `updateTask` takes `addTags`/`removeTags`.
    Not changed:
    - [ ] The page fit reads the page up to 2 + log2(n) times. It is correct, and it reads more often only when a page has no room. A read that measures each item needs the cursor of each item, which only the endpoint has.
    - [ ] `eachCallIsAFunctionOfTheTool` makes the function names by its own rule. The run of the examples with the real mount (`withOperationTool`) is the real check, and it passes.
    Evidence: full run, 2070 tests in 179 suites passed.
  timestamp: 2026-12-07T19:58:54.544010+00:00
position_column: doing
position_ordinal: '80'
title: 'Tool: one OperationTool with list, show, search, add, edit, remove task and run kanban'
---
Card 5 of the accepted design of the task operations (coordinator, 2026-12-07). Audit facts: ^g9wkhsx. It waits for the third audit of the coordinator, which decides what stays in `run kanban` (for example `assignTask`, `tagTask`, `completeTask`, `rejectTask`, `copyTask`, `moveTask` and the bulk forms).

- FoundationModelsKanban gives one `OperationTool` named `kanban` with the Operation types of Extras and `SchemaFusion.fuse`: `list tasks`, `show task`, `search tasks` (alias `find`), `add task`, `edit task`, `remove task`, and `run kanban`, which moves here from FoundationModelsACPAgent with the same op string.
- Each catalog operation makes one GraphQL document and runs it on the same `KanbanGraph`.
- `limit` defaults to 10, and the result has `nextCursor`. The `ModelTextBudget` cut applies.
- Read marks: the list, show and search operations are read-only. The first sentences of the writes are in the design message.
- Tests: `GraphQLCatalogConformance` with the stated exceptions of card 3, and `OperationMarkCheck`.
- `edit task` with `column` moves the task to the end of the column.

#contract