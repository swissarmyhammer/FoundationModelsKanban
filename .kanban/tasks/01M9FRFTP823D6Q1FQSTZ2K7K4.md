---
assignees:
- claude-code
position_column: todo
position_ordinal: 9a80
title: A public close of KanbanHost for process exit
---
ACPAgent card 30w4z4s: a SIGSEGV after the last test of a full run; the same risk when a person quits the app. A folder change during process exit can start board work after other libraries have torn down.

Since main 319d2f49 the host owns no watcher (the host package gives `HostFolderWatcher.shared`). But the host's board watches and change feeds still run until the process ends.

Do: make `KanbanHost.close()` (KanbanHost.swift:1327, internal now) public, and check what it does: it stops each board's watches and feeds, and after it each callback and each call does nothing (or fails with a clear closed error). A test: close, then a folder event and a call do no board work. Docs: README and divergence.md. Then send the id to ACPAgent.