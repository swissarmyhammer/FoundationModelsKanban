---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9g0jn9kytpg01h8vzwrywhv
  text: |-
    ### unblocked — Extras main 9af311b (2026-12-10)
    - `ChangeLog.dropEntries(through cursor: String) throws(ChangeLogDropError)`: drops each buffered event up to and including `cursor`. A reader at or after it resumes, also with no live subscriber; a reader before it gets RESYNC_REQUIRED. A live stream does not end. A cursor before the oldest buffered event drops nothing. A foreign, unparsable or future cursor throws `.notACursorOfThisLog` / `.afterTheNewestChange`.
    - `capacity: Int.max` is safe in Extras' code (Extras says so; its tests use it). Cost: a slow subscriber is never cut off.
    - Drop through the oldest LIVE subscriber's cursor, never `log.cursor`. With no live subscriber, the coordinator's rule drops all: a reader between its state read and its subscribe then gets RESYNC_REQUIRED and reads again (a named gap; README says it).
    - Do: pin Extras 9af311b (check Multitool a7a795e6 still builds; additive change), call dropEntries when a subscriber leaves or advances, and the tests of the card.
  timestamp: 2026-12-10T12:59:14.099643+00:00
- actor: claude-code
  id: 01m9g6m0cxq4as284kk5z88gw5
  text: 'What a person sees (KanbanViewKit, 2026-12-10): today, on RESYNC_REQUIRED the kit ends its feed and shows a banner that asks the person to press Reload. Its card ^4st1cwk (read the board again by itself, and follow from the new cursor) waits for the coordinator''s OK. With this bound, a client that reconnects with no other live subscriber gets RESYNC_REQUIRED, so the banner would show after each such reconnect. Do not merge this card before ^4st1cwk is on kit main, or the coordinator rules (it is what a person sees).'
  timestamp: 2026-12-10T14:44:49.693712+00:00
- actor: claude-code
  id: 01m9g6ma6hf3rxhx3p9vjzzxw2
  text: The coordinator gave its OK for KanbanViewKit ^4st1cwk (D259). It is the kit's next card. This card merges after the kit sends its main commit with ^4st1cwk.
  timestamp: 2026-12-10T14:44:59.729252+00:00
- actor: claude-code
  id: 01m9g6mcqgzga5969rs3h6qgrs
  text: 'Coordinator ruling (2026-12-10): do not hold this card. The kit and the app pin Kanban by revision, so the bound reaches a person only when TestudoApp moves its pins. RULE FOR THAT MOVE: the app takes a Kanban with this bound only together with a KanbanViewKit that has ^4st1cwk. Send this line with the main id to testudoapp-a4 and kanbanviewkit-15. Merge when green.'
  timestamp: 2026-12-10T14:45:02.320092+00:00
- actor: claude-code
  id: 01m9g9908jf90410a4hh35qqge
  text: |-
    ### implement — changed
    - evidence: lane/extras379 (Extras 379c99a has dropEntries). ChangeFeed.dropReadChanges() drops through the oldest position of the live subscribers (the change that the stream of a subscriber got last, or its start), and each change when none is live. Triggers: after each delivered change (relay `delivered:` callback), after each appended round, and before each new subscriber. No task on leave (lane/close moves relay tasks into the host's tasks). The cursor is opaque, so ChangeLogBound (new file) keeps the cursors of the held changes in order; LoggedChange.ordinal. restart() resets it. Tests: ChangeLogBoundTests (4: old live cursor keeps later changes; last subscriber leaving → RESYNC; no subscriber → dropped; newest cursor resumes). Ten tests that read a cursor, changed the board, then subscribed (the old contract) now hold the log first with ChangeCursorTests.holdLog (a live subscriber that gets no change); ChangeFeedTests.oldCursorResumesEachLaterChange too. README "Watch changes" says what a reconnecting client gets; divergence §54; §52 marked "Replaced in part by §54"; changes(after:) description and golden SDL name the dropped-change case. Filtered remote run: 41 tests in 6 suites passed.
  timestamp: 2026-12-10T15:31:14.834442+00:00
- actor: claude-code
  id: 01m9ga5b0hxxmtz9pf678xb6mz
  text: |-
    ### test — green
    - evidence: lane/extras379 d2e415f1 (50369c5b ^x507zzs, 6d4b0d1b ^w7qcgdy, d2e415f1 ^wnn4v6n), pushed. Full remote run: "━ Test run with 2114 tests in 188 suites passed after 81.246 seconds with 2 known issues." (the 2 known issues are main's TestGateTests time-limit tests).
    - next: coordinator merges; then send the main id with the rule line ("the app takes this Kanban only with a KanbanViewKit that has ^4st1cwk") to testudoapp-a4 and kanbanviewkit-15.
  timestamp: 2026-12-10T15:46:43.345234+00:00
- actor: claude-code
  id: 01m9ga7bcy6pzkpv0byk84k7h1
  text: |-
    ### held — coordinator ruling (2026-12-10)
    The bound does NOT merge now. With opaque cursors, a client cannot follow with no gap after the bound: the usual flow (read the state and its cursor, then subscribe) gets RESYNC_REQUIRED when a change comes between, and a busy board can loop a client's re-read. A Kanban-only fix (a `sequence` only on Kanban's changes; or a client guessing by `before` values) is refused: one protocol for each group's feed.
    Waits for: Extras' card (from the coordinator): a comparable position (an ordinal for one run of the log) on each change AND on the cursor of a state read, in Extras' ChangeLog, so a client subscribes first, reads, and drops the stream's events at or before its read. Then this bound is safe.
    Code: branch lane/bound (6d4b0d1b). The unbounded log stays on main.
  timestamp: 2026-12-10T15:47:49.278201+00:00
- actor: claude-code
  id: 01m9gd20pewctah6980mx1zcav
  text: 'Coordinator ruling (2026-12-10): the bound does NOT merge now. It is kept on branch lane/bound (6d4b0d1b, pushed). lane/extras379 was rebuilt without it. The `sequence` work was stopped before any code was written. Internal ordinal of 6d4b0d1b: LoggedChange.ordinal (Int), made in ChangeFeed.append from ChangeLogBound.nextOrdinal (1 for the first change of a log, +1 per appended change; the writes run one at a time through BoardEngine.writeLog); it counts the changes appended to the current log, including dropped ones; ChangeLogBound.reset() sets it back to 0 at ChangeFeed.restart() (a new log, new epoch); a new engine (new run) starts at 0 too.'
  timestamp: 2026-12-10T16:37:20.206742+00:00
- actor: claude-code
  id: 01m9ggs4trv0hh8vngd84f4hr0
  text: 'KanbanViewKit ^4st1cwk is on kit main f890e10, 989b1df (board 0781cc5): on RESYNC_REQUIRED the board reads itself again with no banner and follows from the new cursor; a second one during the read gives one more read; a third shows the banner with Reload (no loop). End-to-end test on the real KanbanGraph. So the app-pin rule of this card can be met. The card still waits for Extras'' comparable-position design (the coordinator''s ruling).'
  timestamp: 2026-12-10T17:42:23.832004+00:00
- actor: claude-code
  id: 01m9gp5hvh3hpbh2gbzkb746q0
  text: |-
    ### unblocked in part — Extras MAIN 736ffe6 (2026-12-10)
    Extras' follow protocol: `ChangeLogPosition(cursor:)` with `isAtOrBefore(_:) -> Bool?` (nil across runs). The cursor already holds the sequence and its epoch, so it REPLACES Kanban's `LoggedChange.ordinal` (drop the ordinal from lane/bound when pinning). The ONE order for a client: subscribe live, read the state and its `{ cursor }` in the same serial step, drop the stream's events at or before that cursor. Do: pin Extras 736ffe6 (+ the Multitool that builds), rebase lane/bound on it, drop the ordinal (use ChangeLogPosition for the oldest live resumer), move the 10 tests to the one order (no holdLog), docs (README "Watch changes", group doc, schema descriptions) state the order. Merge rule (coordinator): the bound is safe once KanbanViewKit uses the follower too; tell kanbanviewkit-15 and testudoapp-a4 the main id with the rule line.
  timestamp: 2026-12-10T19:16:33.265001+00:00
- actor: claude-code
  id: 01m9gp5wf09mnhg1vph5mpfn15
  text: 'Order (Extras, the coordinator''s condition 4): two steps. (1) As soon as a lane is free: pin Extras 736ffe6, drop the ordinal, move the 10 tests to the one order, docs — this can merge. (2) The BOUND (dropEntries) merges only after KanbanViewKit''s own follower card is on kit main (a kit still on read-then-subscribe would get RESYNC_REQUIRED from it). Keep the bound on lane/bound until kanbanviewkit-15 sends that id.'
  timestamp: 2026-12-10T19:16:44.128140+00:00
- actor: claude-code
  id: 01m9gxckge2kcyr54ryswxjj6a
  text: 'Coordinator (2026-12-10): the FolderWatch hold (note 85) ended. Pin FolderWatch eca3594 with the next pin move — do it with this card''s step 1 pin of Extras 736ffe6 (note 91 has the numbers). With eca3594, GivenFolderEvents.currentEventID() returns the newest KEPT id (a test that means "this already happened" must log(_:) or give(_:) its event), and ReplacedRepoTests.viewReadsNewRepo can go back to the shared fake. Until the user restarts m3u1''s fseventsd, run suites with real FSEvents on m5u1: SAH_REMOTE_HOST=m5u1.local.'
  timestamp: 2026-12-10T21:22:44.366058+00:00
- actor: claude-code
  id: 01m9heaw8c5q3dp2gfvczamfry
  text: 'FolderWatch (folderwatch-5a, 2026-12-10): pin main 0a41fca1cf1fe3766da83d92f6bca88db7461ec1, not eca3594. It fixes a hang (a `watch` from a task with a preferred task executor could wait for ever) and has e0ad89b (no lost paths when folders are added back to back). BREAKING: new case `FolderWatchError.cancelled` (a cancelled watch throws it); a switch over `FolderWatchError` with no default needs an arm.'
  timestamp: 2026-12-11T02:18:53.580708+00:00
- actor: claude-code
  id: 01m9necv7775re62aqpzdcbf2c
  text: |-
    ### RULE: a read in flight is a read cursor (written 2026-12-12, divergence.md §60)
    Since ^zn36fq4 a query runs on a snapshot and its `{ cursor }` is the cursor of its start. The bound treats the cursor of each read of a board that a call makes (BoardEngine.readSession and readSessionHoldingGate: a query, a mutation, the start of a subscription; the board of the call and each related board) as a held cursor until the call ends: the log keeps each change after it, also with no live subscriber (ReadScope, a task-local scope bound in KanbanGraph.runningOnBoard and released after the call; ChangeFeed.holdRead(at:)). The release does not drop. After the call ended, with no live subscriber, the client holds a plain cursor: the gap (RESYNC_REQUIRED, the kit reads again, ^4st1cwk). Tests: ChangeLogBoundTests (4 read-hold tests), QuerySnapshotTests (held query keeps the write that passed it; ended query gives RESYNC), ChangeCursorTests (a gate read holds until its call ends; ended gate read holds nothing). Each was run red first by removing the hold or the drop.

    ### implement — changed
    - Ported onto main (not merged): Extras fb7a866 verified (ChangeLog.dropEntries(through:) throws(ChangeLogDropError), ChangeLogPosition(cursor:) / isAtOrBefore(_:) -> Bool?). LoggedChange.ordinal dropped: HeldCursor (ChangeLogBound.swift) compares positions with ChangeLogPosition. ChangeFeed.dropReadChanges() drops through the oldest of the live subscribers' cursors and the read holds, all when none; a cursor of another run/after the newest/no cursor holds nothing. SubscriberPosition advances under the relay lock with the yield. Triggers: after each delivered event, after each appended round, before each new subscriber (the subscriber holds its start cursor before it is inserted).
    - README Watch changes, divergence §60 (+§52, §59 pointers), schema descriptions + golden SDL name the dropped-change case, the gap, and the follow order (subscribe first, read, drop at or before; Extras ChangeLogFollower).
    - Tests: root suite 2215 passed, 4 known issues (the TestGate/FolderEventWait time-limit tests), 0 failures, no Kanban warnings; IntegrationTests 2 passed.
    - Deviation to say: the 10 resume tests keep a live holder subscriber (ChangeCursorTests.holdLog) rather than moving to the follow order: a replay test of an old cursor needs someone to hold it. It relies on the narrow-filter pin, which ^wx6nhha removes (that card lists the replacement).
    - New card ^wx6nhha: a subscriber whose filter leaves out each change pins the log (its cursor moves only with its own events).
  timestamp: 2026-12-12T15:36:55.783144+00:00
- actor: claude-code
  id: 01m9nem4cn3czqmqjme94c1sz4
  text: |-
    ### review — findings
    - evidence: review sha HEAD~1..HEAD, 2 findings (both reuse/reuse, tests): ChangeLogBoundTests.swift:64, QuerySnapshotTests.swift:270. Hand checks clean: dropEntries errors handled (the oldest(of:notAfter:) filter keeps other-run and after-newest cursors out; the catch covers restart), no dead code, README/divergence §60/schema text describe the RESYNC_REQUIRED gap and the narrow-filter hold (follow-up ^wx6nhha), ChangeLogBoundTests wait on stream events and the drop at subscribe, with no clock.
    - next: implementer fixes the two findings, then re-review.
  timestamp: 2026-12-12T15:40:54.549445+00:00
- actor: claude-code
  id: 01m9nemdywswaxetsrr635czs0
  text: |-
    ### finish iteration 1 — findings
    - implement: changed — ChangeLogBound.swift, ChangeFeed/BoardEngine/KanbanGraph, ChangeLogBoundTests, README, divergence §60, golden SDL; follow-up card ^wx6nhha
    - test: green — root 2215 tests (4 known issues), IntegrationTests 2
    - commit: 2e40e844 (pushed)
    - review: findings — ChangeLogBoundTests.swift:64, QuerySnapshotTests.swift:270 (both test duplication)
  timestamp: 2026-12-12T15:41:04.348506+00:00
- actor: claude-code
  id: 01m9nes8ek42sa2am6x4437gd6
  text: |-
    ### implement — changed
    - ChangeFeedTests now owns transactions(_:of:); ChangeLogBoundTests calls it and the inline loop in oldCursorResumesEachLaterChange is gone (grep: no other NodeID collect loop; SubscriptionTests.events collects String events through a different wait, left).
    - QuerySnapshotTests.runHeldQuery takes a whileHeld step (runs after the write, before the release; result in HeldRun.observedWhileHeld); heldQueryKeepsTheChangesAfterItsCursor calls it.
    - evidence: root suite 2215 tests passed (4 known issues), IntegrationTests 2 passed, no Kanban warnings.
    - next: review
  timestamp: 2026-12-12T15:43:42.547853+00:00
- actor: claude-code
  id: 01m9nev1pgpjxrkpsv8t0p9gw1
  text: |-
    ### review — clean
    - evidence: review sha HEAD~1..HEAD (7f87feca): 0 findings (7 attempted, 0 failed). Prior 2 findings checked and verified fixed by hand: transactions(_:of:) now lives once in ChangeFeedTests.swift and is called from ChangeFeedTests and ChangeLogBoundTests (no copy left); heldQueryKeepsTheChangesAfterItsCursor now calls runHeldQuery with a whileHeld step, no duplicated setup.
    - next: none, moved to done
  timestamp: 2026-12-12T15:44:41.168504+00:00
- actor: claude-code
  id: 01m9nev8v7kke1meph8sjnn94z
  text: |-
    ### finish iteration 2 — clean
    - implement: changed — shared transactions(_:of:) helper, runHeldQuery whileHeld step
    - test: green — root 2215 tests (4 known issues), IntegrationTests 2
    - commit: 7f87feca (pushed)
    - review: clean — 0 findings; task done. Rule line: the app takes this bound only together with a KanbanViewKit that has ^4st1cwk (kit f890e10). Follow-up: ^wx6nhha.
  timestamp: 2026-12-12T15:44:48.487326+00:00
position_column: done
position_ordinal: ffffa280
title: Bound the change log by the oldest live subscriber's cursor (after an Extras trim API)
---
The coordinator (2026-12-10): the change log keeps each change since the board loaded, so it grows with no end in an app that runs for weeks. Bound it with no number: drop each change older than the oldest cursor of a LIVE subscriber.

Checked: undoChange(txn:) and Board.history do not read the change log (undo reads its own log from the board's events; history reads the board's event list), so the bound is safe for them.

Blocked: Extras' ChangeLog (2ba803a) can only trim by capacity on append. Replacing the log when the last subscriber leaves would break the normal flow (read the state and { cursor }, then subscribe) with RESYNC_REQUIRED. Asked Extras for a trim API (drop the entries through a cursor).

When it lands: call it with the oldest live subscriber's cursor; when no subscriber is live, decide with the coordinator what a stored read cursor gets. Tests: the log is empty (or minimal) after the last subscriber leaves; two subscribers keep from the older cursor; a resume after the trim gives RESYNC_REQUIRED. README "Watch changes" says what a reconnecting client gets.

## Review Findings (2026-12-12 09:37)

> Scope: `review sha HEAD~1..HEAD` — reviewed the diffs only — lines this change added or modified.

- [x] `Tests/FoundationModelsKanbanTests/Observe/ChangeLogBoundTests.swift:64` `reuse/reuse` — The new `transactions(_:of:)` helper reimplements the time-limited collect-N-events loop that ChangeFeedTests already writes inline. Two copies of the same wait-and-collect logic will drift apart, and a fix to the timeout or the reduce would have to land twice. Move the helper into one shared place (for example `ChangeFeedTests`, which the other file already reaches) and call it from both suites. Replace the inline block at ChangeFeedTests.swift:164-170 with a call to it, passing `Self.manyChanges`.
- [x] `Tests/FoundationModelsKanbanTests/Tool/QuerySnapshotTests.swift:270` `reuse/reuse` — `heldQueryKeepsTheChangesAfterItsCursor` re-performs the whole setup of `runHeldQuery` inline: make the board, make the held reader view, read the cursor, start the held query, wait for arrival, write the task, and read during hold. Only the subscription point differs, since this test subscribes before it releases the hold. `runHeldQuery` was already extended with a `holdingTheLog` flag for a sibling test, so the same setup is now written twice. Give `runHeldQuery` a parameter (for example `releasingAfter:` or a closure run before release) that runs the subscription while the query is still held. Then this test calls `runHeldQuery` with that closure, in the same way `subscriptionAfterHeldCursorGetsTheWrite` does, instead of duplicating the setup.
