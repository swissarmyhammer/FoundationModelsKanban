---
assignees:
- claude-code
position_column: todo
position_ordinal: a480
title: stopWatching returns only after a watcher move in progress has ended and no watcher of the engine runs
---
From FoundationModelsACPAgent (2026-12-10), found by reading, at Kanban 9b15f314. Case: a new board has no `.kanban/` yet, gets its first write, and its session closes while the engine MOVES its watcher.

Sources/FoundationModelsKanban/Tool/BoardEngine.swift: `movedWatch` starts the new `.kanban/` watcher and then awaits the stop of the old one (:819-:822); `adopt` (:784) stores the new watcher only after that. If `stopWatching()` (:506, reached from KanbanGraph.close()) runs in between, it sets `.paused`, stops only the OLD watcher, and returns. `.kanban/` is still watched when close returns. `adopt` then sees a stopped engine and stops the new watcher later: so the watch is late, not leaked — but the doc of stopWatching ("After the call returns, the folder watcher of the host does not watch the board directory for this engine") and the contract of view.close() (^jcjfgrf) are broken.

Do: stopWatching (and close / retire, if they have the same gap) returns only after a move in progress has ended and its new watcher is stopped; or the engine records the new watch before the first await of the move, so the stop finds it. A deterministic test: gate the stop of the old watcher during the move (fake events, a named time limit), close the view, and `.kanban/` is not watched when close returns. It fails before the fix. No deadlock when the caller holds the serial gate (see the doc of stopWatching).

ACPAgent's tests that hit it: TunnelRuleJudgeTests.aBoardChangeOfAPersonGoesToNoJudge and RuleGateTests.anExternalClientStillWritesToTheBoardOfItsSessionAndThePushIsStillDenied.

After the merge, send the main id to foundationmodelsacpagent-76 (uds:/tmp/cc-socks/5268.sock).