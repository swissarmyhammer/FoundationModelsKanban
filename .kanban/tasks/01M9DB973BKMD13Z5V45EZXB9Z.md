---
assignees:
- claude-code
position_column: todo
position_ordinal: '9780'
title: 'Test loadStartsWhileWatcherStartWaits: a second end for waitForLoadStart'
---
From FolderWatch's owner (2026-12-09): `KanbanHostTests.loadStartsWhileWatcherStartWaits` hung once in `await recorder.waitForLoadStart()`, which waited for the watcher that a held start blocked (the start runs on the FolderWatcher actor queue at FolderWatch ≤ 3256d473/bffb8f4), while the test still held the TestGate. FolderWatch will soon end a held TestGate when the test lets go of it, but that alone does not save this test. Do: release the hold BEFORE any await that needs the watcher, and give `waitForLoadStart()` a second end of its own (for example the end of the load task or the stop of the host), so a missed event fails the test instead of hanging it. No sleep or time limit without a named source. Check the other held-start tests (KanbanHostTests and the watch tests) for the same shape.