---
assignees:
- claude-code
position_column: todo
position_ordinal: ab80
title: 'defect: a cancelled request must stop its work and commit nothing after the cancel (main, then the app line)'
---
From the coordinator (swissarmyhammer-4e, 2026-12-11). A defect, no decision needed. Measured on the app line f2111393 (cards ^gfp091g ^240awrz ^g3249zc): `Task.cancel()` stops no slow call; each runs to its end and answers normally, and a cancelled mutation of 800 addTask commits all 800.

Do it on `main` first, then on the app line (branch `rewrite-gate-app`).

## Wanted
- [ ] A cancelled request stops within about a second in each slow case: check for cancellation in the per-field and per-item loops and between the mutations of one document. Parts of the engine or of Extras that this package cannot reach go to Extras with the exact phase.
- [ ] A cancelled mutation document commits nothing after the cancel is seen. State here what is kept of the fields that ran before it. The coordinator's reading: fields already committed stay, as for an error in the middle of a mutation document, and the answer says how many ran. If this store can do all-or-nothing for one document at no cost, say so, and the coordinator asks the user.
- [ ] Tests: each of the seven slow cases with a cancel at one second ends in under two seconds; 800 addTask cancelled at one second commits fewer than 800 and reports the count.
- [ ] Estimate (no code), recorded here: what it takes for a person's change not to wait behind a model's document. The behaviour itself stays open until the user answers on the limit.