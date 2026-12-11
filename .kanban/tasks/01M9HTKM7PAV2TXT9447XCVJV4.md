---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9htkpgn005md32nwmevcy95
  text: 'Extras (foundationmodelsextras-4c, 2026-12-10): the running gate fix takes both triggers as tests. The new gate has no `{}` fallback for arguments that do not encode (it refuses) and no `try?`. They backport it to the app line too. Check what Kanban still needs after their ids arrive.'
  timestamp: 2026-12-11T05:53:25.525275+00:00
- actor: claude-code
  id: 01m9hx3txhk7gr4haspqerrkqs
  text: 'Extras (2026-12-11): the gate findings are closed on Extras main c4841c74f6c8e00ff0702f2f72e2e51da632e935. Read /tmp/sah-shared/extras-gate-fix-c4841c7.md. A gate made from SDL alone refuses addTask/updateTask without a priority, so the endpoint must give `executableSchema`. One fault is closed only at the gate: `respond` with no gate can still run a document that the engine stopped validating, so Kanban must check its direct door. The pin move on main is part of this card (after the step 5 window).'
  timestamp: 2026-12-11T06:37:11.473576+00:00
- actor: claude-code
  id: 01m9jg5qhrnbbwb12xfnmt837m
  text: 'From the third review of ^d75n0yn: GraphQL 4.4.0 crashes the process on `{a}` repeated 10 times (30 bytes, SIGTRAP), on a document that ends inside a `\u` escape (`{a(x:"\u`), and on a `schema { query: Query }` definition (SIGABRT); many unknown names are slow. By reading, `main` uses the same library, so check these on `main` too.'
  timestamp: 2026-12-11T12:10:16.504403+00:00
- actor: claude-code
  id: 01m9jk65cweyqqh3mvw800r356
  text: 'Extras (2026-12-11): the equal-operations crash was real on Extras main (every door that validates) and is fixed in Extras main 2c23d2006987e871c00cb588a2efa89b07745b4a. Take this id (or newer) when this card moves the pin, and check Kanban''s direct door too.'
  timestamp: 2026-12-11T13:02:56.412866+00:00
- actor: claude-code
  id: 01m9jk72xkqs8exfs7zwdxkddv
  text: 'Coordinator (swissarmyhammer-4e, 2026-12-11): pin Extras 2c23d2006987e871c00cb588a2efa89b07745b4a on main now (security). It refuses at the door repeated operations and duplicate operation or fragment names. Source break: GraphQLDocumentRefusal has three new public cases (an exhaustive switch must add them). In the same move, bring the gate fixes of f2111393 to main where they are not there. Run, push, send the coordinator the id.'
  timestamp: 2026-12-11T13:03:26.643585+00:00
position_column: todo
position_ordinal: a780
title: 'security: on main too, a GraphQL validator early stop plus an unreadable number turns the gate off'
---
Found by the security review of ^d75n0yn (2026-12-10) on the app line. By reading, `main` uses the same GraphQL library (4.4.0) and the same fail-open gate, so it has the same hole. It is NOT proved on `main` yet.

GraphQL 4.4.0 `ValuesOfCorrectTypeRule` returns `.break` where `.skip` is correct, so after a list or object literal for a custom scalar (`priority: []`), or an unknown directive argument on a fragment (`... @include(if: true, x: {})`), it checks no later literal. Then an integer too large for `Int` makes `GraphQLGate.check` return nil (allow), and `1e999` gives a rule check no arguments.

## Wanted
- [ ] Red tests on `main` with a denying `GraphQLFieldCheck`.
- [ ] Bring the endpoint fix of ^d75n0yn (branch `rewrite-gate-app`) to `main`, without the parts that exist only for the name rewrite.
- [ ] If Extras closes this in the gate first, say which parts Kanban still needs.