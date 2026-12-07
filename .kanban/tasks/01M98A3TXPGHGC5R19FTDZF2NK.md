---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98nnehfpq45qx2j9478wwmx
  text: |-
    ## Review Findings (2026-12-07 10:16) — review sha c208f01~1..c208f01

    Scope: the diffs of commit c208f01 only. Engine counts: 7 findings, 7 confirmed, 9 refuted. The 7 engine findings are on card 2 (^zrrc21j). This card holds the findings below.

    ### Findings of the reviewer (checked against the source)

    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanTool.swift:70` — The tool description says "Each list gives a page of 10 items: items and nextCursor." This is not true. Only `tasks` (of the board, the root, a column, an actor, a tag), `searchTasks`, `history` and `Task.timeline` give pages. `Board.columns`, `Board.actors`, `Board.tags`, `Task.comments`, `Task.dependsOn`, `Task.blockedBy` and `Task.tags` are still plain lists (see `Tests/Fixtures/kanban.graphql`). Failing scenario: a model reads the description and sends `{ board { columns { items { name } } } }`. The endpoint gives a GraphQL error, because `Column` has no field `items`. The same false sentence is in `README.md:443` ("Each list and each search gives a page of 10 items") and in `Documentation/kanban/SKILL.md:301`. Correction: name the fields that give a page, in all three texts.
    - [ ] `README.md:448` — The README and `Documentation/kanban/SKILL.md:301` say "A cursor that is not a cursor of the list gives `INVALID_CURSOR`." This is not true for the cursor of a different list. A `history` cursor sent to `Task.timeline(after:)` or to `tasks(after:)` gives a page and no error (see the finding on `TaskPage.swift:35` on card 2). Failing scenario: `history(first: 1)` gives a `nextCursor`; `Task.timeline(after: <that cursor>)` gives the entries older than that transaction, with no error. Correction: make the code match the text (the fix of card 2), or change the text so that it tells the real behavior.
    - [ ] `Sources/FoundationModelsKanban/GraphQL/QueryResolvers.swift:453` — `searchTasks` does not validate `first` and `after` the same way as the other page fields. It copies the size rule of Extras (`arguments.first ?? ListPaging.defaultSize`, then `guard first >= 1`) in place of `PageRequest(size:cursor:)`, and it checks the size before it parses the query. Each other page field (`tasks`, `history`, `Column/Actor/Tag.tasks`, `timeline`) parses the filter first and then calls `PageRequest`. Failing scenario: `searchTasks(query: "&&", first: 0)` gives `INVALID_PAGE_SIZE`, but `tasks(filter: "&&", first: 0)` and `history(filter: "&&", first: 0)` give `INVALID_FILTER`. The same two wrong arguments give two different codes on two lists of one noun. Correction: read the size through the toolkit (`PageRequest`) and use one order of checks on each page field.
    - [ ] `Tests/FoundationModelsKanbanTests/GraphQL/TaskPageTests.swift:107` — `Actor.tasks` and `Tag.tasks` have no page test. `listGivesPagesOfTen` runs only `Board.tasks` and `Column.tasks`, and `pageErrors` (`TaskPageTests.swift:231`) runs only `tasks`, `searchTasks`, `history`, `Column.tasks` and `Task.timeline`. The card asks that `Column.tasks`, `Actor.tasks` and `Tag.tasks` give `TaskPage(filter, first, after)`. Failing scenario: if `TaskHolderObject.tasks` gave the page of `Board.tasks` for an actor (the scope dropped), or ignored `after` for a tag, each test still passes: `QueryResolverTests.columnActorAndTagListTheirTasks` reads one task with no `first` and no `after`. Add `(["actor", "tasks"], …)` and `(["tag", "tasks"], …)` rows (with 11 tasks assigned or tagged) to `listGivesPagesOfTen` and to `pageErrors`.

    ### Checked with no finding

    - History order: `groupedByTransaction` sorts the transactions by ULID, one `Change` for each txn, and `changes.reversed()` gives newest first. `Change.pageOrder` is descending on `txn.text`, and the id is the same text, so the list is in the order of the keyset. `since` stays the lower limit.
    - Timeline order: `timelineEntries` sorts the txns with `ULID >` and keeps the index ascending inside a txn. `pageID` is `<txn>:<16 hex of UInt64.max - index>`, so a descending id is an ascending index. The `assert` of `ListPaging.page` runs in each timeline test with a txn of two entries.
    - `unknownKeys` of `TaskPage` reads `view.allTasks` with the filter only. This is the same base as the `unknownKeys` of `searchTasks` (`TaskSearch.update` indexes `view.allTasks`), and the field text says "no task has", so it is consistent.
    - The tests whose intent changed are correct for the new contract: `timelineAfterRejectsTransaction` (a txn text gives `INVALID_CURSOR`), `timelineNegativeFirstGivesPageSizeError`, `QueryResolverTests.unknownCursorGivesAnError` (now checks the code), `TaskSearchTests` (`INVALID_TASK` to `INVALID_PAGE_SIZE`). `withCursorsDecoded` is needed at Extras 4f2922f, because there `PageCursor.text` did not sort the JSON keys (Extras aefc6ee added `.sortedKeys` later).

    ### review — findings
    - evidence: review sha c208f01~1..c208f01; 4 reviewer findings on this card (4 open): KanbanTool.swift:70 (with README.md:443, SKILL.md:301), README.md:448 (with SKILL.md:301), QueryResolvers.swift:453, TaskPageTests.swift:107 (with TaskPageTests.swift:231)
    - next: the card is in `done` by mistake; a person moves it back so the findings get done.
  timestamp: 2026-12-07T16:33:50.127299+00:00
- actor: claude-code
  id: 01m98qqernjp4fwt2w2wbwda0q
  text: |-
    ### review fixes — result for each finding of the review of c208f01
    - [x] `KanbanTool.swift:70`, `README.md:443` and `SKILL.md:301` said "each list gives a page": FIXED. The texts now name the lists that are pages: `tasks` (also of a column, an actor and a tag), `searchTasks`, `history` and `Task.timeline`. They also say that `columns`, `actors` and `tags` are plain lists. Card 8 changes those lists later.
    - [x] `README.md:448` and `SKILL.md:301`, the `INVALID_CURSOR` text was false for a cursor of another list: FIXED.
      - The code now refuses such a cursor (the `PageList` key; see ^zrrc21j).
      - The texts say: "also a cursor of another list or of another filter".
    - [x] `QueryResolvers.swift:453`, `searchTasks` checked the size before the query, and copied the size rule: FIXED.
      - It now reads the query and the filter first, then the size through `PageRequest(size:cursor: nil)`. The cursor of a search stays the cursor of the registry.
      - Test `searchReadsQueryFirst`: `searchTasks(query: "&&", first: 0)` gives `INVALID_QUERY`, and `tasks(filter: "&&", first: 0)` gives `INVALID_FILTER`.
    - [x] `TaskPageTests.swift:107/231`, `Actor.tasks` and `Tag.tasks` had no page tests: FIXED.
      - Each added task now has the tag `paged` and the assignee `alice`.
      - `smallPagesGiveWholeList` walks pages of 3 over `tasks`, `Column.tasks`, `Actor.tasks`, `Tag.tasks` and `history`.
      - `pageErrors` covers `Actor.tasks` and `Tag.tasks`.
      - The fixture adds each task in its own document, so that the history has more than one page.
    - Evidence: full run, 2041 tests in 178 suites passed (`/tmp/sah-build swift test`).
  timestamp: 2026-12-07T17:09:53.045805+00:00
- actor: claude-code
  id: 01m98r5ht0wydv1aer7je2axqc
  text: |-
    ## Review Findings (2026-12-07 11:10) — review sha 26d18d4~1..26d18d4

    Scope: the diffs of commit 26d18d4 only. Engine counts: 1 finding, 1 confirmed, 3 refuted (the engine finding is on ^zrrc21j). README.md and SKILL.md had no validator, so the reviewer read them. This card holds 1 reviewer finding.

    ### Findings of the reviewer (checked against the source)

    - [ ] `Sources/FoundationModelsKanban/Tool/KanbanTool.swift:70` — The tool text says "A task list, a search, history, and timeline give a page of 10 items: items and nextCursor." `README.md:443` says "A list of tasks, a search, `history`, and `Task.timeline` give a page of 10 items". This is not true for each list of tasks: `Task.dependsOn: [Task!]!` and `Task.blockedBy: [Task!]!` are lists of tasks and plain lists (`Tests/Fixtures/kanban.graphql`). The README then says that only "`columns`, `actors`, and `tags` are plain lists", but `Task.comments`, `Task.tags`, `Task.dependsOn`, and `Task.blockedBy` are plain lists too. The fix comment says "The texts now name the lists that are pages: `tasks` …", but only SKILL.md names the field `tasks`. Failing scenario: a model reads "a task list gives a page" and sends `{ board { task(id: "…") { dependsOn { items { id } } } } }`. The endpoint gives a GraphQL error, because `Task` has no field `items`. Correction: in the tool text and in the README, name the fields that give a page (`tasks`, also of a column, an actor, and a tag; `searchTasks`; `history`; `Task.timeline`), as SKILL.md does, and say that each other list is a plain list.

    ### Checked with no finding

    - `searchTasks` (`QueryResolvers.swift:452`): it parses the query, then the filter, then the size through `PageRequest(size:cursor: nil)`. The `do`/`catch` gives `KanbanError.page(PageError)`; the build at 26d18d4 is complete (`/tmp/sah-build swift build`), so the inferred error type of the `do` body is `PageError`. A bad cursor stays the check of `TaskSearch.page` (`SearchCursor`). `searchReadsQueryFirst` proves `INVALID_QUERY` and `INVALID_FILTER` before `INVALID_PAGE_SIZE`.
    - `findTasks` alias (`FieldAliases.swift:213`): `Board` had no `byType` entry before, and no other field or alias of `Board` is named `findTasks`. The argument aliases are on the coordinate `Board.searchTasks`. `findTasksIsSearch` runs both the board and the root form with no error and a page, and `NameMatcherTests` gives `findTasks` → `searchTasks` and no match for `findColumn` and `findBoards`. The full suite (with the conformance tests) passed in the fix comment.
    - `Actor.tasks` and `Tag.tasks`: `smallPagesGiveWholeList` walks pages of 3 over each one, and `pageErrors` covers each one.
    - SKILL.md Pages text: it names the fields that give a page, and the `INVALID_CURSOR` text matches the code.

    ### review — findings
    - evidence: review sha 26d18d4~1..26d18d4; 1 open on this card: KanbanTool.swift:70 (with README.md:443)
    - next: the implementer corrects the finding; the card stays in `review`.
  timestamp: 2026-12-07T17:17:34.912709+00:00
- actor: claude-code
  id: 01m98rgwdwgngtp6hm9w6sm5z3
  text: |-
    ### review of 26d18d4 — the 1 finding fixed in 22d8c66
    - [x] `KanbanTool.swift:70` and `README.md:443` said "a list of tasks gives a page", but `dependsOn` and `blockedBy` are plain lists of tasks. The tool text, README and SKILL.md now name the fields that give a page: the `tasks` fields (of the board, a column, an actor and a tag), `searchTasks`, `history` and `Task.timeline`. They say that each other list is a plain list, for example `columns`, `actors`, `tags`, and the `comments`, `tags`, `dependsOn` and `blockedBy` of a task.
    - Evidence: full run, 2043 tests in 178 suites passed. Pushed 22d8c66.

    ### commit — changed
    - evidence: c208f01, caa1cf7, 26d18d4, 22d8c66 on origin/main
    - next: done
  timestamp: 2026-12-07T17:23:46.236684+00:00
position_column: done
position_ordinal: ffdd80
title: 'Endpoint pages: searchTasks, Column/Actor/Tag.tasks, history and timeline in pages of 10'
---
Card 4 of the accepted design of the task operations (coordinator, 2026-12-07). Audit facts: ^g9wkhsx. It waits for the Extras page type (see card 2).

- `searchTasks`: `first` is optional, with the default of `ListPaging.defaultSize`.
- `Column.tasks`, `Actor.tasks` and `Tag.tasks` are lists of the noun `task`: they give `TaskPage(filter, first, after)`.
- `Board.history` gives `ChangePage(filter, since, first, after)`, newest first; `after` gives the older changes, and `since` stays the lower limit.
- `Task.timeline` gives `TimelinePage(first, after)`.
- KanbanViewKit must change in the same cutover: the `Board` query reads `columns { tasks { items … } nextCursor }` and follows the cursor or sends its own count; `Task.timeline` reads `items` and `nextCursor`.

#contract