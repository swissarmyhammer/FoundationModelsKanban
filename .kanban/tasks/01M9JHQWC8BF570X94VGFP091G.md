---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jjx6emtvsyndps3jv1rz6n
  text: 'Fourth review of ^d75n0yn (f2111393, debug): one STRING of 1,000,000 bytes in a variable, read by 100 fields, takes 18 s; read by 1,000 fields (36 KB document) 183 s. It is not refused, because a string counts as 1 value for each length. Same cause as this card.'
  timestamp: 2026-12-11T12:58:02.580833+00:00
position_column: todo
position_ordinal: a880
title: 'app line: a large variable that many fields read takes 13 s inside the family limit (rewrite-gate-app)'
---
Decision of the coordinator (2026-12-11): stays open for the app line. Slow, no crash, no bypass. No limit with a named source covers it, so no number is invented.

Branch `rewrite-gate-app` f2111393: 100 fields that each read one variable of 10,000 items is inside the Extras family limit (1,000,100 reads of 1,148,576) and takes 13 s (debug build, m5u1).

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras or the library gives a named bound.