---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m99jb3bvcen5tr9krgnrw1w0
  text: |-
    ### Measure of the second read (for the coordinator). No schema change.

    **Sizes.** I used the largest board of the user, `swissarmyhammer/.kanban`: 4 columns, 11 actors, 140 tags and 2972 tasks. This engine refuses that board (INCOMPATIBLE_BOARD, the old sah format), so I made a board with the same sizes. I used the real tag names and actor ids, which I read only. The adds gave 4 columns, 11 actors, 135 tags (the add refused 5 names) and 8 virtual tags (a fixed set). 135 and 140 both give 14 pages of 10, so the round-trip counts are the same. There are 34 boards under ~/github/swissarmyhammer, so a page of 10 for `Query.boards` gives 4 pages, which is 3 more round trips.

    **Method.** I used a scratch Swift Testing test in lane E, which I did not commit. It counts engine calls with `CallRecorder` and records the bytes of the documents and the responses. Times are the median of 7 warm runs (ContinuousClock), in process, with no transport.

    **Today: one query** `board { columns{id name order} actors{id name} tags{id name color} virtualTags{name color description} }`
    - 1 engine call, 1 round trip
    - the document is 120 bytes and the response is 13,150 bytes
    - median time 10.0 ms; a bare `{ board { key } }` takes 1.6 ms

    **Pages of 10, following nextCursor**
    | list | n | pages | extra round trips | whole-list request alone |
    |---|---|---|---|---|
    | columns | 4 | 1 | 0 | 2.6 ms, 306 B |
    | actors | 11 | 2 | 1 | 2.3 ms, 821 B |
    | tags | 135 (140) | 14 | 13 | 6.9 ms, 11,144 B |
    | virtualTags | 8 | 1 | 0 | 2.3 ms, 939 B |
    - Extra round trips: 14 when each list follows its own cursor (1 + 13), or 13 when one request per round puts the next page of each list in aliases (the number of pages of the longest list, minus 1). In all: 15 or 14 requests, not 1.
    - Engine calls: 1 becomes 14 or 15.
    - Engine time per extra request: between 1.6 ms (the fixed cost of a request) and 6.9 ms (a page request makes the whole list, then cuts it). That gives about 21 to 90 ms more, against 10 ms today, before any cost of transport or of a model turn for each round trip.
    - Bytes: each extra page sends a cursor of about 190 to 210 bytes in the request and gets one back in the response, plus the document and the page envelope. That is about 400 to 550 bytes for each extra request, so about 6 to 8 KB more on a view of 13 KB (about +50 to +60 %).

    **The load on the machine.** The times are from a shared machine with 30 cores. The load averages during the runs were 19 to 30 (at 18:54: 19.4 / 29.6 / 30.8), and three build slots were in use. Use the counts (round trips, engine calls, bytes) as the result. The times are only a scale.
  timestamp: 2026-12-08T00:54:59.707911+00:00
- actor: claude-code
  id: 01m99tc6akcexppte2bhe01gy8
  text: '2026-12-08: the measurement for this card is in the comment above, and the coordinator has it. Lane E''s code part (Extras `PageList` in place of our own list key) is now in lane F (^k2df97n): the Extras pin 97e4e5f made `list:` required, so lane F did it. The branch `lane/pages-8` is dropped. The search cursor defect that the shared check found is marked as a known issue in lane F, until the registry adds `search(list:)`. This card waits for the coordinator''s decision on the pages of these lists.'
  timestamp: 2026-12-08T03:15:24.115479+00:00
- actor: claude-code
  id: 01m9ap6ygxm3ftezxb8jq800kg
  text: '2026-12-08, the user''s decision (through the coordinator): "remember pagination is a parameter and should be standardized. ten was suggested as a default, not a fixed number so agents can ask for more." So these lists ARE pages with the one standard page parameters (Extras PageRequest: first, after), default ten; a caller that needs the whole list asks a larger size in one call. Shared page code and check only; no maximum of our own. Built in lane/pages8 (worktree FoundationModelsKanban-lanes/pages8). Send KanbanViewKit the SDL lines when it is on main.'
  timestamp: 2026-12-08T11:21:52.413431+00:00
- actor: claude-code
  id: 01m9aypz6t083j06zmp6sfbmgt
  text: |-
    Lane pages8 (worktree FoundationModelsKanban-lanes/pages8): the six lists are pages now (RED then GREEN on the new BoardListPageTests and BoardsPageTests, 8 tests). Discoveries:
    - The shared code has no maximum size: `PageRequest.init(size:cursor:)` checks only `size >= 1` (Extras ListPaging.swift, PageRequest; its doc says "There is no largest size").
    - `GraphQLPageConformance` checks only root query fields. For Board.columns/actors/tags the test wraps the engine in `BoardFieldEndpoint` (test target), which sends the field inside `board { }`.
    - `GraphQLPageConformance` needs 11 items, and there are only 8 virtual tags (a fixed set). So the shared check cannot run on Board.virtualTags; it has its own tests (default page, pages of 3 to the end, errors, cursor of another list).
    - `Page` of Extras has no public init and no map, so the item of a page must be the GraphQL item itself. checkLinks can hold the same link two times (one URL two times in a body), so `LinkCheck` got an `occurrence` count, and the page id is that count after the order text.
    - `BoardKey(rootCommit:)` keeps only 12 digits, so the board fixture takes the end of the folder name (a UUID) as the key.
    - `Query.boards` checks the cursor before the scan, so a cursor of another list (for example from the page check of `tasks`) costs no scan of the folder of the test folders.
  timestamp: 2026-12-08T13:50:26.010773+00:00
position_column: doing
position_ordinal: '8180'
title: Pages for Board.columns, actors, tags, virtualTags, Query.boards and checkLinks
---
Card 8 of the design of the task operations. After the cutover, not in it (coordinator, 2026-12-07). These are lists, so the page rule applies, but a board view needs them all. First measure the cost of the second read for each view, and give it to the coordinator.

#contract