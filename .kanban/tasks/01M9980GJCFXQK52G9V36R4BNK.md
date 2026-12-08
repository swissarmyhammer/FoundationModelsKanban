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
- actor: claude-code
  id: 01m99z8b9r9qjjqawa076c6f0m
  text: |-
    ### implement — changed (step T2, lane/T2)
    - evidence: `/tmp/sah-build swift test` → "Test run with 2109 tests in 179 suites passed after 32.351 seconds with 1 known issue." (the known issue is the searchTasks cursor of §38). No warning of this package.
    - Done: `emptyTrash(input: EmptyTrashInput): EmptyTrashPayload!` (`EmptyTrashInput { ids: [ID!], board: String }`, `EmptyTrashPayload { count: Int!, ids: [ID!]! }`); NOT_IN_TRASH; the purge record `add: { purged: [refs] }` in board.jsonl, then the file removals; purged wins at load and at the apply of changed files; a purged file counts as complete in IncompleteTransactions; emptyTrash is final for undo (as collectBoards); `Change.removed` = trashed ids + purged ids; design E (dependsOn lists a trashed dependency, blockedBy never; a purged dependency is in unresolvedDependsOn and does not block); tool `empty trash` [.delete] with `ids`, `board`; conformance states `.search, .trash`; SDL golden; README, SKILL.md, divergence §39.
    - Open points (reported, not chosen alone):
      1. `kanban doctor`: this package has no doctor (only the Rust kanban-cli has one). The load records a file of a purged id with swift-log. Proposal: a public read `KanbanHost.purgedFiles(inFolder:)` (or a check type) that the doctor of FoundationModelsACPAgent calls, one line per file.
      2. `layer`: not in EmptyTrashInput (the card: "We have no layer"); the brief said the exact shape with `layer`.
      3. Extras K1 rule 7 (required `input` for each mutation) conflicts with the `.trash` column (optional `input` of emptyTrash). EndpointConventionTests and MutationInputSchemaTests list the one conflict.
      4. Extras K1: OperationResolver finds a table by the op noun `trash`, so the alias `id` of `ids` of `empty trash` does not reach the tool (the endpoint alias works). Listed in the conformance test; no copy of the alias.
      5. `.trash` column also asks: `trashID` (registry step), `uncovered` (no layers), non-null `Task` of trashTask/restoreTask. Listed as pending in the conformance test.
      6. A filtered change feed (`changes(filter:)`) drops the emptyTrash change unless the board or actor update matches: a purged node has no update to test.
  timestamp: 2026-12-08T04:40:41.016840+00:00
- actor: claude-code
  id: 01m99z8qxpwc119kaby96dbqw2
  text: |-
    ### commit — changed
    - evidence: lane/T2 at 1182877 "feat(graphql)!: emptyTrash removes the nodes in the Trash for good (Trash step T2)", pushed to origin/lane/T2 (main not touched).
    - next: the coordinator decides the 6 open points of the comment above; then /review.
  timestamp: 2026-12-08T04:40:53.942084+00:00
- actor: claude-code
  id: 01m99zapcg4webqahjqjwty3tb
  text: |-
    T2 follow-ups, decided (2026-12-08). Do them with the review findings:
    1. Extras `main` c178ffa (newest base e56d296): rule 7 wins with no exception, so the signature is `emptyTrash(input: EmptyTrashInput!)`, with every field optional. `{}` means each trashed item. Pin Extras to e56d296; make the input required; remove the two listed conflicts in `EndpointConventionTests` and `MutationInputSchemaTests`.
    2. The shared `NounAliasTable.trash` (the noun of `empty trash`) gives `ids` with the alias `id`, through `NounAliasTable.table(ofNoun:among:)`. Remove the listed tool alias gap; do not copy the alias.
    3. Kanban's own gap: `trashTask` and `restoreTask` return a non-null `Task!` (the shared shape `<Noun>!`). The same holds for the other nouns. Remove that pending entry.
    Still open with the coordinator: the doctor line, `layer`, and filtered feeds.
  timestamp: 2026-12-08T04:41:57.904087+00:00
- actor: claude-code
  id: 01m9a08sy51wjccbf0re7bpqez
  text: |-
    ### review — findings (T2, 5c4db1b..1182877, lane/T2)
    - evidence: `review sha 5c4db1b..1182877` → 4 findings (4 confirmed, 18 refuted), each checked in the worktree: Replay.swift:692 (2), EmptyTrashTests.swift:292, LiveGraphApplyTests.swift:239. The engine ran in the main checkout, so its code-hygiene rules could not read the 4 new files. Hand review: 7 findings: TrashPurge.swift:26 (a purged column or tag slug that is made again is lost at the next load), TransactionCheck.swift:44 (an old count transaction with a purged file is held), Loader.swift:180 (the purge record of a held transaction applies), EmptyTrashTests.swift:229, TrashDependencyTests.swift:74, Commit.swift:1021, EmptyTrashTests.swift:316 (tests missing). Filtered run: 64 tests in 6 suites passed.
    - next: /implement the 11 open items on lane/T2, then /review again.
  timestamp: 2026-12-08T04:58:24.581554+00:00
- actor: claude-code
  id: 01m9a1j84731c7tpkrjczxch4h
  text: |-
    ### implement — changed (the 11 findings of the T2 review + the decided follow-ups, lane/T2 rebased on origin/main ba1c250)
    - evidence: `/tmp/sah-build swift test` → "Test run with 2141 tests in 181 suites passed after 41.417 seconds with 1 known issue." (the §38 search cursor). RED seen first for the data-safety tests (C1 slug made again ×5 cases, C2 count transaction, C3 held purge) by turning off each rule once.
    - Follow-ups: Extras pin e56d296 (Package.resolved, one line); `emptyTrash(input: EmptyTrashInput!)`, `{}` = whole Trash; the rule-7 conflict entries and the tool alias gap removed (the alias comes from `NounAliasTable.trash`); trash<Noun>/restore<Noun> give a non-null `<Noun>!` (5 nouns); pending list now: trashID ×3, uncovered.
    - C1: the record is a board `set` of `purged` = `[{"last": "<ULID>", "ref": "<local ref>", "txns": ["<ULID>", …]}]`; the board folds the lists of all its emptyTrash events. Purged wins drops only events of the ref with id ≤ last (load, apply of changed files, merged-back old lines); a later event makes a live node. A node written again in the same document keeps its file.
    - C2 rule (exact): `txns` = the transactions of the node's events at the purge. A transaction counts a purged file as a file it wrote iff its txn is in that node's `txns`: in the named-files form the file counts as written; in the count-only form each such purged node counts as one more file. A later transaction of a new node with the same ref is not in `txns`, so it still needs its line.
    - C3: the record is read only from board events whose transaction passed the check (fixed point: record → check → record, it only grows). The `emptyTrash` field is a transaction of its own (EventStamp.startOwnTransaction/resume): ops `["emptyTrash"]`, its own files list; `extensions.txn` is that txn when only it wrote.
    - D: tests for unknown / other-board / repeated ids, a purged dependency on a related board, a removal that fails through the new seam `EventLogWriter.removeLog(of:in:)`, no update of a purged node (also trashTask + emptyTrash in one document); `ReplaySkip.compactMap` is the one skip-and-warn helper (removeLocalRefs is gone); `EmptyTrashTests.list(of:)`; `LiveGraphApplyTests.loadAfterPurgeRecord(in:)`.
    - Also: a decoded JSON value of a patch has its object keys sorted (`Map.withSortedKeys`), so two reads of one line are equal.
    - Still open with the coordinator: the doctor line, `layer`, filtered feeds.
  timestamp: 2026-12-08T05:21:02.599760+00:00
- actor: claude-code
  id: 01m9a1jkbs69s98y2yzx739aqm
  text: |-
    ### commit — changed
    - evidence: lane/T2 = 262083e (T2, rebased) + e7f4a8b "fix(trash): the findings of the review of emptyTrash", pushed with --force-with-lease (1182877...e7f4a8b). All 11 findings ticked.
    - next: /review again; the doctor line, `layer` and filtered feeds stay open with the coordinator.
  timestamp: 2026-12-08T05:21:14.105066+00:00
- actor: claude-code
  id: 01m9a28c3kn2211mqagnebvgwa
  text: |-
    ### review — findings (T2 fix, 262083e..e7f4a8b, lane/T2)
    - evidence: `review sha 262083e..e7f4a8b` → 1 finding (1 confirmed, 0 refuted): EmptyTrashTests.swift:44. Hand review (data safety): 5 findings: PurgeRecord.swift:40 (a later event of an old purged task from another Mac makes it live again, from that event only: breaks decision 3), Commit.swift:407 (the record leaves out held events: a held transaction stays held forever), Commit.swift:1080 (a crash after board.jsonl can purge a node whose trash line is not on the disk), LiveGraph.swift:203 (adopt and removePurgedLogs use two rules: a stale signature after trashTask + emptyTrash), Commit.swift:338 (extensions.txn of emptyTrash on a related board names a txn with no line). Filtered run: 51 tests in 4 suites passed.
    - client-visible changes of e7f4a8b: (1) SDL: trash<Noun>/restore<Noun> (10 fields) give `<Noun>!`, and `emptyTrash(input: EmptyTrashInput!)`. (2) An error of one of those 10 fields now gives `data: null` for the whole response, so the answers of the other fields of the document go too, though they still write (before: `data: { trashTask: null, … }`). (3) A board that the engine did not load yet gives NOT_FOUND in place of null; the run after the load replaces it. (4) `emptyTrash` with no `input`, or with a variable of the type `EmptyTrashInput` (not `!`), is a validation error. (5) A document with `emptyTrash` and another field writes two transactions: two changes in the feed and the history, `ops` `["emptyTrash"]` and the rest; `extensions.txn` is the run transaction, or the `emptyTrash` transaction when only it wrote. (6) A column or tag made again with a purged slug is live. (7) The `purged` value in `board.jsonl` is a `set` of a list of `{last, ref, txns}`.
    - next: the coordinator decides the column/tag case of PurgeRecord.swift:40; /implement the 6 open items, then /review again.
  timestamp: 2026-12-08T05:33:07.571746+00:00
- actor: claude-code
  id: 01m9a2ppqrrk8k4fxqnba8pxtr
  text: |-
    ### implement — changed (the 6 findings of the second review + nullable Trash results, lane/T2)
    - evidence: `/tmp/sah-build swift test` → "Test run with 2147 tests in 181 suites passed after 29.591 seconds with 1 known issue." RED seen first for each new test (5 review tests; the nullable test with the non-null resolvers).
    - F1 (decided part): a purged task or comment is purged at any id (`PurgedNode.removes`); test with a second Mac's late edit merged back. Column/tag keep the `last` rule; proposal below.
    - F2: `last`/`txns` come from the applied AND held events (`WorkingCopy.heldEvents` from `LiveGraph.heldEvents`); test: held txn on a purged task + a task that stays, the missing line comes, the change applies.
    - F3: the purge line is appended last, in its own append; test with a writer that crashes after the first board line (no abort records): no purge on the disk.
    - F4: one rule `WorkingCopy.removedLogs`, read by `adopt(…, removing:)` and `removePurgedLogs`; test: trashTask + emptyTrash in one document → `changedRefs()` empty.
    - F5: `extensions.txn` = the run txn only when the run txn has a line on some board, else the emptyTrash txn of this or a related board; test with `board` of a related board.
    - F6: `AddUpdateTaskTests.list(of:)`.
    - Extras pinned to fcc36a2; trash<Noun>/restore<Noun> (5 nouns) and emptyTrash give nullable results again; the four error tests are back to the per-field null form; new test: trashTask of an unknown id + addColumn → `trashTask: null` and the column answer. No pending entry was listed for it.

    Proposal for a purged COLUMN/TAG (not built): an "incarnation" rule. The purge records, for each column/tag, the ids of its create events (the events with no earlier event of the ref in their own file history: the first event of each lineage = each event that sets `name` when the node did not exist before it in the fold). A later create event that the record does not hold starts a live node at any id; each other event of the ref is read by lineage: an event after a recorded create and before the next unrecorded create stays purged.
    - Right: a new tag made after the purge on any Mac, also on a Mac whose clock is behind (its create id is ≤ last, but it is not in the record, so it starts a live node); a late edit of the OLD tag from a second Mac (it folds after a recorded create, so it stays purged); a merge of old lines into the new file.
    - Wrong / open: an edit of the old tag that sorts AFTER the new create (by id) is read as part of the new node, because a fold by id cannot tell which lineage a non-create event belongs to unless each event names its create (an `of: <create id>` envelope field, a format change); two Macs that both make the same slug after the purge give two creates, which the fold merges into one node (the same as today without a purge); a "create" is a convention (first set of the node), so a manual line that edits a missing node also starts a node.
    - Exact form would need: each column/tag event to carry the id of its create event (or the purge to bump a per-slug generation that each later event records). Without that, the rule is right for creates at any clock and for late edits that sort before the new create.
  timestamp: 2026-12-08T05:40:57.208992+00:00
- actor: claude-code
  id: 01m9a2q0m1kvcwv23mf0585a1q
  text: |-
    ### commit — changed
    - evidence: lane/T2 b521295 "fix(trash): the findings of the second review of emptyTrash" (on e7f4a8b), pushed. 6 findings ticked.
    - next: the coordinator decides the column/tag purge rule (proposal above), the doctor line, `layer`, filtered feeds; then /review.
  timestamp: 2026-12-08T05:41:07.329098+00:00
- actor: claude-code
  id: 01m9a2qqw1qc1ae4n0pbgrqq36
  text: |-
    T2 at b521295 on `lane/T2`. The full run gives 2147 tests in 181 suites passed, 1 known issue. All 26 findings of the two reviews are fixed. The results are nullable, on Extras fcc36a2.
    It waits for the coordinator on:
    1. Columns and tags in the purge: (a) the `last` rule, as built now; (b) the incarnation rule, which is not exact without a change of the file format; (c) never purge them. The proposal is (c).
    2. The home of the doctor line.
    3. `layer`: the proposal is to leave it out.
    4. Filtered feeds: the proposal is that a purge matches by the `type:` of a removed id.
    After the decision on (1): a third, short review of that change, then main and the lines to KanbanViewKit.
  timestamp: 2026-12-08T05:41:31.137068+00:00
- actor: claude-code
  id: 01m9aq67f5pyd5tk2hhgqg290j
  text: |-
    T2 decisions of the coordinator (2026-12-08), being built on lane/T2:
    1. emptyTrash removes ONLY tasks and comments. The column/tag purge (referenced-set search, `last` rule, `wroteAgain`, `removedLogs`) is gone; the record is `{ref, txns}`; each event of a purged ref is purged at any id. An id in `ids` that names no task but a column, a tag, or an actor (live or trashed) gives NOT_PURGEABLE (new code, named in the SDL description) and writes nothing.
    2. `layer`: Extras builds the Trash parameters from `columns.parts([layer], ifContains: .layer)`; Kanban states `[.search, .trash]` (no `.layer`), so the shared check asks for `ids` only on emptyTrash and accepts the input with no `layer`.
    3. `{board}`: covered by EmptyTrashTests.boardFieldNamesBoard.
    4. Filtered feeds were NOT built: a purged node had no update, so a filter dropped the emptyTrash change. Built now: ChangeFilter tests each purged id with `NodeSearchItem(purged:)` (ids + type); `removed` keeps only the matching ids.
    5. Coordinator: `KanbanHost.purgedFiles(inFolder:) async throws -> [URL]`, one rule `PurgeRecord.returnedFiles(among:of:)` shared with the load's swift-log record.
    6. New rule "no backward compatibility": removed the T2 purge rule for count-only transaction lines (and its test).
    7. HOLD: the `empty trash` tool operation is removed from lane/T2; b521295 pushed as `lane/T2-tool` keeps it. The conformance test lists "The tool has no operation empty trash." as pending.
  timestamp: 2026-12-08T11:38:57.381459+00:00
- actor: claude-code
  id: 01m9aqnx8x2bcf52ddb387r9q8
  text: 'Registry for the registry step (2026-12-08): main 1c5f597 has `nouns:` (`.trashIsAList`, INVALID_QUERY); f653f8b has `listPage`, which fills `unknownKeys`; 26fcbdd has (1) the key `id` for each item, with the display name under `SearchMetadata.Key.name`, and (2) `SearchMetadata.noun(_:id:name:)`, which gives `<noun>.id`, `<noun>.name` and `<noun>` (it matches the name or the id). Use it for references of a task (column, actors, tags) in the search metadata. The cursor change (`list: PageList? = nil`) is in progress. Pin ONE time, when its id comes.'
  timestamp: 2026-12-08T11:47:31.229034+00:00
- actor: claude-code
  id: 01m9avmv95cx8nh8227f2f6e89
  text: |-
    ### implement — changed
    - evidence: lane/T2 7d62ba9 "fix(trash)!: emptyTrash removes only tasks and comments; the tool waits for a decision", pushed (b521295..7d62ba9). `/tmp/sah-build swift test` → "Test run with 2149 tests in 181 suites passed after 75.796 seconds with 1 known issue." (TaskPageTests searchTasks, unchanged). RED seen first for keep/restore column+tag, NOT_PURGEABLE, only-tasks payload, filtered history by type, purgedFiles of a returned file.
    - lane/T2-tool = b521295 (keeps the `empty trash` tool operation).
    - Public API: `public nonisolated func purgedFiles(inFolder folder: URL) async throws -> [URL]` on KanbanHost.
    - next: /review of b521295..7d62ba9.
  timestamp: 2026-12-08T12:56:50.725644+00:00
- actor: claude-code
  id: 01m9aw2ebyebc32ebby1kjjq6j
  text: |-
    ### review — findings (T2 decisions, b521295..7d62ba9, lane/T2)
    - evidence: `review sha b521295..7d62ba9` → 0 findings (0 confirmed, 2 refuted); the code-hygiene rules could not read the 4 files that exist only on lane/T2, so the reviewer read them in the worktree. Hand review against the 7 decisions: 2 findings: SchemaDescription.swift:99 (the shared `updateFilter` text tells `Change.updates(filter:)` that it keeps ids in `Change.removed` and keeps a change, which that field does not do), EmptyTrashTests.swift:234 (NOT_PURGEABLE has no test for an actor id, a live column or tag id, or a list with a trashed task and a column id). Decisions 1-6 are correct in the code; the docs are correct except the first finding. No build or test run in this pass.
    - next: /implement the 2 open items on lane/T2, then /review again.
  timestamp: 2026-12-08T13:04:16.254374+00:00
- actor: claude-code
  id: 01m9ax7kdn95kg384rc0bayfkm
  text: |-
    ### implement — changed (the 2 findings of the third review)
    - evidence: lane/T2 8899f02 "fix(trash): the findings of the third review of emptyTrash" + 69cc748 "test(trash): NOT_PURGEABLE for an actor in the Trash too", pushed (7d62ba9..69cc748). Full run at 8899f02: `/tmp/sah-build swift test` → "Test run with 2150 tests in 181 suites passed after 42.835 seconds with 1 known issue." (TaskPageTests searchTasks, unchanged). 69cc748 adds one test case only: `/tmp/sah-build swift test --filter EmptyTrashTests` → "Test run with 43 tests in 1 suite passed after 1.545 seconds."
    - SchemaDescription.swift:99: `updateFilterRule` (shared), `updateFilter` (history, changes: with the Change.removed clauses), `changeUpdatesFilter` (Change.updates: without them); golden SDL line 749 recorded again.
    - EmptyTrashTests: `unpurgeableIDGivesNotPurgeable` over a column and a tag in the Trash, an actor in the Trash, a live actor, a live column, a live tag; `trashedTaskAndColumnKeepTask` (ids [task in the Trash, column] → NOT_PURGEABLE, writes nothing, task log file stays).
    - Both findings ticked.
  timestamp: 2026-12-08T13:24:33.845932+00:00
- actor: claude-code
  id: 01m9axnee8q2sdm7vyzt1nh6km
  text: 'T2 is on main at 69cc748 (fast-forward of lane/T2). Full run on main: 2150 tests in 181 suites passed, with 1 known issue. The worktree and lane/T2 are removed. lane/T2-tool (the held `empty trash` operation) stays, and ^66wzwkh deletes it. Still open on this card: the registry step (live-only search index, `nouns: "tasks"`, `listPage`, INVALID_QUERY, `trashID`, newest-first by `Trash.isNewer`, `SearchMetadata.noun`, and removal of the search known issue). It waits for the registry''s `search(list:)` id.'
  timestamp: 2026-12-08T13:32:07.496667+00:00
- actor: claude-code
  id: 01m9azqmhwb3mm1edpcr7w6faz
  text: 'Registry main 136be3b (2026-12-08, board commit 0c85af1): `search`/`searchGroups` take `list: PageList? = nil` (after `cursor:`). Give the PageList of the list, for example `PageList("searchTasks", parts: [boardID])`. A cursor of another list, of no list, or of the other kind of search throws `SearchCursorMismatch`, a CodedError with code INVALID_CURSOR and the message of PageError.invalidCursor. The registry step can start now: pin registry 136be3b (on or after 66ab5ff, which Multitool 57198880 uses), and remove the known issue of TaskPageTests.rootSearchConforms. It starts in the worktree of lane/external after that lane merges (disk under 150 GiB).'
  timestamp: 2026-12-08T14:08:16.444254+00:00
- actor: claude-code
  id: 01m9b16shmbyjqgbfpfxdyk697
  text: 'Registry step picked up (worktree FoundationModelsKanban-lanes/T2, branch lane/registry on main 719fc3e). Registry pin → 136be3b53deba2c775db8f9e8bcc253d1c97534c (66ab5ff is its ancestor; 66ab5ff..136be3b changes only the search cursor: `list:` and `SearchCursorMismatch` as a CodedError INVALID_CURSOR). Plan: (1) `list: PageList(\"searchTasks\", parts: [board key])` (Query.searchTasks is Board.searchTasks of the named board, so one list); (2) only live tasks in the index and `nouns: \"tasks\"`; (3) no `BoardQuery.defaultQuery` (^jg5a214); (4) `SearchQuery.listPage` for the task lists, with the Trash order (trash id descending, `Trash.isNewer`) when the filter can keep a trashed task, the same rule as FoundationModelsAgents `AgentsPaging.listsTrash`; (5) `SearchQueryError` (INVALID_QUERY) for each bad query or filter, wrapped as `KanbanError.query`, as `KanbanError.page` wraps PageError; (6) `trashID` = the ULID of the event that moved the task to the Trash; (7) `SearchMetadata.noun` keys for column, assignees and tags.'
  timestamp: 2026-12-08T14:34:01.652164+00:00
- actor: claude-code
  id: 01m9b3qm9eww8jmd843rfkd2vj
  text: 'Registry step, progress: `swift build --build-tests` passes with registry 136be3b and Multitool 57198880 (no Multitool change needed). RED run seen for each new test (search cursor of another board, trash search INVALID_QUERY, Trash order newest first, trashID, noun keys, INVALID_QUERY of a filter). Built: `list:` of the search; live-only index + `nouns: "tasks"`; no BoardQuery.defaultQuery; `TaskPage(of:within:heldBy:filter:first:after:)` with `SearchQuery.listPage` (page size read before the filter now); `TaskPageOrder` with the Trash order (trash id descending, live tasks after, same rule as FoundationModelsAgents `AgentsPaging.listsTrash`); `NodeFields.trashed: NodeTrash { time, id }` and `Node.trashID`; `KanbanError.query(SearchQueryError)` replaces INVALID_FILTER/invalidQuery; `SearchMetadata.noun` keys for column/actor/tag. Not built: the `trashID` input of restoreTask and the parameter of `restore task` (one tombstone per id: no copy to select, no error decided for a wrong trash id); kept as pending in the conformance test. Coordinator: newest-first across pages with first: 1 (board and column lists) is tested; descriptions, README and SKILL.md say the order.'
  timestamp: 2026-12-08T15:18:10.478663+00:00
- actor: claude-code
  id: 01m9b9jt7wz2f5p3060r8sjrpw
  text: |-
    ### implement — changed (registry step, lane/registry 0fef8b2 on main 0e07acd, pushed)
    - evidence: `/tmp/sah-build swift test` → "✔ Test run with 2153 tests in 182 suites passed after 81.788 seconds." 0 known issues, no warning.
    - Two existing expectations changed with the contract: `tasks(filter: "&&", first: 0)` now gives INVALID_PAGE_SIZE first (listPage reads the request first); `is:trashed || #bug` gives the Trash first. `!is:trashed` keeps the board order (a term below "not" does not choose the Trash order). A tag with no name gives its slug as its display name (`TagNode.comparedName`) in the search item.
    - Not done: `trashID` input of restoreTask / parameter of `restore task` (pending in the conformance test, reason in divergence §40).
    - next: /review
  timestamp: 2026-12-08T17:00:24.188190+00:00
- actor: claude-code
  id: 01m9b9kyhd7ngyvy2mb096s4s7
  text: 'Coordinator (2026-12-08): ACCEPTED: Kanban has no `trashID` input on `restoreTask` (a node has one copy in the Trash, so it selects nothing); `trashID` is an output field only. Write it as a STATED EXCEPTION with its reason in the conformance check (the `exceptions:` of the check), not as an item of a pending list. The tool-side row (`restore task` trashID) is the same exception and goes with the tool at the second half of step 3. At the merge: tell KanbanViewKit and TestudoApp that INVALID_QUERY is the one code for a bad filter (INVALID_FILTER is gone).'
  timestamp: 2026-12-08T17:01:01.357803+00:00
- actor: claude-code
  id: 01m9badrn1cw1px07gm6a63vc3
  text: |-
    ### review — findings (registry step, 0e07acd..0fef8b2, lane/registry)
    - evidence: `review sha 0e07acd..0fef8b2` → 2 findings (2 confirmed, 6 refuted): NodeSearchItem.swift:275 (main-checkout line = `SlugNamedState.slug`, line 318 in the worktree), TrashTests.swift:265. Hand review against the 9 points: 5 findings: TaskPage.swift:131 (the live tasks of a mixed list come by URI descending, newest created first; not documented, tested with one live task only), SchemaDescription.swift:42 (the Trash order is a syntax rule; `!not:trashed`/`-not:trashed` give the Trash in board order; `!is:trashed` and `trashed:true` differ from "With is:trashed in the filter"), TaskPage.swift:44 (a blank list filter is now no filter, docs still say INVALID_QUERY; nextTask/history/changes still refuse it; no test), divergence.md:1479 (§40 does not correct §24 and §8 F11, which still name INVALID_FILTER as the current span rule), ChangeFilter.swift:10 (a doc line of 143 characters). Points 1-4, 6-8 correct; pin correct. No build or test run in this pass.
    - next: /implement the 7 open items on lane/registry, then /review again.
  timestamp: 2026-12-08T17:15:07.297158+00:00
- actor: claude-code
  id: 01m9bckhjwsb5mvkxq0fz5kwb6
  text: |-
    ### implement — changed (the 7 findings of the review of 0e07acd..0fef8b2 + the trashID exception)
    - evidence: lane/registry rebased on main bbefce8 (after 7d0be32): 3bbda04 (the registry step) + 1ae45e0 "fix(search): the findings of the review of the registry step", pushed with --force-with-lease (0fef8b2...1ae45e0). `/tmp/sah-build-remote swift test` → "✔ Test run with 2164 tests in 184 suites passed after 29.046 seconds." 0 known issues. The golden file was recorded locally after the rebase (no change).
    - One order, no syntax trigger: `TaskPageOrder` order value = "0" + `Trash.pageID(trashID:)` for a task in the Trash, "1" + board order text for a live task; one ascending keyset. Test `mixedListOrderHoldsAcrossPages` (2 trashed + 2 live, `first: 1`).
    - Blank filter = no filter: `BoardQuery.filter(_:)` in lists (listPage), nextTask, history/changes/Change.updates (ChangeFilter), and the filter of searchTasks. Tests `FilterCompatibilityTests.blankFilterIsNoFilter`, `HistoryTests.historyBlankFilterIsNoFilter`.
    - trashID: `restoreTask` input row is a stated exception in `KanbanOperationToolTests.trashExceptions` with the reason; the Extras check has no `exceptions:` parameter for a contract row (only `oneSided:`, which needs the name on one side), so the test states it. The tool row stays pending.
    - divergence: the registry step is §41 (main's §40 is the pages); §8 F11 and §24 point to §41.
    - Not seen RED in this pass for the new order test and the blank-filter tests (written with the code); the old order gave the live tasks by id descending, so `mixedListOrderHoldsAcrossPages` fails on it.
  timestamp: 2026-12-08T17:53:13.820055+00:00
- actor: claude-code
  id: 01m9bd0j496yp9xng1qtkg3t8e
  text: |-
    ### review — findings (re-review of lane/registry after the rebase, 3bbda04..1ae45e0)
    - evidence: `review sha 3bbda04..1ae45e0` → 1 finding (1 confirmed, 0 refuted): TrashTests.swift:288. Hand review against the 4 points: 5 findings: NodeQueryTests.swift:346 (a comment still says that the filter chooses the order), FilterCompatibilityTests.swift:316 (no blank-filter test for changes, Change.updates, the searchTasks filter), SchemaDescription.swift:104 (the SDL filter descriptions of nextTask, history/changes, Change.updates and searchTasks do not say the blank rule; README.md leaves out Change.updates), KanbanOperationToolTests.swift:99 (the pending reason of the `restore task` trashID row does not say that it is the same exception), TaskPage.swift:46 (a doc line breaks at 33 characters). The 7 earlier findings are fixed as decided; the one-order cursor holds across the Trash/live boundary (no loss, no repeat); the trashID exception is stated with its reason; the rebase kept main's pages change (§40) and the registry step (§41) whole. No build or test run in this pass.
    - next: /implement the 6 open items on lane/registry, then /review again.
  timestamp: 2026-12-08T18:00:20.361721+00:00
- actor: claude-code
  id: 01m9bdnb4fg4ndvyzwznawseey
  text: |-
    ### implement — changed (the 6 findings of the re-review of 3bbda04..1ae45e0)
    - evidence: lane/registry 801e312 "fix(search): the findings of the re-review of the registry step" (on 1ae45e0), pushed. `/tmp/sah-build-remote swift test` → "✔ Test run with 2166 tests in 184 suites passed after 29.068 seconds." 0 known issues. SDL golden recorded locally (6 lines: the blank-filter sentence).
    - `trashedBoard(in:adding:trashing:)` (defaults: 2 added, all trashed in board order); `AddUpdateTaskTests.mutation(of: [String])` beside the variadic form.
    - New tests: `SubscriptionTests.blankFilterSubscriptionIsNoFilter`, `HistoryTests.changeUpdatesBlankFilterIsNoFilter`, a searchTasks case in `FilterCompatibilityTests.blankFilterIsNoFilter`.
    - `SchemaDescription.blankFilter` in taskFilter, nextTaskFilter, updateFilterRule (history, changes, Change.updates), searchFilter; README lists Change.updates.
    - The `restore task` trashID row: no parameter comes; same exception; moves with the tool (test doc + divergence §41). NodeQueryTests comment states the one order; TaskPage `- Throws:` wraps at 120.
    - All 6 findings ticked.
  timestamp: 2026-12-08T18:11:41.327007+00:00
- actor: claude-code
  id: 01m9bdnz9gxt5w3bd679xa1e4h
  text: 'The registry step is on main at 801e312 (3bbda04 + 1ae45e0 + 801e312, fast-forward of lane/registry on bbefce8). Full run (second Mac): 2166 tests in 184 suites passed, 0 known issues. Two reviews; all findings fixed. The Trash card is done: T2 (emptyTrash) and the registry step are both on main. The `restore task` trashID row moves to the exceptions with the tool at the second half of step 3 (^66wzwkh).'
  timestamp: 2026-12-08T18:12:01.968584+00:00
position_column: done
position_ordinal: ffe980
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

## Review Findings (2026-12-07 22:45)

> Scope: `review sha 5c4db1b..1182877` (step T2, branch `lane/T2`) — reviewed the diffs only — lines this change added or modified. 33 file(s) reviewed, 6 not reviewed. The engine ran in the main checkout (at d20ab0c), so the code-hygiene rules (disallowed-constructs, function-length, idioms, magic-numbers, missing-docs) found no file for the 4 new files `Derived/TrashPurge.swift`, `GraphQL/EmptyTrashMutation.swift`, `EmptyTrashTests.swift` and `TrashDependencyTests.swift`. Each file:line below was checked against the worktree `FoundationModelsKanban-lanes/T2`.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 4 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Sources/FoundationModelsKanban/Events/Replay.swift:692` `duplication/duplication` — `PropertyBag.removeLocalRefs(forKey:)` repeats the body of `removeBoardNames(forKey:)` (Replay.swift:674-685). Both remove a set-valued property, `compactMap` its members, and on a member of the wrong kind call `Log.kanban.warning` with `property` and `value` metadata, then return nil. The two differ only in the per-member parse (`member.boardName` versus `case .local(let ref)`) and the warning text. Copies like this drift: a change to the skip-and-warn policy would have to be made in both places. Extract one private helper on `PropertyBag`, for example `removeMembers(forKey:reading:warning:)`, that takes a per-member closure returning an optional value and the warning text. Have `removeLocalRefs` call it with its `.local` parse. Route `removeBoardNames` through the same helper as a separate follow-up, since that counterpart is outside this change.
- [x] `Sources/FoundationModelsKanban/Events/Replay.swift:692` `reuse/reuse` — `removeLocalRefs(forKey:)` repeats the body of the existing `removeBoardNames(forKey:)` at line 674: it removes a set-valued property, runs `compactMap` over its members, logs a swift-log warning for a member of the wrong kind, and returns the parsed values. Only the parse differs (`member.boardName` there, `case .local(let ref)` here). That is a near-match that was not generalized, so the warning and removal logic now exists in two places and can diverge. Extract one generic helper on PropertyBag, for example `removeMembers<T>(forKey name: String, parsedBy parse: (PatchValue) -> T?, warning: String) -> [T]`, and express `removeBoardNames` and `removeLocalRefs` as calls to it with their parse closures and warning messages. Keep the per-type parse closures at the call sites.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:292` `reuse/reuse` — This is the same inline id-list construction as line 215, repeated for the transaction test. It duplicates the list-building logic in `emptyTrashField(naming:key:)` instead of calling a shared helper. Call the same shared quoting helper used by `emptyTrashField(naming:key:)`, so the list format is defined once.
- [x] `Tests/FoundationModelsKanbanTests/Observe/LiveGraphApplyTests.swift:239` `duplication/duplication` — The two new purge-record tests repeat the same setup and apply sequence. The record construction, the append, and the apply are copied, so a change to how a purge record is applied must be made twice. Extract a helper, for example `static func loadAfterPurgeRecord(in:) async throws -> (live: LiveGraph, task: LocalRef)`, that performs the shared steps. Each test then keeps only its assertion.

### Checks of the reviewer (2026-12-07 22:45, by hand in the worktree)

- [x] `Sources/FoundationModelsKanban/Derived/TrashPurge.swift:26` — A purged column or tag stays purged by its SLUG, and a slug can be made again. After `emptyTrash` removes the tag `bug`, `tag/bug` is in `purged`. Then `addTag(name: "bug")`, `tagTask(tags: ["bug"])`, `addTask` with that tag (`TaskMutations.swift:711`), a tag rename to `bug`, or a task transfer (`TaskTransferMutations.swift:376`) reach `ensureLiveTag` (`TagMutations.swift:207`), which asks only `graph.hasNode`, so it writes a NEW `tags/bug.jsonl`. `addColumn` with a purged slug does the same (`ColumnActorMutations.swift:240`). The next load, or the next apply of a changed `board.jsonl` (`Loader.swift:238`, `stale`), reads that live node as purged and removes it, and each edge to it becomes unresolved. So a live node is lost. Nothing in `Sources` reads `purged` on the add paths, and no test makes a slug again after a purge. Make a new node with a purged ref stay live (for example, give each purged column and tag a record that a later `add` of the same slug ends, or refuse the purged slug with an error), and add a test: purge the tag `bug`, add the tag `bug`, load again, and the tag is live.
- [x] `Sources/FoundationModelsKanban/Events/TransactionCheck.swift:44` — `besides purged` is used only for a transaction that names its files (`.refs`). A transaction of an older version names only a count (`.count`, `Event.swift:185`). When such a transaction wrote a task that is now purged and a node that stays, the purged file and its line are gone, so `written.count >= expected` is false and the check holds the transaction: the node that stays loses that change. This breaks "the transaction check still applies an older transaction to the surviving nodes" for a board with old lines. Make a count transaction that wrote a purged node count as complete (for example, the purge record also names the transactions of the removed files that have only a count), and add a test with a count line.
- [x] `Sources/FoundationModelsKanban/Events/Loader.swift:180` — `purgedRefs(in:or:)` (`Loader.swift:210`) reads `purged` from the board log BEFORE the transaction check. A document can hold `emptyTrash` and another field, and all its fields are one transaction. When a crash leaves `board.jsonl` written but a different file of that transaction not written, the check holds the transaction, but the purge record still applies: the nodes leave the graph, and the purged refs also count as complete in the same check. So a part of a held transaction applies. Read `purged` from the board node after the check (the board log without its held events), and add a test with a held `emptyTrash` transaction.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:229` — The `ids` list is tested only with trashed tasks and a live task. No test gives `emptyTrash` an unknown id (`NOT_FOUND`, writes nothing), the id of a task of another board, or the same id two times (count 1, one `purged` member). Add these three tests, each with "writes nothing" or the exact payload.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/TrashDependencyTests.swift:74` — A purged dependency on a RELATED board (`Readiness.swift:452`, `RelatedBoards.isPurged` at `RelatedBoards.swift:471`) has no test. All four tests use a dependency on the same board. Add a test: a task depends on a task of a related board, that board empties its Trash, and the task is `ready`, with the URI in `unresolvedDependsOn`.
- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:1021` — The branch for a file that cannot be removed (log the error, go on with the next file) has no test. Add a deterministic test: make the file of a purged task impossible to remove (for example, a read-only `tasks/` directory in the temporary repo), run `emptyTrash`, and check that the call succeeds, the other files are removed, and a new engine does not have the task.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:316` — divergence.md §39 and the description of `Change.removed` say that a purged node has no update, but the feed tests select only `ops removed`. Select the updates of the change too, and assert that no update names the purged task (also for `trashTask` and `emptyTrash` in one document).

Checked and correct: the purge record is appended (fsync) before any file removal, and the removals run under the lock after the live graph has the new state; a file that comes back is read as purged at load and at the apply of a changed `board.jsonl`; NOT_IN_TRASH writes nothing (the test checks the disk); with or without `ids`, no live task and no comment of a live task is removed (only comments in the Trash), and a column or tag in the Trash that a node that stays references (also through a rename redirect or a tag marker) is kept; an actor is never removed; `undoChange` with the `emptyTrash` txn and with no txn gives NOTHING_TO_UNDO, and an older txn cannot write to a purged file (its events leave the event lists); the feed has the actor, `removed` = trashed ids then purged ids, and no update for a purged node (`trackedFields` of `after` is nil); design E (`dependsOn` lists a trashed dependency with `trashedAt`, `blockedBy` never, `ready` is right, a purged dependency is in `unresolvedDependsOn` and does not block, a missing dependency that was never purged still blocks); the Extras K1 names of `emptyTrash` are `internal`, so the Kanban constants are not a copy of a public part; README.md, SKILL.md, divergence.md §39 and the SDL golden file match the code, except where the findings above show a gap. Filtered run: `/tmp/sah-build swift test --filter "EmptyTrashTests|TrashDependencyTests|LiveGraphApplyTests|KanbanOperationToolTests|EndpointConventionTests|MutationInputSchemaTests"` → 64 tests in 6 suites passed. The 5 open points with the coordinator and Extras are not reported.

## Review Findings (2026-12-07 23:26)

> Scope: `review sha 262083e..e7f4a8b` (the fix commit of T2, branch `lane/T2`, on 262083e = T2 rebased on main ba1c250) — reviewed the diffs only — lines this change added or modified. 29 file(s) reviewed, 7 not reviewed. The engine ran in the main checkout, so the code-hygiene rules (disallowed-constructs, function-length, idioms, magic-numbers, missing-docs) found no file for `Derived/TrashPurge.swift`, `Events/PurgeRecord.swift`, `GraphQL/EmptyTrashMutation.swift`, `EmptyTrashTests.swift` and `TrashDependencyTests.swift`. Each file:line below was checked against the worktree `FoundationModelsKanban-lanes/T2`.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 5 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:44` `reuse/reuse` — `EmptyTrashTests.list(of:)` reimplements `AddUpdateTaskTests.list(of:)`, which already gives the same GraphQL list of quoted string values with the same body. Two copies of one test helper will drift apart, and a fix to one will not reach the other. Delete `EmptyTrashTests.list(of:)` and call `AddUpdateTaskTests.list(of:)` in its place. Update the calls in EmptyTrashTests.swift (`emptyTrashField(naming:)`, `idsRemoveOnlyNamedTasks`, `transactionWithPurgedFileStaysComplete`, `failedRemovalKeepsNodePurged`) to use the shared helper.

### Checks of the reviewer (2026-12-07 23:26, by hand in the worktree, data safety)

- [x] `Sources/FoundationModelsKanban/Events/PurgeRecord.swift:40` — `removes(_:)` drops only the events with an id up to `last`, for each ref. A later event of the OLD node from another copy of the board makes the node live again, from that event only. Example: Macs A and B both have task X in the Trash. B runs `restoreTask(X)` (or trashes X again, or edits it) after the last event of X that A knows; A runs `emptyTrash`. After the merge, the file of X holds the line of B, its id is larger than `last`, and `PurgedLogs.refolded` (`Loader.swift:269`) folds X from that line only (`Replay.swift:428`): a live task with the title "", no column, and none of its tags. This breaks decision 3 of the coordinator ("The purge record WINS ... Empty Trash cannot be undone, on one Mac or on two"). A task and a comment have a ULID ref, so nothing can make them again: keep each event of a purged `task/` or `comment/` ref purged, at any id. For a column or a tag, the id rule cannot tell a new node from a late event of the old node, and a new node made on a Mac whose clock is behind gets ids up to `last` and is dropped; take that choice to the coordinator. Add a test: a line of a purged task with an id after `last` comes back by a merge, and the task is not in the graph after a load.
- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:407` — The record of a node comes from `events(of:)`, which reads `live.events`, the applied events only. A held event of the node (its transaction waits for another file) is not in `last` and not in `txns`, and the commit removes the file that holds it. When the missing file of that transaction comes, the transaction stays held forever: in the named form the purged file is still missing (262083e counted each purged file as complete), and in the count form it has one file too few. So the change of that transaction to a node that stays is lost. On another copy that still has the file, the held line can have an id larger than `last`, so it makes the node live again (the finding above). Build `last` and `txns` from the applied AND the held events of the node (`LiveGraph.heldEvents`), and add a test: a held transaction wrote X and Y, `emptyTrash` purges X, the missing line comes, and the change to Y applies.
- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:1080` — The `emptyTrash` transaction applies on its own, but its purge can depend on a field of the run transaction of the same document: in `trashTask(X)` then `emptyTrash`, X is purged only because the run moved it to the Trash. The appends go in the order of the first event of each node, and the purge line goes with the other board lines. When the run writes the board first (for example `updateBoard` as the first field, or the old board names that the first kept field records), a crash after `board.jsonl` and before the other files leaves the `emptyTrash` transaction complete and the run transaction held. Then X is removed for good, though the line that moved X to the Trash is not on the disk and the rest of the document does not apply. Append the board line of the `emptyTrash` transaction after each other file of the run, in an append of its own, so that the purge is on the disk only when each line of the run is; add a test with a writer that fails after `board.jsonl`.
- [x] `Sources/FoundationModelsKanban/Observe/LiveGraph.swift:203` — `adopt` keeps the file signature of each purged node that the commit wrote (`writtenNodes`), but `removePurgedLogs` keeps the file only when `wroteAgain` (an event with an id after `last`). The two rules differ for `trashTask(X)` and `emptyTrash` in one document: X is in `written` (its trash line), so the live graph records the signature of the file of X, and then the commit removes the file. The next commit reads X as a changed file (`changedRefs()`), applies the changed files and runs the call again, and the watcher reads the removal as a change of another process. Use one rule: give `adopt` only the refs whose file the commit removes (`!work.wroteAgain(ref)`), and add a test: after `trashTask` and `emptyTrash` in one document, `changedRefs()` is empty.
- [x] `Sources/FoundationModelsKanban/Tool/Commit.swift:338` — `writtenTransaction` counts each related board with patches as a write of the run transaction. `emptyTrash(input: { board: "<a related board>" })` alone writes only the `emptyTrash` transaction of that board, so `extensions.txn` names the run transaction, which no line has, and which is not the `txn` of the change in the feed. Count a related board as a write of the run only when it kept an event of the run transaction, else give its `emptyTrash` transaction, and add a test with `board` of a related board.

Checked and correct: the fixed point of `checkTransactions` ends (a larger record only makes more transactions complete, and the merge keeps the larger `last` and the union of `txns`, so the record only grows) and gives one result in each order of files (sets, and a merge that does not depend on order); the count rule cannot make an incomplete transaction look complete, because `txns` holds only transactions that had a line in the node (except the same-document case of the finding at `Commit.swift:1080`), and `written` is a set, so a purged file that is still there counts one time; `Map.withSortedKeys` changes no stored meaning, no BoardStamp (it hashes file stamps, not lines) and no client output (no JSON property reaches a client); it fixes only the key order of an object in a line that the engine encodes again from a read (a copied line of `collectBoards`), which had no fixed order before; `FileEventLogWriter` has no removal of its own, so production calls `EventLog.removeLog(of:)` as in 262083e; the tests `countTransactionWithPurgedFileApplies`, `heldPurgeRecordDoesNotApply` and `remadeInSameDocumentIsLive` each fail with their rule turned off (read by hand). The old `add purged` form of 262083e is no longer read; 262083e was never on main, so no board has it. Filtered run: `/tmp/sah-build swift test --filter "EmptyTrashTests|TrashDependencyTests|LiveGraphApplyTests|UndeleteCycleTests"` → 51 tests in 4 suites passed.

## Review Findings (2026-12-08 06:57)

> Scope: `review sha b521295..7d62ba9` (the third, short review of T2: the decisions of the coordinator of 2026-12-08, branch `lane/T2`) — reviewed the diffs only — lines this change added or modified. 21 file(s) reviewed, 4 not reviewed. The engine found 0 findings (0 confirmed, 2 refuted). The engine ran in the main checkout, so the code-hygiene rules (disallowed-constructs, function-length, idioms, magic-numbers, missing-docs) found no file for `Derived/TrashPurge.swift`, `Events/PurgeRecord.swift`, `GraphQL/EmptyTrashMutation.swift` and `EmptyTrashTests.swift`; the reviewer read these files in the worktree `FoundationModelsKanban-lanes/T2`.

> 4 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

### Checks of the reviewer (2026-12-08 06:57, by hand in the worktree, against the 7 decisions)

- [x] `Sources/FoundationModelsKanban/GraphQL/SchemaDescription.swift:99` — `SchemaDescription.updateFilter` is the description of three `filter` arguments: `Board.history`, `Subscription.changes`, and `Change.updates` (`Change.swift`, `addChangeTypes`; `Tests/Fixtures/kanban.graphql:749`). The new sentence "its id stays in Change.removed when its id and its type match, for example type:task, and a change stays when an update or such an id stays" is true only for `history` and `changes` (`ChangeFilter.applied(to:readingNodesOf:)`). `Change.updates(filter:)` (`Change.updates(context:arguments:)`) filters only the updates: it does not change `Change.removed`, and it does not remove a change. So the SDL text of `Change.updates(filter:)` says what the code does not do (decision 7). Give `Change.updates` a description without the clauses about `Change.removed` and about a change that stays (put them only in the descriptions of `history` and `changes`), and record the SDL golden file again.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/EmptyTrashTests.swift:234` — `NOT_PURGEABLE` is tested only with the id of a column or a tag IN THE TRASH (`trashedColumnAndTag`). Decision 1 and divergence.md §39 say that the id of an actor, and the id of a live column or tag, also give `NOT_PURGEABLE` and write nothing (`Graph.unpurgeableTypes` holds `.actor`, and `namesUnpurgeableNode` resolves with `includingTombstones: true`). No test gives an actor id, the id of a live column or tag, or a list with a task in the Trash and a column id (the case in which "writes nothing" means that the task is not purged). Add these cases (an actor in the Trash, a live actor, a live column, a live tag) to the parameterized test, and one test with `ids: [<task in the Trash>, <column>]` that checks `NOT_PURGEABLE` and that the log file of the task is still there.

Checked and correct: (1) `purgeRefs` gives only tasks and comments; no search of referenced columns and tags is left; a column and a tag in the Trash keep their files and come back with restore (`keepsTrashedColumnAndTag`, `restoresAfterEmptyTrash`); `input: {}` gives only tasks and comments in `count` and `ids` (`emptyInputGivesOnlyTasks`); an actor is never removed; `NOT_PURGEABLE` is checked before the task refs, and the error goes through `runWritingNothing`. (2) `EmptyTrashInput` has `ids` and `board`, no `layer`; `emptyTrash(input: EmptyTrashInput!)`. (3) `ChangeFilter.applied` tests each purged id with `NodeSearchItem(purged:)` (full URI and local ref as `id`, `type` = `pathSegment`, the same value as a live node); `removed` = kept trashed ids + kept purged ids; `History` and `ChangeFeed` both call `applied`. (4) `KanbanHost.purgedFiles(inFolder:)` and the load's swift-log record both call `PurgeRecord.returnedFiles(among:of:)`; it writes nothing and prints nothing. (5) `EmptyTrash` operation, its description and `AnyOperation(EmptyTrash.self)` are gone; the conformance test lists "The tool has no operation empty trash."; the tool description, README.md and SKILL.md send a model to `emptyTrash` through `run kanban`. (6) `last`, `refsMadeOnce`, `removes(_:)`, `wroteAgain`, `removedLogs` and the count-only purge rule are gone, with no reader of the old form; each event of a purged ref is purged at any id (`PurgedLogs.emptied`, `LiveGraph.adopt`). (7) README.md, SKILL.md, divergence.md §39, the schema descriptions of `emptyTrash`, `EmptyTrashInput.ids` and `EmptyTrashPayload`, and the SDL golden file say what the code does, in ASD-STE100 Simplified Technical English, except the finding at `SchemaDescription.swift:99`. No build or test was run in this pass (the implement step reports 2149 tests in 181 suites passed, 1 known issue).

## Review Findings (2026-12-08 11:01)

> Scope: `review sha 0e07acd..0fef8b2` (the registry step, branch `lane/registry`, worktree `FoundationModelsKanban-lanes/T2`) — reviewed the diffs only — lines this change added or modified. 35 file(s) reviewed, 5 not reviewed. The engine ran in the main checkout (at 0e07acd), so a line number of the engine can be the line of the file at 0e07acd: `NodeSearchItem.swift:275` is `var slug: String { get }` of `protocol SlugNamedState` there, at line 318 in the worktree.

> 5 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Sources/FoundationModelsKanban/Search/NodeSearchItem.swift:275` `code-hygiene/dead-code-swift` — var.instance `slug` is unused.
- [x] `Tests/FoundationModelsKanbanTests/Mutations/TrashTests.swift:265` `reuse/reuse` — The new paging loop in `trashFilterGivesPagesNewestFirst` rebuilds the `after` query fragment (`cursor.map { ... } ?? ""`) that `pageQuery(filtering:size:after:)` already builds in the same file. Two copies of the cursor-clause logic can drift apart, for example if the cursor syntax changes. Extract a small `private static func afterClause(_ cursor: String?) -> String` and call it from both `pageQuery` and the new loop. `pageQuery` itself cannot be reused directly because the loop needs the `column(id:)` path and the `PAGE` selection, so only the cursor clause should be shared.

### Checks of the reviewer (2026-12-08 11:01, by hand in the worktree, against the 9 points of the step)

- [x] `Sources/FoundationModelsKanban/GraphQL/TaskPage.swift:131` — The order of the LIVE tasks of a mixed list is not documented and not tested. `TaskPageOrder` gives each live task the order text "" and the page is descending, so two live tasks compare by their id (the full URI) DESCENDING: the live tasks of `is:trashed || #bug` come newest-created first, not in board order. `sorted(_:)` and `PageOrder(descending: true)` agree (Extras `PageOrder`: equal values come in the descending order of their ids), so the order is well defined and the keyset holds. But README.md, SKILL.md, divergence.md §40 and `SchemaDescription.taskListOrder` say only "and then the live tasks that the filter keeps", and `TrashTests.trashOrderPutsLiveTasksLast` has one live task and one full page. State the order of the live tasks of a mixed list in the code doc of `TaskPageOrder`, in `taskListOrder` (and the SDL golden file), README.md, SKILL.md and divergence.md §40 (or give them the board order, if that is the intended order), and add a test with two trashed and two live tasks in pages of `first: 1` that checks the full order across pages.
- [x] `Sources/FoundationModelsKanban/GraphQL/SchemaDescription.swift:42` — The rule that chooses the Trash order is a rule of the syntax (`TaskPageOrder.listsTrash`: a term `is:trashed` or `trashed:true` that no "not" contains), but the client texts say "With is:trashed in the filter". The two differ: `!is:trashed` has `is:trashed` in the filter and gives the board order; `trashed:true` gives the Trash order with no `is:trashed`; `!not:trashed` and `-not:trashed` keep each task in the Trash and give it in BOARD order, not newest first. Say the exact rule in `taskListOrder`, `taskFilter`, `nodeTrashID`, README.md and SKILL.md (as divergence.md §40 says it), and make or document a filter that keeps the Trash through a negated `not:trashed`; add a test of `!not:trashed`.
- [x] `Sources/FoundationModelsKanban/GraphQL/TaskPage.swift:44` — A blank filter is no longer an error on a task list, but the docs say it is. `SearchQuery.listPage` reads a `nil` or blank filter as no filter, so `tasks(filter: "")` (and the `tasks` of a column, an actor, or a tag) gives each live task, where 0e07acd gave `INVALID_FILTER`. The doc of `TaskPage.init(of:within:heldBy:filter:first:after:)`, of `BoardObject.tasks(context:arguments:)` and of `TaskHolderObject.tasks(context:arguments:)` still say "`INVALID_QUERY` for a filter that is empty". `nextTask(filter: "")`, `history(filter: "")` and `changes(filter: "")` still give `INVALID_QUERY` (`BoardQuery(parsing:)`), so one blank text gives two results. No test covers `tasks(filter: "")`. Make the docs say what the code does, and add a test of a blank list filter; take the difference with `nextTask`, `history` and `changes` to the coordinator if it is not intended.
- [x] `divergence.md:1479` — §40 says which sections it corrects (§33, §37, §38), but §24 ("The span of a filter error in `extensions.start` and `extensions.end`") still says that an `INVALID_FILTER` error gives the span, that the unit is the unit of `KanbanError.invalidFilter(position:)`, and that a subscription with a filter that is not valid gives `INVALID_FILTER`; §8 F11 also names the `INVALID_FILTER` position. These are the current rules of the span, now of `INVALID_QUERY` (`SearchQueryError.extensionFields`). Add §24 and §8 (F11) to the sections that §40 corrects, and say in §40 that the span keys and the character unit stay with `INVALID_QUERY`. (The other names of `INVALID_FILTER`, in §10, §11 and §17, are records of the removed filter agent; no code, test, README.md, SKILL.md or schema text names `INVALID_FILTER`.)
- [x] `Sources/FoundationModelsKanban/Observe/ChangeFilter.swift:10` — The changed doc line is 143 characters; each other doc line of the file wraps at 120. Wrap it as the rest of the comment.

Checked and correct: (1) `Package.resolved` changes only FoundationModelsMetadataRegistry 66ab5ff → 136be3b53deba2c775db8f9e8bcc253d1c97534c; each other pin is unchanged. (2) `TaskSearch` gives `list: PageList("searchTasks", parts: [view.boardKey])`; `SearchCursorMismatch` gives INVALID_CURSOR; `TaskPageTests.rootSearchConforms` is `#expect(problems == [])` with no `withKnownIssue`. (3) The index gets `view.liveTasks` only, the hits map over `liveTasks`; the searcher has `nouns: KanbanNoun.taskNouns` ("tasks"); a `SearchQueryError` of the search maps to `KanbanError.query` (INVALID_QUERY with `Trash.searchCorrective(nouns: "tasks")`, `TaskSearchTests.trashSearchGivesInvalidQuery`, 3 forms). (4) `BoardQuery.defaultQuery` and `BoardQuery.example` are gone; a list calls `matches(_:defaultQuery: nil)` (the registry default); the change feed calls `matches(_:)` for a `.trashed` update and a purged id; `HistoryTests.historyTagFilterKeepsOnlyDelete` and `BoardQueryTests.doneTag` are unchanged. (5) Each paged task list (`Board.tasks`, `Query.tasks`, `Column/Actor/Tag.tasks`) calls `SearchQuery.listPage`; `TaskPageOrder.unknownKeys(of:in:)` is gone; the Trash order is trash id descending (`Trash.trashIDKey`, the same compare as `Trash.isNewer`); the keyset across pages of `first: 1` is tested for the board list and the column list (`trashFilterGivesPagesNewestFirst`). (6) `Node.trashID` = the ULID of the last `delete: true` event (`NodeTrash`), null when live, equal to `version` after `trashTask` and null after `restoreTask` (tested); `SearchMetadata.noun` keys for column, assignees and tags (`nounValues`, tested by `BoardQueryTests.nounKeysMatch`). (7) `KanbanError.invalidFilter` and `.invalidQuery` are replaced by `.query(SearchQueryError)` with the registry code, message and `extensionFields`; `tasks(filter: "&&", first: 0)` gives INVALID_PAGE_SIZE (tested). (8) No alias or old form (`BoardQuery(parsingSearch:)` is gone); the tool has no new operation or parameter (only the descriptions of `list tasks` and of the tools change); the pending list loses only "The item type Task has no field trashID.". (9) README.md, SKILL.md, divergence.md §40, the schema descriptions and `Tests/Fixtures/kanban.graphql` say what the code does, in ASD-STE100 Simplified Technical English, except the findings above. No build or test was run in this pass (the implement step reports 2153 tests in 182 suites passed, 0 known issues).

## Review Findings (2026-12-08 11:53)

> Scope: `review sha 3bbda04..1ae45e0` (the fix commit of the registry step, branch `lane/registry`, worktree `FoundationModelsKanban-lanes/T2`; 3bbda04 = the registry step rebased on main bbefce8) — reviewed the diffs only — lines this change added or modified. 13 file(s) reviewed, 4 not reviewed. The engine found 1 finding (1 confirmed, 0 refuted). The rebase (bbefce8..3bbda04) was checked by hand with `git range-diff 0e07acd..0fef8b2 bbefce8..3bbda04`, not with the engine.

> 4 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `README.md` — no validator matches this file
> - `Tests/Fixtures/kanban.graphql` — no validator matches this file
> - `divergence.md` — no validator matches this file

- [x] `Tests/FoundationModelsKanbanTests/Mutations/TrashTests.swift:288` `reuse/reuse` — `mixedListOrderHoldsAcrossPages` rebuilds the fixture setup that `trashedBoard(in:)` already performs: it adds tasks with `AddUpdateTaskTests.mutation`, reads them with `TaskOperationTests.listedTasks`, and trashes them one by one with `CommentTests.run(TaskOperationTests.taskField("trashTask", ...))`. `trashedBoard` is a near-match that differs only in task count and in which tasks are trashed. Copying the pattern means two copies of the setup that will drift apart. Extend `trashedBoard` to take the task count and the trash order, for example `trashedBoard(in:adding:trashing:)` with the default values that reproduce the current behavior. Then `mixedListOrderHoldsAcrossPages` calls it with three tasks and the order `[2, 0]`, and the setup lives in one place.

### Checks of the reviewer (2026-12-08 11:53, by hand in the worktree, against the 4 points of the re-review)

- [x] `Tests/FoundationModelsKanbanTests/GraphQL/NodeQueryTests.swift:346` — The comment of the case `is:trashed || #<tag>` of `deletedFilterCombines` (written by 3bbda04, kept by 1ae45e0) says "The filter can keep a task in the Trash, so the list has the order of the Trash: the task in the Trash first, then the live task." That is the removed rule, in which a term of the filter chooses the order. Since 1ae45e0 each list has one order and no term of the filter chooses it (divergence.md §41). Say the one order: the task in the Trash that the filter keeps comes first, then the live task in board order.
- [x] `Tests/FoundationModelsKanbanTests/Filter/FilterCompatibilityTests.swift:316` — The blank-filter rule is tested only for `Board.tasks` and `nextTask` (`blankFilterIsNoFilter`) and for `history` (`HistoryTests.historyBlankFilterIsNoFilter`). README.md, divergence.md §41 and `BoardQuery.filter(_:)` say that it also applies to `changes`, `Change.updates`, and the `filter` of `searchTasks`. No test gives a blank filter to `Subscription.changes`, to `Change.updates`, or to `searchTasks(query:filter:)`, so a return to `INVALID_QUERY` there passes the suite. Add one case for each: the answer with a blank filter is the answer with no filter, with no `errors`.
- [x] `Sources/FoundationModelsKanban/GraphQL/SchemaDescription.swift:104` — Of the SDL descriptions of a `filter` argument, only `taskFilter` says "A blank filter is no filter." `nextTaskFilter`, `updateFilter` (`history`, `changes`), `changeUpdatesFilter` (`Change.updates`) and `searchFilter` (`SchemaDescription+Types.swift:133`) read a blank filter as no filter too (`BoardQuery.filter(_:)`, `ChangeFilter(parsing:)`), but do not say it. README.md lists "each list, `nextTask`, `history`, `changes`, and the `filter` of `searchTasks`" and leaves out `Change.updates`, which divergence.md §41 and the code include. Add the sentence to each of these descriptions, add `Change.updates` to the list in README.md, and record the SDL golden file again.
- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanOperationToolTests.swift:99` — The reason of the pending item "The operation restore task has no parameter trashID." is "the parameter changes with the tool, at the second half of step 3". The decision of the coordinator (comment of 2026-12-08 17:01) says that the tool row is the SAME exception as `restoreTask` (no `trashID` input: a node has one copy in the Trash, so a trash id selects nothing) and that it goes with the tool at the second half of step 3. The text does not say that no parameter comes, so a reader can think that the tool gets a `trashID` parameter. Say that the row is the same exception as the row of `trashExceptions` and moves to that list at the second half of step 3; say the same in divergence.md §41 ("No `trashID` input").
- [x] `Sources/FoundationModelsKanban/GraphQL/TaskPage.swift:46` — The changed doc line "///   is no filter. Another error of" stops after 33 characters, and the next line continues the sentence; each other doc line of the file wraps at 120. Wrap the `- Throws:` paragraph as the rest of the comment.

Checked and correct: (1) the 7 findings of 2026-12-08 11:01: `SlugNamedState.slug` is gone; `TrashTests.afterClause(_:)` is the one cursor clause (its only reader is `listedIDs`, as `pageQuery` is gone); `TaskPageOrder.listsTrash`, `isTrashOrder` and the `filter:` parameter are gone, and no text in Sources, Tests, README.md or SKILL.md names a syntax trigger, except the finding at `NodeQueryTests.swift:346`; `BoardQuery.filter(_:)` reads `nil`, empty and white space as no filter, and `TaskSelection` (nextTask, column counts), `ChangeFilter(parsing:)` (`History`, `ChangeSubscription`, `Change.updates`) and the `filter` of `searchTasks` call it (the `query` of `searchTasks` stays required); divergence.md §8 F11 and §24 point to §41, and §41 names them; `ChangeFilter.swift` wraps at 120. (The cursor) The order value is "0" + `Trash.pageID(trashID:)` (26 mirrored Crockford digits, fixed length, so ascending = `Trash.isNewer`) for a task in the Trash, and "1" + `sortableHex(place)` (padded) + ordinal for a live task; each value of the Trash part sorts before each value of the live part, so one ascending keyset of (value, id) holds across the boundary. `sorted(_:)` gives the same order as `pageOrder` ((trashText, id) ascending for the Trash, the board order of `allTasks` for the live part, as before), and `ListPaging.page` starts after the first key that `places(after:)` the cursor, so a page that ends on the last task in the Trash goes on with the first live task: no task is lost or given two times. `mixedListOrderHoldsAcrossPages` reads 2 trashed + 2 live tasks in pages of `first: 1` (a page boundary between the two parts), and the old order (live tasks by id descending) fails it. (2) `KanbanOperationToolTests.trashExceptions` holds "The field Mutation.restoreTask has no input field trashID." with the reason "A node has one copy in the Trash, so a trash id selects nothing."; it is not in `pendingTrashProblems`; `conforms` checks the rest against the pending list and checks that the exception is still a problem of the check. `GraphQLCatalogStateConformance.problems` of Extras has no `exceptions:` parameter (only `oneSided:` and `operations:`), so the test states it. (3) `git range-diff` shows only the rebase merges in SKILL.md, README.md, `SchemaDescription+Types.swift`, `TaskPage.swift`, `FilterCompatibilityTests.swift` and divergence.md; main's pages change is whole (the `columns`, `actors`, `tags`, `virtualTags`, `boards` and `checkLinks` pages, `pageField` in `Schema.swift`, `ColumnPage`, divergence.md §40 "Pages for the lists of a board, the boards, and the links", `BoardListPageTests`/`BoardsPageTests`); the registry step is whole as §41: pin 136be3b53deba2c775db8f9e8bcc253d1c97534c (the only change of `Package.resolved`), `list: PageList("searchTasks", ...)`, `rootSearchConforms` with `#expect(problems == [])` and no `withKnownIssue`, `INVALID_QUERY` (no `INVALID_FILTER` in Sources, Tests, README.md, SKILL.md), `Node.trashID`, `SearchMetadata.noun`. (4) README.md, SKILL.md, divergence.md §41, `taskListOrder`, `taskFilter`, `nodeTrashID`, `taskPage`, the `list tasks` description and the SDL golden file say the one order and the blank rule, in ASD-STE100 Simplified Technical English, except the findings above. No build or test was run in this pass (the implement step reports 2164 tests in 184 suites passed, 0 known issues).