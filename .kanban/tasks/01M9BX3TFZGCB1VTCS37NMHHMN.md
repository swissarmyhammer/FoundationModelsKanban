---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9bx9x8xrr3vvc51ff6zqb7e
  text: 'Also in this lane (registry, 2026-12-08, the coordinator''s decision): `SearchRow.noun` is the SINGULAR noun of the tool''s noun table: use `row(noun: "task")`, not "tasks" (Extras doc and registry 9447702). Pin the registry 9447702 or later, change the call, the tests and the docs that state "tasks", and tell KanbanViewKit and TestudoApp (a SearchRow.noun value changes).'
  timestamp: 2026-12-08T22:45:03.901651+00:00
- actor: claude-code
  id: 01m9c0555v0byjgdkck7qfpn6p
  text: |-
    ### implement — stuck
    - Blocker: FoundationModelsMultitool 57198880 does not build with the new Extras pin. Remote `swift build --build-tests` (lane/pins worktree, Extras 4f4165f, registry 9447702) gives:
      `.build/checkouts/FoundationModelsMultitool/Sources/FoundationModelsMultitool/Capabilities/Sessions/SessionsGraphChanges.swift:71:9: error: switch must be exhaustive` with the notes `add missing case: '.elicitationOpened(_)'`, `'.elicitationStateChanged(id: let id, sessionId: let sessionId, state: let state)'`, `'.elicitationClosed(id: let id, sessionId: let sessionId, state: let state, reason: let reason)'`. Then `error: Build failed`.
    - Cause: Extras 03fd268 (feat(elicitations): ... the directory events) adds three session directory events; it is after the old pin 3c82ed2 and before 0b60d48, so each pin that holds 0b60d48 has it. Multitool origin/main (16d99eb3) has the three cases in that switch; 57198880 does not.
    - Pins set in the worktree (uncommitted): Extras 4aec1697919ee77d2d44a35ab492653dd67c35b9 (newest main; holds 0b60d48, 3c82ed2 and the coordinator's 4aec169), registry 94477024e79047341089a3eb76ba7817bfdf008a (holds 9447702 and af52c8f).
    - Done in the worktree, uncommitted, not yet built: test changes (KanbanErrorTests subscription correction and JSON-quoted query text; KanbanToolTests correction of SUBSCRIPTION_NOT_IN_TOOL; TaskPageTests page correction and row noun `task`; TaskNounTests trashIdentity; KanbanOperationToolTests toolAnswer text, page correction, no trashID omission and no pending trashID row), docs (README, SKILL.md, plan.md, divergence.md §41/§42 and new §44), TaskSearch doc comment. Production code (KanbanError.correction, KanbanToolError.correction + toolAnswer text, row noun `task`, trashIdentity .itemID) is NOT written yet: TDD RED needs a build.
    - next: the coordinator decides the Multitool pin (for example origin/main 16d99eb3 or a later main). Then build, RED, production code, full suite, commit, push.
  timestamp: 2026-12-08T23:34:53.883074+00:00
- actor: claude-code
  id: 01m9c283gacjb5haemhnxax7n6
  text: |-
    ### implement — changed
    - evidence: commit a404c62 on lane/pins (pushed). Full suite (remote): "Test run with 2177 tests in 186 suites passed after 33.015 seconds." Local `swift build --build-tests`: Build complete.
    - Pins: Extras 4aec1697919ee77d2d44a35ab492653dd67c35b9, registry 94477024e79047341089a3eb76ba7817bfdf008a, Multitool 139264c3f292be1460bb7d2fed3c629c268f38a9 (coordinator's decision; Multitool has no Package.resolved and no Package.swift change since 57198880, so no other pin moved).
    - Found: the new Multitool names the snippet function of `run kanban` `tools.kanban.run` (ModelOperationName of Extras), so SKILL.md, README, CodeModeTests and KanbanSkillTests changed.
    - The checks report no problem for Node.trashID: groupConforms gives [], the old check gives only uncovered and empty trash.
    - RED seen for each new test, except errorTextIsToolAnswer, whose RED was the missing initializer parameter `correction:` (held out of the RED run, then restored).
    - next: /review
  timestamp: 2026-12-09T00:11:27.626555+00:00
- actor: claude-code
  id: 01m9c2hgmcthvp45h8x4bqmavd
  text: |-
    ### review — findings
    - evidence: engine `review sha 9f77398..a404c62` (main checkout; the commit is in the shared object store): counts findings 0, confirmed 0, refuted 1, attempted 7; 5 files no validator matched (SKILL.md, Package.resolved, README.md, divergence.md, plan.md), checked by the reviewer. 2 findings: Documentation/kanban/SKILL.md:53 (error text and `message` no longer as stated); KanbanViewKit and TestudoApp not told of the SearchRow.noun and error changes.
    - verified: pins Extras 4aec169 (holds 0b60d48 and 3c82ed2), registry 9447702 (holds af52c8f), Multitool 139264c (on origin/main; main has newer commits now, 870eaca1); only those 3 revisions in Package.resolved. No assertion of the old toolkit texts remains except through `.correction`. SearchRow noun `task`; plural `tasks` only in the searcher for the Trash corrective. trashIdentity .itemID; omission and pending row gone; Node.trashID stays. `tools.kanban.run` in SKILL.md, README, CodeModeTests; KanbanSkillTests reads ModelOperationName. New tests each can fail. No new tool operation, no root field rename, no compatibility shim.
    - next: fix the 2 findings, then /review ^7nmhhmn.
  timestamp: 2026-12-09T00:16:35.980464+00:00
- actor: claude-code
  id: 01m9c2ms8dnvyd0faqsdkdf18k
  text: |-
    ### implement — changed
    - evidence: 36ee373b on lane/pins (pushed): SKILL.md states that the error of a function is the toolAnswer JSON (code, message, correction) and then the warning lines; with a correction, the message is for a person and the correction (extensions.correction of a run error) tells how to correct the call. Doc only; no test reads that text, so no run.
    - The finding `card/notify-dependents` stays open: the coordinator tells KanbanViewKit and TestudoApp at the merge.
  timestamp: 2026-12-09T00:18:23.117878+00:00
- actor: claude-code
  id: 01m9c2nfvrzhrcmtst49sw48wb
  text: 'On main at 36ee373b (a404c62 + 36ee373b, fast-forward). Full run (remote): 2177 tests passed, 0 known issues. Review: 2 findings, both closed (SKILL.md text fixed; KanbanViewKit, TestudoApp, Extras and the registry told at the merge).'
  timestamp: 2026-12-09T00:18:46.264944+00:00
position_column: done
position_ordinal: fff180
title: 'Pin Extras 0b60d48 or later: person message and correction of toolkit errors'
---
Extras main 0b60d48 (2026-12-08, a NAMED BREAK of exact texts; the coordinator decided no window): `GraphQLToolkitError.subscriptionNotInTool(hint:)`.message is now the person text "Live updates aren’t available here.", and the old text "The tool does not run a subscription. <hint>" is its `correction` (GraphQL `extensions.correction`). The same split for `notFound`: message "There’s no <kind> “<id>”.", the old text is the correction. A tool answer renders `error.toolAnswer`.
At the next Extras pin: fix Tests/FoundationModelsKanbanTests/GraphQL/KanbanErrorTests.swift:~590 (assert `.correction` or the person message), find each other assertion of the old texts, check that Kanban's tool answers use `error.toolAnswer`, and update docs that quote the texts. Tell KanbanViewKit and TestudoApp if a Kanban error they read changes.

## Review Findings (2026-12-08 18:12)

> Scope: `review sha 9f77398..a404c62` — reviewed the diffs only — lines this change added or modified. 11 file(s) reviewed, 5 not reviewed.

> 5 file(s) not reviewed — no validator matched:
> - `Documentation/kanban/SKILL.md` — no validator matches this file
> - `Package.resolved` — no validator matches this file
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file
> - `plan.md` — no validator matches this file

## Review Findings (2026-12-08 18:30) — the 5 files that no validator matched, checked by the reviewer against the card

- [x] `Documentation/kanban/SKILL.md:53` `card/docs-say-what-the-code-does` — the text "The error of each other function starts with the code. The `message` tells you how to correct the call." is not true after a404c62. `KanbanToolError.description` is now `CodedError.toolAnswer`: a JSON object `{"code":…,"correction":…,"message":…}`, then each warning line, so the text does not start with the code. For `INVALID_PAGE_SIZE`, `INVALID_CURSOR`, `INVALID_QUERY` and `SUBSCRIPTION_NOT_IN_TOOL`, the `message` is the text for a person, and `correction` (`extensions.correction` of a `run` error) tells the model how to correct the call. Change the text so that it says what the code does: the error of a function is a JSON object with `code`, `message` and, when there is one, `correction`; read `correction` (or `extensions.correction` of a `run` error) first to correct the call. (Corrected in 36ee373b.)
- [ ] `card/notify-dependents` — the card and its comment ask to tell KanbanViewKit and TestudoApp that `SearchRow.noun` changes from `tasks` to `task`, and that the toolkit errors that Kanban gives now have a person `message` and an `extensions.correction`. No comment on the card records that they were told. Tell them, and record it on the card.