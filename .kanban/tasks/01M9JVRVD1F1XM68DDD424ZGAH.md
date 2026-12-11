---
assignees:
- claude-code
position_column: todo
position_ordinal: ac80
title: pin the FolderWatch fix for a kept proof on a volume with a log UUID and no history
---
From FolderWatch (folderwatch-c8, 2026-12-11), after our report: real by reading, they fix it now. On a volume that gives a log UUID but keeps no history, a folder with a kept proof stays `.live` with no events after a stream replacement: silent. It applies from FolderWatch 8b999c7b on, so it applies to our pin 9690da13. (0a41fca1 proved each folder again at each replacement, so it showed not-live.)

## Wanted
- [ ] Wait for the FolderWatch id, move the pin, run, push.
- [ ] Correct divergence.md §29 and §57 to what is then true.