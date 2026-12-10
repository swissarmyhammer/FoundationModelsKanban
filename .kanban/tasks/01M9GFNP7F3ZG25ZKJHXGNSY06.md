---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9grhb08c1xch7fdteyt9k85
  text: |-
    ### finish iteration — resumed after the agent stopped (weekly limit)
    - implement: changed — lane/places e87d66b8 (the place watches stop at zero users; a dropped view lets go; each close wait ends at a cancel) and 8f0452b9 (two test fixes)
    - test: green — remote full run pl5 after 8f0452b9: "Test run with 2142 tests in 192 suites passed after 82.888 seconds with 2 known issues" (the 2 known issues are the TestGate limit tests that expect them); warnings are only the remote toolchain's backtrace notice
    - commit: 8f0452b9 on lane/places (pushed); main is 5e17ce14
    - next: review 5e17ce14..8f0452b9
  timestamp: 2026-12-10T19:57:56.616019+00:00
- actor: claude-code
  id: 01m9gsst82pgf36pe4jvkrvawx
  text: |-
    ### review — findings
    - evidence: `review sha 5e17ce14..8f0452b9` (8f0452b9) gave 2 findings. A read of the code by hand gave 13 more. All 15 are open in the description.
    - compile: `/tmp/sah-build-remote swift build --build-tests` in the lane worktree: "Build complete!", exit 0, no line with "warning:". No test ran in this review.
    - skipped rules: the tool read the main checkout, thus it did not read ViewUseOwner.swift, HostTasksTests.swift and PlaceUseTests.swift for 5 rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift). I ran the script of each rule on the 3 files in the worktree. Each script gave no finding. Each script gave findings on its fail fixture.
    - dead code (by hand, no local index): one item, the return value of `startUnlessRefused`.
    - most important: (1) a cancel does not end the waits in `closeEngines()`; (2) a cancel of a second caller ends the close of the first caller; (3) three races in the resume of a scan place can give old data or a place with no watch; (4) `releaseBoards()` can remove the uses of a new call.
    - good by read of the code: each session hold adds and removes the same places one time; the drop of a view captures no `self` and starts no task after the close of the host; the wait registration in `waitUntilEmpty()` and `waitForRunningCalls()` cannot lose a cancel.
    - next: implement corrects each open item. The card stays in review.
  timestamp: 2026-12-10T20:20:02.946607+00:00
- actor: claude-code
  id: 01m9gst7jgb1n6105zefy92aw7
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — e87d66b8, 8f0452b9 (lane/places)
    - test: green — full run 2142 tests in 192 suites, 2 known issues
    - commit: 8f0452b9
    - review: findings — HostTasks.swift:210, KanbanGraph.swift:571, KanbanHost.swift:1285, KanbanHost.swift:1206, KanbanHost.swift:1290, KanbanGraph.swift:600, KanbanHost.swift:1561, KanbanHost.swift:1948, KanbanHost.swift:1900, HostTasks.swift:208, HostTasks.swift:124, KanbanGraph.swift:566, README.md:122, divergence.md:1716, PlaceUseTests.swift:19
  timestamp: 2026-12-10T20:20:16.592403+00:00
- actor: claude-code
  id: 01m9gt55sz35gwn30pvq2s04ex
  text: |-
    ### implement — picked up the 15 findings (research done)
    - Plan for the places: one state for each place (users, scanned, released, watch, compare mark, last step) and one chain of steps, as the engine watch steps. The compare runs in the same actor step that keeps the watch.
    - Plan for the close: the closing caller starts each stop in a task of the host, and waits only in cancellable waits of its own (calls, then `HostTasks.waitUntilEmpty()`). No shared closing task that a caller can cancel.
    - Uses: each period of holds of a view gets its own `ViewUseOwner`.
    - Tests first: two new hooks of `BoardScanObserver` go in before the red run.
    - No conflict found between findings or with a documented contract.
  timestamp: 2026-12-10T20:26:15.231405+00:00
- actor: claude-code
  id: 01m9gv99rnads12tm13vbcyxt5
  text: |-
    ### implement — changed
    - evidence: all 15 review findings fixed and ticked. bbead310 on lane/places; 11 files: Tool/KanbanHost.swift, Tool/KanbanGraph.swift, Tool/HostTasks.swift, Tool/ViewUseOwner.swift, Tool/BoardEngine.swift, CrossRepo/ScanChange.swift, HostTasksTests.swift, PlaceUseTests.swift, PlaceRaceTests.swift (new), README.md, divergence.md
    - design: one `ScanPlaceState` for each place with one chain of steps (`queuePlaceStep`); the keep of a watch and the compare are one actor step. The close has no shared task any more: each caller waits in its own cancellable waits (running calls, then `HostTasks.waitUntilEmpty()`), and each stop runs in a task of the host. Each period of holds of a view has its own `ViewUseOwner`.
    - two new hooks of `BoardScanObserver` (`placeStepWillWait`, `latePlaceWatchWillEnd`) let the tests gate the orders.
    - red run on the old sources (plus the two hooks): 24 tests, 15 issues; 11 tests failed. The 4 new tests that passed there cover behaviour that was already correct and had no test (late start ends, drop ends subscriptions, drop after close, cancel during a running call).
    - no conflict between findings or with a documented contract.

    ### test — green
    - evidence: `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all /tmp/sah-build-remote swift test` on the committed tree: "Test run with 2158 tests in 193 suites passed after 87.315 seconds with 2 known issues." (the 2 known issues are the TestGate limit tests that expect them). No warning from this package; the log has the toolchain backtrace notice and one build-system warning of the dependency mlx-swift ("missing creator for mutated node").

    ### commit — changed
    - evidence: bbead310 fix(host): one chain of watch steps for each scan place; each wait of the close ends at the cancel of its own caller (^xgnsy06); pushed 8f0452b9..bbead310 to origin/lane/places. Not merged; main not touched. The worktree had no .kanban change.
    - next: review 8f0452b9..bbead310
  timestamp: 2026-12-10T20:45:58.933133+00:00
- actor: claude-code
  id: 01m9gwq4709ya7f0tke08mvrjn
  text: |-
    ### review — findings
    - evidence: `review sha 8f0452b9..bbead310` (commit bbead310) gave 0 findings. A read of the code by hand gave 1 finding. It is open in the description: `Tool/KanbanHost.swift:1384` (`releaseUses(of:)`).
    - the 15 items of the first review: 14 are fixed in the code. The item for `releaseBoards()` (`KanbanGraph.swift:600`) is fixed only in part. Each period of holds has its own `ViewUseOwner`, and a watch with no user ends at once. But `releaseUses(of:)` makes its list one time and then waits at each stop of a watch. A call that comes during that wait can lose the watch of a folder that it uses.
    - good by read of the code: the chain of each scan place has no step that waits for itself, loses no watch, and gives no old index as current. Each wait of the close ends at the cancel of its own caller, and I found no deadlock between the chain and the close. The two new hooks of `BoardScanObserver` are internal and do nothing by default. The new tests use gates with time limits. Apart from the finding, README and `divergence.md` §53 and §55 agree with the code.
    - skipped rules: the tool read the main checkout. Thus it did not read ViewUseOwner.swift, HostTasksTests.swift, PlaceRaceTests.swift and PlaceUseTests.swift for 5 rules (disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift). I ran the script of each rule on all 9 changed Swift files in the worktree. Each script gave no finding. Each script gave findings on its fail fixture.
    - dead code (by hand, no local index): none found.
    - build and test: this review ran no build and no test.
    - next: implement corrects the open item. The card stays in review.
  timestamp: 2026-12-10T21:11:00.576806+00:00
- actor: claude-code
  id: 01m9gwqfc15atcwz5twc17vjhb
  text: |-
    ### finish iteration 3 — findings
    - implement: changed — bbead310 (all 15 first-review items)
    - test: green — 2158 tests in 193 suites passed, 2 known issues
    - commit: bbead310
    - review: findings — Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1384 (releaseUses stops a watch that a call began to use during an await; same in the unloadable-board loop)
  timestamp: 2026-12-10T21:11:12.001834+00:00
- actor: claude-code
  id: 01m9gx0s7ktrsvx7p4zhkejbbe
  text: |-
    ### implement — picked up the open finding (`releaseUses(of:)`)
    - Confirmed by a read of the code: both loops of `releaseUses(of:)` await a stop between two removals.
    - Same cause, second place: `retireEngines(replacedBy:)` makes the list `replaced` and then awaits `retire` for each entry. A second `retire` of one engine also stops the `git init` watch of a newer engine of the same folder, because `retire` removes `bareBoardWatches[identity]` with no `isLoaded` check.
    - Plan: take each watch out of the tables in one actor step, then stop. Tests first, with one new hook of `BoardScanObserver` at the stop.
  timestamp: 2026-12-10T21:16:17.011659+00:00
- actor: claude-code
  id: 01m9gyncy3xfr95zka1t1h7ssr
  text: |-
    ### implement — changed
    - evidence: the finding at `Tool/KanbanHost.swift:1384` is fixed and ticked. 4 files: Tool/KanbanHost.swift, CrossRepo/ScanChange.swift, Tests/.../Tool/PlaceRaceTests.swift, divergence.md.
    - `releaseUses(of:)`: the new `takeUnusedWatches(afterRemoving:)` takes each unused folder watch and unloadable-board watch out of the tables in one actor step; then the watches stop.
    - same cause, second place: `retireEngines(replacedBy:)` now takes each engine out of the tables (`takeOutOfTables(_:)`) before it stops one. A second `retire` of an engine no longer stops the `git init` watch of a newer engine of the same folder.
    - also checked: `stopUnneededWatches`, `keepPlaceWatch`, `publish` and `pathCopy(namedBy:)` read the current state again for each entry, or only read. `resumedKnownFolder` holds one record (not a list) over the start of its watch; I did not change it.
    - doc link in `board(ofFolderAt:usedBy:)` names `recordBoard(_:ofFolderAt:folderMark:usedBy:)`.
    - one new hook, `BoardScanObserver.unusedWatchWillStop(watching:)`, lets the tests hold a stop.
    - red run (old logic plus the hook): "Test run with 12 tests in 1 suite failed after 0.438 seconds with 3 issues." The 3 new tests failed: second folder, second unloadable board, second retire. The change in `retireEngines` itself has no test of its own; the second-retire test covers the stop of the newer watch.
    - format: the repository has no `.swift-format` file. `swift format` with no configuration rewrites each file with 2 spaces; I used 4 spaces and 120 columns, which leaves the HEAD files unchanged.

    ### test — green
    - evidence: `SAH_REMOTE_HOST=m5u1.local SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all /tmp/sah-build-remote swift test`: "Test run with 2161 tests in 193 suites passed after 78.683 seconds with 2 known issues." (the 2 known issues are the TestGate limit tests that expect them). No warning from this package; the log has the toolchain backtrace notice and one build-system warning of the dependency mlx-swift ("missing creator for mutated node").
    - no test ran on m3u1: the one run that could go there was stopped while it still waited for a slot.

    ### commit — changed
    - evidence: e8440011 fix(host): a release takes each unused watch out of the tables before it stops one (^xgnsy06); pushed bbead310..e8440011 to origin/lane/places. Not merged; main not touched.
    - next: review bbead310..e8440011. The card stays in doing.
  timestamp: 2026-12-10T21:45:01.123351+00:00
- actor: claude-code
  id: 01m9gytyrgmtqq0xtxhjbg5fjm
  text: |-
    ### review — clean
    - evidence: `review sha bbead310..e8440011` (commit e8440011) gave 0 findings. A read of the code by hand gave 0 findings. All earlier items are checked.
    - the fix is correct. `releaseUses(of:)` removes each unused watch from the tables in one actor step, with no await. Then it stops only the watches that it removed. `retireEngines(replacedBy:)` does the same. A second `retire` of an engine does not touch the `git init` watch of the newer engine.
    - a new use during a stop: the tables stay consistent. A folder has its paused record, thus the call starts a new watch. An unloadable board has no mark, thus the call loads the board again. A new engine can keep a new `git init` watch. The old stop does not remove the new entries. A late batch of an old watch reads the current table entry. At worst, the host reads files or git again.
    - close: a close that starts during a release waits for the task of each removed watch. The release loop stops each of these watches.
    - tests: the 3 new tests are deterministic. 2 tests hold the first stop at a `TestGate` with a name and the default time limit. The third test has no wait, because its steps run in sequence. The change of order in `retireEngines` has no test of its own. The second-retire test covers the new `isLoaded` guard.
    - skipped files and rules: the tool read the main checkout. Thus these rules did not read PlaceRaceTests.swift: disallowed-constructs-swift, function-length-swift, idioms-swift, magic-numbers-swift, missing-docs-swift. No validator matches `divergence.md`. I ran the script of each of the 5 rules on the 3 changed Swift files in the worktree. Each script gave no finding. Each script gave findings on its fail fixture. I read the change of `divergence.md` by hand. It agrees with the code.
    - dead code (by hand, no local index): none. Each new symbol has a caller.
    - build and test: this review ran no build and no test. The implement step records 2161 tests that passed.
    - next: the card is in done. e8440011 is not merged into main.
  timestamp: 2026-12-10T21:48:03.216850+00:00
- actor: claude-code
  id: 01m9gyvcjfztrr73wr9qbjqnrk
  text: |-
    ### finish iteration 4 — clean
    - implement: changed — e8440011 (a release takes each unused watch out of the tables before it stops one)
    - test: green — SAH_REMOTE_HOST=m5u1.local: 2161 tests in 193 suites passed, 2 known issues
    - commit: e8440011
    - review: clean — bbead310..e8440011, 0 findings; all 16 items checked; card done
    - next: merge to main
  timestamp: 2026-12-10T21:48:17.359192+00:00
position_column: done
position_ordinal: ffff8880
title: Scan-place watches stop when no session uses that place (keep the index, check again at next use)
---
ACPAgent's leak check (its card y022hpv, 2026-12-10): after a session closes, HostKanban.shared still watches that session's folders: `<folder>/.kanban`, `<repo>/.kanban` and `<folder>`. In an app that runs for days, each folder a session ever opened stays watched.

What is already true on main b88428be (card r5v2k7m, "keep in memory, stop watching"): a board's `.kanban/` watcher and a bare board's git-init watch stop when no session VIEW holds the board — but only after the view's `close()`. A view that is never closed keeps its boards watched. First check: does ACPAgent's session tool factory (KanbanOperationTool.sessionToolFactory / its session close) call `close()` on the KanbanGraph view? If not, that alone explains `<folder>/.kanban` and `<repo>/.kanban`.

What is NOT released: the scan-place watches (`placeWatches`, `locator.places(around: root)`), and the folders a path ref named (`knownFolders`) and boards that could not load. They end only at the host's close().

Do (the same pattern as the user's ruling for boards: keep in memory, stop watching): count the sessions that use each scan place (each place of `places(around:)` of a session's root); at zero, stop the place's watch and keep the index; at the next use, start the watch first, then check the place again (rescan only what changed, or rescan the place) before the index is read. The same for path-ref folders and unloadable boards, if they belong to a session. Test: open and close N sessions on one folder; the watched folders (and the route count on the shared watcher) go back to their start, and a folder created while unwatched is found at the next use.

## Review Findings (2026-12-10 13:58)

> Scope: `review sha 5e17ce14..8f0452b9` — reviewed the diffs only — lines this change added or modified. 12 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its declarations are unread

- [x] `Sources/FoundationModelsKanban/Tool/HostTasks.swift:210` `reuse/reuse` — `waitUntilEmpty()` allocates a new registry number with its own `state.withLock { state in state.lastNumber += 1; return state.lastNumber }`. That is a third copy of the number allocation, alongside `start(_:_:)` and `startTask(in:doing:running:)`. The shared allocation logic is repeated instead of being called from one helper, so a change to how numbers are handed out has to be made in three places. Add one small helper on `State`, or a private `nextNumber()` method on `HostTasks`, that increments `lastNumber` and returns the new value. Use it in `start`, `startTask`, and `waitUntilEmpty`.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:571` `duplication/duplication` — The `deinit` release sequence repeats the release sequence of `releaseBoards()`: it loops over the holds and calls `host.release(hold)`, then calls `host.releaseUses(of:)` on the view's use owner. Both copies must release the same things in the same order. If one gains a step, such as a new kind of hold or a new use, the other silently leaks watches or folder uses. Extract one helper, for example `static func releaseHolds(_ holds: [HeldEngine-hold type], owner: ViewUseOwner, from host: KanbanHost) async`, that does the loop and the `releaseUses` call. Call it from `deinit`'s task and from `releaseBoards()`. The deinit task captures `host`, `released`, and `owner` rather than `self`, so a static or free helper fits without retaining the view.

## Review Findings (2026-12-10 14:10)

> Scope: `5e17ce14..8f0452b9`, read by hand in the worktree `lane/places`: concurrency, close of the process, docs, tests, dead code. These findings come from a read of the code. No test ran for them.

- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1285` `manual/concurrency` — A second session view can read the old index while the first view starts the watch of a paused place again. `usePlaces` removes the place from `pausedPlaces` before it awaits `watch(resumed)`, and it applies `.place` to `scanCache` only after that wait. A second `usePlaces` for the same place in that interval gets count 2, finds no paused mark, and returns at once. Its view then reads `scanIndex(around:)`, which has no check against the marks yet. `currentScanIndex` can also give the old index as current after the watch is kept and before the compare runs. Keep the resume (the start and the compare) as one task for each place, and let each `usePlaces` of that place await it before it returns. Add a test with a gate at the start of the watcher and two views.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1206` `manual/concurrency` — A place can have users and no watch. A start S runs. The count goes to zero, so the place is paused. `keepPlaceWatch` sees the pause and awaits `watch.end()`, while `placeWatchStarts` still holds S. A new view then removes the paused mark, joins S in `watch(_:)`, and S keeps no watcher. The compare runs with no watch, so a later change is lost. At the release, `pausePlace` finds no watch and no start, so it does not pause the place, and the next use does no compare. After the joined start ends, `usePlaces` must check that the place has a watch, and start one if not, before the compare. Add a test with gates for this order.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1290` `manual/concurrency` — A failed start of the watch at the resume loses the paused mark. `usePlaces` removes the mark, `watch(resumed)` fails, and the compare runs one time. At the release, `pausePlace` finds no watch and no start, so it adds no mark. At the next use there is no compare, and `scanIndex(around:)` gives the old index although files changed while no watch ran. Keep the place paused when it has no watch after the start, so that each later use compares it again. Add a test with a watcher that cannot start.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:600` `manual/concurrency` — `releaseBoards()` can remove the uses of a call that started during its waits. The holds are taken away before the first await, but `releaseUses(of: useOwner)` runs after the awaits and removes each use of the owner, also the uses that the new call just added. The watch of a folder that the open view uses then stops, and a board that could not load is forgotten. If the git read or the watch start of the new call still runs, `releaseUses` finds no `knownFolders` entry, and `keepKnownFolder` (or `markUnloadable`) later keeps a watch that has no user. That watch runs until the close of the host. Give each period of holds its own `ViewUseOwner` (replace it in the same synchronous step as `holds = ViewHolds()`, and release the old one). Also end at once a folder watch or an unloadable watch whose start ends when it has no user. Add a test.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1561` `manual/correctness` — A paused record does not resolve a ref by its key, and a view that resolves a key through `pathCopy(namedBy:)` is not counted as a user of the folder. Thus view B can use a board by its key, and when view A (which named the path) closes, the key of B does not resolve any more. A new session also cannot use the key until some call names the path again. The card says to keep what the host knows and to check it at the next use. The docs of `knownFolders`, `board(ofFolderAt:)`, `pathCopy(namedBy:)` and `KanbanGraph.resolution(of:current:)` still say that a later ref with the key resolves. Let `pathCopy(namedBy:)` also read the paused records, resume and check the one that matches, and count the view as its user. Add a test.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1948` `manual/process-exit` — A cancel does not end each wait of the close. `closeEngines()` awaits `load.value` of a load that runs, and `BoardEngine.close()` awaits `watch?.end()` (that is, `consumer.value`) and `waitForEmbeddings()` (`MetadataSearcher.waitForEmbeddings` awaits `task.value`). None of these ends at a cancel. An embedder or a load that never ends stops a cancelled close for ever. After a cancel ends the wait for the calls, a hung call that holds a gate can also keep the task of a watch, and thus `watch.end()`, waiting. This is against the card (3), the doc of `close()` ("A cancel of the task of a caller ends the close early") and the doc of `HostTasks`. Make each of these waits end at the cancel (for example, stop the watch with no wait and let `tasks.waitUntilEmpty()` do each wait). Add tests with a held embed and a held load.
- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1900` `manual/process-exit` — A cancel of one caller of `close()` ends the close of each other caller. `waitForEnd(of:)` calls `closing.cancel()` on the shared task of the first close, also when the cancelled caller is a second caller. The first caller, which no one cancelled, then returns while tasks of the host still run. This is against the doc: "A close that a cancel did not end returns only after each such task ended." Let each caller end only its own wait at its cancel, and cancel the shared steps only when no caller waits any more. Add a test with two callers.
- [x] `Sources/FoundationModelsKanban/Tool/HostTasks.swift:208` `manual/process-exit` — `waitUntilEmpty()` does not check the registry again after it resumes. `remove(_:)` resumes the waiter when the registry is empty, but a task can start before the waiter runs. The method then returns that task although no cancel occurred, and `closeEachTask` logs "A cancel ended the close of the host". The code before this change read the registry again in a loop. Wait in a loop until the registry is empty or the task is cancelled.
- [x] `Sources/FoundationModelsKanban/Tool/HostTasks.swift:124` `manual/dead-code` — No caller and no test reads the `Bool` that `startUnlessRefused(_:_:)` returns. The one caller is the `deinit` of `KanbanGraph`, and `@discardableResult` hides it. Remove the return value, or add a test that reads it (for example: after the close of the host, the drop of a view starts no task).
- [x] `Sources/FoundationModelsKanban/Tool/KanbanGraph.swift:566` `manual/docs` — The doc says that `close()` "lets go at once, also while a call runs". The code does not: `close()` calls `releaseBoards()` only when `runningOperations == 0`, and the doc of `close()` says so. `divergence.md` §55 ("A dropped view") has the same false sentence, and `README.md` says "lets go at once". Write what the code does in all three places.
- [x] `README.md:122` `manual/docs` — The new text says that the host keeps what it knows of a folder that no session uses. It does not tell that a board that could not load is forgotten, or that a key ref does not resolve through a paused record. The text also gives "ends the subscriptions" as a difference of `close()`, but a dropped view ends its subscriptions too. Write what the code does.
- [x] `divergence.md:1716` `manual/docs` — "Without the changes of this section, the tests of the new repo, the changed remote, the git init, the unloadable board and the left watches fail" does not name the test of the two sessions (`sharedPlaceStaysWatched`). Its last expectation (the place is not watched after the second close) also needs the change. Correct the list.
- [x] `Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift:19` `manual/tests` — These new behaviors have no test: a place watch whose start ends after the count went to zero ends at once; a dropped view ends its subscriptions; the drop of a view after the close of the host starts no task; a cancel ends the wait of the close for a running call (`closeEndsAtCancel` holds only a task of the registry). Add a test with a gate and a named limit for each.

## Review Findings (2026-12-10 14:46)

> Scope: `review sha 8f0452b9..bbead310` — reviewed the diffs only — lines this change added or modified. 9 file(s) reviewed, 2 not reviewed.

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceRaceTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/disallowed-constructs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> disallowed-constructs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its constructs are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceRaceTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/function-length-swift' declined an item — it judged the rest of the code, and this it could not judge:
> function-length-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its bodies are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceRaceTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/idioms-swift' declined an item — it judged the rest of the code, and this it could not judge:
> idioms-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceRaceTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/magic-numbers-swift' declined an item — it judged the rest of the code, and this it could not judge:
> magic-numbers-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its literals are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Sources/FoundationModelsKanban/Tool/ViewUseOwner.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/HostTasksTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceRaceTests.swift, so its declarations are unread

> ⚠️ tool rule 'code-hygiene/missing-docs-swift' declined an item — it judged the rest of the code, and this it could not judge:
> missing-docs-swift found no file at Tests/FoundationModelsKanbanTests/Tool/PlaceUseTests.swift, so its declarations are unread

> The engine gave no finding. The script of each of these 5 rules then ran on each of the 9 changed Swift files in the worktree of `lane/places`, and gave no finding. A read of the code by hand gave the finding below. No test ran for it.

- [x] `Sources/FoundationModelsKanban/Tool/KanbanHost.swift:1384` `manual/concurrency` — `releaseUses(of:)` can stop the watch of a folder that a new call uses. Thus the item for `releaseBoards()` (`KanbanGraph.swift:600`) is not fully fixed. `unusedKeys(afterRemoving:from:)` makes the list of the folders with no user one time, and the loop then awaits `known.watch.stop()` for each folder of the list. The host actor can run other calls during that wait. A call with a different `ViewUseOwner` (of the same view during `releaseBoards()`, or of a different view) can name a later folder of the list: `board(ofFolderAt:usedBy:)` adds its owner to `knownFolderUsers` and gives the watched record. The loop then removes `knownFolders[path]`, pauses the record, and stops the watch, although the folder has a user. The loop over `unloadableUsers` has the same cause: during the stop of the watch of the first board, a call can get the kept error of the second board and become its user, and the loop then forgets that board. This is against the new docs of `ViewUseOwner` and `releaseBoards()`, and against `divergence.md` §55 ("a release removes no use of a call that started during the release"). Take each watch out of `knownFolders` and `unloadableBoards` in the same actor step that finds the keys with no user, with no await between them. Then stop the watches that you took. Add a test: one view names two folders, and a second call names the second folder while the stop of the first watch waits.