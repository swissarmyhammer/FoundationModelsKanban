---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9anvpsb5hebegycb46ppswz
  text: '2026-12-08 05:15 CST: the proposal (b) went to the coordinator again. It changes the user''s text, so it waits for the user''s answer; the 15-minute rule does not apply.'
  timestamp: 2026-12-08T11:15:44.043621+00:00
- actor: claude-code
  id: 01m9apctd4v48gvbyrzx8fw6st
  text: 'Closed by the user''s decision (2026-12-08): "again, there is no need for backward compatibility". No doctor --fix, no rewrite, no reader for the old form. A marker is read by the new tag rule only; one that points at no tag by the new rule is plain text.'
  timestamp: 2026-12-08T11:25:04.804542+00:00
position_column: done
position_ordinal: ffe580
title: 'Old boards: a tag marker whose key changed under the new tag rule'
---
After ^3nj9ye9 (on main at d20ab0c), an OLD board can lose tags when it is read. An `#marker` in a description whose key changed under the new rule finds no tag, so the task loses that tag. Examples:
- `#c` written for `C#`;
- `#area-backend` for `area/backend`;
- a body `#v2.0` that the old parser read as `v2`;
- `#bug` for a tag with id `bug` and name `Defect`.
Editing the body does not bring the tag back. Old refs (`tag/<id>`, the URI) and the tag files stay. README.md and SKILL.md say this now.

The question is with the coordinator, for the user (2026-12-08). The options:
- (a) Accept it; it is documented. This is the state now.
- (b) A one-time migration in `kanban doctor --fix`: for each old marker that finds no tag by the new key but found one by the old slug, rewrite the marker to the tag's name. One event for each task.
- (c) The read keeps a fallback to the old slug.
The proposal is (b). Do nothing until the decision comes.