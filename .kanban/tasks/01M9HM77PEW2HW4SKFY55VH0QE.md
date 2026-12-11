---
assignees:
- claude-code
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