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
- actor: claude-code
  id: 01m9jsk0p3tp8mewkzfaz5pg7g
  text: |-
    Measured by test, 2026-12-11. Branch `rewrite-gate-app` f2111393, m5u1. The scratch tests are deleted. No source changed. One run each on a shared Mac.

    | case (all refused, no field runs) | debug | release |
    |---|---|---|
    | 4,000 unknown fields | 6.3 s | 2.1 s |
    | 14,000 unknown fields | 21.2 s | 7.5 s |
    | 10,000 unknown keys in `$input` | 11.2 s | 3.9 s |
    | 100,000 unknown keys in `$input` | 122 s | 50 s |

    Phase: the name rewrite is the whole time (6.2-6.9 s, 21.6 s, 10.7 s, 126-129 s alone). Parse and the ceiling checks are less than 0.1 s. Validation does not run. Error formatting costs nearly nothing. The board is never read.

    CANCEL: does NOT stop the work. Cancel sent at 1.0 s; the call returned the normal `DOCUMENT_TOO_LARGE` response after 5.2 s, 20.4 s, 9.7 s and 117 s more. CPU after the return: 0.00 s in 2 s.

    OTHER WORK DURING THE SLOW CALL. These calls hold no board gate themselves, but they hold the ACTOR of their view, because `refusal(of:)` is synchronous on `KanbanGraph`:
    - Same view: each call waits for the rest of the time, also a document that is only refused: 5.7 s, 22.5 s, 9.7 s, 121 s.
    - Another view of the same host, a small read: runs beside (0.04 s) when no write is ahead of it.
    - A person's write on another view: WAITS for the rest of the time: 5.7 s, 22.6 s, 9.7 s, 121 s. A read that arrives after that write waits behind it. Cause (from `KanbanHost.publish`, by reading): after its commit the write sends the changes to each view of the host, one by one, while it holds the board gate; the busy view does not answer.
    - A log file changed on disk: applied only after the slow call ends: 5.9 s, 23.2 s, 10.9 s, 127 s after the write.

    So a refused document of 65 bytes plus variables can stop each person's write on the board for 2 minutes (debug).
  timestamp: 2026-12-11T14:54:49.027910+00:00
- actor: claude-code
  id: 01m9kdm86jra4kn9jbsx0zrrbp
  text: 'The user''s decision (relayed by the coordinator, 2026-12-11): no fixed time limit on a document; the answer is the cancel fix (^d6y9p5z). The name-rewrite time is Extras'' card. Not worked further here.'
  timestamp: 2026-12-11T20:45:01.010997+00:00
- actor: claude-code
  id: 01m9n3g3fnnc19y4jw45bwmp43
  text: |-
    ### closed as obsolete (2026-12-12)
    The user decided "Cancel fix only": the slow-document bounds go from Extras, which keeps only what stops a process crash (crash refusals, selection depth, value depth). The rewrite gate branch is archived (tag archive/rewrite-gate-app c55ad59f). Decision relayed by the coordinator (swissarmyhammer-4e). No work is done on this card.
  timestamp: 2026-12-12T12:26:28.213308+00:00
position_column: done
position_ordinal: ffff9980
title: 'app line: many wrong names take up to 20 s in the Extras name rewrite (rewrite-gate-app)'
---
Decision of the coordinator (2026-12-11): stays open for the app line. Slow, no crash, no bypass. The time is spent in the name rewrite of FoundationModelsExtras at this pin, before the endpoint can refuse; the finding was sent to Extras. A limit before the rewrite would refuse forgiving names that run today.

Branch `rewrite-gate-app` f2111393, debug build, m5u1: 4,000 wrong names take 7 s; 14,000 wrong names (what the token ceiling allows) take 20 s; one name of 1 MB takes 6 s.

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras closes its card.