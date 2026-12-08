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