---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ddm9pkd1a7xf7w51m4pys7
  text: |-
    Research (lane/unload, rebased on 54dd0cf5). Design:
    - The host keeps a set of holders (session views, by ObjectIdentifier) for each engine object. The lookups engine(ofSessionBoardAt:) / relatedEngine(...) add the holder in the same actor turn as the table lookup, so no unload can come between the lookup and the hold. After a wait for a load task, the host checks that the engine is still the loaded one; else it looks up again (a new load).
    - A view holds its current board and each related board (relatedBoards) from its first use until close(). Hold == registered: close() releases; a later call or subscription of the view holds again until the next close. close() ends the subscriptions of the view, so an open subscription always is in a holding view.
    - In-flight work: the view counts its running work (calls through runningOnBoard, and publish rounds). A close during work releases when the last work ends. Each write runs inside a call, so no write is in flight on an engine whose holder set is empty.
    - Unload (holder set empty and engine is the loaded one): in ONE actor turn the engine leaves `engines` and its bareBoardWatches entry; then the watches stop. A new session after that turn loads a new engine. The engine stops with stop(), not end(): a release can come inside a serial gate (publish round), and end() waits for the consumer task that can wait for that gate (deadlock).
    - Kept as is: place watches, knownFolders (path-ref records), unloadableBoards, boardChanges(inFolder:) feeds (own watcher, stops at the stream end) -- they are not per engine.
    - Old test closeOfViewKeepsBoard asserted the old behavior (stays loaded after the last view); replaced by BoardUnloadTests.
  timestamp: 2026-12-09T12:49:35.955845+00:00
- actor: claude-code
  id: 01m9drry82nj9fbq93em5skzsm
  text: 'Full remote run of 65a1515d on 0d432e23 HUNG (log silent from 08:13; six concurrent-load tests never ended) and had 2 failures. Cause of the hang (my defect): a second caller that waited for a load task saw the slot still `.loading` after the task ended, and its loop awaited the ended task again with no suspension, so the starter never ran to store `.loaded` (livelock). Fix: loadedEngine(of:identifiedBy:) -- the first caller that resumes after the end of the task stores the engine. The 2 failures were tests of the old rule: KanbanGraphTests.boardStaysInMemory (now: a call after close() loads the board again and reads the later write) and ChangeLogRestartTests.writeKeepsLogOfUnchangedBoard (now holds the board with HostFixture.testHolder so it stays loaded with no view). Full run again locally with /tmp/sah-build-first.'
  timestamp: 2026-12-09T16:04:22.402960+00:00
- actor: claude-code
  id: 01m9ds9waj7b3dap8encdgw73r
  text: |-
    ### implement — changed
    - evidence: lane/unload 65a1515d + bec066dc on 0d432e23, pushed. Full suite (local, /tmp/sah-build-first swift test): "✔ Test run with 2181 tests in 186 suites passed after 88.601 seconds." /tmp/sah-build swift build --build-tests: Build complete. N-board test (3 git + 3 bare): watched folders 0 at start, 7 open, 7 after close before the change; 0 after close with the change. Files: KanbanHost.swift, KanbanGraph.swift, BoardEngine.swift, SessionFeeds.swift, BoardUnloadTests.swift (new), KanbanHostTests, KanbanGraphTests, ChangeLogRestartTests, CollectBoardsTests, ReplacedRepoTests, ChangeCursorTests, SearchReadinessTests, README.md, divergence.md.
    - note: divergence.md held the user's hard rule "A board does not unload when its last session closes"; this card replaces it (marked replaced, with the TestudoApp evidence).
    - next: /review; then send the commit to TestudoApp (its StubKanbanHandler closes its graph in deinit).
  timestamp: 2026-12-09T16:13:37.490861+00:00
- actor: claude-code
  id: 01m9dsr2wqcqdr8twf42cc41wk
  text: |-
    ### review — findings
    - evidence: `review sha 0d432e23..bec066dc` with root kbunload worktree (lane/unload). 21 validator runs, 1 confirmed, 1 refuted. 1 finding: Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift:33 (reuse/reuse).
    - scope note: the range `0d432e23..HEAD` gave 0 files. The engine found HEAD in the main tree, not in the worktree. Thus the review uses the tip sha bec066dc.
    - scope note: five code-hygiene tool rules (disallowed-constructs, function-length, idioms, magic-numbers, missing-docs) did not find BoardUnloadTests.swift. These scripts ran in the main tree, where this new file does not exist. They did not examine that file.
    - concurrency: the swift validator (its concurrency rule included) and the completeness validator examined the KanbanHost, KanbanGraph, BoardEngine and SessionFeeds changes. They gave no concurrency finding.
    - next: make one shared quiet-watcher host helper, and use it in BoardUnloadTests and CollectBoardsTests. Then do the review again.
  timestamp: 2026-12-09T16:21:22.967549+00:00
position_column: review
position_ordinal: '80'
title: A board unloads, with its watches, when its last session view closes
---
Defect from TestudoApp (2026-12-09), with evidence: `KanbanHost.shared` keeps every board it loads, and its watches, until the process ends (KanbanHost.swift:16-17; :458 `engines[identity] = .loaded(engine)`; removals only on a failed load :466, a moved folder `retire` :504, or the process-wide `close()` :1257). Each board keeps its BoardWatcher on `.kanban/` (BoardEngine.swift:247) and, for a board outside git, a `watchGitInit` watch of its parent folder (KanbanHost.swift:1040, `bareBoardWatches`). `KanbanGraph.close()` (KanbanGraph.swift:379) only unregisters the view. Measured in the app's root run (3364 tests): live graphs ≤ 53, but the host's watched folders climb in a line 11 → 266 → 378 → 655 → 756 (362 boards, ~2 folders each), never removed; with FSEvents' per-parent directory descriptors this reaches ~20,000 descriptors and a stdio MCP spawn fails (EMFILE above OPEN_MAX 10,240). The real app grows the same way over a long day.
Do: a board unloads (its engine leaves `engines`, its BoardWatcher and bare-board/git-init watch stop) when the last session view that holds it closes. Count the views of each engine (also the views that hold it as a RELATED board through cross-board refs, if a view keeps related engines). A board that a change feed (`boardChanges`/subscription) still uses stays until that feed ends. A board with a write in flight unloads after the write. A test: open and close N boards (with and without git) and find the host's watched-folder count (watchedFolderChanges / the fake's started paths) back at its start; a test that a second view of the same board keeps it loaded until both close; and that a reopened board loads again. Then send the commit to TestudoApp (its StubKanbanHandler then closes its graph in deinit).

## Review Findings (2026-12-09 10:15)

> Scope: `review sha 0d432e23..bec066dc` — reviewed the diffs only — lines this change added or modified. 12 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift, so its declarations are unread

- [ ] `Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift:33` `reuse/reuse` — `makeCountingGitHost` rebuilds the same `HostFixture.makeHost(...)` call with the quiet folder watcher that `CollectBoardsTests.makeQuietHost` already builds. It differs only by the `mintingFrom:` argument. Two copies of the quiet-watcher host setup will drift apart when the fixture changes. Extend `HostFixture.makeHost` or the quiet helper with an optional `mintingFrom` parameter, or move the quiet-watcher host into one shared helper. Then `makeCountingGitHost` and `makeQuietHost` both call it with their own arguments.
