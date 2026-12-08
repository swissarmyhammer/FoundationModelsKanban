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
position_column: doing
position_ordinal: '8180'
title: The verb aliases into the noun table, and the shared page aliases
---
Lane F (coordinator, 2026-12-07), after Trash T1 (on main at 1bf7c36).

1. Move the verbs `label`, `unlabel`, `done`, `finish`, `close`, `restore`, `unarchive` and `recover` from `Sources/FoundationModelsKanban/GraphQL/KanbanNameRules.swift` into the noun table (`KanbanNoun.swift`, the `NounAliasTable` of Extras). One place gives each alias; no copy stays in the name rules. Keep each alias that reaches a mutation today reaching the same mutation; T1 already made `restore` a verb and `undelete`/`unarchive`/`recover` its aliases, so check what is left.
2. `FieldAliases.swift`: use the shared constants of Extras, `NounAliasTable.Search.limit` and `NounAliasTable.Search.cursor` (Extras `Aliases/NounAliasTable+Search.swift`, in the pinned d5228b8), for `first ← limit` and `after ← cursor`, in place of our own strings.
3. No pin change.
4. When Extras K1 lands (`makeCatalog(…, trash: true)`), the trash verbs move to it. That is NOT part of this card; see ^36r4bnk.
#contract