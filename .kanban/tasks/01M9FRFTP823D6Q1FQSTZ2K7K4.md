---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9fsa4kz302bpnq36dc8bd7d
  text: 'Coordinator (2026-12-10): this goes with the watch rework r5v2k7m (step 5 of the order), on lane/unload after its rebase: a public stop of KanbanHost that ends its watch, and a test that no callback comes after the stop (ACPAgent 30w4z4s). TestudoApp ^3d6rrc4 (the descriptor climb) also waits for r5v2k7m.'
  timestamp: 2026-12-10T10:52:14.847799+00:00
- actor: claude-code
  id: 01m9g1d91ds5b0yy5ya75b4zj6
  text: |-
    ### review — findings
    - evidence: review of the range 757fde74..c35b73f6 (commits ecbba7e5, cb126e84 for this card). The findings for `KanbanHost.close()` are on card ^r5v2k7m, in the section "Review Findings (2026-12-10 07:02)": a second close during the first returns early; the close does not wait for the tasks of watches that a stop of an unheld board stopped; a call that runs at the close continues after it; a hold during the close returns an engine and no `KanbanHostClosedError`; HostCloseTests does not prove "no callback after close", and has no test of a subscription after the close, a double close, or a close during a call; §53 and the README say more than the code does.
    - next: correct these items on ^r5v2k7m. Then send the id to ACPAgent.
  timestamp: 2026-12-10T13:13:46.285599+00:00
- actor: claude-code
  id: 01m9g2jgce12ec8r1vabjxmatj
  text: 'Coordinator (2026-12-10): FolderWatch 3yr7m0t lane A gives a public `FolderWatcher.stop() async`. Note for B: the FolderWatcher of the process is the host package''s (HostFolderWatcher.shared), shared by other packages, so KanbanHost.close() must NOT stop that watcher. close() ends only Kanban''s own watches and tasks, and returns after each has ended. Read 3yr7m0t for a per-watch end that can be awaited.'
  timestamp: 2026-12-10T13:34:06.222702+00:00
- actor: claude-code
  id: 01m9g3ttj0wp98qbt0r723sz39
  text: |-
    ### implement — changed (branch B, lane/close)
    - evidence: lane/close 27d31022 on main b107abfa, pushed: ef8fdcdc (public close, cherry-pick of ecbba7e5; message §52), 8b05f668 (two tests, cherry-pick of cb126e84), 27d31022 (real close). Full suite REMOTE: "━ Test run with 2112 tests in 186 suites passed after 67.251 seconds with 2 known issues." (the 2 known issues are the TestGate limit tests). Local build --build-tests "Build complete! (2.74 sec)". The 7 moved review items ticked.
    - Design: close() starts a task (a second close awaits it). At its start isClosed (sessions, calls, subscriptions, holds throw KanbanHostClosedError; a hold whose step ends after the start releases and throws). Then it waits: running calls (KanbanGraph counts each call with host.callDidStart/callDidFinish, after its holds are released) -> host watches end() -> each queued step (lastStep of each control) -> each engine close (loaded, loading, retired; BoardEngine.close awaits the tasks of each watch it stopped earlier: unheld stop, retire, moved watch) -> each folder feed (stop + consumer) -> each watch task the host stopped earlier (git-init, self-stopped path-ref/unloadable watches). BoardEngine.receive does nothing on a stopped engine. The shared FolderWatcher is not stopped: BoardWatcher.stop removes only Kanban's sink, and the consumer tasks are Kanban's own, so no FolderWatch API was needed.
    - Tests (HostCloseTests + UnheldBoardTests, fakes and TestGate with named limits): no conflict check/batch after close for a held and an unheld board (probe watcher proves the event came); a batch held in its conflict check across close ends first; close during a held call and two closes return after the call; subscription after close throws; close during a held start fails the hold with KanbanHostClosedError. Hook BoardLoadObserver.hostCloseDidStart() for the tests.
    - Docs: README paragraph and divergence §52 (strictpins §52 is not on main yet; coordinator renumbers).
    - next: review of lane/close; then send the id to ACPAgent.
  timestamp: 2026-12-10T13:56:07.360967+00:00
- actor: claude-code
  id: 01m9g4jxsbfn37cqtr60axmg86
  text: |-
    ### review — findings
    - evidence: `review sha b107abfa..27d31022` on lane/close at 27d31022: 11 findings (11 confirmed, 4 refuted). By hand: 11 findings (H1 to H11). Build complete. The close tests pass 3 of 3 runs. The 5 declined tool rules ran by hand on the two new files: 0 findings.
    - open items: KanbanHost.swift closeEachTask (H1), BoardEngine.swift receive (H2), BoardEngine.swift close and the embeddings (H3), close docs (H4, H6, H10), KanbanGraph.swift close (H5), KanbanGraph.swift loadRelatedBoard (H7), HostCloseTests.swift (H8, H9, H11, and line 118), duplication in BoardEngine.swift and KanbanHost.swift (10 items).
    - checked and correct: the shared FolderWatcher stays on; a load in flight is waited for; each new watch checks the close; the order of the waits is correct; hostCloseDidStart changes no behaviour; the view that owns its host is for tests only.
    - next: implement each open item on lane/close, then review again.
  timestamp: 2026-12-10T14:09:17.099961+00:00
- actor: claude-code
  id: 01m9g6hfcc9m50ctf0p03q0j77
  text: |-
    Full run 16 (eb00dbd4) was red: one failure, SessionGitInitTests gitInitWriteRecordsBoardID. The git-init wait in SessionBareFolder.make() ran past its 60 s limit. The cause is the same class as ^qwdjnpg: the shared fake GivenFolderEvents.shared drops an event that a test gives while no stream covers the folder. The coordinator ruled: no flake acceptance, no repeat run.

    Fix (363020fb):
    - SessionBareFolder.make() gives its host its own fake (OwnFolderEvents). It waits for the start of the stream of the parent folder, with the named limit of FolderEventWait. Then it runs git init and gives the event with that service.
    - ScanRecorder.waitForChange gains a form with givenBy:. The old form calls it with the shared service.
    - OwnFolderEvents.swift and FolderEventWait.swift are verbatim copies of lane/strictpins, for a dedupe at the rebase.

    ### implement — changed
    - evidence: full run 17 remote, 2117 tests in 186 suites passed, with 2 known issues (the gate limit tests); local `swift build --build-tests` complete; pushed lane/close 363020fb
    - next: review of eb00dbd4..363020fb; at the strictpins merge, rebase and renumber §52 to §53
  timestamp: 2026-12-10T14:43:26.732042+00:00
- actor: claude-code
  id: 01m9g7mkz16n5e7070ysy1y5r6
  text: |-
    Rebased lane/close on origin/main 986afa0c, which has the strictpins merge.
    - divergence.md: main's §52 (the change log) stays as it is; the close section is §53. The three commit messages that named the close section now say "divergence.md §53". README, Sources and Tests have no number of the close section.
    - ChangeFeed/BoardEngine conflicts: main removed the capacity, so `ChangeFeed(keepingTasksIn:)` keeps only the tasks of the host, and `BoardEngine` has no `keepingChanges:`. In ChangeFeedTests, the new feeds of strictpins get `HostTasks()`.
    - OwnFolderEvents.swift and FolderEventWait.swift: the copies of the lane are gone; the lane uses main's files (no diff against main).

    ### test — green
    - evidence: filtered local run of the close suites, 146 tests in 12 suites passed, 2 known issues; full run 18 remote, 2123 tests in 187 suites passed, 2 known issues (the gate limit tests); no local build after the coordinator's note 68 (disk). Pushed lane/close 8cd83c50 (force-with-lease after the rebase).
    - next: review of the whole lane (origin/main..8cd83c50)
  timestamp: 2026-12-10T15:02:38.305002+00:00
- actor: claude-code
  id: 01m9g8chjk8x5ww052qt20xswv
  text: |-
    ### review — findings
    - evidence: `review sha 986afa0c..8cd83c50` on lane/close at 8cd83c50: 3 findings (3 confirmed, 9 refuted). The 5 declined tool rules ran by hand on the 4 new files: 0 findings. The dead-code index is missing (0 call edges); dead code checked by hand: 0 findings. No local build (note 68). By hand: 7 findings (R1 to R7).
    - round 1: 19 of 22 are fixed and ticked (the 11 engine items, H2, H3, H4, H6, H7, H9, H10, H11). H1, H5 and H8 stay open.
    - open items: KanbanHost.swift session load and release after the close (R1, H1); retired engine embed (R2); HostTasks.isHostWork is not for one host (R3); KanbanGraph.swift followMovedBoards drops the closed error (R4); detached host close of a test view (R5); BoardWatch doc (R6); docs (R7); held change-round test (H5); proof of the second close (H8); BoardEngine.swift:562, :795 and TestGate.swift:159 (engine).
    - checked and correct: each task of the host goes through HostTasks; the close waits until the registry is empty, also for a task that starts during the wait; a step after the close does nothing; receive checks the stop at 4 points; the shared FolderWatcher stays on; a close from inside host work stops at once.
    - next: implement each open item on lane/close, then review again.
  timestamp: 2026-12-10T15:15:42.291532+00:00
- actor: claude-code
  id: 01m9gb27yj38kpmt5bvzmj5h9n
  text: |-
    Round 2 fixed in 3dfff73d (remote runs only, note 68):
    - R1: `session(workingDirectory:actor:)` counts as a call (`callDidStart`/`callDidFinish`) and runs as host work. When the close starts during the load, `startLoad` closes the new engine and throws `KanbanHostClosedError` before it does anything else. After the start of the close, `hold` throws at once, and `release` queues no step. Tests: `HostCloseWorkTests.sessionLoadAtCloseFails` and `releaseStepAtCloseEndsBeforeReturn` (H1). Each checks that the last event is the return of the close, and that `tasks.runningCount == 0`.
    - R2: `retire(_:)` starts a registry task that keeps the engine and awaits `BoardEngine.waitForEmbeddings()`. Test: `closeWaitsForEmbeddingsOfRetiredEngine` (GatedEmbedder; nothing outside the host keeps the engine).
    - R3: the mark names its host (`HostTasks.runAsWork`, `isInsideWork`; task-local `Set<ObjectIdentifier>`). A close of a different host from host work runs. A close of the same host from a `Task` that the work started is refused; the reason and the `Task.detached` way out are in the close doc, `HostTasks`, the README and §53. Tests: `closeOfOtherHostInsideCallReturns` and `closeInTaskOfCallIsRefused`.
    - R4: `followMovedBoards()` throws `KanbanHostClosedError`, and `followMovedRelatedBoard` passes it up; any other error still forgets the board. A change round stops at that error. Test: `movedRelatedBoardAtCloseFailsCall`: the call throws the closed error, and `view.relatedBoardPaths` still holds the board.
    - R5: `KanbanGraph.close()` keeps the detached host close (`hostClosing`); `waitForHostClose()` awaits it. The test awaits it and finds no watched folder; its host has a watcher of its own.
    - H5: `owningViewClosedDuringChangeRoundClosesHost` holds a change round with the new hook `KanbanCallObserver.changeRoundDidStart()` (default does nothing).
    - H8: the new hook `BoardLoadObserver.hostCloseWillWaitForFirstClose()`; the test waits for `CloseStartProbe.secondClose` before the release.
    - Engine: one `watch(of:)` maker makes each engine watch (startWatching, consume, movedWatch); stale `BoardWatch` init doc links are fixed. TestGate: `recordNotReleased()`. R6: one `- Parameters:` list. R7: the README, §53 and the close doc tell what the code does.

    ### implement — changed
    - evidence: remote filtered run `HostClose`: 22 tests / 3 suites passed; full run 19 remote: 2130 tests / 188 suites passed, 2 known issues (the gate limit tests); pushed lane/close 3dfff73d
    - next: review round 3 of origin/main..3dfff73d
  timestamp: 2026-12-10T16:02:30.482482+00:00
- actor: claude-code
  id: 01m9gbsp67v4x20x27mr9j0ccz
  text: |-
    ### review — findings
    - evidence: `review sha 8cd83c50..3dfff73d` on lane/close at 3dfff73d: 0 findings (0 confirmed, 4 refuted). The 5 declined tool rules ran by hand on the 4 files: 0 findings. No dead-code index; dead code checked by hand: 0 findings. Remote `swift build --build-tests`: Build complete, exit 0, 1 new warning (N4). No local build (note 68). By hand: 4 findings (N1 to N4).
    - round 2: 12 of 13 are fixed and ticked (H1, H5, H8, R1, R2, R3, R5, R6, R7, and the 3 engine items). R4 stays open: the code is correct, but its test does not prove it (N1).
    - open items: HostCloseWorkTests.swift movedRelatedBoardAtCloseFailsCall does not reach followMovedRelatedBoard (R4, N1); KanbanHost.swift retire waits only for the embeds at the retire (N2); HostTasks.swift the mark holds ObjectIdentifier, which can name a gone registry (N3); HostTasks.swift runAsWork uses a deprecated withValue overload (N4).
    - checked and correct: KanbanGraph.host is a nonisolated let of an actor type (safe), and internal is the smallest access that the tests can use; the two new hooks are internal, do nothing by default, and change no behaviour in production; the R3 rule is in the close doc, HostTasks, KanbanHostCloseError, README and §53.
    - next: implement R4/N1, N2, N3 and N4 on lane/close, then review again.
  timestamp: 2026-12-10T16:15:18.727318+00:00
- actor: claude-code
  id: 01m9gder82f88bfes4t1v40kq6
  text: |-
    Round 3 fixed in 637c0a61 (remote runs only):
    - N1/R4: `movedRelatedBoardInRoundAtCloseIsKept` replaces the call test. It holds a change round of view A (`HeldRoundProbe`, armed); view B writes to A's current board; the test moves A's related repo, starts the close, and lets the round go. Expected: `view.relatedBoardPaths == [folder]`. Proof against the old code: I took out the `catch let closed as KanbanHostClosedError { throw closed }` in `followMovedRelatedBoard`, ran the one test remote, and it failed at HostCloseWorkTests.swift:142 (`relatedBoardPaths` was empty). Then I put the change back.
    - N2: `BoardEmbedder` (Search/BoardEmbedder.swift) wraps the embedder of the host for each engine, and forwards `embeddingIdentity`. Each `embed`, `tokenLimit` and `tokenCounts` call runs through `HostTasks.runUnlessRefused`, so the close waits for each embed that runs, also of a retired engine that no one keeps. From the start of the close (`tasks.refuseGuardedWork()`), each new call is refused with `BoardEmbedRefusal.closedHost`. A retired engine refuses each new embed (`.retiredBoard`), so a search of a retired board gives an un-embedded result, ranked by the keyword signals. The retire task of round 2 is removed. Tests: `retiredEngineRefusesNewEmbed`, `closedHostRefusesNewEmbed`, and `closeWaitsForEmbeddingsOfRetiredEngine` (kept).
    - N3: `workingRegistries` is `[HostTasks]`, compared with `===`. The mark keeps the registry alive while the task lives. No test: with a strong reference, a registry of a live mark cannot go away, so no reused address can happen, and a test would need to force an address reuse, which it cannot do deterministically.
    - N4: `runAsWork` is `nonisolated(nonsending)` and uses the `nonisolated(nonsending)` overload of `withValue`. The remote build gives no warning.

    Note: origin/main is now 33f2b1a3 (§54, schema-only group). A merge of lane/close conflicts only in divergence.md (§53 sits next to the new §54). I did not rebase.

    ### implement — changed
    - evidence: remote filtered run (close + search suites): 97 tests / 11 suites passed, 2 known issues; full run 20 remote: 2132 tests / 188 suites passed, 2 known issues; pushed lane/close 637c0a61
    - next: review round 4; rebase on 33f2b1a3 when the coordinator says
  timestamp: 2026-12-10T16:44:17.538296+00:00
- actor: claude-code
  id: 01m9gdts9jbba6pqxtntqph9kp
  text: |-
    ### review — findings
    - evidence: `review sha 3dfff73d..637c0a61`: 0 findings, 0 confirmed, 2 refuted. I ran the 5 declined tool rules by hand on `BoardEmbedder.swift`, `HostTasks.swift` and `HostCloseWorkTests.swift` at 637c0a61: 0 findings. Round 4 ticks: N2, N3, N4. Open: R4 and N1. The test `movedRelatedBoardInRoundAtCloseIsKept` proves only that the view keeps the related board. It does not prove that the round stops with no log, and it does not prove that a subscription of the view on that board stays open until the close ends it. No local build (note 68).
    - next: add the two proofs to `movedRelatedBoardInRoundAtCloseIsKept`, and do a build of the lane to show no warning (N4).
  timestamp: 2026-12-10T16:50:51.826027+00:00
- actor: claude-code
  id: 01m9gdvcyg5j4adb5jgj8dytj1
  text: 'Decision on R4/N1 (round 4): the code is fixed; the test now proves the related board is kept and (after the rebase) that the held round logs nothing. The third proof (a subscription on that board stays open until the close ends it) moves to its own card, and §53''s test list says it is not checked. So R4 and N1 are closed for this card; merge after the rebased full run is green.'
  timestamp: 2026-12-10T16:51:11.952945+00:00
- actor: claude-code
  id: 01m9gf57ttjpszp1znc7y2qhcv
  text: |-
    Rebased lane/close on origin/main 33f2b1a3. In divergence.md, both sections stay, in order: §53 (the close) and then §54 (the schema-only group). §53 is the same as in 637c0a61, and §54 is the same as on main. The rebase changed nothing outside divergence.md.

    N1 addition (327fda80): `movedRelatedBoardInRoundAtCloseIsKept` now also expects that `view.changeRoundCount` does not change, so the round logs nothing. The subscription check is not small, so I did not add it: §53's test list names the test and says that the subscription of the view on the moved board is not checked.

    ### test — green
    - evidence: remote filtered run `HostClose`: 24 tests / 3 suites passed; full run 21 remote on the rebased branch: 2133 tests / 189 suites passed, 2 known issues (the gate limit tests); pushed lane/close 327fda80 (force-with-lease)
    - next: the review of 3dfff73d..637c0a61 (running); then 637c0a61..327fda80 holds only the rebase and this test/doc commit
  timestamp: 2026-12-10T17:14:02.970301+00:00
position_column: done
position_ordinal: ffff8480
title: A public close of KanbanHost for process exit
---
ACPAgent card 30w4z4s: a SIGSEGV after the last test of a full run; the same risk when a person quits the app. A folder change during process exit can start board work after other libraries have torn down.

Since main 319d2f49 the host owns no watcher (the host package gives `HostFolderWatcher.shared`). But the host's board watches and change feeds still run until the process ends.

Do: make `KanbanHost.close()` (KanbanHost.swift:1327, internal now) public, and check what it does: it stops each board's watches and feeds, and after it each callback and each call does nothing (or fails with a clear closed error). A test: close, then a folder event and a call do no board work. Docs: README and divergence.md. Then send the id to ACPAgent.

## Review Findings (2026-12-10 07:02, moved from ^r5v2k7m)

> From `review sha 757fde74..c35b73f6` of card ^r5v2k7m. These items are about the public close, which goes into branch lane/close (made from lane/unload); lane/unload has no public close.

- [x] `Tests/FoundationModelsKanbanTests/CrossRepo/CrossRepoCycleTests.swift:77` `reuse/reuse` — The second engine's host is built inline with the same quiet-watcher construction that CollectBoardsTests now also builds inline. The duplication is the reuse miss: a shared quiet-host helper should own this setup, and the test should only state what differs (the engine IDs and the comment about the write). Call the shared quiet-host helper (see the finding on CollectBoardsTests.swift:348) with `mintingFrom: GitGraphFixture.secondEngineIDs`, and keep only the comment explaining why the second engine's watcher is quiet.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` — A second close that starts while the first close waits (for `watch.end()` or `engine.close()`) sees `isClosed == true` and returns at once. Then the caller of the second close continues before the watches end, and board work can still run. The doc says "After the close returns: a folder event does no board work". This is not true for the second caller. Keep the task of the first close (for example `closing: Task<Void, Never>?`), and make each later close wait for that task. Add a test: start two closes at the same time, and prove that each close returns only after each watch ended.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` / `stopWatches(of:)` — The close waits only for the watches that run at the close. It does not wait for the task of a watch that the host stopped earlier with `stop()`, not `end()`: the `.kanban/` watch of each board that no view holds (`BoardEngine.stopWatching()` sets `.paused` and forgets the watch), the `git init` watch that `stopWatches(of:)` or `bareBoardDidChange` stopped, and the watch of a retired engine. That task can still give the batch that it has: `BoardEngine.receive(_:)` then runs `resolveConflicts` (file reads, and a write of a merged log) and waits for the gate, and `bareBoardDidChange` can run `git`. This can run after `close()` returns, which is the crash risk of ACPAgent 30w4z4s. Keep each watch that the host or an engine stops with `stop()` until its task ends, and make `close()` wait for each such task (`BoardWatch.end()` or `consumer.value`; the close holds no gate). Also make `receive(_:)` do nothing on a stopped engine before `resolveConflicts`. Add a test with a fake events service: hold a batch of a board in its receiver, release the last view so that the watch stops, close the host, and prove that no step of that batch (no conflict check, no gate, no publish) runs after the close returns.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `close()` / `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `runningOnBoard(postingPlansTo:_:)` — `checkOpen()` runs only at the start of a call. A call that started before the close continues after `close()` returns: it reads and writes the board, and at its end `releaseBoards()` runs `host.release` → `performWatchStep` → `stopWatches(of:)`, so `loadObserver.boardWatchesWillStop` and `engine.stopWatching()` run after the close. The steps of the watch chain (`queueStep`) are tasks that the close does not wait for either. The doc of `close()` says "A view reads and writes no board", and the card says that no callback runs after close. Make `close()` wait until each running call of each view of the host and each queued or running step of `watchControls` has ended (a call that is in flight then ends normally, or throws `KanbanHostClosedError` at its next step of the host), and make a step after the close do nothing. Add a test: hold a call at its start (`CallStartGate`), close the host, release the call, and prove that `close()` returns only after the call ended, and that no callback of the host runs after the close returns.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `hold(_:)` / `engine(identifiedBy:at:knownKey:)` — `checkOpen()` runs before the wait for the load and for the step of the chain, and not after them. When the close comes during these waits (for example a close during a held start, as in `closeDuringStartLeavesNoWatcher`), `startWatching(in:)` stops the new watcher and does no compare, but the hold returns a `HeldEngine` with no error. Then `resolveBoard()` registers the view in the closed host, and the call reads the board with no compare. After the step, check `isClosed` again: release the hold and throw `KanbanHostClosedError`. In `closeDuringStartLeavesNoWatcher`, expect `KanbanHostClosedError` from `start.task`, not `try?`.
- [x] `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` — The tests do not prove each item of the card. (a) `folderEventAfterCloseAppliesNothing` closes a board that a view holds (its watch ends with `end()`), and it checks only `recorder.appliedBatches` (`didApply` comes only after an apply that read a file). It does not prove that no callback runs: no receive, no conflict check, no publish, no load-observer call. Use a fake events service (`GivenFolderEvents` or an own `FolderWatcher(events:)`), give an event of the board folder after the close, and record each callback of the host and the engine; expect none. Do the same for a board that no view holds at the close. (b) No test of a subscription after the close (`subscribe` must throw `KanbanHostClosedError`). (c) No test of a close that is called two times, also at the same time. (d) No test of a close during a running call.
- [x] `divergence.md` §53 / `README.md` / `KanbanHost.close()` doc — §53 says that the close "waits until the task of each watch ends", and that after the close "a folder event does no board work". The doc of `close()` says "A view reads and writes no board". The README says "Then each file watcher and each change stream of the host has ended, and no folder change starts board work." These are not true now: see the items for the stopped watches, the running call, the second close, and the hold during the close above. After those items are closed, make §53, the README and the doc of `close()` tell what the code does (also what happens to a call that runs at the close). The words of the user and the ruling stay as they are; the ruling bullet of §16 and the README paragraph of the held boards agree with the code.

## Review Findings (2026-12-10 07:56)

> Scope: `review sha b107abfa..27d31022` — reviewed the diffs only — lines this change added or modified. 9 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Tool/KanbanHostClosedError.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift, so its declarations are unread

- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:481` `duplication/duplication` — The engine's new keep-until-ended machinery (a numbered dictionary, a Task that awaits the consumer and then forgets the entry with weak self, and a separate forget method) is written a second time in KanbanHost, where the same mechanism exists for folder feeds and watches. Two copies of the same bookkeeping can diverge in one place only. Extract one reusable type, such as a small `EndingTasks` keeper with `keep(_ task:)` and `wait()`, and use it in both BoardEngine and KanbanHost. It can own the numbering, the weak-self forget, and the close-time wait.
- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:514` `duplication/duplication` — The pair `keepUntilEnded(watch)` then `await watch.stop()` is repeated at each place the engine stops a watch with no wait: stopWatching (514-515), retire (572-573), and adopt (775-776). Each copy must keep the same order (keep first, then stop), and a later edit to one copy can silently drop the keep and reintroduce the lost-batch race that this change exists to fix. Extract one private helper, e.g. `stopKeepingTask(of watch: BoardWatch) async`, that does keep-then-stop, and call it from stopWatching, retire, and adopt. Keep movedWatch (814) on the same helper if its watch type can be unified.
- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:572` `duplication/duplication` — retire() repeats the keep-then-stop pair from stopWatching and adopt. It is the same logic with a different guard, so the three copies can drift apart. Call the shared keep-and-stop helper proposed for line 514 from retire, so the optional-unwrap is the only difference left.
- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:775` `duplication/duplication` — adopt() repeats the keep-then-stop pair for the moved watch, duplicating the same logic in stopWatching and retire. Route the stopped-engine branch through the shared keep-and-stop helper instead of inlining the two calls.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:800` `duplication/duplication` — retire(_:) repeats the git-init watch remove, keep, and stop block of stopWatches and bareBoardDidChange. Call the shared git-init stop helper proposed for line 704 instead of repeating the block.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:879` `duplication/duplication` — unloadableBoardDidChange repeats the keep-then-stop pair used in the other host watch stops (knownFolderDidChange at 1313-1314). Add one host helper, e.g. `stopKeepingTask(of watch: BoardWatch) async`, and call it from both places. Consider using it in the git-init sites above as well.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1414` `duplication/duplication` — bareBoardDidChange repeats the git-init watch remove, keep, and stop block a third time. Call the shared git-init stop helper here too. This block is the same across all three sites apart from the key it uses.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1693` `duplication/duplication` — KanbanHost.keepUntilEnded(_ watch:) repeats the BoardEngine.keepUntilEnded machinery. Both overloads of keepUntilEnded in this file also repeat the number-then-store-then-forget sequence. Use the shared keeper type proposed for BoardEngine.swift:481 here as well. The watch and feed overloads then differ only in what they pass in.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1693` `reuse/reuse` — The host's `keepUntilEnded(_ watch:)` reimplements the same keep-until-the-task-ends bookkeeping that the engine's `keepUntilEnded(_:)` and `forgetEnded(_:)` already do in BoardEngine.swift, in the same change. Two parallel copies of "store a task under a number, then remove it when the task ends" will drift apart, and the host copy also adds a third variant (`forget(_:whenEnded:)` and `forgetEndedTask(_:)`) for the same job. A close bug fixed in one copy stays in the other. Extract one small generic helper, for example a `EndingTasks` struct or a `keepUntilEnded(_ task:, in:)` function, that stores each `Task<Void, Never>` under a number and removes the entry when the task ends. Have BoardEngine and KanbanHost both use it. Each owner then keeps only its own dictionary and the close-time wait.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1721` `duplication/duplication` — forget(_:whenEnded:) and forgetEndedTask duplicate the Task-awaits-then-removes logic of BoardEngine.forgetEnded, so the weak-self cleanup pattern exists in two places. Move the await-then-forget behavior into the shared keeper type and delete the local copy.
- [x] `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift:118` `test-integrity/no-test-cheating` — `_ = try? await calling.value` discards the error of the call under test. The test asserts only the order of events (`callEnded` before `closeReturned`), so the test still passes if the call throws. The test does not prove that the call that the close must wait for succeeded. Await the call with `try await calling.value`, so a throw fails the test. If the call is expected to fail in some case, assert that exact error instead of discarding it. Make `closesDuringHeldCall` either propagate the error or return the call's outcome alongside the event order, and assert on it.

## Review Findings (2026-12-10 08:20, by hand)

> Scope: `b107abfa..27d31022` on lane/close (worktree kbunload), by hand: concurrency, process exit, tests, docs. Build: `/tmp/sah-build swift build --build-tests` complete. The close tests pass 3 of 3 runs. The engine read the new files from the main checkout, so 5 tool rules declined `KanbanHostClosedError.swift` and `HostCloseTests.swift`. I ran each of these 5 rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) by hand in the worktree on the two files: 0 findings. I read `README.md` and `divergence.md` §52 by hand (items below).
>
> The 7 items above: 1 (quiet host) and 5 (hold after the step) are fixed. 2 (second close) is fixed in the code; its test does not prove it (item H8). 3 (stopped watches) is fixed for the waits; `receive(_:)` is not fully fixed (H2). 4 (running calls) is fixed for calls; steps after the snapshot escape (H1). 6 (tests) is done, but two proofs are weak (H8, H9). 7 (docs) is changed, but the docs still tell more than the code does (H2, H3, H4, H6, H7, H10).
>
> Checked and correct: the close does not stop the shared `FolderWatcher` (each `BoardWatcher.stop()`/`end()` removes only the entries of Kanban). A load in flight goes into `engines` as `.loading` before its first wait, and `closeEngines()` waits for it. Each new watch (place, unloadable board, path-ref folder, `git init`) checks `isClosed` after its start. The order of the waits is correct: calls, host watches, steps, engines, folder feeds, stopped watches. `hostCloseDidStart()` is a requirement of the internal `BoardLoadObserver`, with a default that does nothing; it changes no behaviour. The view that owns its host comes only from an internal init (tests only).

- [x] H1 `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `closeEachTask()` — Step 3 waits only for the `lastStep` of each control at the time of the snapshot. A step that is queued later is not waited for: the release of a view that closes during the host close (`KanbanGraph.close()` → `releaseBoards()` → `host.release`), and the hold of a `session(workingDirectory:actor:)` load that is not a call. Before `closeEngines()` sets `isWatching = false`, such a step runs `stopWatches(of:)`: `loadObserver.boardWatchesWillStop` and `engine.stopWatching()` run during the close and can run after it returns; `hold(_:)` also calls `boardHoldWillWait`. The docs say that after the close "the observers get no call". Make `performWatchStep(of:)` do nothing when `isClosed` (the close does each stop), and after `closeEngines()` wait again until no control has a running step. Add a test: hold a release step at a gate during the close, and prove that no observer call comes after the close returns.
- [x] H2 `Sources/FoundationModelsKanban/Tool/BoardEngine.swift` `receive(_:)` — The engine checks `isStopped` only at the start. A batch that passed the check before the stop continues on a stopped or closed engine: the gate, the apply (file reads), `publishChanges`, and the second `resolveConflicts`. The doc of `receive(_:)` and §52 say "A stopped engine does nothing with the batch (no conflict check, no gate, no apply)". Check `isStopped` again after the first `resolveConflicts`, inside the gate before the apply, and before the second `resolveConflicts`. In `heldBatchEndsBeforeCloseReturns`, also expect that `batches.appliedBatches` is empty and that no second check ran.
- [x] H3 `Sources/FoundationModelsKanban/Tool/BoardEngine.swift` `close()` / `Sources/FoundationModelsKanban/Search/TaskSearch.swift` — The close does not wait for the background embeddings of the search of each board (`TaskSearch.update(from:)`: "The embeddings of the tasks that changed are done in the background"; the reload embed loop of `MetadataSearcher`). With an MLX embedder, this task runs after the close returns, while the other libraries stop: the crash risk of ACPAgent 30w4z4s. The README says "each other task of the host has ended". FoundationModelsMetadataRegistry says: "A process that ends calls only `waitForSaves()`, which waits for the embed too." Make `BoardEngine.close()` wait for the embeddings of its search (`TaskSearch.waitForEmbeddings()` or `waitForSaves()`). Add a test with a fake embedder that holds an embed at a gate: the close returns only after the embed ended.
- [x] H4 `KanbanHost.close()` doc / `README.md` / `divergence.md` §52 — The docs say "No task of the host or of its engines runs" after the close. These tasks are not waited for: the forget task of each kept watch or feed (`KanbanHost.forget(_:whenEnded:)`, the task in `BoardEngine.keepUntilEnded(_:)`), and the relay task of each subscription (`SubscriberRelay` in `ChangeFeed.swift`: `feed.finish()` cancels it and does not wait). Make the close wait for these tasks, or tell in the three docs which tasks can still run after the close, and that they do no board work.
- [x] H5 `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `close()` — A view that owns its host defers the host close while `runningOperations > 0`, but only `runningOnBoard(postingPlansTo:_:)` reads `closesHostAfterCalls`. A change round (`publish(_:skipping:)`) also counts in `runningOperations`. When a change round is the only operation at the close, the view sets the flag and returns, and the host does not close (it closes at a later call, or never). The host close must not run inside the round: the round runs in a batch task that the close waits for. Defer the host close only for a running call of the view (count the calls apart from the change rounds), and close the host at once when only change rounds run. Add a test: hold a change round of a view that owns its host, close the view, release the round, and prove that the host is closed (a call throws `KanbanHostClosedError`, and `watchedFolders` is empty).
- [x] H6 `KanbanHost.close()` doc / `README.md` / `divergence.md` §52 — A close that a caller awaits from inside a call of a view of the host never returns: `waitForRunningCalls()` waits for that same call. The same is true for a close inside a serial gate, a load (`boardLoadDidStart`), a step of the watches, or a batch (observer hooks). The docs do not tell this. Tell it in the three docs ("do not await the close from inside a call of the host"). Also make it fail at once: a task-local value that `runningOnBoard` sets, and a precondition in `close()`.
- [x] H7 `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `loadRelatedBoard(_:)` — When the close starts during a call, a related load throws `KanbanHostClosedError`, and this method makes it a `BOARD_UNREADABLE` warning. The call continues and can commit. The docs say that such a call "fails with `KanbanHostClosedError` at its next hold of a board". Throw `KanbanHostClosedError` again in `loadRelatedBoard(_:)`, as for a cancel. Add a test: hold a call at its start, start the close, release the call, and let it load a related board; expect `KanbanHostClosedError` and no write.
- [x] H8 `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` `closesDuringHeldCall(count:)` — The test releases the held call at once after it makes the close tasks. It does not wait until a close started. Thus the close can start after the call ended, and the test passes with no proof that the close waited. With two closes, nothing proves that the second close started while the first close waited. Wait for `CloseStartProbe.closeStart` before the release. For the second close, prove that it called `close()` before the release (for example, record its start in the test before it awaits, and wait for that record).
- [x] H9 `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` `CloseFixture.eventAfterClose()` — The probe watcher proves that the folder watcher gave the event. It does not prove that a watch of the host that was not stopped would have run before the read: both get the event at the same time, and the test reads `versions.checkedFiles` and `batches.appliedBatches` at once after the probe. A close that did not stop the watch can pass. Before the event, assert that the folder watcher has no registration of the host for the folder (for example the count of the streams of the folder in the fake events service is only the one of the probe).
- [x] H10 `README.md` / `divergence.md` §52 / `KanbanHost.close()` doc — After the close, `boardChanges(inFolder:)` gives a stream that ends at once, with no error. A feed whose start runs when the close starts reads the board, stops its watcher, and gives a stream that ends. The docs tell only the error of a new session, call, subscription, and board load. Tell what `boardChanges(inFolder:)` does after and during the close.
- [x] H11 `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` `HeldVersionSource.conflictVersions(of:)` — The held check waits with `TestGate.blockUntilReleased()`, which has no time limit. A test that does not release the gate blocks a thread of the pool for ever. Each gate wait must have a named limit. Use a blocking wait with the limit of the gate, and record an issue when the limit comes.

## Review Findings (2026-12-10 09:02)

> Scope: `review sha 986afa0c..8cd83c50` — reviewed the diffs only — lines this change added or modified. 20 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> The engine read the files from the main checkout, so 5 tool rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) declined `HostTasks.swift`, `KanbanHostCloseError.swift`, `KanbanHostClosedError.swift` and `HostCloseTests.swift`. I ran the run block of each of these 5 rules by hand in the worktree on the 4 files: 0 findings. The dead-code rule had no local index (0 call edges, sourcekit-lsp not installed). I checked dead code by hand: each new symbol has a caller.

- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:562` `duplication/duplication` — The `consume` site repeats the same `BoardWatch(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)` construction as `startWatching`. The copy is marked as changed, so the duplicate was introduced by this change. Use the shared helper proposed for BoardEngine.swift:520 here, so the watch is built in one place.
- [x] `Sources/FoundationModelsKanban/Tool/BoardEngine.swift:795` `duplication/duplication` — The `movedWatch` site repeats the same `BoardWatch` construction with the same owner, task registry, and receiver as the other two sites. Only the `of:` argument differs. The copy is marked as changed. Route this site through the shared helper, passing the started watcher as `of:`, so only the watcher construction differs.
- [x] `Tests/FoundationModelsKanbanTests/TestGate.swift:159` `reuse/reuse` — blockUntilReleased() records its time-limit issue with the same message string that waitUntilReleased() already records at line 149. The new synchronous wait copies the message instead of sharing it, so a change to the wording or the issue format has to be made in two places and can drift apart. Move the message into one private method on TestGate, for example `private func recordNotReleased()`, that calls Issue.record. Both waits call it when the limit ends first.

## Review Findings (2026-12-10 09:30, by hand)

> Scope: `986afa0c..8cd83c50` on lane/close (worktree kbunload), by hand: process exit, concurrency, tests, docs. No local build (note 68). I read the code only.
>
> Round 1, checked against the code. Fixed and ticked: the 11 engine items (the keep machinery is gone; `HostTasks` has the one copy; `closesDuringHeldCall` awaits the call with `try await`), H2, H3, H4, H6, H7, H9, H10, H11. Not fixed: H1 (see R1), H5 (the code is fixed, but the test of a held change round is not there), H8 (the proof of the second close is not there, see R7).
>
> Checked and correct: each task of the host goes through `HostTasks`: the steps (`queueStep`), the loads (`startLoad`), the start of the scan-place watches, the task of each `BoardWatch` (host and engine), the consumer of each `BoardFolderFeed`, and each `SubscriberRelay` task. A task goes into the registry under the lock before it can run, and removes itself at its end. `waitUntilEmpty()` loops until the registry is empty, so it also waits for a task that starts during the wait. `BoardWatcher.stop()` now waits for its forwarding task. Each task of the registry ends after the close: each watcher is stopped, each feed is finished, and a relay ends at its cancel (`AsyncThrowingStream`). A second close awaits the `closing` task. A step after the start of the close does nothing. `receive(_:)` checks the stop at the start, after the first conflict check, inside the gate (`applyPublishing`), and before the second check. `loadRelatedBoard(_:)` throws `KanbanHostClosedError` again, and `runCall` throws the error of the board. The close does not stop the shared `FolderWatcher`: each stop is a stop of a `BoardWatcher`. `BoardEngine.close()` waits for the embeddings of the search, and starts no new embed (the first `update(items:)` sets `firstEmbedIsPending` to false). The view counts its calls apart from the change rounds (H5, code part). `close()` from inside a call, a step, a load, a batch, or an observer hook stops at once with `KanbanHostCloseError.insideHostWork`.

- [x] R1 `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `session(workingDirectory:actor:)` / `startLoad(ofBoardAt:identity:knownKey:)` / `release(_:)` — The load of a new session is not a call, so the close does not wait for it. The close waits for the load task (`closeEngines()`), but the task of the caller of `session` goes on after the load, and it can go on after the close returns: `startLoad` runs `unloadableBoards.removeValue(forKey:)?.watch.end()` and `retireEngines(replacedBy:)` (each retire stops watches), and `hold(_:)` calls `loadObserver.boardHoldWillWait` and queues a step (a new task of the registry). A release of a view that closes after the host close also queues a new task of the registry. The docs say: "After the close returns, no task of the host or of its engines runs, and the observers get no call." Count the board load of `session(workingDirectory:actor:)` as a call (`callDidStart()` / `callDidFinish()`). In `startLoad`, when the host closed during the load, close the engine and throw `KanbanHostClosedError` before the other steps. Make `release(_:)` and `hold(_:)` queue no step and call no observer after the start of the close. Add a test: hold a session load at `boardLoadDidStart`, start the close, release the load, and prove that `session` throws `KanbanHostClosedError`, and that no observer call and no task of the registry comes after the close returns. Also add the test that H1 asks for (a release step held during the close).
- [x] R2 `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `retire(_:)` / `closeEngines()` — The host keeps a retired engine only weakly (`retiredEngines`). When no view holds a retired engine, the engine goes away, but the embed of its search can still run (the loop of `MetadataSearcher` holds the searcher while it embeds one chunk). The close does not wait for that embed, so an MLX embed can run after the close returns (the crash risk of ACPAgent 30w4z4s). In `retire(_:)`, start a task of the registry that awaits the embeddings of the search of the engine (`session.source.search.waitForEmbeddings()`), so that the close waits for it. Add a test with `GatedEmbedder`: retire an engine whose embed is held, let the view go, close the host, and prove that the embed ended when the close returns.
- [x] R3 `Sources/FoundationModelsKanban/Tool/HostTasks.swift` `isHostWork` / `KanbanHost.closeOrRefuse()` — The mark of host work is one task-local value for each host of the process, and each unstructured `Task` that starts inside host work gets it too. Thus a close of host B from inside a call of host A, and a `Task { await host.close() }` that an observer starts and does not await, stop the process with a precondition failure, but these closes do not wait for themselves and would return. Make the mark name its host (for example the `ObjectIdentifier` of the `HostTasks`), and refuse only a close of that host. Tell in the doc of `close()`, the README and §53 that a task that starts inside host work is host work. Add a test: a close of a second host from inside a call of the first host returns.
- [ ] R4 `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `followMovedBoards()` / `followMovedRelatedBoard(at:)` — The two loads of a moved board use `try?`. When the close starts during a call, `KanbanHostClosedError` becomes "the board went away": the view forgets the related board and ends the streams of its subscribers on that board, and the call goes on. The docs say that such a call "throws `KanbanHostClosedError` at its next hold of a board". Let `KanbanHostClosedError` go up from both loads (make `followMovedBoards()` throw it), as `loadRelatedBoard(_:)` does now. Add a test: a call that runs at the close, with a related board that moved, throws `KanbanHostClosedError`, and the subscriptions of the view on that board do not end because of the close.
- [x] R5 `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift` `close()` / `Tests/FoundationModelsKanbanTests/Tool/HostCloseTests.swift` `owningViewClosedInHostWorkClosesHost` — A view that owns its host and closes inside host work starts the host close in a `Task.detached` that nothing keeps and nothing awaits. The view close returns before the host close ends. The test waits only for the start of the close (`closeStart`), so the host close runs on after the end of the test. Keep the task of that close in the view, and give the test a way to await its end. Then make the test await it, and expect that `watchedFolders` is empty.
- [x] R6 `Sources/FoundationModelsKanban/Tool/BoardEngine.swift` `BoardWatch.init(of:heldWeaklyBy:keepingTaskIn:sendingBatchesTo:)` doc — The doc has two `- Parameters:` lines. The new paragraph about `HostTasks` is between them, inside the parameter list. Remove the first `- Parameters:` line, so that the paragraph is part of the discussion and the list starts one time.
- [x] R7 `divergence.md` §53 / `README.md` / `KanbanHost.close()` doc — The docs say more than the code does. (a) "After the close returns, no task of the host or of its engines runs, and the observers get no call": not true until R1 and R2 are fixed. (b) §53 Tests: "two closes at the same time (the second called before the release)": the test records an arrival before `await host.close()`, so it does not prove that the second close called the host before the release (H8). (c) §53: "a view that closes inside other host work ... closes its host in a task outside that work": tell that the view close returns before that host close ends (R5). After R1 to R5 and H8 are fixed, make the three docs tell exactly what the code does.

## Review Findings (2026-12-10 10:02)

> Scope: `review sha 8cd83c50..3dfff73d` — reviewed the diffs only — lines this change added or modified. 8 file(s) reviewed, 2 not reviewed. Counts: 0 findings, 0 confirmed, 4 refuted.

> 2 file(s) not reviewed — no validator matched: `README.md`, `divergence.md`. I read them by hand (items below).

> The engine read the files from the main checkout, so 5 tool rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) declined `HostTasks.swift`, `KanbanHostCloseError.swift`, `HostCloseTests.swift` and `HostCloseWorkTests.swift`. I ran the run block of each of these 5 rules by hand in the worktree on the 4 files: status 0, 0 findings. The dead-code rule has no local index (sourcekit-lsp not installed). I checked dead code by hand: each new symbol has a caller (`runAsWork`, `isInsideWork`, `waitForEmbeddings`, `watch(of:)`, `closedError(of:)`, `recordNotReleased()`, the two hooks; `runningCount`, `relatedBoardPaths` and `waitForHostClose()` are read by the tests).

## Review Findings (2026-12-10 10:40, by hand)

> Scope: `8cd83c50..3dfff73d` closely, and `986afa0c..3dfff73d` for regressions, on lane/close (worktree kbunload). No local build (note 68). Remote compile check `/tmp/sah-build-remote swift build --build-tests`: "Build complete! (23.27 sec)", exit 0, with 1 new warning in this change (N4).
>
> Open items, checked against the code. Fixed and ticked: H1 (`releaseStepAtCloseEndsBeforeReturn`; `release(_:)` queues no step after the start of the close), H5 (`owningViewClosedDuringChangeRoundClosesHost`), H8 (`hostCloseWillWaitForFirstClose`; the test waits for `secondClose` before the release), R1 (the session load is a call and runs as host work; `startLoad` closes the engine and throws before the other steps, and its `catch` takes the engine out of the table; `hold(_:)` checks the close first), R2 (the code and the test are there; a gap stays, see N2), R3 (the mark names its host; the docs tell the rule; a gap stays, see N3), R5, R6, R7, and the 3 engine items (`watch(of:)` makes each engine watch; `recordNotReleased()`). Not fixed: R4. The code of R4 is correct, but its test does not prove it (N1).
>
> Checked and correct: `KanbanGraph.host` is a `nonisolated let` of the actor type `KanbanHost` (Sendable, and it does not change), so it is safe. Internal access is the smallest that works: only `HostCloseTests` and `HostCloseWorkTests` read it, from the test module through `@testable import`. `private` and `fileprivate` do not reach them, and without `nonisolated` the synchronous reads of the tests need `await`. The two hooks are requirements of the internal protocols `KanbanCallObserver` and `BoardLoadObserver`, each with a default that does nothing. Only internal inits take an observer, so production has no observer. `hostCloseWillWaitForFirstClose()` is synchronous and does not suspend. `await observer?.changeRoundDidStart()` with no observer does not suspend; with a test observer it adds one suspension point in `publish(_:skipping:)`, and the H5 test needs that point. Thus there is no change of behaviour in production.
>
> R3, the rule: a close of the same host from a `Task` that its work started is refused, and `Task.detached` is the way out. The doc of `close()`, the doc of `HostTasks`, `KanbanHostCloseError`, the README and §53 tell this. The detection is not exact. (1) It refuses a close in a `Task` that the work does not await, and that close would return. This is the documented safe side of the rule. (2) The mark can name a registry that is gone (N3). The other refusals are correct: a close from a call, from a session load, from a task of the registry, or from a child of a task group in that work, would wait for itself. A close of a different host from that work runs (`closeOfOtherHostInsideCallReturns`).

- [ ] N1 `Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift` `movedRelatedBoardAtCloseFailsCall` — The test does not prove R4. The held call waits at `KanbanCallObserver.callDidStart()`. `runCall` calls it inside the gate, after `followingMovedBoards` already ran `followMovedBoards()`. After the release, the call loads the related board through `loadRelatedBoard(_:)` → `host.relatedEngine` → `checkOpen()`, and that throws `KanbanHostClosedError`. The call never gets to `followMovedRelatedBoard(at:)`. Thus the test also passes without the R4 change. Make the moved related board and the start of the close come before `followMovedBoards()` runs. For example, hold a change round with `HeldRoundProbe` (`changeRoundDidStart()` runs before `logRound` calls `followMovedBoards()`), move the related board, start the close, and release the round. Then prove that the round stops with no log, that `view.relatedBoardPaths` still holds the board, and that the subscription of the view on that board did not end before the close ended it. Also tell in §53 which test proves R4.
- [x] N2 `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` `retire(_:)` — The task of the retire waits only for the embeddings that run at the retire. A call that resolved the engine before the retire, and that waits for the gate while the batch retires the engine, then runs on the retired engine. A search of that call (`TaskSearch.page(for:filteredBy:in:first:after:)` → `update(from:)`) starts a new embed. When the view lets go of the engine (its next call or change round, `followMovedBoards()`), only the embed loop of `MetadataSearcher` keeps the searcher. The host keeps the engine only weakly, so the close does not wait for that embed. Thus an MLX embed can run after the close returns (ACPAgent 30w4z4s). The README ("the embeddings of each search (also of a board that a new repo replaced)") and §53 say more than the code does. Make the close wait for each embed of a retired engine, also for one that starts after the retire. For example, keep each retired engine strongly until the close, so that `closeEngines()` closes it and waits for its embeddings. Add a test: retire the engine during a held call, let the call search, let the view go, close the host, and prove that the embed ended when the close returns.
- [x] N3 `Sources/FoundationModelsKanban/Tool/HostTasks.swift` `workingRegistries` / `isInsideWork` — The mark holds the `ObjectIdentifier` of each registry, and the identifier does not keep the registry alive. A `Task` that starts inside the work of a host copies the mark, and it can run after that host and its `HostTasks` are gone. A new `HostTasks` can then get the same address. Then a close of the new host from that task is refused, and the process stops with a precondition failure, but that close would return. Keep the registries themselves in the task-local value (compare them with `===`), so that a task with a mark keeps its registry alive and the identity cannot be used again. Tell this in the doc of `isInsideWork`.
- [x] N4 `Sources/FoundationModelsKanban/Tool/HostTasks.swift` `runAsWork(_:isolation:)` — The build gives a new warning: "'withValue(_:operation:isolation:file:line:)' is deprecated: Prefer the 'nonisolated(nonsending)' overload with stricter execution on caller context semantics: withValue(_:operation:file:line:)". Use the `nonisolated(nonsending)` overload `withValue(_:operation:file:line:)` (make `runAsWork` and its operation `nonisolated(nonsending)`, and remove the `isolation` parameter), so that `swift build --build-tests` gives no warning from this package. Then check that the operation still runs on the isolation of the caller (`runningOnBoard`, `session(workingDirectory:actor:)`, `HostTasks.start(_:)`).

## Review Findings (2026-12-10 10:44)

> Scope: `review sha 3dfff73d..637c0a61` — reviewed the diffs only — lines this change added or modified. 5 file(s) reviewed, 2 not reviewed. Counts: 0 findings, 0 confirmed, 2 refuted.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Search/BoardEmbedder.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Tool/HostTasks.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Search/BoardEmbedder.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Tool/HostTasks.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Search/BoardEmbedder.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Tool/HostTasks.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Search/BoardEmbedder.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Tool/HostTasks.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Search/BoardEmbedder.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Tool/HostTasks.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostCloseWorkTests.swift, so its declarations are unread

## Review Findings (2026-12-10 10:49, by hand)

> Scope: `3dfff73d..637c0a61` on lane/close, read with `git show 637c0a61` and `git diff 3dfff73d 637c0a61` (not the working tree of kbunload, which can rebase). No local build (note 68). I did not compile in this round.
>
> The declined rules: the engine read the files from the main checkout, so 5 tool rules declined `Search/BoardEmbedder.swift`, `Tool/HostTasks.swift` and `HostCloseWorkTests.swift`. I took the 3 files at 637c0a61, and ran the run block of each of these 5 rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift) on them by hand: status 0, 0 findings. Each rule gives findings on its known bad sample, so each rule ran. I read `README.md` and `divergence.md` §53 by hand: they agree with the code.
>
> Open items, checked against the code. Fixed and ticked: N2, N3, N4. Not fixed: R4 and N1.
>
> R4 / N1. The code of R4 is correct. The new test `movedRelatedBoardInRoundAtCloseIsKept` holds a change round before `logRound` calls `followMovedBoards()`, moves the related board, starts the close, and releases the round. `followMovedRelatedBoard(at:)` then gets `KanbanHostClosedError` from `host.relatedEngine`, and the view keeps the board. Without the R4 change the view forgets the board, so the test proves this part. §53 names the test. But N1 asks for three proofs, and the test has only one (`view.relatedBoardPaths`). These two proofs are not there: (a) the round stops with no log (for example, `changeRoundCount` of the view does not change, or the change log of the view has no entry for the write); (b) a subscription of the view on the related board, made before the arm, does not end before the close ends it. R4 asks for proof (b) too. Add the two proofs.
>
> N2, each path to the embedder: the host keeps the raw embedder only in `embedder`, and gives it to a load only as a new `BoardEmbedder` (`embedder.map { BoardEmbedder(...) }`). `TaskSearch` gets that object, and the engine keeps the same object (`searchEmbedder`). The test init of `KanbanGraph` gives its embedder to the configuration of the host, so the same wrap applies. In FoundationModelsMetadataRegistry (e71698c), each call goes through the embedder of the searcher: the first embed and the reload loop (`embedPendingEntries` → `embeddedParts`: `tokenLimit()`, `tokenCounts(of:)`, the `tokenCounts` of the splitter, and `embed(texts:)`), and the embed of the query of a search (`embeddedParts(ofQuery:)`). Kanban makes no `SharedCatalogEmbedding` and calls no `MetadataIndex.build`. No path calls the raw embedder.
>
> N2, the state after a refusal: a refused call throws at once, and starts no task (`runUnlessRefused` gives `nil` before it starts one). `embedPendingEntries` catches each error and gives `nil`, so the chunk merges nothing: the vectors of a chunk merge only after each call of the chunk ended, thus no half vector. The pass ends, and the loop goes to `.idle`; it makes one more pass only for a newer catalog, which is refused again. The items stay pending. A searcher that waits for the flight of a refused lead (`LiveCatalog`) gets `nil` and embeds by itself. The query of a search uses `try?`, so a refused query gives the keyword rank and no error. `tokenLimit()` gives `Int??` through `runUnlessRefused`, and `guard let` unwraps one level, so an embedder with no limit still gives `nil` and not a refusal. The close sets `isClosed` and calls `refuseGuardedWork()` in one step of the actor before its first wait, so step 3 (`waitForEmbeddings`) and step 5 (`waitUntilEmpty`) end.
>
> N2, the keyword rank of a retired board: a person does not see it in normal use. Each call (`followingMovedBoards`) and each change round runs `followMovedBoards()` first, so the view moves to the engine of the folder that is now at the path before it searches. Only a call that resolved the engine before the retire, and searches after it, gets the keyword rank. That call reads the old folder already. A retired engine never comes back: a later load of the folder makes a new engine. The search of each other board does not change. The doc of `BoardEmbedder` and §53 tell this. Each refusal records one failed `catalogEmbed` span in the telemetry of the registry; this is the same as a failed embed.
>
> N2, the test: the item asked for a search on an engine that retires during a held call. With the new design that search is refused, and `retiredEngineRefusesNewEmbed` proves the refusal on the same object that `TaskSearch` uses. The old test of the embed of a retired engine that no one keeps proves that the close waits for an embed that runs.
>
> N3: the mark holds each registry with a strong reference. `HostTasks` holds only its `state`: the waits of the tasks that run now. It holds no host, no engine, and no board. A long-lived `Task` that gets the mark (for example a worker that the embedder of the host starts in an embed task) keeps only this small object alive, and after the close the registry is empty. A task of the registry held its registry before this change too (`self.remove(number)`), so the strong mark makes no new cycle. A new registry at a reused address never counts. The doc of `workingRegistries` and §53 tell this.
>
> N4: `runAsWork` is `nonisolated(nonsending)`, its operation is `nonisolated(nonsending)`, and it calls the overload of `withValue` with no `isolation` parameter. Thus the operation runs on the executor of the caller: the `KanbanGraph` actor (`runningOnBoard`), the `KanbanHost` actor (`session(workingDirectory:actor:)`), and the task of `start(_:)`. The call of the deprecated overload is gone. I did not compile (note 68); the next build of the lane must show no warning from this package.