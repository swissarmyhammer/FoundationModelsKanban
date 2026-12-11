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
position_column: doing
position_ordinal: '80'
title: 'pin FolderWatch 8b999c7b after the step 5 window: one marker and one rescan for each added folder'
---
From FolderWatch (folderwatch-5a), 2026-12-10. Do NOT take it before the step 5 window closes: the round stays on FolderWatch 0a41fca1.

FolderWatch main 8b999c7b8f44b381cda6d56de6dc8a1cde474f5b: adding a folder writes one marker and causes one rescan (before: every watched folder).

## Check when you take it
- [x] A test that waits for a `.live` batch on one folder after the add of ANOTHER folder now waits for ever: change it.
- [x] A fake with its own event ids must give ids after the watch, or the folder never becomes live. The three fakes (PlaceRaceTests.swift:527, StreamEndSignal.swift:13, UnheldBoardTests.swift:693) compile unchanged: check their ids.
- [x] No product wrapper of SystemFolderEvents exists, so nothing must forward the new `hasEventLog(onDevice:)`.