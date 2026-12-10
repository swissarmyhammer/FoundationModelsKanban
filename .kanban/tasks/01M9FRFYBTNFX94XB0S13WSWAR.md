---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gd2xd22rzwt24c73tkkc4g
  text: 'State (2026-12-10): parts 1 and 2 are done on main (the field-view check gives no problems; the safety-required break is in 44383445: marks personOnly: [] and parentOnly: []). Part 3 is NOT done: Kanban''s rows in /tmp/sah-shared/model-change-table.md (append only), with the output of GraphQLCatalogGroupConformance.modelChanges(of:), per /tmp/sah-shared/model-change-rule.md. I moved it to done by mistake and back.'
  timestamp: 2026-12-10T16:37:49.602365+00:00
- actor: claude-code
  id: 01m9gefgw5e979zzx5kncc2ka3
  text: |-
    ### implement — changed (part 3: the table rows)
    - evidence: lane/table (kbtable, from main 33f2b1a3, Extras 6614ca1). New test ModelChangesTests.modelAndChildRunMayChangeEachMutation: GraphQLCatalogGroupConformance.modelChanges(of: KanbanGraph.schemaOnlyGroup()) gives one line per Mutation mark (42), each "a child run can too." — the marks state personOnly: [] and parentOnly: [] (derivedFieldMarks), as main before 2026-12-09, where the board refused no mutation to a model or a child run. Remote run: 1 test in 1 suite passed. The rows and the modelChanges output go to the coordinator (it appends them to /tmp/sah-shared/model-change-table.md). FOR THE USER rows proposed: emptyTrash (removes for good; undoChange never reverses it) and collectBoards (removes each source .kanban folder of other repos; undoChange does not reverse it).
  timestamp: 2026-12-10T17:02:11.333455+00:00
- actor: claude-code
  id: 01m9gegqbs1dt6ed20g1ss03j4
  text: |-
    ### part 3 done — rows appended to /tmp/sah-shared/model-change-table.md (2026-12-10)
    All 42 kanban mutations: personOnly false, parentOnly false (as main before 2026-12-09). Two FOR THE USER rows: emptyTrash (cannot be undone; wish: person only) and collectBoards (removes source `.kanban` folders in other repos; cannot be undone; wish: person only and parent only). Only the user closes a part of D100 (a). Test: ModelChangesTests on lane/table e4cb9ad1 (filtered run passed; merges with the next full run).
    modelChanges(of:) output (42 lines): addActor, addChecklistItem, addColumn, addComment, addTag, addTask, assignTask, collectBoards, completeTask, copyTask, emptyTrash, initBoard, moveColumn, moveTask, moveTasks, redoChange, rejectTask, removeChecklistItem, repairLinks, restoreActor, restoreColumn, restoreComment, restoreTag, restoreTask, restoreTasks, tagTask, trashActor, trashColumn, trashComment, trashTag, trashTask, trashTasks, unassignTask, undoChange, untagTask, updateActor, updateBoard, updateChecklistItem, updateColumn, updateComment, updateTag, updateTask — each "A model may change Mutation.<name> in the group kanban (...); a child run can too."
  timestamp: 2026-12-10T17:02:50.745932+00:00
position_column: done
position_ordinal: ffff8680
title: Extras safety-required break and the field-view check for the kanban group
---
From Extras (2026-12-09):
1) The field-view check (Extras branch `window` 213c738, card ewcqmbs): an operation of the field view (`.graphQL`/`.both`) that no field of the group runs is a problem. Run the group-check test on that branch and send Extras the problems, or "none". This comes after the security and watcher work.
2) The safety break (branch `safety-required`, 19dcc69): no default for RunPlane(userPresence:), GraphQLGate.check(isChildRun:), GraphQLTool.init(checks:), API.respond/subscribe(nameHints:), CatalogTags.write/untag(check:). A MUTATION mark states `personOnly:` and `parentOnly:`. Kanban's lines: /tmp/sah-shared/extras-safety-breaks.md.
3) The table /tmp/sah-shared/model-change-table.md: `personOnly: true` and `parentOnly: true` are the default for a mutation; `false` only with a one-line reason. Add Kanban's rows before Kanban merges its side, with the output of `GraphQLCatalogGroupConformance.modelChanges(of:)` beside them. The marks of what a model may change on a board are the user's call where the table does not decide.