---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jyjqw6f7n4k6vsba4zq3yz
  text: 'UNBLOCKED (folderwatch-c8, 2026-12-11): fixed at FolderWatch 9fc716e32f86b77e68e69c2e0d5901111c30f14e. A replacement stream that never gives the history-done mark is replaced by a stream from now (after 60 s of marker pauses, 10 s of them its own; 78 s at the default latency); receivers get `.eventsLost` and each folder proves again. Folders can still show `.live` until then. flush() is already removed from our two test wrappers.'
  timestamp: 2026-12-11T16:22:02.886864+00:00
- actor: claude-code
  id: 01m9k7jyek4wmrs2ehdndy7wgp
  text: |-
    ### implement — changed
    - FolderWatch 9690da13 -> 9fc716e3 (root and IntegrationTests Package.resolved). No other pin moved. FolderWatch changes: new rule that a silent replacement stream (no history-done mark) is replaced by a stream from now after ~60 s of marker pauses; receivers get .eventsLost, folders prove again. New public: GivenFolderEvents.silenceHistoryStreams(_:), EventRouter.loseProofs (internal). No API break; no code of ours needed a change (flush() already gone).
    - divergence.md: pin refs in §16, §29, §34, §57 updated; §29 fault text replaced by the fix; §57 gives-up list no longer has "the new stream gives no event at all" and has a new "silent new stream" point. BoardWatcher.swift docs: paragraph on the silent stream.
    - Tests: swift test full suite: Test run with 2235 tests in 204 suites passed after 61.713 seconds with 4 known issues (the 4 known issues are the expected-failure tests of the wait limits). IntegrationTests: Test run with 2 tests in 2 suites passed after 0.166 seconds.
  timestamp: 2026-12-11T18:59:26.803217+00:00
position_column: doing
position_ordinal: '80'
title: pin the FolderWatch fix for a kept proof on a volume with a log UUID and no history
---
From FolderWatch (folderwatch-c8, 2026-12-11), after our report: real by reading, they fix it now. On a volume that gives a log UUID but keeps no history, a folder with a kept proof stays `.live` with no events after a stream replacement: silent. It applies from FolderWatch 8b999c7b on, so it applies to our pin 9690da13. (0a41fca1 proved each folder again at each replacement, so it showed not-live.)

## Wanted
- [ ] Wait for the FolderWatch id, move the pin, run, push.
- [ ] Correct divergence.md §29 and §57 to what is then true.