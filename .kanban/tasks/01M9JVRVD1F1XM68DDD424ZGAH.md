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
- actor: claude-code
  id: 01m9k7mzjwnyndc3b1bvd204xh
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — FolderWatch 9fc716e3, docs of the silent stream
    - test: green — "Test run with 2235 tests in 204 suites passed after 61.713 seconds with 4 known issues."; IntegrationTests 2 passed
    - commit: 724646c1 (local)
    - review: findings — 5 doc claims not true or not complete: divergence.md §16 line 991, §34 line 1402, §57, §29 line 1330, Observe/BoardWatcher.swift:30
  timestamp: 2026-12-11T19:00:33.500212+00:00
- actor: claude-code
  id: 01m9k7rpqtec6q1zr1seek1x1h
  text: |-
    ### implement — changed
    - evidence: divergence.md (§16 Gap 4, §29 History replay and the fault point, §34, §57 list and silent point), Observe/BoardWatcher.swift doc. Rule stated from FolderWatch 9fc716e3: a stream starts from now when no stream runs, when it replaces a silent stream, when it watches a volume of an earlier silent stream, or when the system id is 0 and the running stream gave no event. Silent = 60 s over all streams and 10 s of the running stream; 78 s for one stream at the default latency; detected late when each add replaces the stream before its own 10 s. First compare is at the .eventsLost batch. Build: swift build --build-tests on m5u1.local, Build complete. Docs and comments only; no test run.
    - next: review
  timestamp: 2026-12-11T19:02:35.514601+00:00
- actor: claude-code
  id: 01m9k7sze40g6x1j0gdywsj7a6
  text: |-
    ### review — clean

    Range 724646c1..1f6e59e5 (docs and one doc comment). All 5 findings fixed. Checked against FolderWatch 9fc716e3 (SilentStream.swift, FolderWatcher.swift, README): start-from-now cases (no stream; replaces a silent stream; watches a volume of a silent stream; system id 0 and the running stream gave no event), 60 s / 10 s / 78 s (12th pause) / 19 s (10th pause), detected-late, first compare at the `.eventsLost` batch, §57 list. Grep: no old rule remains in divergence.md or Sources.
  timestamp: 2026-12-11T19:03:17.188880+00:00
- actor: claude-code
  id: 01m9k7t9m74f5mr5a6xbw00cbm
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — the 5 doc findings
    - test: green — "Test run with 2235 tests in 204 suites passed after 61.713 seconds with 4 known issues."; IntegrationTests 2 passed (docs only after that; `swift build --build-tests` ok)
    - commit: 724646c1, 1f6e59e5 (pushed)
    - review: clean — card in done
  timestamp: 2026-12-11T19:03:27.623529+00:00
position_column: done
position_ordinal: ffff9280
title: pin the FolderWatch fix for a kept proof on a volume with a log UUID and no history
---
From FolderWatch (folderwatch-c8, 2026-12-11), after our report: real by reading, they fix it now. On a volume that gives a log UUID but keeps no history, a folder with a kept proof stays `.live` with no events after a stream replacement: silent. It applies from FolderWatch 8b999c7b on, so it applies to our pin 9690da13. (0a41fca1 proved each folder again at each replacement, so it showed not-live.)

## Wanted
- [ ] Wait for the FolderWatch id, move the pin, run, push.
- [ ] Correct divergence.md §29 and §57 to what is then true.

## Review Findings (2026-12-11 13:10)

Checked against FolderWatch 9fc716e3 (`git show`). True: both Package.resolved files move only FolderWatch 9690da13 to 9fc716e3; 60 s total, 10 s own minimum, 78 s with the 19 ms default latency (12th doubled pause); `.eventsLost` to each receiver, then `.live` after a new proof; volumes count as no-event-log for the life of the watcher; the "Not detected" list; the heading "A stream that gives nothing" exists. Product code (`BoardWatcher.swift`) only yields `.eventsLost` and needs no change. Tests use the fakes; the full suite passed.

- [x] divergence.md §16 Gap 4 (line 991) says "At the pin 9fc716e3 ... a stream that replaces the running stream reads the history ... only a stream that starts while no stream runs starts at now". This is now false. In 9fc716e3 a replacement stream also starts from now when it replaces a silent stream (`StartReason.silentStream`), and when it watches a volume that an earlier silent stream marked (`silentDevices`, no kept proof). Same wrong claim in §34 (line 1402): "At the pin 9fc716e3, only a stream that starts while no stream runs starts at "now"". The commit moved the pin number in these two places but did not correct the rule. Fix both.
- [x] divergence.md §57 "When a folder does not keep its proof" (the list) lacks the new case: its volume is in a silent stream of this watcher (counted as a volume with no event log for the life of the watcher), so a stream that watches it starts from now and keeps no proof. Add it.
- [x] divergence.md §29 line 1330 and §57 "A silent new stream" say "for up to about 78 s". 78 s holds for one stream with the default latency only. FolderWatch states "Detected late": when each add replaces the stream before it waited its own 10 s (19 s of pauses), the silence is found only when one stream stays that long. With a different grouping latency the number differs too. Say "about 78 s for one stream with the default latency", and add the detected-late case to the "not detected, or detected late" text of §29 and §57. §57 now says the silent stream "is no longer a case that this package gives up" with no such limit.
- [x] divergence.md §29: "a change in that time is found only at the compare after the proof" is not exact. The first compare is the one at the `.eventsLost` batch (at the replacement); the `.live` compare comes after it. Name the `.eventsLost` compare.
- [x] BoardWatcher.swift doc (line 30): "after about 60 s of pauses of its markers" omits that the running stream must also have waited 10 s itself, and the detected-late case. Add both, or point to the FolderWatch section only.
