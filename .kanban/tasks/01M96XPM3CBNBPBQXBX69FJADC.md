---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m96z7sg2c2y42b0t5bfx2x16
  text: 'Cause: FSEvents can give the event of the make of the repo folder after the write to the board log. `BoardIndex.forgetting(expiredBy:)` then compared the full mark of the repo, found the new board log, and handled the late event as a repo change. A repo change forgets the key and makes a new scan. Correction: each repo event stands for the files that are different from the marks (`BoardIndex.resolving(_:)`), so this case reads only the board log again. Proof: `ScanCacheTests.newBoardIDResolvesWithNoScan` now gives the late event itself, and `ScanMarksTests.lateRepoChangeAfterBoardWriteNeedsNoScan` is new. Both fail with the old rule and pass with the new rule.'
  timestamp: 2026-12-07T00:42:39.490946+00:00
position_column: done
position_ordinal: ffd680
title: 'ScanCacheTests: a new board ID of a related repo makes a new scan'
---
The test `newBoardIDResolvesWithNoScan` ("A new board ID in the board log of a related repo resolves with no new scan") fails at `ScanCacheTests.swift:228`: `recorder.scanCount == scans` is false.

## Facts (2026-12-06)

- It failed in 7 of 7 runs with `swift test --no-parallel`, on the working tree of ^3kedb66: 1 run with other suites, and 6 runs of `ScanCacheTests` alone.
- It failed in 3 of 3 runs of `ScanCacheTests` alone on a clean worktree of `HEAD` (94a6204). Thus the change of ^3kedb66 is not the cause.
- In parallel runs on the same day, the test stopped before this line with an FSEvents time-out, or passed.
- The computer had a load average from 46 to 113 during the runs, and `fseventsd` used more than 100% CPU. The cause of the failure is not known.

## Work

- Find why the scan count changes: a second scan of the code, or an FSEvents event of the scan place that the test does not expect.
- Correct the cause. Do not run the test again to get a pass, and do not make the check weaker.

## Acceptance

- `swift test --no-parallel --filter ScanCacheTests` passes. #bug