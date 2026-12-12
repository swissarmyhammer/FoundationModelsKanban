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
- actor: claude-code
  id: 01m9n4x4kabmwp9x4tjrxppkbn
  text: |-
    ### Audit to use (coordinator, 2026-12-12)
    Read /tmp/sah-shared/audit/FoundationModelsKanban.md (15 findings, 12 unsure, about 705 source lines) and compare it with the inventory above. The user's test: a HARD-CODED worry about what a local, in-process tool might be asked to do goes (the direct-door gate, field marks, operation facts that exist only for rule checks, executableSchema for the gate, per-loop cancel points). Attribution is not a refusal and STAYS (the viewer mapped to the write actor of a change, so the board says who changed a card). Decide the 12 unsure rows by the same test; tell the coordinator (swissarmyhammer-4e) only about one that cannot be decided. Report lines removed, the main commit id, and how many commits main is ahead of origin.
  timestamp: 2026-12-12T12:51:03.914985+00:00
position_column: todo
position_ordinal: a380
title: Remove the direct-door gate, field marks and executableSchema from main (user decision 2026-12-12)
---
User decision, relayed by the coordinator (swissarmyhammer-4e): rule grain is one event per call (a rule sees a whole `sah` call as one session lifecycle event); the per-field gate and field marks go in every package; the no-known-caller refusal goes too.

Remove from main: `gateRefusal`, the refusals UNKNOWN_CALLER / CHILD_RUN / PERSON_ONLY / UNMARKED_MUTATION, `fieldMarks` (KanbanGraphGroup.swift), `executableSchema`, and their tests (DirectDoorGateTests, GateExecutableSchemaTests, and what only they use). Remove the texts about them (README, divergence §51). Nothing replaces them here.

Waits on: Extras removes its gate API first and sends the names that disappear and its commit id; then pin to that id (break and fix). Do not start before that id arrives.