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
position_column: todo
position_ordinal: '9e80'
title: Bound the change log by the oldest live subscriber's cursor (after an Extras trim API)
---
The coordinator (2026-12-10): the change log keeps each change since the board loaded, so it grows with no end in an app that runs for weeks. Bound it with no number: drop each change older than the oldest cursor of a LIVE subscriber.

Checked: undoChange(txn:) and Board.history do not read the change log (undo reads its own log from the board's events; history reads the board's event list), so the bound is safe for them.

Blocked: Extras' ChangeLog (2ba803a) can only trim by capacity on append. Replacing the log when the last subscriber leaves would break the normal flow (read the state and { cursor }, then subscribe) with RESYNC_REQUIRED. Asked Extras for a trim API (drop the entries through a cursor).

When it lands: call it with the oldest live subscriber's cursor; when no subscriber is live, decide with the coordinator what a stored read cursor gets. Tests: the log is empty (or minimal) after the last subscriber leaves; two subscribers keep from the older cursor; a resume after the trim gives RESYNC_REQUIRED. README "Watch changes" says what a reconnecting client gets.