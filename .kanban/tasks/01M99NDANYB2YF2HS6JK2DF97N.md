---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99np32e51jyfeqy8cx1acpa
  text: |-
    Research (lane F):
    - After T1, KanbanVerbs.synonyms in KanbanNameRules.swift holds done/finish/close -> complete, label -> tag, unlabel -> untag, undelete/unarchive/recover -> restore. (`restore` is now canonical; its aliases are undelete/unarchive/recover.)
    - GraphQLNameRules reads only rootFields/parameters/arguments of a NounAliasTable, not `verbs`. So the plan: the verb aliases go into `KanbanNoun.task.verbs` (complete, tag, untag, restore), and KanbanNameRules derives its global verbSynonyms from those table entries, as trashSynonyms already does. Global (all nouns) stays, so undeleteColumn etc. still reach restoreColumn.
    - Side effect: KanbanOperationTool's OperationResolver reads the same table, so the tool now also takes `label task`, `unlabel task`, `undelete task`, `unarchive task`, `recover task` (and `done task` resolves to `complete`, which the tool has no operation for, as before).
    - BLOCKER-ish for item 2: `NounAliasTable.Search` is `internal enum Search` in Extras d5228b8 (Aliases/NounAliasTable+Search.swift), so Kanban cannot name `NounAliasTable.Search.limit`/`.cursor`. No pin change and no sibling edit are allowed. The public shared table gives the same alias sets: `makeCatalog` puts `first: [limit], after: [cursor]` on `Query.<plural>` and `query: [text, q], first: [limit], after: [cursor]` on `Query.search<Plural>` (both built from Search.limit/.cursor). Plan: take those sets from the noun table's public `arguments` in FieldAliases, and remove Kanban's own strings.
  timestamp: 2026-12-08T01:53:25.582965+00:00
- actor: claude-code
  id: 01m99npsg7wqchyt2vfh428pk7
  text: 'Scope change (2026-12-08): Extras K1 is on main at 97e4e5f. This lane pins Extras to exactly 97e4e5f. It takes the trash verbs and their aliases from `makeCatalog(…, trash: true)`, and removes Kanban''s own lines for them. It moves only the verbs that K1 does not give into the noun table. It removes `pendingVerbAliasProblems` and the filter in `conforms()`: `problems == []`. `emptyTrash` stays for Trash T2.'
  timestamp: 2026-12-08T01:53:48.551538+00:00
- actor: claude-code
  id: 01m99pc6ewx3xqkpfhfvskkynr
  text: |-
    Brief change from the coordinator: pin Extras to 97e4e5f (K1), take trash verbs from makeCatalog(…, trash: true), drop pendingVerbAliasProblems.
    - Pinned: Package.resolved Extras d5228b8 -> 97e4e5f0c46140d012651b108f9ab1615cafe25b; `swift package resolve` moved no other package.
    - K1 also gives tag:[label], untag:[unlabel] and restore:[untrash, putBack]. So Kanban adds only complete:[done, finish, close] and undelete/unarchive/recover after the shared restore aliases.
    - NounAliasTable.Search is still internal at 97e4e5f; FieldAliases reads the shared table's Query.tasks / Query.searchTasks arguments and rootFields instead.
    - 97e4e5f changed ListPaging.page (new `list: PageList` param) and PageCursor(list:). Kanban did not compile (TaskTimeline.swift). Adapted: Kanban's own PageList struct removed; an extension of Extras' PageList with init(kind:parts:); the key prefix in order values removed (the shared check replaces it); TaskTimeline cursor passes list.key.
    - Lost the first RED run output (piped through head, and the build failed anyway on the paging change).
  timestamp: 2026-12-08T02:05:29.948873+00:00
- actor: claude-code
  id: 01m99tavbzmk3czbv26zhzb7bw
  text: |-
    ### implement — stuck
    - evidence: filtered runs `/tmp/sah-build swift test --filter "TaskPageTests|KanbanOperationToolTests|TaskNounTests|NameMatcherTests|AliasTableTests|TrashTests|NameRewriteTests|TaskTimelineTests"`. All pass except one: TaskPageTests "The root field searchTasks passes the page check of the toolkit" -> problem text: "The cursor of a page sent to searchTasks with another board gave the codes [], not INVALID_CURSOR."
    - cause: Extras 97e4e5f's GraphQLPageConformance now sends the cursor of a list to the same field with another value of each argument (here `board`). The search cursor is the registry's SearchCursor, whose fingerprint holds only the query and the filter, not the board. So a search cursor of board A runs on board B. Fixing it needs a decision on the search cursor form (for example: wrap the registry cursor in the shared PageCursor with a PageList(kind: search, parts: [boardKey]), or a registry change). Not decided, so I stopped.
    - the catalog check (conforms) gives problems == [] with makeCatalog(…, trash: true); it did NOT ask for emptyTrash.
    - other fallout of the pin, fixed: ListPaging.page needs `list:` (Kanban PageList -> extension of the shared PageList); the page check needs otherValues/otherLists (tests give them; a key reader gives the other board its own key); the two cut-page tool tests derived their room from the old, longer cursor (now derived from the page of one task).
    - nothing committed: the tree is not green. Full run not done.
    - next: a person decides the board in the search cursor; then fix, run the full suite once, commit and push lane/F.
  timestamp: 2026-12-08T03:14:40.127613+00:00
- actor: claude-code
  id: 01m99thrmmc5vmmc2xm15djz56
  text: |-
    ### implement — changed
    - decision of the coordinator: the registry fixes the search cursor (`search(list:)`); Kanban does not wrap it. Until then the `searchTasks`-with-another-board part of the page check is in `withKnownIssue` (TaskPageTests.rootSearchConforms), which fails when the registry fix makes it pass.
    - evidence: full run `/tmp/sah-build swift test`: "Test run with 2099 tests in 181 suites passed after 65.568 seconds with 1 known issue." No warning in the sources.
    - next: commit on lane/F and push; then /review.
  timestamp: 2026-12-08T03:18:26.708130+00:00
- actor: claude-code
  id: 01m99tj8s69q81xvzsntqb13e5
  text: |-
    ### commit — changed
    - evidence: 814b4ce on lane/F, pushed to origin/lane/F.
    - next: /review.
  timestamp: 2026-12-08T03:18:43.238477+00:00
- actor: claude-code
  id: 01m99v06056xdf3sjxttvb7c1r
  text: |-
    ### review — findings
    - evidence: `review sha 694d1d0..7d53876` (engine 1 finding, 2 refuted) + a check by hand of each changed line in the worktree lane/F. 4 findings: KanbanNameRules.swift:32 (reuse), KanbanNameRules.swift:32 (`putBack` dead verb synonym), TaskNounTests.swift:162 (no tests for untrash*/putBackTask), README.md:467 + Documentation/kanban/SKILL.md:319 (INVALID_CURSOR text vs the known issue).
    - checked clean: each old alias reaches the same mutation; page aliases are the same sets; no list key, alias string or trash verb line of Extras stays; each cross-list cursor test still gives INVALID_CURSOR; root `tasks` and `board { tasks }` keep one PageList; an old cursor (version 1) is refused by PageCursor(parsing:); withKnownIssue covers only the "with another board" problem and fails when it passes; the two cut tests take their room from the page of one task.
    - next: fix the 4 findings on lane/F, then /review again.
  timestamp: 2026-12-08T03:26:19.141606+00:00
- actor: claude-code
  id: 01m99vrag7svgkgskkdqk8a78z
  text: |-
    Review findings fixed (on top of 7d53876):
    1. reuse: one helper `KanbanVerbs.verbMap(of:)` builds both `synonyms` and `trashSynonyms`.
    2. putBack: the helper keeps only aliases of one word (`isOneWord`), so `putBack` is not a verb synonym; `putBackTask` stays as the shared root field alias. Doc comment and divergence §38 say the same. Tests: verbSynonyms["putBack"] == nil (RED then GREEN), putBackColumn gives no mutation, putBackTask gives restoreTask.
    3. tests: `untrash` in TaskNounTests.verbAliases; NameMatcherTests untrashTask, putBackTask, untrashColumn/Comment/Tag/Actor; TrashTests execution for untrashTask, putBackTask, untrashTasks, and untrashColumn/Comment/Tag/Actor (setup moved into one helper addOtherNodes).
    4. docs: README pages paragraph and SKILL.md Pages name the known issue of the searchTasks cursor across boards.
    Filtered: 79 tests in 4 suites passed.
  timestamp: 2026-12-08T03:39:30.183164+00:00
- actor: claude-code
  id: 01m99w0ht5f5g912pt86vqh3wx
  text: |-
    ### implement — changed
    - evidence: full run `/tmp/sah-build swift test`: "Test run with 2079 tests in 177 suites passed after 60.397 seconds with 1 known issue." All 4 review findings ticked.
    - next: commit on lane/F and push.
  timestamp: 2026-12-08T03:43:59.813674+00:00
- actor: claude-code
  id: 01m99w0vfwk94v653ywha30bgn
  text: |-
    ### commit — changed
    - evidence: 9b7b4c8 on lane/F (on top of 7d53876), pushed.
    - next: /review.
  timestamp: 2026-12-08T03:44:09.724979+00:00
- actor: claude-code
  id: 01m99w1nxcvs0c7h10mc213acs
  text: |-
    ### commit — changed
    - evidence: on main at 9b7b4c8, a fast-forward from 694d1d0: 7d53876 (the noun table and the page aliases of Extras K1, with no list key of Kanban's own; Extras pin 97e4e5f) + 9b7b4c8 (the 4 findings of its review, all ticked).
    - full run at 9b7b4c8: 2079 tests in 177 suites passed, 1 known issue: the `searchTasks` cursor of another board, until the registry adds `search(list:)`.
    - This lane also did lane E's code part (Extras `PageList`); `lane/pages-8` is dropped.
    - next: done.
  timestamp: 2026-12-08T03:44:36.780823+00:00
position_column: done
position_ordinal: ffe280
title: The verb aliases into the noun table, and the shared page aliases
---
Lane F (coordinator, 2026-12-07), after Trash T1 (on main at 1bf7c36).

1. Move the verbs `label`, `unlabel`, `done`, `finish`, `close`, `restore`, `unarchive` and `recover` from `Sources/FoundationModelsKanban/GraphQL/KanbanNameRules.swift` into the noun table (`KanbanNoun.swift`, the `NounAliasTable` of Extras). One place gives each alias; no copy stays in the name rules. Keep each alias that reaches a mutation today reaching the same mutation; T1 already made `restore` a verb and `undelete`/`unarchive`/`recover` its aliases, so check what is left.
2. `FieldAliases.swift`: use the shared constants of Extras, `NounAliasTable.Search.limit` and `NounAliasTable.Search.cursor` (Extras `Aliases/NounAliasTable+Search.swift`, in the pinned d5228b8), for `first ← limit` and `after ← cursor`, in place of our own strings.
3. No pin change.
4. When Extras K1 lands (`makeCatalog(…, trash: true)`), the trash verbs move to it. That is NOT part of this card; see ^36r4bnk.
#contract

## Review Findings (2026-12-07 21:22)

> Scope: `review sha 694d1d0..7d53876` (commit 7d53876 on `lane/F`, worktree FoundationModelsKanban-lanes/F) — the diffs only. The engine ran in the main checkout; each file:line below is checked against the worktree. The last three items come from the check by hand of the changed lines.

- [x] `Sources/FoundationModelsKanban/GraphQL/KanbanNameRules.swift:32` `reuse/reuse` — The new `KanbanVerbs.synonyms` inverts the `verbs` map of the noun table `KanbanNoun.task` into an alias-to-verb dictionary with `Dictionary(uniqueKeysWithValues:)` over `flatMap`. The same file already builds that inversion for the Trash verb in `trashSynonyms` (lines 43-47), from the same `KanbanNoun.task.verbs` table, with the same `Dictionary(uniqueKeysWithValues:)` shape. Two copies of one capability, both reading the noun table, can drift apart when one gains a fix or a guard. Extract one private helper that takes a list of verbs and returns the alias-to-verb map, for example `aliasMap(of verbs: [String], in noun: NounAliasTable) -> [String: String]`. Build `synonyms` and `trashSynonyms` from it. If `trashSynonyms` is kept as is, the helper can still serve the new code, which keeps one implementation of the inversion.
- [x] `Sources/FoundationModelsKanban/GraphQL/KanbanNameRules.swift:32` `hand/correctness` — `synonyms` puts `putBack` → `restore` in `verbSynonyms` (from the shared aliases of `restore`). The name matcher of Extras reads only the first word of a mutation name as its verb (`NameMatcher.canonicalVerb(of:before:rules:)` gets `order.prefix(1)`), so the key `putBack` is never reached: `putBackColumn` gives no mutation. The doc comment (lines 28-30) says each alias of the table verbs gives that verb, and `divergence.md:1449` says `putBack` is not a verb synonym; the code and the two texts disagree. Leave out each alias of more than one word when the synonyms are built (or state it in the comment), and add a test that `putBackColumn` gives no mutation and `putBackTask` gives `restoreTask`.
- [x] `Tests/FoundationModelsKanbanTests/GraphQL/TaskNounTests.swift:162` `hand/tests` — The change makes new names reach a restore, and no test covers them: `untrashTask`, `untrashTasks`, `putBackTask` (root field alias of the shared table), and `untrashColumn`, `untrashComment`, `untrashTag`, `untrashActor` (the global verb synonym `untrash` that `KanbanVerbs.synonyms` now derives). `verbAliases` here has no `untrash`, and `NameMatcherTests` (restore synonyms of each noun) and `TrashTests.restoreTaskNames` / `restoreTasksNames` were not changed. `divergence.md:1449` and `README.md:483-484` state these names. Add them to the name tests and to the execution tests of the Trash.
- [x] `README.md:467` and `Documentation/kanban/SKILL.md:319` `hand/docs` — Both say that a cursor of another list gives `INVALID_CURSOR`, with no exception. This change records the known issue that a `searchTasks` cursor of one board runs on another board and gives no error (`divergence.md` §38, `TaskPageTests.rootSearchConforms`). The two docs must tell what really happens until the registry adds `search(list:)`: name the exception, or point to §38.