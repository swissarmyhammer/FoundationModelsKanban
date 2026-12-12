---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9n3jg3tzj9wncecf3dkfzpa
  text: |-
    ### Scope added (2026-12-12, user's words relayed by the coordinator)
    The tools run IN PROCESS; there are no rogue network calls. Remove all "fake security" in Kanban: while doing this card, look once through all of Kanban for anything else that defends the board's tool or endpoint against its own caller (viewer or caller checks, person-only, child-run) and remove it too. STAYS: concurrency control (serial gates), the transaction check, the incompatible-board check, basic cancel. Report what was removed with line counts and the main commit id to swissarmyhammer-4e.
  timestamp: 2026-12-12T12:27:46.682392+00:00
position_column: todo
position_ordinal: a380
title: Remove the direct-door gate, field marks and executableSchema from main (user decision 2026-12-12)
---
User decision, relayed by the coordinator (swissarmyhammer-4e): rule grain is one event per call (a rule sees a whole `sah` call as one session lifecycle event); the per-field gate and field marks go in every package; the no-known-caller refusal goes too.

Remove from main: `gateRefusal`, the refusals UNKNOWN_CALLER / CHILD_RUN / PERSON_ONLY / UNMARKED_MUTATION, `fieldMarks` (KanbanGraphGroup.swift), `executableSchema`, and their tests (DirectDoorGateTests, GateExecutableSchemaTests, and what only they use). Remove the texts about them (README, divergence §51). Nothing replaces them here.

Waits on: Extras removes its gate API first and sends the names that disappear and its commit id; then pin to that id (break and fix). Do not start before that id arrives.