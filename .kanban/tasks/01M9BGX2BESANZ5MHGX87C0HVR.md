---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bkndxfncc188qgv2p916sa
  text: |-
    Cause, found by reading code (no repeat runs): a race of the test, not a defect, and not the FolderWatch pin.
    - FolderWatch 3ffa341..33b82eb changes only EventRouter.recordResult(ofMarkerAt:) for a REFUSED marker and forgetProofs() at a stream restart. This test writes each marker (GivenFolderEvents() with no failure) and has no restart, so the new code does not run here.
    - Not the shared /tmp/fmk-tests: each run has its own UUID folder and each TemporaryDirectory its own UUID folder; the stamp reads only `<board>/.kanban`, and the GivenFolderEvents service gives only the events of the test.
    - The race: BoardFolderChanges.changes(afterBoardPaths:) reads the stamp entries, reads the changed files, and reads the entries again until two reads agree; the change holds the stamp of the last read. After `hold.gate.release()` the held batch is still in that loop while the test writes the sentinel. JSONLFile.append opens the sentinel file with create, then writes the line, then fsyncs. When two entry reads of the held batch fall between the create and the write (a busy machine), they agree on the state "sentinel file empty": the change of the fixture task gets that stamp. It is a true state of the board (the later event of the sentinel gives the change with the final stamp), but it is none of afterFirst, expected, afterSentinel.
    - Fix (a gate, in the test): after the release, the test waits for the change of the fixture task (the held batch gives its changes only after its last read of the entries), and only then writes the sentinel. Each change of the task must now hold exactly `expected` (the alternative `afterSentinel` is gone).
    - Run: one filtered remote run of BoardFolderProofTests ("✔ Test run with 5 tests in 1 suite passed after 0.084 seconds."), then one full remote run at Extras 376065e: "✔ Test run with 2181 tests in 185 suites passed after 35.762 seconds."
  timestamp: 2026-12-08T19:56:35.631882+00:00
- actor: claude-code
  id: 01m9bmnhz2sg1bxkeqfe2teryy
  text: |-
    ### implement — changed
    - evidence: lane/step3 1c1826d (the gate in BoardFolderProofTests.writeDuringReadGivesChangeWithLaterStamp). Full remote runs after it: 1c1826d "✔ Test run with 2181 tests in 185 suites passed after 35.240 seconds."; 968eb71 "… 2181 tests … passed after 32.811 seconds."; 3b199d3 "✔ Test run with 2184 tests in 186 suites passed after 33.231 seconds."
    - next: review.
  timestamp: 2026-12-08T20:14:08.354831+00:00
position_column: done
position_ordinal: ffef80
title: BoardFolderProofTests.writeDuringReadGivesChangeWithLaterStamp failed one time in a full run
---
Found on lane/step3 (2026-12-08), local `/tmp/sah-build swift test`, with Extras 376065e, registry 7b6da5a, FolderWatch 33b82eb, on a busy machine. The run before at the same FolderWatch pin (Extras 99f06b8, registry 7dcd617) passed this test. The step 3 diff does not touch the watch, the stamp, or the change stream.

Exact result: `✘ Test "A write between the read of the stamp and the read of a file still gives a change with the stamp after it" recorded an issue at BoardFolderProofTests.swift:203:9: Expectation failed: last == expected || last == afterSentinel` — `stampsOfTask` held one stamp, `BoardStamp(value: "028e505a31b3d7107532bf878295059df8674c9149f62de72af561420274dc3a")`, which is not `afterFirst`, not `expected`, and not `afterSentinel`.

Result line: `✘ Test run with 2181 tests in 185 suites failed after 107.860 seconds with 1 issue.`

- [ ] Find which board state the stamp of the change holds (a read between the second write and the sentinel write?), and whether the test or the stamp rule is wrong.