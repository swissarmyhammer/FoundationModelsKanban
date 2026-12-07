---
assignees:
- claude-code
position_column: done
position_ordinal: ffd980
title: The stream of a board folder gives the removal of a task that it never saw live
---
Found by ACPAgent in a read of the code.

## Defect
A task is made and deleted before `BoardFolderReader` reads the first batch. `BoardFolderDiff.removedTaskID` needs a task that was live before, so the stream of `KanbanHost.boardChanges(inFolder:)` gives no `tasksRemoved`. A reader that knows the task from its own read keeps it.

## Correction
- Give `tasksRemoved` for each changed task that is not live after the change, also when it was not live before.
- A removal of an id that the reader does not know is correct and harmless. Write it in the documents.
- Check the same case for a comment, a column, a tag, and an actor, for a task file that went away, and for a new `.kanban/`.

## Acceptance
- [ ] A test through the event seam fails before the correction and passes after it.
- [ ] The documents of `tasksRemoved` tell the reader to ignore an unknown id.