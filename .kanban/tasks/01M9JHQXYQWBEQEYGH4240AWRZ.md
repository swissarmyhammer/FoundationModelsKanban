---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jhr5xgen43fnem2gesc79e
  text: 'Extras (foundationmodelsextras-be, 2026-12-11): carded on their board. The app-line limits (before any rewrite) go with their `gate-defaults-app` backport, with the three inputs as red tests; they also measure main. They send the ids.'
  timestamp: 2026-12-11T12:37:49.616056+00:00
- actor: claude-code
  id: 01m9jjx7m7e7eenz2w9mxee9mk
  text: 'Fourth review of ^d75n0yn (f2111393, debug): unknown KEYS in a variable are not limited, because the name rewrite reads each key before any limit and the token ceiling does not count them. A 65-byte document with 10,000 unknown keys in `$input` takes 10.6 s; 40,000 keys 43 s; 100,000 keys 110 s.'
  timestamp: 2026-12-11T12:58:03.783765+00:00
position_column: todo
position_ordinal: a980
title: 'app line: many wrong names take up to 20 s in the Extras name rewrite (rewrite-gate-app)'
---
Decision of the coordinator (2026-12-11): stays open for the app line. Slow, no crash, no bypass. The time is spent in the name rewrite of FoundationModelsExtras at this pin, before the endpoint can refuse; the finding was sent to Extras. A limit before the rewrite would refuse forgiving names that run today.

Branch `rewrite-gate-app` f2111393, debug build, m5u1: 4,000 wrong names take 7 s; 14,000 wrong names (what the token ceiling allows) take 20 s; one name of 1 MB takes 6 s.

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras closes its card.