---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jjx6emtvsyndps3jv1rz6n
  text: 'Fourth review of ^d75n0yn (f2111393, debug): one STRING of 1,000,000 bytes in a variable, read by 100 fields, takes 18 s; read by 1,000 fields (36 KB document) 183 s. It is not refused, because a string counts as 1 value for each length. Same cause as this card.'
  timestamp: 2026-12-11T12:58:02.580833+00:00
- actor: claude-code
  id: 01m9jsjva7hkve1z69q7m7phfr
  text: |-
    Measured by test, 2026-12-11. Branch `rewrite-gate-app` f2111393, m5u1. The scratch tests are deleted. No source changed. Each time is one run on a shared Mac, so expect variation.

    Cases: a = 100 fields read 10,000 items. b100 / b1000 = one string of 1,000,000 bytes read by 100 / 1,000 fields. m800 = one mutation with 800 aliased `addTask` (added to check a slow mutation). The release build works (`swift test -c release -Xswiftc -enable-testing`).

    | case | debug | release | debug time before the board gate / in the gate |
    |---|---|---|---|
    | a | 13.2 s | 5.1 s | 0.3 / 12.9 s |
    | b100 | 25.6 s (card: 18 s) | 16.0 s | 0.3 / 25.3 s |
    | b1000 | 222 s | 182 s | 2.7 / 219 s |
    | m800 | 79 s | 12.0 s | 11-12 / 67-69 s |

    Phase. a, b100, b1000: nearly all time is execution in the gate. Rewrite is 0.07-0.7 s, validation 0.01-0.1 s, error formatting is not used. m800 debug: before the gate, rewrite 3.3 s and the gate read 7 s; then 67 s in the gate (execution and commit).

    CANCEL: `Task.cancel()` does NOT stop the work. The call runs to its end and returns the full response with no error. The total time is the same as with no cancel.

    | case | cancel sent at | time from cancel to return |
    |---|---|---|
    | a | 4.4 s / 8.3 s | 8.5 s / 4.1 s |
    | b100 | 1.0 s / 16 s | 21.7 s / 7.1 s |
    | b1000 | 1.0 s / 2.7 s / 141 s | 217 s / 228 s / 76 s |
    | m800 | 1.1 s / 11 s / 54 s | 80 s / 70 s / 25 s |

    A cancelled m800 still committed all 800 tasks (board total 801). CPU after the return: 0.00 s in 2 s (m800: about 0.55 s in 2 s).

    OTHER WORK DURING THE SLOW CALL (alone, each of these takes 0.04-0.12 s):
    - In the gate (execution), query and mutation alike: a small read on the same view, a small read on another view, and a person's write on another view all WAIT for the end: a 19 s, b100 23 s, b1000 210 s, m800 73-79 s. They wait at the board gate (`SerialGate`). A refused document, which needs only the actor, does not wait (0.01-0.02 s).
    - A log file changed on disk: the watcher applies it only after the slow call ends (a 9.8 s, b100 23 s after the write). For b1000 and m800 the in-gate probe saw no watcher batch up to 5 s after the end, probably because the queued write read the file first (not checked).
    - Before the gate (m800 for 11 s, b1000 for 2.7 s): see the comment on ^240awrz. A person's write on another view also waits then.
    - In case a, the 1 s timer of the test woke after 4.0 s. This is probably the full cooperative pool, so unrelated tasks can start late (not proved).
  timestamp: 2026-12-11T14:54:43.527994+00:00
- actor: claude-code
  id: 01m9kdm79fazcmjdjn6g79gbfg
  text: 'The user''s decision (relayed by the coordinator, 2026-12-11): no fixed time limit on a document; the answer is the cancel fix (^d6y9p5z). This card stays open for the app line only for the unreachable parts (Extras). Not worked further here.'
  timestamp: 2026-12-11T20:45:00.079229+00:00
- actor: claude-code
  id: 01m9n3g29vwsbv94tp2jdy90pk
  text: |-
    ### closed as obsolete (2026-12-12)
    The user decided "Cancel fix only": the slow-document bounds go from Extras, which keeps only what stops a process crash (crash refusals, selection depth, value depth). The rewrite gate branch is archived (tag archive/rewrite-gate-app c55ad59f). Decision relayed by the coordinator (swissarmyhammer-4e). No work is done on this card.
  timestamp: 2026-12-12T12:26:27.003056+00:00
position_column: done
position_ordinal: ffff9880
title: 'app line: a large variable that many fields read takes 13 s inside the family limit (rewrite-gate-app)'
---
Decision of the coordinator (2026-12-11): stays open for the app line. Slow, no crash, no bypass. No limit with a named source covers it, so no number is invented.

Branch `rewrite-gate-app` f2111393: 100 fields that each read one variable of 10,000 items is inside the Extras family limit (1,000,100 reads of 1,148,576) and takes 13 s (debug build, m5u1).

## Wanted
- [ ] Add a release-build time when a run is free.
- [ ] Close it when Extras or the library gives a named bound.