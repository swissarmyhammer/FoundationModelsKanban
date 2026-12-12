---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jsk3dya49yc4zqv9gmcc7n
  text: |-
    Measured by test, 2026-12-11. Branch `rewrite-gate-app` f2111393, m5u1. The scratch tests are deleted. No source changed. One run each on a shared Mac.

    400 aliased introspection reads (document 26 KB, response 10.7 MB): debug 8.2 s, release 5.3 s.

    Phase: execution inside the board gate (debug: 0.26 s before the gate, 7.95 s in the gate). Rewrite 0.01 s, validation 0.08 s.

    CANCEL: does NOT stop the work. Cancel sent at 1.9 s returned after 6.3 s more; cancel sent at 5.3 s returned after 2.9 s more. Both returned the full 10.7 MB response with no error. CPU after the return: 0.00 s in 2 s.

    OTHER WORK DURING THE SLOW CALL (sent at 2.1 s of 8.2 s; alone each takes 0.08-0.09 s):
    - Small read on the same view, small read on another view, a person's write on another view: all WAIT for the end (6.1 s), although the document reads no board data. They wait at the board gate.
    - A refused document on the same view took 2.0 s (it needs only the actor; cause of the delay not checked).
    - A log file changed on disk: applied only after the slow call ends (6.7 s after the write).
  timestamp: 2026-12-11T14:54:51.838442+00:00
- actor: claude-code
  id: 01m9kdm8ze3fcx75tfxtn32t47
  text: 'The user''s decision (relayed by the coordinator, 2026-12-11): no fixed time limit on a document; the answer is the cancel fix (^d6y9p5z); introspection fields are Extras'' next card. Not worked further here.'
  timestamp: 2026-12-11T20:45:01.806497+00:00
- actor: claude-code
  id: 01m9n3g164vzk37kg522ja7tv0
  text: |-
    ### closed as obsolete (2026-12-12)
    The user decided "Cancel fix only": the slow-document bounds go from Extras, which keeps only what stops a process crash (crash refusals, selection depth, value depth). The rewrite gate branch is archived (tag archive/rewrite-gate-app c55ad59f). Decision relayed by the coordinator (swissarmyhammer-4e). No work is done on this card.
  timestamp: 2026-12-12T12:26:25.860078+00:00
position_column: done
position_ordinal: ffff9780
title: 'app line: many aliased introspection reads have no limit (rewrite-gate-app)'
---
Found by the fourth security review of ^d75n0yn. Slow, no crash, no bypass; decision of the coordinator for slow cases of the app line: no number is invented.

At f2111393 (debug, m5u1): 400 aliased introspection reads take 8.2 s and return 10.7 MB. Only divergence.md §49 on the branch records it.

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras or the library gives a named bound.