---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9c34wxr7w7cvw9ts5snvtpw
  text: 'Research (worktree kbmarks, lane/marks rebased on main 193ed0ab): derivedFieldMarks only keeps ops that the given tool declares, so GraphQL-only ops need a describing tool. Added internal `KanbanFieldOperations: OperationDescribing` (name `kanban`) = KanbanOperationTool descriptors + declared `.graphQL` descriptors; KanbanOperationTool itself unchanged (no new model op). `KanbanGraph.fieldMarks` builds the tool per access (Snapshots pattern; the user said no cache). Facts: contract says trash/restore = [change], emptyTrash = [delete] (old check trashFactProblems requires trash task = exactly [change]), so trash keeps change. collectBoards = [change, delete] (removes source folders, not undoable); removeChecklistItem = [change] (undoable body edit). Nested content fields (Task.body etc.) get no mark: root fields that read the board all have read ops.'
  timestamp: 2026-12-09T00:27:11.160213+00:00
- actor: claude-code
  id: 01m9c6gt8h9qn5022ndx2gre5g
  text: |-
    ### implement — changed
    - evidence: commit 5b4681f2 on lane/marks (pushed), based on main 193ed0ab. Full suite (local, /tmp/sah-build-first after the remote run hung in a llama.cpp submodule clone and was stopped): `✔ Test run with 2185 tests in 187 suites passed after 34.810 seconds.` Local `swift build --build-tests`: Build complete. RED was a compile failure (KanbanFieldOperations missing); GREEN 45 tests in 3 suites.
    - files: Sources/FoundationModelsKanban/Tool/KanbanFieldOperations.swift (new), Tool/KanbanGraphGroup.swift, Tests/.../Tool/KanbanFieldMarksTests.swift (new), Tool/KanbanGroupTests.swift, divergence.md §45, README.md, Documentation/kanban/SKILL.md
    - next: /review. The message to foundationmodelsacpagent-76 and swissarmyhammer-f0 is for the coordinator to send after merge (no messaging tool here).
  timestamp: 2026-12-09T01:26:07.377027+00:00
- actor: claude-code
  id: 01m9c6r9zgjx9rw9r6shgjfqbr
  text: |-
    ### review — findings
    - evidence: review sha 193ed0ab..5b4681f2 (engine 0 findings, but it could not read the worktree-only Swift files; hand read); local swift test filter 61 tests passed; 2 findings — Sources/FoundationModelsKanban/Tool/KanbanGraphGroup.swift KanbanGraph.fieldMarks (external viewer can now run each mutation, not stated or tested), Sources/FoundationModelsKanban/Tool/KanbanGraphGroup.swift KanbanGraph.fieldMarks (table rebuilt with a new KanbanOperationTool on each read; the gate reads it per request)
    - next: implementer fixes the 2 findings on lane/marks, then re-review
  timestamp: 2026-12-09T01:30:12.848398+00:00
- actor: claude-code
  id: 01m9c6rz8n847126sqnh5p264w
  text: 'Review finding 1 (the marks let an external viewer through) is BY DESIGN: the user decided that the external client goes and a valid token has full access (card ^za64aqb, on main 719fc3e); the Extras gate keeps its externalViewer flag only until its step B. No code or doc change (no old forms). Finding 2 (the table is built on each read) is fixed in the lane.'
  timestamp: 2026-12-09T01:30:34.645108+00:00
- actor: claude-code
  id: 01m9c6wbg91r7hzrph47q9rhyw
  text: 'BLOCKER on review finding 2 ("build the marks ONCE where the graph is made, a stored let"): a stored `let` cannot hold the marks in `KanbanGraph`. KanbanGraph is an actor, so every stored `let` must be set before `self` is complete. The marks need `self` two ways: (1) the tool descriptors come only from `KanbanOperationTool(graph: self)`; `OperationDescriptor(_:resolver:)` is internal to Extras, and `KanbanToolContext` holds the graph. (2) `derivedFieldMarks` is a method of a `GraphQLCatalogGroup`, whose init needs an `endpoint` closure, and that closure is `self`. The marks are the same for every graph. Options: (A) `nonisolated(unsafe) private(set) var fieldMarksTable` that the end of each init sets once, after phase 1. It is stored and not lazy, but it is a var with an unsafe mark. (B) A static derive in phase 1: the group gets an endpoint closure that is never called (a placeholder), and KanbanToolContext changes to hold an executor so that a describing tool needs no graph. That is a refactor of the tool context plus a placeholder endpoint. (C) The host makes the table once and gives it to the graph''s init (same need for a placeholder graph or endpoint). Nothing changed; 5b4681f2 stands. Waiting for the coordinator to choose.'
  timestamp: 2026-12-09T01:32:25.481491+00:00
- actor: claude-code
  id: 01m9c6wy0xv2ssd41sqeypfhjj
  text: 'Decision (lead, 2026-12-08): finding 2 is a cost point, not a defect, and ACPAgent waits for this PRIORITY card; the fix needs a design (a stored let cannot be set in the actor init). It moves to its own card ^(the new card "Build the field-mark table … once"). This card merges at 5b4681f2.'
  timestamp: 2026-12-09T01:32:44.445016+00:00
- actor: claude-code
  id: 01m9c6x40ghak99td4gecav96z
  text: 'On main at 5b4681f2 (fast-forward). Full run (local, priority slot): 2185 tests in 187 suites passed, 0 known issues. Finding 1: by design; finding 2: card ^rkwp37w. Sent to foundationmodelsacpagent-76 and swissarmyhammer-f0: "each field of kanban has a mark".'
  timestamp: 2026-12-09T01:32:50.576142+00:00
position_column: done
position_ordinal: fff280
title: 'PRIORITY: each field of the kanban group has its declared operation mark'
---
From the coordinator (2026-12-08), PRIORITY: ACPAgent's lane K (the `graphql` mount) cannot merge without it. Since Rules 520c262 the gate sends each mutation field with NO operation mark to the rule check with EVERY action fact (change, delete, network, send, delegate), so `secrets-out` runs the judge model on each person's edit (3–7 s, refused when the judge is not loaded). Kanban's endpoint has no marks today (`GraphQLFieldMarks.none`).
DO: return `GraphQLCatalogGroup.derivedFieldMarks(tool:operations:)` (Extras 1fa4cfb or newer; the feed mark in 4f4165f) from the endpoint's `fieldMarks`, with a rename map where a field's operation has another name, and a declared GraphQL-only operation for each field that has no tool operation; so that NO root field, no feed (`changes`/`kanbanChanged`) and no field that gives content is left without a mark.
Tests: the group check reports no unmarked field; a plain edit (update, tag, rename, move) has the fact `change` and no `network` or `send`; a delete (trash, emptyTrash) has its fact; a field that gives content has its read operation.
Then send the main id to foundationmodelsacpagent-76 and swissarmyhammer-f0 with "each field of kanban has a mark", or the list of fields that cannot have one yet and why.

## Review Findings (2026-12-08 19:45)

> Scope: `review sha 193ed0ab..5b4681f2` (branch lane/marks, worktree FoundationModelsKanban-lanes/kbmarks). The engine ran from the main checkout: it reviewed 4 files with 0 findings, but each Swift rule reported "found no file" for `KanbanFieldOperations.swift` and `KanbanFieldMarksTests.swift`, and the 3 docs had no validator. The reviewer read the worktree-only files and the Extras checkout (`.build/checkouts/FoundationModelsExtras`) by hand. Local run: `swift test --filter 'KanbanFieldMarksTests|KanbanOperationToolTests|KanbanGroupTests|KanbanToolTests'` — 61 tests in 4 suites passed.

- [ ] `Sources/FoundationModelsKanban/Tool/KanbanGraphGroup.swift` `KanbanGraph.fieldMarks` — the external viewer rule of the gate changes, and no doc or test states it. `GraphQLFieldMark(operations:)` (the init that `derivedFieldMarks` uses) has `externalViewer: true` by default. Before this change the marks were `.none`, so `GraphQLGate.externalDenial` gave `.externalClientReadOnly` for each mutation of a viewer with trust `.external`. Now each mutation has a mark with `externalViewer == true`, so that viewer can run each mutation, `emptyTrash` and `collectBoards` included. Either state the change in divergence §45 (with the Extras decision of 2026-12-08 that removed the external client) and add a test of the external viewer flag of the marks, or merge `externalViewer: false` over the mutation marks and test that.
- [ ] `Sources/FoundationModelsKanban/Tool/KanbanGraphGroup.swift` `KanbanGraph.fieldMarks` — each read builds a new `KanbanOperationTool` (it fuses the `GenerationSchema` of the operations), a group, and the derived table, and it runs the `preconditionFailure` path. `GraphQLGate` reads `endpoint.fieldMarks` on each request, and `catalogGroup` and `graphQLGroups` read it on each access. The table is the same on each read: the descriptors and the group fields are static. Make the table once (for example a stored or static value) and give it from `fieldMarks`.

Checked with no finding: each root field of `Query`, `Mutation`, and `Subscription` (the feed `changes` too) has a mark, and `catalogGroup.fieldMarks == fieldMarks`; no mark has `network`, `send`, or `delegate`; trash and restore have only `change`, and `empty trash` only `delete`, as `GraphQLCatalogContract+Trash.swift` of Extras states; `collectBoards` has `change` + `delete`, and `UndoLog.Transaction.finalOperations` holds only `collectBoards` and `emptyTrash`, so `repairLinks` (one undoChange reverses it), `initBoard` (on a board that exists it changes only fields), and `moveTask`/`copyTask` to another board (undo across boards) correctly have only `change`; `KanbanOperationTool` is unchanged, each declared operation has exposure `.graphQL`, and the SDL has no rename; `noUnmarkedField` reads each root field from the SDL with `#require` on each root type, so an unmarked field fails it; SKILL.md, README, and §45 state what the code does.