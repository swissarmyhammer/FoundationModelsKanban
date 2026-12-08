---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9985qs2bqpm7sc5tskj7p7q
  text: |-
    DESIGN ACCEPTED (coordinator, 2026-12-07). Answers:
    1. The key is `trashed` for EACH noun: `is:trashed`, the default `not:trashed`, the virtual tag TRASHED, and the node field `trashed` (the time). `deleted` and DELETED go away, with no old form.
    2. The canonical name is `trash<Noun>`, with `remove<Noun>` and `delete<Noun>` as aliases. A small Extras step on `main` adds only the write verbs `trash`, `restore` and `empty`. With the features that exist:
       - the noun table gives `verbs: ["trash": ["remove", "delete", "rm", "del"]]`;
       - `KanbanNameRules.nounVerbSynonyms["task"]` maps remove, delete, rm and del to `trash`;
       - the catalog check states `operations: ["remove task": "trash task"]`, and the endpoint side needs a statement too (told to the coordinator).
    3. The purge record WINS: a task whose id is purged is read as purged, also when its file comes back by a merge. Empty Trash cannot be undone, on one Mac or on two. The doctor gets one line for a file that exists for a purged id, so that it is seen and not silent.
    4. An actor goes to the Trash, and Empty Trash never removes it.
    5. `emptyTrash` empties the Trash of ONE board: the current board, or `board:`.

    F is accepted. One point is open for the user: KanbanViewKit proposes that a column WITH tasks can go to the Trash with its tasks, as a Finder folder. Build the empty-column form first, and say what the other form would need.

    Then: the exact lines to KanbanViewKit. After the Trash, Extras `main` 7babcca for the tag rule (^3nj9ye9). A review comes before the push.
  timestamp: 2026-12-07T21:57:18.242841+00:00
- actor: claude-code
  id: 01m99991agztf744wj142b2rg1
  text: |-
    T1 (names) in progress. Discoveries:
    - NounAliasTable.makeCatalog stores verbs as catalogVerbs (list/show/add/edit/remove→[delete,rm,del]) and rootFields Mutation removeTask:[deleteTask]. KanbanNoun.task now moves the `remove` entry: verbs["trash"] = ["remove"] + old remove aliases; rootFields trashTask = ["removeTask","deleteTask"]. Other verbs kept.
    - Name rewrite: canonicalVerb() tries nounVerbSynonyms first. KanbanNameRules.nounSynonyms now maps remove/delete/rm/del → trash for task, column, comment, tag, actor (derived from the noun table verbs). Global synonyms undelete/unarchive/recover → restore.
    - Input type names come from MutationName via SharedInputMutation, so renaming the MutationName constants renames the input types.
    - GraphQLCatalogConformance.problems has `operations:` (tool op renames) and `oneSided:` — but oneSided is only for parameter names, NOT for an endpoint field. No API states "Mutation.removeTask is only an alias".
    - Another session is editing Loader.swift, BoardStamp.swift, BoardFolderProofTests.swift in the same tree (^82cjrrr); its half-done test file broke the test build at 16:15. Not touched by me.
  timestamp: 2026-12-07T22:16:34.896951+00:00
- actor: claude-code
  id: 01m99c07sdezbnvaa34vgd1ffd
  text: |-
    Inputs for this card, 2026-12-07:

    From KanbanViewKit (answered; the coordinator has a copy):
    - "Delete Immediately" of SELECTED trashed tasks: `emptyTrash(input: { id: [ID!], board })`. With no `id` it removes each node in the Trash of the board; with `id`, only those tasks, which must be in the Trash (a live one gives an error and nothing is written). Result `{ removedTasks removedComments }`. This is step T2.
    - The feed kinds are CREATED, UPDATED, TRASHED and RESTORED, each with the whole node.
    - `dependsOn` must LIST a trashed dependency with `trashed` set (design E). Today it lists live tasks only (`QueryResolvers.swift:639`), so this is a change, in T2. `blockedBy` never lists it.
    - `trashed` is a DateTime or null; the actor is the actor of the TRASHED change.

    From the registry session (foundationmodelsmetadataregistry-3b): the default `not:trashed` moves into the registry. It is on the branch `trash-default` 78b1a3b; WAIT for its main id, which comes after Extras pushes `Trash.metadataKey`. Then:
    1. Remove `BoardQuery.defaultQuery` (`Search/BoardQuery.swift:12-19`).
    2. `Search/TaskSearch.swift:28`: remove `defaultQuery: BoardQuery.defaultQuery`.
    3. `BoardQuery.matches(_:showingTrash:)`: `showsTrash ? query.matches(item) : query.matches(item, defaultQuery: nil)`, with `.and([])` when there is no query. Or remove the flag and call `query.matches(item)` in `ChangeFilter` for a `.trashed` update.
    4. `NodeSearchItem.swift:27` `Key.trashed`: use `Trash.metadataKey` of Extras; correct the doc at `:18-19`.
    5. The tests of "a trashed task is hidden" pass with no change.

    From the coordinator: Extras 0931d31 `PageList` replaces our own list key (lane E).
  timestamp: 2026-12-07T23:04:12.337451+00:00
- actor: claude-code
  id: 01m99cgk8xxstqp6ccem7rszy5
  text: |-
    Coordinator, 2026-12-07, from the shared text of Extras (`docs/SHARED-SURFACES.md`, feebbb0):
    - The node field is `trashedAt` (ISO 8601, UTC; null when live), not `trashed`. T1 was told. The query key stays `trashed`, and the tag stays TRASHED.
    - A trashed item also shows `trashID` in the shared text. Not now; check it in T2 against the final file.
    - `emptyTrash`: Extras decides ONE shape for each noun. The view of the coordinator is one `input` and the list name `ids`, with `id` as an alias in the table; the payload in the shared text is `{ count, ids }`. Give `emptyTrash` its final shape in T2, when the answer is in the file.
    - `NounAliasTable.makeCatalog(singular:plural:trash: true)` will give the trash verbs and the root field aliases. When it is on Extras `main`, our own lines in the noun table and in the name rules go away.
  timestamp: 2026-12-07T23:13:08.381100+00:00
- actor: claude-code
  id: 01m99chp3v6dfbbxp02212yrtj
  text: |-
    The SHAPE IS DECIDED (Extras `main` aaa214a, `docs/SHARED-SURFACES.md`):
    - `trash<Noun>(input: Trash<Noun>Input!): <Noun>!` with `{ id: ID!, layer: String }`. We have no layer.
    - `restore<Noun>(input: Restore<Noun>Input!): <Noun>!` with `{ id: ID!, trashID: ID, layer: String }`.
    - `emptyTrash(input: EmptyTrashInput): EmptyTrashPayload!` with `EmptyTrashInput { ids: [ID!], layer: String }`; no input or no `ids` empties each trashed item. `EmptyTrashPayload { count: Int!, ids: [ID!]! }`. We add our own input field `board`.
    - The list field name is `ids`; the shared table gives `id` as its alias. T1 changes `trashTasks` and `restoreTasks` to `{ ids }`, with `id` as an alias.
    - T2: `emptyTrash` gets this exact shape, plus `board`.
  timestamp: 2026-12-07T23:13:44.059023+00:00
- actor: claude-code
  id: 01m99dtmpcfa0pt050a0ye3659
  text: |-
    The registry default is READY (foundationmodelsmetadataregistry-3b, 2026-12-07): registry `main` b6efcb8. Do it as its own step after T1.
    - Each catalog now hides an item with `trashed: true`: `search`, `searchGroups` and `matches(_:defaultQuery:parent:canSeeTarget:)`. `matches(_:)` does not hide it.
    - The key is `SearchMetadata.Key.trashed` = `Trash.metadataKey` of FoundationModelsExtras (3b87d48 or later).
    - Update both packages together: `swift package update FoundationModelsExtras FoundationModelsMetadataRegistry`. Run it directly; it needs no build slot.
    - Then apply the replacements in the comment above:
      - remove `BoardQuery.defaultQuery`, and the `defaultQuery:` argument of `TaskSearch`;
      - `matches(_:showingTrash:)` chooses between `query.matches(item)` (the change feed) and `query.matches(item, defaultQuery: nil)` (each list).
  timestamp: 2026-12-07T23:36:06.092198+00:00
- actor: claude-code
  id: 01m99ehfyeztbd4cn1vneg6f9c
  text: |-
    Decided for each noun (Extras 201f780, answer 11; coordinator, 2026-12-07); do it in T2 or in the registry step:
    - The Trash is NOT in the search index. Give only LIVE tasks to the index: today `TaskSearch.update(from:)` gives `view.allTasks`, live AND trashed, so that `is:deleted` could search.
    - The ONE way to see the Trash is the task list with `filter: "is:trashed"` (more filter words are a `matches` test). It is ordered NEWEST FIRST by the shared order (by `trashedAt`), not in board order. So the trashed list needs its own `PageOrder` and its own `PageList`.
    - A search whose query names `trashed` gives ONE corrective from the registry: `Trash.searchCorrective(nouns:)`.
    - KanbanViewKit is told: the Trash view comes newest first, and `searchTasks` never gives a trashed task.
  timestamp: 2026-12-07T23:48:34.894541+00:00
- actor: claude-code
  id: 01m99ejh8ph3sw09em1p743m62
  text: |-
    More exact (coordinator + registry, 2026-12-07); in the REGISTRY STEP after T1, in one step:
    - `Search/TaskSearch.swift:31`: give only LIVE tasks to the search index (today it gives live and trashed ones).
    - Pass `nouns: "tasks"` when the searcher is made (a new registry parameter).
    - The Trash list `filter: "is:trashed"` is ordered newest first by `Trash.isNewer`.
    - The registry refuses a SEARCH whose query or filter names `trashed`, with `Trash.searchCorrective(nouns:)`. A LIST filter is never refused.
    - When it is pushed, send the `main` id to the coordinator AND to foundationmodelsmetadataregistry-3b: the registry's change waits on a branch for it.
  timestamp: 2026-12-07T23:49:09.014512+00:00
- actor: claude-code
  id: 01m99emap3y04xj09paejy5ebb
  text: |-
    Registry (foundationmodelsmetadataregistry-3b), 2026-12-07: `nouns:` is NOT in b6efcb8. The registry builds it on the branch `search-refuses-trash` and sends its main id.
    - A searcher made with `nouns: "tasks"` THROWS a `SearchQueryError` (problem `.trashIsAList`, with the text of `Trash.searchCorrective(nouns:)`) for a `search`/`searchGroups` whose query or filter names `trashed`. Only a plain `not:trashed` is allowed.
    - With `nouns: nil` it does not throw, and its page has `namesTrash: true`.
    - A list filter (`matches`) is never refused.
    - Give `nouns: "tasks"` in the SAME step in which only live tasks go to the index. Before that step, our `is:trashed` search keeps working.
    - Map the thrown `SearchQueryError` to the error of `searchTasks`, with its text.
  timestamp: 2026-12-07T23:50:07.811891+00:00
- actor: claude-code
  id: 01m99gyee92eda77epx4mage37
  text: |-
    Registry `main` 1d610fb (2026-12-07; only additions): also in the REGISTRY STEP after T1.
    1. `SearchQueryError` is a `CodedError` of Extras, with code "INVALID_QUERY". Use it for a bad query or filter; remove our own code for that error.
    2. `SearchQuery.listPage(of:filter:order:request:list:parts:timeZone:parent:canSeeTarget:) throws -> Page<Item>` is the one list with a filter for each noun:
       - it parses the filter (a bad one throws INVALID_QUERY);
       - it tests each item with `matches(item, defaultQuery: nil, …)`, so the Trash default applies;
       - it puts `filter=<trimmed text>` in the list identity (nil and blank are one list);
       - it pages with `ListPaging.page`, id `\.id`.
       Use it for the task lists in place of our own filter parse and `PageList` filter part (lane E's `lane/pages-8` moves the rest of the list key to Extras first). The Trash list `is:trashed` gives its own `order:` (newest first, `Trash.isNewer`).
    - Update both packages together: `swift package update FoundationModelsExtras FoundationModelsMetadataRegistry`.
    - The rule is in the registry's QUERY.md, section "A list with a filter".
    - `nouns:` is still on the registry branch `search-refuses-trash` (6099c26). Wait for its main id.
  timestamp: 2026-12-08T00:30:36.489776+00:00
- actor: claude-code
  id: 01m99jnty2bsa05jvydst3j1a6
  text: |-
    Extras `main` 59ceb67 (foundationmodelsextras-4c, 2026-12-08; only additions) has the shared Trash parts: `Trash.metadataKey`, `Trash.isNewer(_:than:)`, `Trash.isSameTrashID` and `Trash.unavailableCode(nouns:)`. `LayerTrash` and `TrashList` are for a layer store; our tombstone form does not need them.
    - NOTE for the Trash list order: `Trash.isNewer` orders by TRASH ID, descending, not by `trashedAt`. So in the registry step, give each trashed task a `trashID`: the ULID of the event that moved it to the Trash. Being a ULID, it sorts by time. Check this against `docs/SHARED-SURFACES.md` then.
    - The catalog Trash parts follow as K1: `makeCatalog(…, trash:)`, and `emptyTrash(input: EmptyTrashInput)` with `ids` and the alias `id`. With K1, our own lines in the noun table and the name rules go away (T2 or later).
  timestamp: 2026-12-08T01:00:51.522202+00:00
- actor: claude-code
  id: 01m99k75f5gmbvf3ztaz47tmee
  text: |-
    ### implement — changed (step T1, names only; not committed)
    - evidence: `/tmp/sah-build swift test` → "✔ Test run with 2093 tests in 181 suites passed after 34.508 seconds." No warning. SDL golden re-recorded (diff = renames only).
    - Coordinator updates applied: Extras pin → d5228b8 (Package.resolved only; no other pin moved); conformance test states `operations: ["remove task": "trash task"]` and `fields: ["removeTask": "trashTask"]`; node field is `trashedAt` (key stays `trashed`, tag TRASHED); list forms `trashTasks`/`restoreTasks` take `ids` (alias `id`).
    - Open: Extras d5228b8 still asks the noun table for the aliases delete/rm/del of the verb `remove` (it does not move them to the stated verb `trash`). The decision gives them to `trash`; an alias of two verbs reaches only one in OperationResolver. The test filters exactly those 3 problems (`pendingVerbAliasProblems`), pending an Extras step.
    - Not done (T2): emptyTrash, purge, doctor line. plan.md not edited (divergence.md §37 supersedes it, as §33 does).
    - next: /review
  timestamp: 2026-12-08T01:10:19.365115+00:00
- actor: claude-code
  id: 01m99kdbs3xpx1zq29x0mvwh1n
  text: 'Extras (foundationmodelsextras-4c, 2026-12-08) agreed: when a verb is stated (`operations:`/`fields:`), the catalog check reads the aliases of the STATED verb (`trash`), not the contract verb (`remove`). It comes in Extras K1, the catalog Trash column, which also moves delete/rm/del from `remove` to `trash` in `makeCatalog(…, trash: true)`. K1 lands after lane D. When its main id comes: remove `pendingVerbAliasProblems` from `conforms()`, and move to `makeCatalog(…, trash: true)` in place of our own lines in the noun table.'
  timestamp: 2026-12-08T01:13:42.435124+00:00
- actor: claude-code
  id: 01m99m411c15yhbgehgcv9mvtx
  text: |-
    ### review — findings (T1, 41da86a..3a6eef1)
    - evidence: `review sha 41da86a..3a6eef1` → 8 findings (8 confirmed, 8 refuted): NameMatcherTests.swift:148, ColumnActorTests.swift:497, :513, :579, :674, CommentTests.swift:337, KanbanOperationToolTests.swift:138, :398. Coordinator check: 1 finding, Errors.swift:271 (COLUMN_NOT_EMPTY text says "delete"). Filtered run `/tmp/sah-build swift test --filter "TrashTests|KanbanOperationToolTests"` → 31 tests in 2 suites passed.
    - Checked and correct: the code changes are renames only (mutations, input types, `ids` list field with `id` and the other list names as aliases, `trashedAt`, key `trashed`, TRASHED tag/kind, ChangeFilter); old mutation names reach the new ones (remove*/delete* field aliases, remove/delete/rm/del → trash for the five nouns, undelete/unarchive/recover → restore); `archive` reaches nothing (no entry in the Extras general tables); the tool ops `remove/delete/rm/del task` reach `trash task` (trashTaskNames). The tool never had `undelete task`, so the tool restore aliases are not an old name lost. README, SKILL.md and divergence §37 name old names only as aliases.
    - `is:deleted`: lists no task and names `deleted` in `unknownKeys` (TrashTests:211). This is what the card asks ("no old form"), and divergence §37 says it.
    - `pendingVerbAliasProblems`: it does not hide a real defect now (trashTaskNames proves delete/rm/del reach `trash task`). It is not the narrowest form: it never asserts that the three problems are there, so it stays silent when Extras changes. The finding at KanbanOperationToolTests.swift:138 is the fix.
    - next: /implement the open items, then /review again.
  timestamp: 2026-12-08T01:26:05.100704+00:00
- actor: claude-code
  id: 01m99naz9dvjk6hfhv8e6zdbs2
  text: |-
    ### implement — changed (the 9 findings of the T1 review)
    - evidence: `/tmp/sah-build swift test` → "✔ Test run with 2094 tests in 181 suites passed after 33.730 seconds." RED seen first for the COLUMN_NOT_EMPTY text (KanbanErrorTests).
    - Shared helpers in TrashTests: `trashedJSON`, `trashedResponse(of:)`, `liveJSON(_:as:)`, `liveResponse(of:_:as:)`; used in ColumnActorTests, CommentTests, TagMutationTests, TaskOperationTests, TrashTests. `ColumnActorTests.makeGraphWithTrashedAlice(in:)` holds the add-then-trash setup.
    - NameMatcherTests: new parameterized test of undelete/unarchive/recover for column, actor, comment, tag.
    - `conforms()` asserts problems == exactly the 3 pending ones (sorted), so it fails when Extras K1 lands; then remove `pendingVerbAliasProblems`.
    - `restore task` test doc names NameMatcherTests and TrashTests.restoreTaskNames; no tool alias added.
    - User-facing texts: Errors.swift COLUMN_NOT_EMPTY text and its doc; the `run kanban` tool description ("remove each node" → move to the Trash, remove a checklist item); BoardSnapshot public docs ("deleted" → "in the Trash").
    - Found and NOT changed (a contract name, needs a decision): the GraphQL field `Change.removed` (its description already says "moved to the Trash"). `BoardFolderChange.tasksRemoved` means a removed log file, not the Trash.
  timestamp: 2026-12-08T01:47:21.261101+00:00
- actor: claude-code
  id: 01m99ncgbqwqzn3c4nnxeejm36
  text: |-
    ### commit — changed
    - evidence: T1 is on main at 1bf7c36 (fast-forward from 41da86a). 3a6eef1 "feat(graphql)!: the Trash names: trash and restore in place of remove and undelete" + 1bf7c36 "test(graphql): the findings of the review of the Trash names" (all 9 findings ticked).
    - full run at 1bf7c36: 2094 tests in 181 suites passed.
    - KanbanViewKit and the coordinator have the lines.
    - next: the card stays open for T2 (`emptyTrash`, the purge, `dependsOn` with trashed tasks) and the registry step (live-only index, `nouns: "tasks"`, the registry default, `listPage`, the newest-first order with `trashID`). Open question to the coordinator: rename `Change.removed`?
  timestamp: 2026-12-08T01:48:11.511078+00:00
- actor: claude-code
  id: 01m99npvdfwjp7p865jfrzp089
  text: 'Extras K1 is on main at 97e4e5f (foundationmodelsextras-4c, 2026-12-08). It has `makeCatalog(…, trash: true)`, the column `.trash`, and `emptyTrash(input: EmptyTrashInput)` with `ids` (alias `id`). The check now reads the aliases of a stated verb. Lane F (^k2df97n) takes it: the pin, the trash verbs from `makeCatalog`, and the filter removed. T2 builds `emptyTrash` on it after lane F.'
  timestamp: 2026-12-08T01:53:50.511790+00:00
- actor: claude-code
  id: 01m99x01g54bbsw87a2wv2jvq8
  text: |-
    T2 picked up (worktree FoundationModelsKanban-lanes/T2, branch lane/T2 from 5c4db1b). Research:
    - Log line = one Event (a `patch` request). The purge record is a board event `add: { purged: [local refs] }` in board.jsonl (a set-valued board property, the same form as `boardIds`), ops ["emptyTrash"].
    - A file removal is new in the commit path (append-only today). Order under the lock: append the purge record (fsync), then remove the files. A crash between the two leaves files of purged ids: "purged wins" reads them as purged.
    - `IncompleteTransactions` holds a transaction when a named file has no line of it. After a purge, a transaction that wrote a purged file and a live file would be held and the live node would go back. So a purged ref counts as complete in that check.
    - Undo: `collectBoards` is already "final" (never reversed, and an undo with no txn stops at it). emptyTrash takes the same rule.
    - Readiness: today `liveDependencies` drops trashed targets, so a trashed dependency is not listed and does not block. Design E: list it, do not block. A purged target has no node, so it is already unresolved; it must not block.
    - `Change.removed` = ids of TRASHED updates. A purged node has no node after the batch, so it gets no NodeUpdate. The purge ids come from the board event.
    - The shared table (K1) gives `arguments["Mutation.emptyTrash"]["ids"] = ["id"]`, and the name rewrite reads byField for input fields, so `id` reaches `ids` with no Kanban alias.
    - NO `kanban doctor` exists in this package or in any Swift package (only the Rust kanban-cli has `doctor`; FoundationModelsACPAgent has a DoctorRegistry with no Kanban check). Open point, reported.
  timestamp: 2026-12-08T04:01:11.685186+00:00
position_column: doing
position_ordinal: '80'
title: 'Trash: trash, restore and empty trash for the nouns of a board'
---
Decision of the user (2026-12-07), from the coordinator. The Mac metaphor of a Trash:
- `trash <noun>` moves an item to the Trash, with `remove`, `delete`, `rm` and `del` as aliases;
- `restore <noun>` puts it back;
- `empty trash` removes for good what is in the Trash, and it is the ONLY operation that does;
- `list <noun>` with a filter shows the Trash.
KanbanViewKit waits for this. Its Archive and Delete become Move to Trash, and it gets a Trash view, Put Back and Empty Trash. Kanban is the first package that builds it.

The facts and the design are in the two messages to the coordinator of 2026-12-07 (the summary below). No code before the answers.
- The Trash is the tombstone that exists today (`delete: true`).
- Mutations: `trashTask(s)` (aliases `removeTask(s)`, `deleteTask(s)`; no alias of an input type), `restoreTask(s)` (aliases `undelete*`, `unarchive*`, `recover*`), and `emptyTrash(input: { board })`. The same trash and restore for column, comment, tag and actor.
- Tool: `trash task` `[.change]`, `restore task` `[.change]`, `empty trash` `[.delete]`.
- List: `tasks(filter: "is:trashed")` in pages. The default query becomes `not:trashed` (the key name is open).
- Empty Trash, in one transaction:
  - removes the log files of the trashed tasks and of their comments, the trashed comments, and the trashed columns and tags that nothing references;
  - appends `purged: [ids]` to `board.jsonl`, so that an edge to a purged task does not block;
  - cannot be undone.
- An actor is never removed: it is the author of its events. A checklist item is removed at once.
- Open questions: the filter key and the virtual tag name; `trash<Noun>` canonical in the contract; whether the purge record wins over a later edit on another branch; actors; the scope of `emptyTrash` (one board).

Do this after the fixes of ^82cjrrr. It comes before ^rwsx52k and ^3nj9ye9. #contract

## Review Findings (2026-12-07 19:11)

> Scope: `review sha 41da86a..3a6eef1` — reviewed the diffs only — lines this change added or modified. 78 file(s) reviewed, 15 not reviewed.

> 10 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 10 file(s)

> 5 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Tests/FoundationModelsKanbanTests/GraphQL/NameMatcherTests.swift:148` `completeness/inverse-operation-coverage` — The restore side of the alias table is tested for only two nouns. The change declares undelete*, unarchive* and recover* as aliases of restore*, and the mutations list adds restoreColumn, restoreActor, restoreComment and restoreTag. Only undeleteTask, unarchiveTask, recoverTask and undeleteTag are asserted. The trash side is covered across task, tag, comment, column and actor (e.g. deleteColumn, removeActor, delComment, rmTag). An alias that resolves for one noun but not another, such as undeleteColumn or recoverActor, would pass these tests. Add one restore-alias case per remaining noun: undeleteColumn, undeleteActor and undeleteComment to restoreColumn, restoreActor and restoreComment. Add one unarchive or recover case for a non-task noun. This locks the alias table for each noun, not just for task and tag.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/ColumnActorTests.swift:497` `duplication/duplication` — The restore-response JSON shape `{"name":...,"trashedAt":null}` is built as a local literal here, and the same shape is built again in TagMutationTests.swift:612 and inline in ColumnActorTests.swift:680. The three copies differ only by the name value, and a change to the restore response shape would have to be made in each. Add one helper, for example `static func liveJSON(name: String) -> String` returning `{"name":"<name>","trashedAt":null}`, in a shared test helper. Call it from all three sites with the name value.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/ColumnActorTests.swift:513` `duplication/duplication` — The expected restore response builds a local `{"name":...,"trashedAt":null}` literal and wraps it in `{"data":{"restoreColumn":...}}`. That is the same live-object shape as ColumnActorTests.swift:497, TagMutationTests.swift:612 and line 680, and it is duplicated again here. Replace the local literal with the shared live-object helper proposed for ColumnActorTests.swift:497, called with `KanbanGraphTests.todoName`.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/ColumnActorTests.swift:579` `duplication/duplication` — The three-line setup (`makeFixtureGraph`, `execute(addAlice)`, then `execute("mutation { trashActor(...) { id } }")`) is repeated verbatim in `restoreActor` at lines 672-674. The copies must stay in sync, and a change to the fixture or the trash step has to be made in both places. Extract a helper such as `makeGraphWithTrashedAlice(in directory:) async throws -> KanbanGraph` that builds the fixture, adds alice, and trashes her. Call it from both tests and delete the inline copies.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/ColumnActorTests.swift:674` `duplication/duplication` — The same trash-alice setup appears here as in `addActorEnsureUndeletes`. Both are marked lines the change wrote, so the pair is a changed-set duplicate. Use the shared helper proposed for line 579 in both tests, and delete this copy of the three-line setup.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/CommentTests.swift:337` `duplication/duplication` — The expected trash response `{"data":{"trashComment":{"trashedAt":...}}}` repeats the tombstone shape built in ColumnActorTests.swift:661 and TagMutationTests.swift:583. It differs only by the mutation key. Build the expected string from the shared tombstone helper proposed for ColumnActorTests.swift:661, with the mutation key as the only varying part.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift:138` `test-integrity/no-test-cheating` — The catalog conformance assertion is weakened. It now drops three named problems from the result before comparing against an empty list, so the `conforms` test passes even when the tool misses the `delete`, `rm`, and `del` aliases of the verb `remove`. The mandate treats a loosened assertion as an integrity violation, and the exclusion is not one of the listed exceptions (it is not a pending-file test). Keep the full `problems == []` assertion and mark the conformance test as known-failing with a linked issue (for example a `.disabled("Extras aliases pending, #<issue>")` trait or an explicit `withKnownIssue` around these three expected messages). That keeps the gap visible in the test run. Alternatively, have the tool accept the aliases now so the list is not needed.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift:398` `completeness/inverse-operation-coverage` — The change makes undelete*, unarchive* and recover* aliases of restore*, but only the canonical `restore task` is exercised. The trash side has a parameterized test (`trashTaskNames`, lines 384-396) that covers each alias of the trash verb, so the restore direction of the same alias contract is unproven. An alias table that is wrong for `unarchive` or `recover` would pass this suite. Make `restoreTask` parameterized over `["restore task", "undelete task", "unarchive task", "recover task"]`, mirroring `trashTaskNames`, so each restore alias is asserted to return a null `trashedAt`. If those aliases are already covered in another suite, cite that suite in the test or the change description.

### Checks of the coordinator (2026-12-07 19:25)

- [x] `Sources/FoundationModelsKanban/GraphQL/Errors.swift:271` — The text of `COLUMN_NOT_EMPTY` still names the old verb: "Move or delete these tasks, and then delete the column again." `trashColumn` gives this error, so the text does not tell what really happens. Say that the tasks must move to another column or to the Trash, and that the column then goes to the Trash. Correct the doc comment of the case at `Errors.swift:45` ("so the call cannot delete it") the same way.