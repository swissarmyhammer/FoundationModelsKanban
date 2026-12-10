---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9fsa4kz302bpnq36dc8bd7d
  text: 'Coordinator (2026-12-10): this goes with the watch rework r5v2k7m (step 5 of the order), on lane/unload after its rebase: a public stop of KanbanHost that ends its watch, and a test that no callback comes after the stop (ACPAgent 30w4z4s). TestudoApp ^3d6rrc4 (the descriptor climb) also waits for r5v2k7m.'
  timestamp: 2026-12-10T10:52:14.847799+00:00
position_column: todo
position_ordinal: 9a80
title: A public close of KanbanHost for process exit
---
ACPAgent card 30w4z4s: a SIGSEGV after the last test of a full run; the same risk when a person quits the app. A folder change during process exit can start board work after other libraries have torn down.

Since main 319d2f49 the host owns no watcher (the host package gives `HostFolderWatcher.shared`). But the host's board watches and change feeds still run until the process ends.

Do: make `KanbanHost.close()` (KanbanHost.swift:1327, internal now) public, and check what it does: it stops each board's watches and feeds, and after it each callback and each call does nothing (or fails with a clear closed error). A test: close, then a folder event and a call do no board work. Docs: README and divergence.md. Then send the id to ACPAgent.