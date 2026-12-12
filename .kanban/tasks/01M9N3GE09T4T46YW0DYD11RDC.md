---
assignees:
- claude-code
position_column: todo
position_ordinal: a480
title: 'Cancel: basic cancel only — remove the per-loop cancellation points and their tests (user decision 2026-12-12)'
---
User decision, relayed by the coordinator (swissarmyhammer-4e): "Basic cancel only". Keep the cancel check between the changes (mutation fields) of one request and before the one commit; a cancelled request commits nothing; the answer reports how many fields ran (^d6y9p5z).

Remove: the per-loop `CallCancellation.checkPoint()` calls (20+ files) and the tests that only count them (Cancelled*Tests, CancelledLoopTests, ReadinessCancelTests and similar), and the texts about them (divergence §58, README, doc comments of CallCancellation). Keep the tests for the basic cancel. Order: after ^d6y9p5z is done.