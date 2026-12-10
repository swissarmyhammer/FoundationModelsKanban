---
assignees:
- claude-code
depends_on:
- 01M9GFNP7F3ZG25ZKJHXGNSY06
position_column: todo
position_ordinal: a380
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