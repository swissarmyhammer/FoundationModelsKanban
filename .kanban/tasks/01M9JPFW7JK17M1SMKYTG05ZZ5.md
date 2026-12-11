---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9jpp79wsf577ycr1vf8254y
  text: 'Multitool (2026-12-11): main f39e175591920efac4bd7a2d286d42ab40cfc600 gates each group with `endpoint(nil).executableSchema` and pins Extras 2c23d200. It is tried now on `main` in place of the known-issue marks. It does not compile with c2d9f075 until CodeContext passes `executableSchema` (their ^8b60n0y).'
  timestamp: 2026-12-11T14:04:08.380715+00:00
- actor: claude-code
  id: 01m9jq82a84z11vyc670af16fm
  text: 'CodeContext (2026-12-11): main e40dea65d0d529e5ee46bc12d3a44edf54b9aaf9 (code 639b7b3) works with Extras c2d9f075. Still needed: the Multitool id that compiles with c2d9f075 (foundationmodelsmultitool-6d sends it).'
  timestamp: 2026-12-11T14:13:53.096653+00:00
- actor: claude-code
  id: 01m9jqktpnfn0dgjtbv4rhpz91
  text: 'UNBLOCKED (2026-12-11): Multitool main 3529723d1308238ae1fdb595744b19d4a5041edf takes Extras c2d9f075 and CodeContext e40dea65 (their full run: 5740 passed, 1 known).'
  timestamp: 2026-12-11T14:20:18.517615+00:00
position_column: todo
position_ordinal: ab80
title: pin Extras c2d9f075 with a CodeContext that compiles with it, and remove the private schema-only wrapper
---
From the push of ^7xcvjv4 (coordinator, 2026-12-11). Kanban `main` pins Extras 2c23d200 and Multitool f39e1755, which gates each group with `endpoint(nil).executableSchema`. So the 23 composed-surface failures are gone, and no test was marked as a known issue.

Waits for: CodeContext main that compiles with Extras c2d9f075, and a Multitool main that pins c2d9f075 (the coordinator tells them).

## Wanted
- [ ] Pin Extras c2d9f075 (or newer), Multitool and CodeContext. Give the schema-only endpoint `executableSchema:` and remove the private wrapper.
- [ ] Full suite green, push, send the id to ACPAgent (foundationmodelsacpagent-24) and the coordinator.