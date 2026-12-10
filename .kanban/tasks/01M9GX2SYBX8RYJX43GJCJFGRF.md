---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gzt182dwdme2kxkbqgad51
  text: |-
    ### implement — changed
    - evidence: Sources/FoundationModelsKanban/Tool/KanbanGraph.swift, Tool/ViewReleaseSignal.swift (new), Tool/HostTasks.swift (HostWork.viewRelease), Tests/FoundationModelsKanbanTests/Tool/ViewCloseWaitTests.swift (new, 7 tests), Tool/UnheldBoardTests.swift (closeDuringCall closes from a different task), README.md, divergence.md §56
    - decisions: close() waits for the running operations and for each release of the view that runs. "Gone": a call or subscription start before the release keeps the view open, so no release comes and the waiting close returns. A cancel ends the wait only; the release runs in a host task. A close from inside host work (HostTasks.isInsideWork) does not wait while an operation of the view runs; the mark is of the host, not of the view, because a call of one view can hold the gate that a call of a second view waits for. deinit is unchanged.
    - limit (documented on close()): a scan-place watcher that a different caller starts at the moment of the release stops at the end of that start; close() does not wait for it. After the start of KanbanHost.close(), the host close stops the watches.
    - RED: before the fix, closeDuringRound, cancelledCloseStillReleases, secondCloseWaitsForRelease and closeInsideRound failed. With the wait but no inside-work check, closeInsideCall and closeInsideRound failed at the gate time limit.
    - next: review. Still open after the merge (from the card): send the main id to foundationmodelsacpagent-76.
  timestamp: 2026-12-10T22:05:01.570992+00:00
- actor: claude-code
  id: 01m9gzt2z82jwpdt7sgn8nbb2f
  text: |-
    ### test — green
    - evidence: `SWIFT_BACKTRACE=enable=yes,interactive=no,threads=all SAH_REMOTE_HOST=m5u1.local /tmp/sah-build-remote swift test`, exit 0: "Test run with 2168 tests in 194 suites passed after 71.884 seconds with 2 known issues." The 2 known issues are the two expected ones of the TestGate suite. No compiler warning from the sources or tests of this package. The log has the runtime notice "backtrace-on-crash is not supported for privileged executables" and one "missing creator for mutated node" for the mlx-swift bundle.
    - next: commit
  timestamp: 2026-12-10T22:05:03.336801+00:00
- actor: claude-code
  id: 01m9gztftgp6nbz9jc4g7ch7zm
  text: |-
    ### commit — changed
    - evidence: the commit on main with subject "fix(host): the close of a session view returns after the view released its boards (^jcjfgrf)". This record is in that commit, so it names no sha. After the full test run, only a doc comment in HostTasks.swift was wrapped to 120 columns.
    - next: review. Not pushed.
  timestamp: 2026-12-10T22:05:16.496918+00:00
depends_on:
- 01M9GFNP7F3ZG25ZKJHXGNSY06
position_column: doing
position_ordinal: '80'
title: KanbanGraph.close() returns only after the view released its boards and their watches stopped
---
From FoundationModelsACPAgent (its card h3netq2): after `await view.close()` returns at session close, `<folder>/.kanban` is sometimes still watched (its test theCloseOfASessionEndsTheWatchesOfItsBoard, intermittent, at Kanban ce938580).

Confirmed by reading (lane/places bbead310, KanbanGraph.swift:534-539): `close()` calls `releaseBoards()` only when `runningOperations == 0`. When a change round, a call or a subscription start runs, `close()` returns at once, and `operationDidFinish()` releases the boards later.

Do:
- `close()` returns only after the view released each hold and each use, and the watches that the release stops have stopped. It waits for the running operations of the view.
- The wait ends on done, on gone, and on a cancel of the caller of close().
- A close that comes from inside an operation of the view must not wait for itself (no deadlock): decide what it does and document it.
- A test with a gated change round (a gate with a named time limit): close the view, and the board folder is not watched when close returns. It fails before the fix.
- Docs: the doc of close() and README say what is true.
- After the merge, send the main id to foundationmodelsacpagent-76 (uds:/tmp/cc-socks/5268.sock).