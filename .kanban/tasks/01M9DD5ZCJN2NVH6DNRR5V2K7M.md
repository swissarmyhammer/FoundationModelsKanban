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
- actor: claude-code
  id: 01m9e26nz6mbs9mt664tjx0eye
  text: |-
    ### implement — changed
    - Reworked to the user's ruling of 2026-12-09 "Keep in memory, stop watching". The unload design (65a1515d, bec066dc) is gone: the lane is ONE commit 82d42651 on main 48c13d41, pushed (force-with-lease after the squash).
    - Design: the host keeps the set of holder views of each engine. At no holder, the git-init watch and the .kanban/ BoardWatcher stop (stop, not end); the engine stays in `engines` with its live graph and its feed. At the next hold, BoardEngine.startWatching(in:) starts the watcher first, then compareEachFile() gives one compare batch (same as after a load): only changed/added/removed files are read. A change after the start gives its own batch; the apply reads only files whose signature differs, so no loss and no double apply. Views defer their release until their last call/change round ends. The load code is as on main (the waiter-loop fix is not needed: no engine leaves the table now).
    - Evidence: full suite local /tmp/sah-build-first swift test: "✔ Test run with 2090 tests in 182 suites passed after 50.426 seconds."; /tmp/sah-build swift build --build-tests: "Build complete! (9.69 sec)". 6 boards (3 git + 3 bare): watched folders 0 -> 7 -> 0, no new load at the next open, the same engine object. Review finding done: HostFixture.makeQuietGitHost(mintingFrom:observingLoadsWith:) replaces CollectBoardsTests.makeQuietHost. divergence.md: the user's words stay; the ruling is beside them; README matches.
    - Note: the new tests UnheldBoardTests were written with the rework and not run red against the earlier lane commit separately.
    - next: /review
  timestamp: 2026-12-09T18:49:09.862732+00:00
- actor: claude-code
  id: 01m9e2qj3sn264nakzgzcv30xt
  text: |-
    ### review — findings
    - evidence: `review sha 48c13d41..82d42651` on commit 82d42651 (lane/unload). The engine gave 3 findings (3 confirmed, 8 refuted, 21 attempted, 0 failed). Five code-hygiene rules found no file at `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift`, because the tool reads the main checkout. Thus that file is not fully reviewed. The hand review gave 8 more items: KanbanHost.swift release/stopWatches (a hold during the stop gives a held board with no watcher), KanbanHost.swift hold (a failed start with a second holder), KanbanGraph.swift releaseBoards (a call during the release loop loses its hold), BoardEngine.swift startWatching (the first read after the reopen can be old), KanbanGraph.swift close (the view stays unregistered), UnheldBoardTests.swift (no test for a move or a replace while not held), divergence.md ("One watcher for each board" is now false), README.md (one line is not wrapped; the old-read case is not told).
    - checked, no finding: (e) the stop does not wait inside a serial gate. `stopWatching` and `stopWatches` use `BoardWatch.stop()`, not `end()`. A release at the end of a change round runs inside the gate of the batch, and that is safe. (b) The start comes before the compare. A change between them is not lost or applied two times. A release during the start is correct. (d) No engine leaves the table.
    - the item of 2026-12-09 10:15 stays open. The commit message says that `makeQuietGitHost` replaces `makeQuietHost`. The implementer must check that item.
    - next: the implementer corrects each open item on the card and makes a new commit. Then run `review sha` again with the new tip, from a checkout where the new test file is present.
  timestamp: 2026-12-09T18:58:22.969371+00:00
- actor: claude-code
  id: 01m9e6azeh0gckhgnbhz1y1eay
  text: |-
    ### implement — changed
    - evidence: lane/unload db9b193b on main bc2cf0d2, pushed. Full suite REMOTE: "✔ Test run with 2100 tests in 183 suites passed after 47.732 seconds."; local /tmp/sah-build swift build --build-tests: "Build complete! (7.84 sec)". All 13 review items ticked.
    - How each item is closed: holds are tokens (EngineHold in HeldEngine; a release lets go of its own hold only). The host keeps ONE watch control per engine (holds, isWatching, a chain of steps on the host actor); each start/stop is one step, read at run time, so a hold during a stop waits and then starts, and a failed start gives the error to its caller and leaves the watches stopped for the next step. close() and the deferred release are one path (releaseBoards: unregister + release of the taken holds; a call during it holds again and registers again). The first read after a reopen has the changes: the view applies the pending compare before it reads (under the gate with no gate held; inside the gate in a call; GateShortfall when a call lacks the gate; the watcher batch in a change round). A moved folder: the lookup retires an engine whose root lost the folder and loads at the new path. makeGitHost takes observingLoadsWith/watchingWith (makeQuietGitHost and CollectBoardsTests.makeQuietHost gone). UnheldBoardTests checked by hand for the five hygiene rules. divergence.md "One watcher for each board" bullet follows the ruling; README wrapped and tells the reopen.
    - Tests (UnheldBoardTests, gated, no time limits): hold during a stop (bare board), hold waiting for a failed start, call during the release of a close (watcher runs; view registered), changed/added outside git and in a repo, removed, moved, replaced; the reopen tests read with no wait.
    - Stopped: tasks bbz9mq2vs and bqq0k7ggv; the old hung run (task bzwdswgei) by its pids 51902/51776/51773; m3u1 pids 81510/79320 gone; stale busy.79320 removed.
    - next: /review
  timestamp: 2026-12-09T20:01:24.945976+00:00
- actor: claude-code
  id: 01m9e747xa4ba2adeexkafgbs0
  text: |-
    ### review — findings
    - evidence: `/tmp/sah-build swift build --build-tests` in the worktree: Build complete. `review sha bc2cf0d2..db9b193b`: 1 finding (1 confirmed, 0 refuted, 21 attempted). The five `code-hygiene` tool rules found no file for `UnheldBoardTests.swift`, because the tool reads the main checkout. The reviewer ran the five rule scripts by hand in the worktree on that file: zero findings. Hand review: 8 findings. The 13 items of the earlier rounds are fixed in the code, each with a test.
    - open: `UnheldBoardTests.swift:563` (CloseProbe Optional); `BoardEngine.startWatching(in:)` (close or retire during the start: a watcher stays); `KanbanGraph.runCall` (no compare for a board resolved in a change round); `KanbanGraph.relatedSessions(holding:)` (no compare and no gate request for a related board that a change round loaded); `KanbanHost.loadedCopies(withKey:)` (a paused engine at a moved or replaced path: a new repo can take the old key); `KanbanHost.queueStep` (ObjectIdentifier key can be used again after a retire); `reopenAfterChange` tests do not prove the order; `replacedFolderOpensNewBoard` does not prove that no task doubles; divergence.md and README.md.
    - next: correct each open item on the card, with its test. Then review again.
  timestamp: 2026-12-09T20:15:12.810283+00:00
- actor: claude-code
  id: 01m9e8sj75s41b2pd1pg04cfev
  text: |-
    ### implement — changed
    - evidence: lane/unload 17332c38 on main 319d2f49 (rebased; README conflict merged by hand), pushed. Full suite REMOTE: "✔ Test run with 2107 tests in 184 suites passed after 77.067 seconds."; local build --build-tests "Build complete! (5.19 sec)". 9 items of the 14:04 round ticked (22 of 22 in all).
    - (3)(4)(7): the compare is in ONE place now: the start step of the host chain runs BoardEngine.startWatching, which starts the watcher and then compares each file inside the gate of the board, before the hold returns. No caller holds that gate then (a start comes only after a time with no hold; calls and change rounds hold only gates of held engines). The per-path code (pending compare, GateShortfall path, RelatedLoadContext, waitingForCompare) is gone, and the restart gives no compareEachFile batch, so the quiet reopen tests can only pass through the hold's compare.
    - (2) startWatching checks the state again after the start; a close or retire during it stops the new watcher (tests with HeldStartFolderEvents holding the stream start). (5) loadedCopies(withKey:) retires an engine not at its root (test with a new repo at the old path). (6) controls, holds, and steps are keyed by BoardEngine.number, which the host gives at each load and never repeats. (8) replaced test: old repo has an extra task (absent), count 2, engineCount 1. (1) CloseProbe replaced by CallStartGate (no Optional): the test closes the view while the call waits at its start. (9) divergence ruling bullet names the change round and "before the first read"; README tells it for related boards too.
    - next: /review
  timestamp: 2026-12-09T20:44:20.069698+00:00
- actor: claude-code
  id: 01m9fygnjvefd92eaqmdd8zsfp
  text: |-
    ### state — in work, not stuck (2026-12-10)
    - Since 17332c38: rebased on main 9847ed15 (2f3b92d6), and the public host close for process exit added (3c2a5124, card ^tz2k7k4, ACPAgent 30w4z4s).
    - The full remote run of 3c2a5124 HUNG on m3u1 (pid 65077, ended by pid; dumps in /tmp/sah-shared/samples/kanban-m3u1-65077-*): UnheldBoardTests.retireDuringStartLeavesNoWatcher waits with no end in holdDuringHeldStart's gate. The lane fixes it (each gate wait gets a second end so a missed arrival FAILS; the real cause by reading). Its full remote run is going now.
    - Next: the third review of the whole lane, then the merge. The merge order is the coordinator's: lane/strictpins and lane/gate first, then this lane.
  timestamp: 2026-12-10T12:23:11.707843+00:00
- actor: claude-code
  id: 01m9fywrd2a2z1qqqmk1fhjc3c
  text: |-
    ### implement — stuck
    - lane/unload on main 9847ed15, pushed: 2f3b92d6 (unload/stop watching, Sonnet trailer), 3c2a5124 (public KanbanHost.close, ^tz2k7k4), e4a610c0 (test fix of the hang), 859ebec5 (two tests that called a view after its host closed).
    - Full run REMOTE of 2f3b92d6 alone: "✔ Test run with 2093 tests in 184 suites passed after 106.969 seconds."
    - Hang (m3u1 pid 65077, 40 min) — cause: at FolderWatch 72392472 a stop does not wait for the actor; the empty stream ends later on the actor queue. The restart of the watcher in holdDuringHeldStart came before that end, so FolderWatch watched the folder on the kept stream and started no new stream: the held start never arrived, and TestGate.waitForArrival (polls via EventLogTests.waitUntil, no end) never returned. Product correct. Fix: HeldStartFolderEvents records each stream end at a gate; the tests wait for it before they arm the held start (also the refused-start test). New AsyncGate (no poll): each arrival wait ends after FolderEventWait.timeLimit with GateArrivalMissed naming the gate; held stream start blocks at the FolderWatch TestGate entry; no EventLogTests.waitUntil in the suite. UnheldBoardTests+HostCloseTests locally: 27/27 passed.
    - Last full run REMOTE (859ebec5): "✘ Test run with 2097 tests in 185 suites failed after 104.507 seconds with 1 issue." — BoardWatcherTests.mergedLinesUpdateTaskAndHistory (not changed by this lane): the given file event of its task file brought no batch in 60 s. The suite alone locally: 14/14 passed. Not proven; possible cause: a given event during a stream change of the shared test watcher (FolderWatcher.testHosts) is dropped (FolderWatch 72392472 starts a new stream at stops when stale paths >= live paths). Not repeated (no repeat runs to find a flaky test). Needs a decision: a card for the shared-watcher event loss, or one more full run.
  timestamp: 2026-12-10T12:29:47.810670+00:00
- actor: claude-code
  id: 01m9g0pr867a1v2ecqkrnzfj28
  text: |-
    ### implement — changed
    - evidence: lane/unload c35b73f6 on main 757fde74 (rebased; KanbanGraph close doc and divergence.md merged by hand; host close is §53; commit message of ecbba7e5 says §53), pushed. Full suite REMOTE: "✔ Test run with 2105 tests in 186 suites passed after 61.087 seconds."; local build --build-tests "Build complete! (5.69 sec)".
    - Commits: 9e3bd29a keep in memory, stop watching (^r5v2k7m); ecbba7e5 public KanbanHost.close + KanbanHostClosedError (^tz2k7k4); 32a1f576 test fix of the hang (stream end gate, AsyncGate with a named limit); cb126e84 two tests that called a view after its host closed; c35b73f6 BoardWatcherTests.mergedLinesUpdateTaskAndHistory gives its event to its own GivenFolderEvents (coordinator's decision; makeGraph takes a folder watcher).
    - Direct-door gate: the test helpers of main state the caller; no test of this lane needed a change (112 tests of the touched suites passed locally).
    - Before the rebase, the same lane on 9847ed15 was green too: "✔ Test run with 2097 tests in 185 suites passed after 86.468 seconds."
    - next: third review; then send ecbba7e5 (host close) to ACPAgent (card tz2k7k4) and the lane to TestudoApp.
  timestamp: 2026-12-10T13:01:28.198269+00:00
- actor: claude-code
  id: 01m9g1d6z96e2589yp1g2e54e1
  text: |-
    ### review — findings
    - evidence: `/tmp/sah-build swift build --build-tests` in the worktree kbunload: complete. `review sha 757fde74..c35b73f6`: 3 findings (confirmed 3, refuted 2). Hand review: 7 findings. Total: 10 open items in the section "Review Findings (2026-12-10 07:02)". Files: CrossRepoCycleTests.swift:77, UnheldBoardTests.swift:390, UnheldBoardTests.swift:588, KanbanHost.swift close() (3 items), KanbanHost.swift hold(_:), HostCloseTests.swift, UnheldBoardTests.swift AsyncGate.waitUntilReleased(), divergence.md §53 / README.md.
    - The 22 items of rounds 1 and 2 are in the code. The four spot checks are correct. The FolderWatch compare batch on the restart path is correct.
    - The five code-hygiene rules found no file in the main checkout. The reviewer ran them by hand in the worktree on KanbanHostClosedError.swift, HostCloseTests.swift and UnheldBoardTests.swift: zero findings (each control gave findings).
    - next: correct the 10 items. The close items also close the work of card ^tz2k7k4.
  timestamp: 2026-12-10T13:13:44.169860+00:00
- actor: claude-code
  id: 01m9g1knk7v3k9xgbp4k8pfhyt
  text: |-
    Split (coordinator, round 3): branch A = lane/unload rebuilt on main 757fde74 with cherry-picks of the watch rework (96332d99), the hang test fix (057e0f2d), the merged-lines seam (4fc04c4e), plus one commit for the round-3 items of this branch. The public close commit (ecbba7e5) and the tests that need it (cb126e84) are NOT in A: they go to lane/close (B) for ^tz2k7k4, local ref close-wip.
    Recorded for B (not fixable in A, because KanbanHostClosedError is not in A): finding 4 "hold during a close" — the hold checks the host before its waits only, so a close during a held start gives the holder a HeldEngine with no error (closeDuringStartLeavesNoWatcher uses try?). In A the internal close is as on main. Also for B: the close items (second close waits for the first; stopped watches, queued steps, and running calls end before close returns; no callback after close) and the HostCloseTests items; CrossRepoCycleTests:77 quiet-host helper (that test change is in cb126e84, B only).
  timestamp: 2026-12-10T13:17:15.751177+00:00
- actor: claude-code
  id: 01m9g2cpqx52hgyxz53sj2wpgf
  text: |-
    ### implement — changed (branch A)
    - evidence: lane/unload 7f9af746 on main 757fde74 (rebuilt with cherry-picks: 96332d99 watch rework, 057e0f2d hang test fix, 4fc04c4e merged-lines seam, 7f9af746 round-3 fixes of A), force-pushed. Full suite REMOTE: "━ Test run with 2103 tests in 185 suites passed after 77.906 seconds with 2 known issues." (the 2 known issues are the two new TestGate limit tests, which expect their issue). Local build --build-tests "Build complete! (4.24 sec)".
    - Ticked (A): UnheldBoardTests:390 (exact FolderWatchError.streamNotStarted), :588 (AsyncGate gone; TestGate is poll-free with a named limit on both async waits, issue names the gate), AsyncGate.waitUntilReleased/closeDuringStart (named limits; close waited at a named gate; held starts released in defer).
    - Open for B (lane/close, ^tz2k7k4): CrossRepoCycleTests:77 (in cb126e84), the four close() items, HostCloseTests items, the docs item for §53/README/close doc. In A there is no public close: the internal close is as on main, and README/divergence say only what A does (no §53).
    - next: review of A, merge; then branch B from A.
  timestamp: 2026-12-10T13:30:56.125040+00:00
- actor: claude-code
  id: 01m9g2pew9xd5at7zwxsvk31rj
  text: |-
    ### review — findings
    - evidence: `/tmp/sah-build swift build --build-tests` in the worktree kbunload: "Build complete! (2.78 sec)". `review sha 4fc04c4e..7f9af746` on commit 7f9af746: 0 findings (attempted 7, confirmed 0, refuted 0). The five code-hygiene rules found no file at `UnheldBoardTests.swift`, because the tool reads the main checkout. The reviewer ran the five rule scripts by hand in the worktree on that file: zero findings. Each control file gave findings.
    - checked, no finding: (1) range-diff: the three cherry-picks are equal to 9e3bd29a, 32a1f576 and c35b73f6. No close code is in the branch. (2) TestGate: the two async waits do not poll. Each has the limit `FolderEventWait.timeLimit`. At the limit, each wait records an issue that names the gate and returns. The two limit tests use `withKnownIssue` correctly. No caller can pass after a missed arrival, because the issue fails the test. (4) README.md and divergence.md tell only what this branch does.
    - open (new, 2 items): `UnheldBoardTests.swift` `failedStartFailsWaitingHold()`: the test checks the case of the error, but not its path. Some docs in `SearchReadinessTests.swift`, `BoardLocatorTests.swift` and `KanbanHostTests.swift` say that a TestGate wait has no time limit. This is now false.
    - open (earlier, 7 items of 2026-12-10 07:02): these items are about close code that is not in this branch. The split comment gives them to lane/close (^tz2k7k4). A person must move them or check them.
    - next: correct the two new items in branch A. Then review again and merge.
  timestamp: 2026-12-10T13:36:15.753681+00:00
- actor: claude-code
  id: 01m9g2tm9x811cck2s0qgqypk0
  text: |-
    ### implement — changed (branch A, review fixes of 07:31)
    - evidence: lane/unload f723bcfb (on 7f9af746, main 757fde74), pushed. Filtered local run of the touched suites (UnheldBoardTests, SearchReadinessTests, BoardLocatorTests, KanbanHostTests, TestGateTests): "━ Test run with 86 tests in 5 suites passed after 1.125 seconds with 2 known issues." (the two TestGate limit tests). No full run: tests and comments only (coordinator).
    - (1) failedStartFailsWaitingHold compares the whole FolderWatchError.streamNotStarted(path: <board>/.kanban) of each hold. (2) the stale "no time limit" docs of GatedEmbedder/waitForStart()/MergeProbe, CountingKeyReader/blockedRead/waitForCancel(), HeldConsumer/makeTask() now say the wait ends at the limit of the gate with an issue that names it. (3) the 7 open close items of the 07:02 review are copied to ^tz2k7k4 as a checklist and ticked here with "moved to ^tz2k7k4"; the two 07:31 items are ticked. Card: 0 open.
    - next: wait; the coordinator merges after lane/strictpins, then I rebase.
  timestamp: 2026-12-10T13:38:32.381617+00:00
position_column: done
position_ordinal: ffff80
title: A board keeps its data and stops its watches when its last session view closes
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

- [x] `Tests/FoundationModelsKanbanTests/Tool/BoardUnloadTests.swift:33` `reuse/reuse` — `makeCountingGitHost` rebuilds the same `HostFixture.makeHost(...)` call with the quiet folder watcher that `CollectBoardsTests.makeQuietHost` already builds. It differs only by the `mintingFrom:` argument. Two copies of the quiet-watcher host setup will drift apart when the fixture changes. Extend `HostFixture.makeHost` or the quiet helper with an optional `mintingFrom` parameter, or move the quiet-watcher host into one shared helper. Then `makeCountingGitHost` and `makeQuietHost` both call it with their own arguments.

## Review Findings (2026-12-09 12:49)

> Scope: `review sha 48c13d41..82d42651` — reviewed the diffs only — lines this change added or modified. 10 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

- [x] `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift:695` `reuse/reuse` — `makeQuietGitHost` repeats the body of the existing `makeGitHost` (same `readingKeyWith: BoardKey.read(fromRepoAt:)`, `findingTopWith: BoardKey.worktreeTop(of:)`, and `mintingFrom:` arguments) and adds only `observingLoadsWith` and `watchingWith`. The two helpers are a parallel copy that will drift when the git-host wiring changes, when the shared helper should be generalized instead. Extend `makeGitHost` with optional `observingLoadsWith` and `watchingWith` parameters (the watcher defaulting as `makeHost` does), and delete `makeQuietGitHost`. Callers that need a quiet watcher then pass `watchingWith: FolderWatcher(events: QuietFolderEvents())`. Alternatively, keep `makeQuietGitHost` as a one-line wrapper over `makeGitHost`.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift:172` `completeness/inverse-operation-coverage` — The change-while-unheld path is tested only for a board in a git repo. `changedFileShowsAtReopen` builds its board with `writeFixture(inRepoAt:)`, so a task file changed while no view holds an outside-git board is never shown to be re-read at the next open. The suite opens and closes outside-git boards (`closedBoardsStopTheirWatches`, `closedBoardsStayInMemory`) and states that the change covers them, but the reopen-after-change path is not proven for them. Add a variant of `changedFileShowsAtReopen` on a folder outside git (for example `GitSandbox.makeFolder` with a bare board written to it), and assert the changed title shows at the next open. Do the same for the added and removed cases if the bare-board write path differs.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift:185` `completeness/inverse-operation-coverage` — `addedFileShowsAtReopen` covers a task file added while unheld only inside a git repo. The outside-git variant, where the `.kanban/` watcher is the only watch, is not exercised, so an added file there could be missed at the next open without any test failing. Add an outside-git variant that writes the added task into a bare folder board and asserts it appears at the next open.

> Hand review of commit 82d42651 (items a–f of the request). The engine did not read the new test file (see the five warnings above), so the first item below records that gap.

- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` `review/coverage` — Five `code-hygiene` rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) found no file, because the review tool reads the main checkout. These rules did not examine this file. Run these rules on this file again when the file is in the checkout that the tool reads. Correct each finding that they give.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `release(_:heldBy:)` / `stopWatches(of:)` (a) — The holder set changes in one actor turn, but the stop of the engine watcher comes after one or two waits: `bareBoardWatches.removeValue(...)?.stop()` and the hop to `engine.stopWatching()`. During these waits, a different view can hold the engine. Its `hold` calls `startWatching(in:)`. That call sees `.watching` and does nothing. Then the late `stopWatching()` pauses the engine. Result: a view holds the board, and no `.kanban/` watcher runs. A board outside git always has the first wait. Make the holder change and the stop one step that a later hold cannot pass (for example, the engine stops only when a stop number from the host is still current, or the host starts the watcher again after the stop when a holder is present). Add a test: a view holds a board outside git while the last other view lets go of it, and the watcher of the board runs after both steps.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `hold(_:by:)` (a) — A second view that holds the engine during a start of the watcher sees `wasHeld == true` and starts nothing. When that start fails, the first view lets go. The second view then holds the engine with no watcher, and no step starts the watcher again until all views let go. When the start fails and other holders stay, start again or give the error to those holders too. Add a test with a folder watcher that fails one start.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `releaseBoards()` (a) — The view collects its engines, sets `boardState` to `.unresolved`, and then lets go of each engine with a wait for each. A call that starts during these waits finds its board again and holds the same engine. The host keeps one entry for each view, so a later `host.release` in the loop removes that new hold. Then the watches of the board stop while the view uses it. Do not let go of an engine that the view holds again (check `boardState` and `relatedBoards` before each release, as `releaseIfUnused` does), and add a test.
- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift` `startWatching(in:)` (b) — The hold returns when the compare batch is sent, not when it is applied. A read reads only memory, so the first call after the reopen can give the data from before the stop. The test helper `reopenAfterChange` waits for the applied batch (`FolderEventWait`) before it reads; a real caller does not wait. The ruling says that at the next hold the board compares its files. Make the hold wait until the compare batch is applied (the gate is not held at that point in `resolveBoard`; for a related board, look at the held gates first). Then remove the wait from the test, so that the test proves the order. The order "watcher start first, then compare" is correct, and a change between the start and the compare is not lost or applied two times (the apply reads only files whose signature differs). A release during the start is correct (`isWatchWanted`).
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `close()` / `operationDidStart(reopening:)` (c) — When a call starts before the deferred release (a close during a call and then a second call before the first ends, or a call that starts during the wait of `host.unregister`), the view keeps its boards and `boardState`, but it stays unregistered. A later call does not register it again, because `resolveBoard()` runs only from `.unresolved`. The documentation of `close()` says "takes the view out of the host until its next call or subscription"; that is not true in this case. Register the view again when a call opens it again, and add a test.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` (d) — No test covers a board whose folder moved, or was replaced, while no view held it. A paused engine does not see a move. At the next hold through the new path, `startWatching` watches the old `root`, and the retire comes only after the first batch. Add tests for a move and for a replace while no view holds the board. Prove that the next open gives the correct board, and that no file of a different repo goes into the engine. No engine leaves the table in this commit, and no stored data is dropped: a batch that a stop interrupts stores nothing, and the next compare reads the file again.
- [x] `divergence.md` (f) — The words of the user stay, and the ruling is beside them. But the bullet "**One watcher for each board.** The engine owns the watcher, and the watcher starts and stops only with the engine." is now false: the watcher stops and starts with the holders, and the engine stays. Change that bullet so that it agrees with the ruling.
- [x] `README.md` (f) — The changed paragraph has a line that is not wrapped like the other lines ("watchers start again, and the board reads again only the files that changed. A write of one session shows at once in a read of each"). Wrap it. Also, while the item for `startWatching(in:)` above is open, the README does not tell that the first read after an open can give the data from before the stop. Make the README tell what the code does after that item is closed.

## Review Findings (2026-12-09 14:04)

> Scope: `review sha bc2cf0d2..db9b193b` — reviewed the diffs only — lines this change added or modified. 10 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift:563` `swift/initialization` — `CloseProbe.target` is an Optional that `arm(host:view:)` assigns after the probe is already built. Between `init` and `arm`, `callDidStart()` reads `nil` and returns silently, so every reader must test for a state the type should not have. The probe cannot take its view at `init`, because `makeProbedView` builds the view with the probe as its `reportingTo:` argument, so the defect is real even though the circularity makes the fix hard. Remove the Optional filled later. Give the probe a `let` host, and let `callDidStart()` find the view it must close from that host's registry (for example through the folder it was armed for), so the probe needs no late-filled stored state. If the circularity makes that impossible, state in a comment why the Optional is the only option, and keep `nil` meaning only 'not armed yet'.

> Hand review of commit db9b193b. The 13 items of the earlier rounds are fixed in the code, each with a test (one test gap is below). The five `code-hygiene` tool rules above found no file, because the tool reads the main checkout. The reviewer ran the five rule scripts by hand in the worktree on `UnheldBoardTests.swift` (with a control file that gave findings): zero findings. README.md and divergence.md were read by hand.

- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift` `startWatching(in:)` — The guard `case .paused` runs before the wait `BoardWatcher.started(onBoardAt:in:)`. During that wait, the engine actor can run `close()` (from `KanbanHost.close()`) or `retire()` (from `KanbanHost.retire(_:)`, for example `retireEngines(replacedBy:)` or a hold at a new path). Then the start sets `watchState = .watching(...)` over `.closed` or `.retired`. Result: after a host close, a watcher runs and the closed engine applies batches again, and no later step stops that watcher. A retired engine also gets a watcher again. After the wait, check the state again: when it is not `.paused`, stop the new watcher (`started.watcher.stop()`) and return. Add a test with a folder event service whose stream start the test holds: close the host (and, in a second test, retire the engine) during the start, and prove that no watcher of the engine runs after that.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `runCall(_:recordingWarningsIn:_:)` — In a change round, `followMovedBoards(waitingForCompare: false)` can resolve the board of the working directory to an engine whose watches start again, so that engine has a pending compare. A later call reads that board with `readSessionHoldingGate()` and does not apply the pending compare, so the read can come before the compare. The ruling says that the compare comes before the first read. Before the read in `runCall`, apply the compare (`applyPendingCompareHoldingGate()`, because the call holds the gate). Add a test that holds the compare batch of the watcher, resolves the board in a change round, and proves that the next call reads the changed file.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `relatedSessions(holding:)` — A related board that a change round loaded (`RelatedLoadContext.changeRound` applies no compare) stays in `relatedBoards` with its pending compare. A later call that does not hold the gate of that board reads it with `readSession()`, and no step applies the compare or asks for the gate. Thus the read can come before the compare. In a call, give a related board with a pending compare and no held gate to `GateShortfall`, as `applyPendingCompare(ofRelated:in:)` does, so that the call takes the gate and runs again. Add a test.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `loadedCopies(withKey:)` — The list includes each paused engine, also an engine whose folder moved away or was replaced while no view held it (no watcher sees the move now). `loadRelatedBoard(_:in:)` then asks for the engine at the old root with the old key. When a new repo is at that path, `engine(identifiedBy:at:knownKey:)` loads the new repo and calls `changeKey(to:)` with the key of the old repo, so the board of a different repo takes that key. When the path is empty, the copy is unreadable. Before this commit, the watcher of the engine retired it at the move. In `loadedCopies(withKey:)`, retire each engine that is not at its root (`isAtRoot`), as `engine(identifiedBy:at:knownKey:)` does, and list only engines at their root. Add a test: replace the folder of a board while no view holds it, then run an undo or redo that finds copies by key, and prove that the new repo keeps its own key.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `queueStep(of:after:)` / `watchControls` — The table and each queued step use the `ObjectIdentifier` of the engine as the key, and a queued step keeps only the key, not the engine. After `retire(_:)` removes the control, a retired engine can be freed, and a new engine can get the same `ObjectIdentifier`. A step of the old engine that is still queued then runs `performWatchStep(of:)` on the control of the new engine, outside the chain of the new engine (two steps of one engine can run at the same time), and decrements its `runningSteps`. Make the key unique for the life of the host (for example, a number that the host gives to each control), or let the step keep the engine and do nothing when `watchControls[key]?.engine !== engine`.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` `reopenAfterChange(of:on:_:)` — The start of the watcher also sends one compare batch (`compareEachFile()`), and the task of the watch applies it with no order to the read. Thus `changedFileShowsAtReopen`, `changedFileOutsideGitShowsAtReopen`, `addedFileShowsAtReopen`, `addedFileOutsideGitShowsAtReopen`, and `removedFileIsGoneAtReopen` can pass also when the hold does not apply the compare before the read. The tests do not prove the order. Hold the compare batch of the watcher at a gate until the read ends (for example a batch observer that waits), so that only the compare of the hold can bring the change into memory before the read.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` `replacedFolderOpensNewBoard()` — Both boards come from `writeFixture(inRepoAt:)` with the same ULIDs, and the test only finds the later title. It does not prove that the engine of the old repo retired, or that no task of the old repo shows or shows two times. Give the old repo a task that the new repo does not have, and expect that task to be absent, the task count of the new repo, and `engineCount == 1` after the open.
- [x] `divergence.md` / `README.md` — The ruling of the user says that the board compares its files and reads again only what changed BEFORE the first read. The ruling bullet in divergence.md does not say "before the first read", and it says that a view holds "each related board that a call of the view loaded"; a change round of the view also loads and holds related boards. The README says "This read ends before `session` returns, so the first read of the session has each change"; that is true only for the board of the working directory at `session`, and not for the two cases in the `runCall` and `relatedSessions` items above. Add "before the first read" to the ruling bullet, name the change round, and make the README tell what the code does after those items are closed (also for related boards).

## Review Findings (2026-12-10 07:02)

> Scope: `review sha 757fde74..c35b73f6` — reviewed the diffs only — lines this change added or modified. 16 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

- [x] `Tests/FoundationModelsKanbanTests/CrossRepo/CrossRepoCycleTests.swift:77` `reuse/reuse` — The second engine's host is built inline with the same quiet-watcher construction that CollectBoardsTests now also builds inline. The duplication is the reuse miss: a shared quiet-host helper should own this setup, and the test should only state what differs (the engine IDs and the comment about the write). Call the shared quiet-host helper (see the finding on CollectBoardsTests.swift:348) with `mintingFrom: GitGraphFixture.secondEngineIDs`, and keep only the comment explaining why the second engine's watcher is quiet. — moved to ^tz2k7k4
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift:390` `test-integrity/no-test-cheating` — The test `failedStartFailsWaitingHold` is titled as proving that a failed watcher start "gives its error to the hold that waits for it", but the assertion only counts results that are not successes (`try? result.get() == nil`) and checks that the count equals 2. A hold that fails with an unrelated error, or with no error mapping at all, would pass. The specific error is weakened into "some failure", so the test does not prove the claim in its title. Assert on the error itself. Make `HeldStartFolderEvents` refuse with a known error, then check that each result is `.failure` and that the error equals or matches that refusal, for example by comparing its type or a case. Keep the count check only as a supplement.
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift:588` `reuse/reuse` — `AsyncGate` reimplements the gate that already exists as `TestGate`: an arrival record, a permanent release, `waitForArrival()`, `waitUntilReleased()`, and the rule that later waits return at once. The new class adds a time limit on the arrival wait and a named `GateArrivalMissed` error. Those are the near-match differences a parameter or an extension on `TestGate` would carry, and they should not be a second gate type that the tests must keep in step with the first. Make `TestGate`'s async waits poll-free and give `waitForArrival` the time limit and the named error, then delete `AsyncGate` and point `WatchStepGate`, `CallStartGate`, `HeldStartFolderEvents`, and `HeldStreamStart` at `TestGate`. If a poll-free `TestGate` is not wanted, parameterize `TestGate`'s wait with a time limit instead of writing a second class.

> Hand review of the range 757fde74..c35b73f6 (round 3). The build in the worktree is complete. The 22 items of rounds 1 and 2 are in the code. The reviewer spot-checked four of them: (1) one compare point: `BoardEngine.startWatching(in:)` runs `receive([watch.directory])` inside `gate.run`, and each hold waits for the step of the chain of its engine, so each hold comes after that compare; (2) `startWatching(in:)` checks `watchState` again after the wait for `BoardWatcher.started`, and stops the new watcher when the state is not `.paused`; (3) `watchControls` and `EngineHold` use `BoardEngine.number`, a number that the host gives one time; (4) `loadedCopies(withKey:)` retires each engine that is not `isAtRoot`. FolderWatch context: the restart path uses the same `BoardWatch` consumer as the load. FolderWatch (`BatchSink.receive`) puts the watched folder as the last path of each batch with a `compareReason`, so `receive` sees the board directory and compares each file. A compare batch that comes while the engine is paused applies nothing, and the compare at the next start covers it. The tool rules above found no file, because the tool reads the main checkout. The reviewer ran the five `code-hygiene` rule scripts by hand in the worktree on `KanbanHostClosedError.swift`, `HostCloseTests.swift` and `UnheldBoardTests.swift` (with one control file for each rule that gave findings): zero findings. README.md and divergence.md were read by hand.

- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` — A second close that starts while the first close waits (for `watch.end()` or `engine.close()`) sees `isClosed == true` and returns at once. Then the caller of the second close continues before the watches end, and board work can still run. The doc says "After the close returns: a folder event does no board work". This is not true for the second caller. Keep the task of the first close (for example `closing: Task<Void, Never>?`), and make each later close wait for that task. Add a test: start two closes at the same time, and prove that each close returns only after each watch ended. — moved to ^tz2k7k4
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` / `stopWatches(of:)` — The close waits only for the watches that run at the close. It does not wait for the task of a watch that the host stopped earlier with `stop()`, not `end()`: the `.kanban/` watch of each board that no view holds (`BoardEngine.stopWatching()` sets `.paused` and forgets the watch), the `git init` watch that `stopWatches(of:)` or `bareBoardDidChange` stopped, and the watch of a retired engine. That task can still give the batch that it has: `BoardEngine.receive(_:)` then runs `resolveConflicts` (file reads, and a write of a merged log) and waits for the gate, and `bareBoardDidChange` can run `git`. This can run after `close()` returns, which is the crash risk of ACPAgent 30w4z4s. Keep each watch that the host or an engine stops with `stop()` until its task ends, and make `close()` wait for each such task (`BoardWatch.end()` or `consumer.value`; the close holds no gate). Also make `receive(_:)` do nothing on a stopped engine before `resolveConflicts`. Add a test with a fake events service: hold a batch of a board in its receiver, release the last view so that the watch stops, close the host, and prove that no step of that batch (no conflict check, no gate, no publish) runs after the close returns. — moved to ^tz2k7k4
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` / `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `runningOnBoard(postingPlansTo:_:)` — `checkOpen()` runs only at the start of a call. A call that started before the close continues after `close()` returns: it reads and writes the board, and at its end `releaseBoards()` runs `host.release` → `performWatchStep` → `stopWatches(of:)`, so `loadObserver.boardWatchesWillStop` and `engine.stopWatching()` run after the close. The steps of the watch chain (`queueStep`) are tasks that the close does not wait for either. The doc of `close()` says "A view reads and writes no board", and the card says that no callback runs after close. Make `close()` wait until each running call of each view of the host and each queued or running step of `watchControls` has ended (a call that is in flight then ends normally, or throws `KanbanHostClosedError` at its next step of the host), and make a step after the close do nothing. Add a test: hold a call at its start (`CallStartGate`), close the host, release the call, and prove that `close()` returns only after the call ended, and that no callback of the host runs after the close returns. — moved to ^tz2k7k4
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `hold(_:)` / `engine(identifiedBy:at:knownKey:)` — `checkOpen()` runs before the wait for the load and for the step of the chain, and not after them. When the close comes during these waits (for example a close during a held start, as in `closeDuringStartLeavesNoWatcher`), `startWatching(in:)` stops the new watcher and does no compare, but the hold returns a `HeldEngine` with no error. Then `resolveBoard()` registers the view in the closed host, and the call reads the board with no compare. After the step, check `isClosed` again: release the hold and throw `KanbanHostClosedError`. In `closeDuringStartLeavesNoWatcher`, expect `KanbanHostClosedError` from `start.task`, not `try?`. — moved to ^tz2k7k4
- [x] `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` — The tests do not prove each item of the card. (a) `folderEventAfterCloseAppliesNothing` closes a board that a view holds (its watch ends with `end()`), and it checks only `recorder.appliedBatches` (`didApply` comes only after an apply that read a file). It does not prove that no callback runs: no receive, no conflict check, no publish, no load-observer call. Use a fake events service (`GivenFolderEvents` or an own `FolderWatcher(events:)`), give an event of the board folder after the close, and record each callback of the host and the engine; expect none. Do the same for a board that no view holds at the close. (b) No test of a subscription after the close (`subscribe` must throw `KanbanHostClosedError`). (c) No test of a close that is called two times, also at the same time. (d) No test of a close during a running call. — moved to ^tz2k7k4
- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` `AsyncGate.waitUntilReleased()` / `closeDuringStartLeavesNoWatcher()` — The request is that each wait of a test has a named limit and fails with an issue that names the gate. `AsyncGate.waitUntilReleased()` has no limit (its doc says so), and it relies on a `defer` of each test. `closeDuringStartLeavesNoWatcher` waits for `host.close()` while the held stream start blocks a thread of the start queue (`FolderWatchTestSupport.TestGate` `blockUntilReleased()`, "Each wait has no time limit"), and `start.block.release()` comes only after the close. When the close waits for the folder watcher, this test waits with no end, the same as the hang that 32a1f576 corrected. Give `waitUntilReleased()` the time limit `FolderEventWait.timeLimit` and an issue that names the gate (then the step goes on), and put each wait of a test that holds a blocked start inside a named limit (for example the close in `closeDuringStartLeavesNoWatcher`).
- [x] `divergence.md` §53 / `README.md` / `KanbanHost.close()` doc — §53 says that the close "waits until the task of each watch ends", and that after the close "a folder event does no board work". The doc of `close()` says "A view reads and writes no board". The README says "Then each file watcher and each change stream of the host has ended, and no folder change starts board work." These are not true now: see the items for the stopped watches, the running call, the second close, and the hold during the close above. After those items are closed, make §53, the README and the doc of `close()` tell what the code does (also what happens to a call that runs at the close). The words of the user and the ruling stay as they are; the ruling bullet of §16 and the README paragraph of the held boards agree with the code. — moved to ^tz2k7k4

## Review Findings (2026-12-10 07:31)

> Scope: `review sha 4fc04c4e..7f9af746` — reviewed the diffs only — lines this change added or modified. 5 file(s) reviewed, 0 not reviewed.

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift, so its declarations are unread

> Hand review of commit 7f9af746 (branch A, lane/unload on main 757fde74). The build in the worktree is complete. The engine gave zero findings. The five `code-hygiene` tool rules above found no file, because the tool reads the main checkout. The reviewer ran the five rule scripts by hand in the worktree on `UnheldBoardTests.swift` (with one control file for each rule that gave findings): zero findings.
> (1) `git range-diff 757fde74..c35b73f6 757fde74..4fc04c4e`: 96332d99, 057e0f2d and 4fc04c4e are equal (`=`) to 9e3bd29a, 32a1f576 and c35b73f6. Only ecbba7e5 and cb126e84 are not in the branch. No close code is in the branch: no `KanbanHostClosedError`, no `HostCloseTests`, no `checkOpen`, no public `KanbanHost.close()` (the internal `close()` is as on main), and no §53.
> (2) `TestGate`: `waitForArrival()` and `waitUntilReleased()` do not poll. Each wait races its continuation against `Task.sleep(for: limit)`. The default limit is `FolderEventWait.timeLimit`. At the limit, each wait records an issue that names the gate, and returns. `AsyncGate` is gone. The two limit tests use `withKnownIssue` with a `matching:` closure that finds the name of the gate; `withKnownIssue` records a failure when no issue comes. Each call of `waitForArrival()` runs in the task of the test, so a missed arrival records an issue on that test. The test then fails, also when its later steps go on. No caller can pass after a missed arrival.
> (4) README.md and divergence.md tell only what this branch does: no public close, and no §53.
> The seven open items of 2026-12-10 07:02 (`CrossRepoCycleTests.swift:77`, the four `close()` / `hold(_:)` items, `HostCloseTests.swift`, and §53 / README / close doc) are about code that is not in this branch (ecbba7e5, cb126e84). The split comment records them for lane/close (^tz2k7k4). They stay open on this card until a person moves them.

- [x] `Tests/FoundationModelsKanbanTests/Tool/UnheldBoardTests.swift` `failedStartFailsWaitingHold()` / `refusal(of:)` (3) — The test checks only the case `.streamNotStarted`. It does not check the path of the error, so a refusal for a different folder also passes. `FolderWatchError` is `Hashable`, so the test can compare the full error. Also the expectation compares a `[Bool]`, so a failure does not show the error that came. Compare each result with `.failure` of `FolderWatchError.streamNotStarted(path:)` with the path of the `.kanban/` folder of the board (the path that the board watcher gives to the folder watcher). Show the error in the message when it is different.
- [x] `Tests/FoundationModelsKanbanTests/Search/SearchReadinessTests.swift`, `Tests/FoundationModelsKanbanTests/CrossRepo/BoardLocatorTests.swift`, `Tests/FoundationModelsKanbanTests/Tool/KanbanHostTests.swift` (2) — The docs of the users of `TestGate` still say that its async waits have no time limit. This is now false: commit 7f9af746 gives each async wait of `TestGate` the limit `FolderEventWait.timeLimit`. The false docs: `GatedEmbedder` ("The hold has no time limit"), `GatedEmbedder.waitForStart()` ("The wait has no time limit"), `MergeProbe` ("The hold has no time limit"); `CountingKeyReader` ("waits until the task of the read is cancelled, with no time limit"), its `blockedRead` ("only the cancel of the task ends the wait of the blocked read") and `waitForCancel()` ("The wait has no time limit", "its wait ends only with the `CancellationError` of the cancel"; at the limit it now throws `.cancelled` with no cancel); `HeldConsumer` ("The wait of the task has no time limit") and `HeldConsumer.makeTask()` ("The task waits until ``release()``"). Make each doc tell what the code does: the wait ends at the release (or at the cancel), or at the limit with an issue that names the gate. Do not change `StageOverlapProbe` in `LoaderTests.swift`: it uses `blockUntilReleased()`, which has no limit.