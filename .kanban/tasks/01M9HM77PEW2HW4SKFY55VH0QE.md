---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jg4kjcpnb2bqbp16p6fkr6
  text: 'FolderWatch (folderwatch-c8, 2026-12-11): FolderWatch main 2564112539e1998a01d10ad3b968a33a6cdee66b REMOVES the protocol requirement `FolderEventStream.flush()`. Two forwarding test wrappers call it: Tests/FoundationModelsKanbanTests/Tool/StreamEndSignal.swift:96 and Tool/UnheldBoardTests.swift:787. At this pin, delete the call and the wrapper''s flush() method. Take it together with 8b999c7b, after the step 5 window.'
  timestamp: 2026-12-11T12:09:39.660058+00:00
position_column: todo
position_ordinal: a680
title: 'pin FolderWatch 8b999c7b after the step 5 window: one marker and one rescan for each added folder'
---
From FolderWatch (folderwatch-5a), 2026-12-10. Do NOT take it before the step 5 window closes: the round stays on FolderWatch 0a41fca1.

FolderWatch main 8b999c7b8f44b381cda6d56de6dc8a1cde474f5b: adding a folder writes one marker and causes one rescan (before: every watched folder).

## Check when you take it
- [ ] A test that waits for a `.live` batch on one folder after the add of ANOTHER folder now waits for ever: change it.
- [ ] A fake with its own event ids must give ids after the watch, or the folder never becomes live. The three fakes (PlaceRaceTests.swift:527, StreamEndSignal.swift:13, UnheldBoardTests.swift:693) compile unchanged: check their ids.
- [ ] No product wrapper of SystemFolderEvents exists, so nothing must forward the new `hasEventLog(onDevice:)`.