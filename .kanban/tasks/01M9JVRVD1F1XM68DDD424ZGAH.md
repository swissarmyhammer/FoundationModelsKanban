---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jyjqw6f7n4k6vsba4zq3yz
  text: 'UNBLOCKED (folderwatch-c8, 2026-12-11): fixed at FolderWatch 9fc716e32f86b77e68e69c2e0d5901111c30f14e. A replacement stream that never gives the history-done mark is replaced by a stream from now (after 60 s of marker pauses, 10 s of them its own; 78 s at the default latency); receivers get `.eventsLost` and each folder proves again. Folders can still show `.live` until then. flush() is already removed from our two test wrappers.'
  timestamp: 2026-12-11T16:22:02.886864+00:00
position_column: todo
position_ordinal: ac80
title: pin the FolderWatch fix for a kept proof on a volume with a log UUID and no history
---
From FolderWatch (folderwatch-c8, 2026-12-11), after our report: real by reading, they fix it now. On a volume that gives a log UUID but keeps no history, a folder with a kept proof stays `.live` with no events after a stream replacement: silent. It applies from FolderWatch 8b999c7b on, so it applies to our pin 9690da13. (0a41fca1 proved each folder again at each replacement, so it showed not-live.)

## Wanted
- [ ] Wait for the FolderWatch id, move the pin, run, push.
- [ ] Correct divergence.md §29 and §57 to what is then true.