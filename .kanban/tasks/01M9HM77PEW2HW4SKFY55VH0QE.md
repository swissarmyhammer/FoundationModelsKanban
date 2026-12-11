---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jg4kjcpnb2bqbp16p6fkr6
  text: 'FolderWatch (folderwatch-c8, 2026-12-11): FolderWatch main 2564112539e1998a01d10ad3b968a33a6cdee66b REMOVES the protocol requirement `FolderEventStream.flush()`. Two forwarding test wrappers call it: Tests/FoundationModelsKanbanTests/Tool/StreamEndSignal.swift:96 and Tool/UnheldBoardTests.swift:787. At this pin, delete the call and the wrapper''s flush() method. Take it together with 8b999c7b, after the step 5 window.'
  timestamp: 2026-12-11T12:09:39.660058+00:00
- actor: claude-code
  id: 01m9jr4aexhsmgbgnh700ce39b
  text: 'UNHELD (coordinator swissarmyhammer-4e, 2026-12-11): move the FolderWatch pin now to main 9690da13c0bb592839323f43a26bf0e37a97befc (small commit, run, push). It fixes two faults of 0a41fca1: a missed root-change report at a stream change (measured, 3 of 100) and a deadlock shape in two handlers, one in FolderWatchTestSupport. The coordinator says the API change is additive only; FolderWatch said 2564112539 removes `FolderEventStream.flush()` — check whether 9690da13 holds that removal. This is next after ^aq41nrr.'
  timestamp: 2026-12-11T14:29:18.941363+00:00
- actor: claude-code
  id: 01m9jsr4dpkaksetzqavmbzke5
  text: 'Research and implementation (2026-12-11). 9690da13 holds 8b999c7b (one marker and one rescan for each add), the removal of `FolderEventStream.flush()` (98d5ca1, so the API change is not only additive), the new requirement `hasEventLog(onDevice:)` (default false), and the two fixes (83e5371/f2296bd/aeed09a/cb48afe for moved folders; 14c190e for the deadlock shape). No source of a pinned package (CodeContext, Extras, Multitool, Router) implements the two seams. This package has no wrapper of SystemFolderEvents. The three test fakes wrap QuietFolderEvents, which gives no events, so their event ids do not matter. grep found no test that waits for a `.live` batch after the add of a different folder. New test `BoardFolderProofTests.secondWatchKeepsFirstFolderLive` was red at 0a41fca1. Changed: the two Package.resolved files, the two `flush()` wrappers, the docs of BoardWatcher and KanbanHost.watchedFolderChanges, divergence.md §57. ARCHITECTURE.md needs no change.'
  timestamp: 2026-12-11T14:57:36.694316+00:00
- actor: claude-code
  id: 01m9jsxyrywrsycv1x1jnnc4bj
  text: 'What did not work: the first form of `secondWatchKeepsFirstFolderLive` discarded the stream of `boardChanges` with `_ =`. The release of the stream ends it and stops the watch, and a stop makes the next stream keep no proof, so the test failed at both pins (full run at 9690da1: 2199 tests, this one failure; the other 4 issues are known issues). A test of a kept proof must hold each stream.'
  timestamp: 2026-12-11T15:00:47.518595+00:00
- actor: claude-code
  id: 01m9jt9jt9m42h8jkt55qmyczs
  text: |-
    ### implement — changed
    - evidence: commit 92cd57b9. `swift test` on m5u1: "Test run with 2199 tests in 199 suites passed after 66.061 seconds with 4 known issues." `swift test --package-path IntegrationTests`: "Test run with 2 tests in 2 suites passed after 0.168 seconds." The corrected new test was red at 0a41fca1 and is green at 9690da13.
    - next: review. Not pushed.
  timestamp: 2026-12-11T15:07:08.489067+00:00
- actor: claude-code
  id: 01m9jtdf8wpc350b32k5bv367m
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — FolderWatch 9690da13, flush() deleted from two test wrappers, docs, one new test
    - test: green — "Test run with 2199 tests in 199 suites passed after 66.061 seconds with 4 known issues."; IntegrationTests 2 passed
    - commit: 92cd57b9, d4a8b95a (local)
    - review: findings — Observe/BoardWatcher.swift:16-17, divergence.md:997 and :1748, Tests/.../BoardFolderProofTests.swift:151-152 (4 doc/comment claims not true as written)
  timestamp: 2026-12-11T15:09:15.932571+00:00
- actor: claude-code
  id: 01m9jttd2bcfs61qrrca2ax99t
  text: 'Fixed the 4 findings of 2026-12-11 09:08, from the FolderWatch source at 9690da13 (FolderWatcher.swift, CarriedProofs.swift, EventRouter.swift). The same fault was also in: the KanbanHost.watchedFolderChanges doc ("each live folder stays live"), the BoardEngine.load doc (a directory that is live already gets no `.live` batch), the suite doc and the suite name of BoardFolderProofTests, and divergence.md §16 Gap 4, the §16 and §34 notes that point to §57, and the §57 title, header and bullets. Comment and doc changes only.'
  timestamp: 2026-12-11T15:16:19.659007+00:00
- actor: claude-code
  id: 01m9jttp2xnrnv0jzskhz14m6h
  text: |-
    ### implement — changed
    - evidence: commit 34dd32b7. `swift test --filter BoardFolderProofTests` on m5u1: "Test run with 6 tests in 1 suite passed after 0.055 seconds." The build printed one warning of the build system, "missing creator for mutated node" for the mlx-swift_Cmlx bundle.
    - next: review. Not pushed.
  timestamp: 2026-12-11T15:16:28.893343+00:00
- actor: claude-code
  id: 01m9jvqnvf6egwhneaeq5r1xgv
  text: |-
    ### implement — changed
    - evidence: commit 34bf8a53. Fixed the finding of 2026-12-11 09:17 (BoardWatcher.swift). divergence.md at FolderWatch 9690da13: §16 Gap 4 and two points of "The rule now" (a remove can make a new stream; the shared start has no `FolderStreams`), §29 "History replay", §34 "the stream still starts at now", §57 "What the kept proof rests on" (an old stream from "now" with no event does not give its start id: the new stream starts at the lookback limit). `SAH_REMOTE_HOST=m5u1.local /tmp/sah-build-remote swift build --build-tests`: "Build complete!", exit 0, with the one build-system warning "missing creator for mutated node" (mlx-swift_Cmlx), which the earlier step record also shows. Docs and comments only; no test run.
    - note: `FSEventsCopyUUIDForDevice` gives a UUID also for a volume with no history (§29, ^4p9q125), and FolderWatch `SystemFolderEvents.hasEventLog` uses that call.
    - next: review. Not pushed.
  timestamp: 2026-12-11T15:32:18.927926+00:00
- actor: claude-code
  id: 01m9jvt8sf4ag9kkrd6hqyzgda
  text: |-
    ### finish iteration 2 — findings
    - implement: changed — doc fixes of 09:08 and 09:17, stale history-replay claims
    - test: green — BoardFolderProofTests 6/6; `swift build --build-tests` exit 0
    - commit: 34dd32b7, 8032e0eb, 34bf8a53, efcfe2c1 (local)
    - review: findings — divergence.md:1329 (unreadable sentence) and :991 (the measurement lost its condition)
  timestamp: 2026-12-11T15:33:43.855641+00:00
- actor: claude-code
  id: 01m9jvvpegwt7j5621z0eej1nq
  text: |-
    ### implement — changed
    - evidence: commit 7f72f81d. Fixed the 2 findings of 2026-12-11 09:33 in divergence.md (§29 "History replay", §16 Gap 4). §29 has a new point "A volume with a log UUID and no history" with the fault that FolderWatch confirmed; card ^424zgah takes the fix. Docs only: no build and no test run.
    - next: review. Not pushed.
  timestamp: 2026-12-11T15:34:30.608721+00:00
- actor: claude-code
  id: 01m9jvx3z2ftms0s4whd91fdy2
  text: |-
    ### review — clean

    Range efcfe2c1..391de843, divergence.md §16 Gap 4 and §29. The two findings of 2026-12-11 09:33 are fixed. The new sentences have no false or unreadable sentence. Checked against FolderWatch 9690da13 (git show/grep), commit 3f839c2 (the kept proofs) and the probe record of ^wphkeqk. Review by reading only: no build, no test, no review engine.
  timestamp: 2026-12-11T15:35:17.218264+00:00
- actor: claude-code
  id: 01m9jvxe52kmcah81a64y2frb0
  text: |-
    ### finish iteration 3 — clean
    - implement: changed — the last doc findings
    - test: green — "Test run with 2199 tests in 199 suites passed after 66.061 seconds with 4 known issues."; IntegrationTests 2 passed
    - commit: pushed, main 391de843
    - review: clean — card in done
  timestamp: 2026-12-11T15:35:27.650269+00:00
position_column: done
position_ordinal: ffff9180
title: 'pin FolderWatch 8b999c7b after the step 5 window: one marker and one rescan for each added folder'
---
From FolderWatch (folderwatch-5a), 2026-12-10. Do NOT take it before the step 5 window closes: the round stays on FolderWatch 0a41fca1.

FolderWatch main 8b999c7b8f44b381cda6d56de6dc8a1cde474f5b: adding a folder writes one marker and causes one rescan (before: every watched folder).

## Check when you take it
- [x] A test that waits for a `.live` batch on one folder after the add of ANOTHER folder now waits for ever: change it.
- [x] A fake with its own event ids must give ids after the watch, or the folder never becomes live. The three fakes (PlaceRaceTests.swift:527, StreamEndSignal.swift:13, UnheldBoardTests.swift:693) compile unchanged: check their ids.
- [x] No product wrapper of SystemFolderEvents exists, so nothing must forward the new `hasEventLog(onDevice:)`.

## Review Findings (2026-12-11 09:08)
- [x] `Sources/FoundationModelsKanban/Observe/BoardWatcher.swift:16-17` — The doc comment says "A watch of a different folder gives a proved directory no batch: the new stream keeps the proof (divergence.md §57)." This is false at FolderWatch 9690da13 without a condition. "The proofs that a new stream keeps" says that a folder does not keep its proof, and its receivers get a compare, when a different folder is at its path, when its volume or a volume mounted inside it has no event log, or when the history of the new stream does not reach back (`historyLookbackLimit`). State the condition.
- [x] `divergence.md:997` — §16 still says "The compare batch after a change of the stream stays, so a change loses no event of a folder that the old stream watched." under "The rule now:". At 9690da13 a folder that keeps its proof gets no compare batch, and §57 ("What this package gives up") names the cases that lose a change. The note on line 998 replaces only "the last sentence" of line 998, and the §57 header names only §29 for the compare of each folder. Mark line 997 as replaced by §57.
- [x] `divergence.md:1748` — §57 says "Before this change, each add made each watched folder write a marker and compare its files." An add of a folder that the running stream watched (a folder in a watched folder) made no new stream, so the other folders wrote no marker (§16, and FolderWatcher "The changes of the stream"). Say that this occurred for each add that started a new stream.
- [x] `Tests/FoundationModelsKanbanTests/Observe/BoardFolderProofTests.swift:151-152` — The comment says "after a stop of a watch a new stream keeps no proof." At 9690da13 only the stream that the stop itself starts (`StartReason.remove`) keeps no proof; a later add after a stop keeps the proofs. The reason to hold `firstChanges` is that the release of the stream stops the watch of the first folder, so that folder is then not watched. Correct the comment.

## Review Findings (2026-12-11 09:17)
- [x] `Sources/FoundationModelsKanban/Observe/BoardWatcher.swift:18-19` — The doc comment says "A proved directory that keeps its proof then gets no marker and no proof batch. It does not keep its proof, and it gets a marker and a compare as at its first proof, when:". "It" refers to the subject of the sentence before, "A proved directory that keeps its proof", so the text says that a directory that keeps its proof does not keep its proof. Name the subject, for example "A proved directory does not keep its proof, and it gets a marker and a compare as at its first proof, when:".

## Review Findings (2026-12-11 09:33)
- [x] `divergence.md:1329` — §29 "History replay" says "`FSEventsCopyUUIDForDevice` gives a UUID for that volume, so it cannot find the problem: FolderWatch uses that call to tell if a volume has an event log (`SystemFolderEvents.hasEventLog(onDevice:)`)." This sentence is not readable. The colon says that the use of the call by FolderWatch explains why the call cannot find the problem. Make two sentences, and say that FolderWatch uses the call although the call cannot find this problem.
- [x] `divergence.md:991` — §16 Gap 4 says "A probe with no package code lost the event of a write 0.5 s before the switch in 3 of 8 switches, and lost 0 of 8 events with no switch (^wphkeqk)." The new text removed the condition of this measurement: the new stream of the probe started at "now" ("A new stream starts at "now", with no history replay"). The sentence is now in a paragraph that says that a stream that replaces the running stream reads the history of FSEvents, so it reads as a loss of the present design. That is false: the history of the new stream gives such an event. Say that the new stream of the probe started at "now" and read no history.
