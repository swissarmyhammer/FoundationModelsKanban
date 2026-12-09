---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bjqmkfp8g08906s4mtw78y
  text: |-
    ### implement — changed
    - evidence: branch lane/step3-exposure e11e996 (pushed, NOT merged), on top of lane/step3 18b8706. Each of the 10 operations states exposure: .graphQL; hasModelOperations false; perform(_:) runs the full list; no mark (Kanban has no field marks). Full suite local: "Test run with 2184 tests in 185 suites passed after 59.972 seconds with 1 known issue." Known issue: the graphQLOnly corrective of Extras 376065e names group `tasks`, not `kanban` (send to Extras). SKILL.md "Call the tool" (runCode functions) becomes untrue for a model at this merge: card ^22c7wgr.
    - next: wait for the coordinator's release.
  timestamp: 2026-12-08T19:40:19.439837+00:00
- actor: claude-code
  id: 01m9bjs491n21cppjh7wscspsp
  text: 'Built on branch lane/step3-exposure e11e996 (pushed, NOT merged; 2184 tests, 1 named known issue). Extras (2026-12-08): the tool''s model form reads the TOOL noun (`kanban`), so only `run kanban` → `run`; the group''s field names read the GROUP noun (`task`). After this half the model view is empty, so the tool is not mounted. The known issue (the GraphQL-only corrective names the group `tasks`, not `kanban`) is an Extras bug: an OperationTool will state its group name; keep the known issue until Extras sends the id.'
  timestamp: 2026-12-08T19:41:08.257906+00:00
- actor: claude-code
  id: 01m9bk6wgmswa43ckqhkzxbeqn
  text: 'Extras main 5078c03 (^9akpm41): OperationTool has a new last init parameter `graphQLGroup: String? = nil`. On the exposure branch: rebase on lane/step3 (after its fix), pin Extras 5078c03 or later, pass `graphQLGroup: "kanban"`, and remove the named known issue of the corrective. The pin can also go into lane/step3 (it is additive).'
  timestamp: 2026-12-08T19:48:39.060269+00:00
position_column: done
position_ordinal: fff980
title: 'Tool surface 2: state `exposure:` on each Kanban operation, and the marks from the field view'
---
Part of ^b1bzgpy. Each Kanban operation states `exposure: graphql` (there is no default). Kanban is GraphQL only (TestudoApp `features/catalog-contract.md` main 1e06c3fd). The marks come from the field view of Extras.
Depends on: step 3 (HELD), the ids of step 1 (Extras).