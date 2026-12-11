---
assignees:
- claude-code
position_column: todo
position_ordinal: aa80
title: 'app line: many aliased introspection reads have no limit (rewrite-gate-app)'
---
Found by the fourth security review of ^d75n0yn. Slow, no crash, no bypass; decision of the coordinator for slow cases of the app line: no number is invented.

At f2111393 (debug, m5u1): 400 aliased introspection reads take 8.2 s and return 10.7 MB. Only divergence.md §49 on the branch records it.

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras or the library gives a named bound.