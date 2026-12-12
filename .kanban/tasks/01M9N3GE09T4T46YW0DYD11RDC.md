---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9na1p9bvczcpcyjzg2k08aw
  text: |-
    ### implement — changed
    - Removed per-loop/query/derivation cancel points, cancellableField, derivation point, isComplete, point-only throwing variants, KanbanError.isCancel; kept per-mutation-field start check (CallCancellation.checkFieldStart), check before commit, CANCELLED + mutationFieldsRan. Texts: divergence §58, README, CallCancellation docs.
    - Deleted CancelledLoopTests, CancelledWriteTests, ReadinessCancelTests; CancelledDocumentTests/CancelledRunTests trimmed (dropped the discarded-run-for-related-board test: needs a mid-field trigger).
    - Hang found and fixed: reverse-patching restored TaskSearch.searchStep calling update(from:) which takes the gate the step holds (self-deadlock).
    - Tests: full suite 2226 tests / 203 suites green (26 s); IntegrationTests 2 tests green. 40 files, +271/-2168.
  timestamp: 2026-12-12T14:20:55.979945+00:00
position_column: doing
position_ordinal: '80'
title: 'Cancel: basic cancel only — remove the per-loop cancellation points and their tests (user decision 2026-12-12)'
---
User decision, relayed by the coordinator (swissarmyhammer-4e): "Basic cancel only". Keep the cancel check between the changes (mutation fields) of one request and before the one commit; a cancelled request commits nothing; the answer reports how many fields ran (^d6y9p5z).

Remove: the per-loop `CallCancellation.checkPoint()` calls (20+ files) and the tests that only count them (Cancelled*Tests, CancelledLoopTests, ReadinessCancelTests and similar), and the texts about them (divergence §58, README, doc comments of CallCancellation). Keep the tests for the basic cancel. Order: after ^d6y9p5z is done.