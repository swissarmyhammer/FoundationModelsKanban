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
position_column: todo
position_ordinal: '9e80'
title: Bound the change log by the oldest live subscriber's cursor (after an Extras trim API)
---
The coordinator (2026-12-10): the change log keeps each change since the board loaded, so it grows with no end in an app that runs for weeks. Bound it with no number: drop each change older than the oldest cursor of a LIVE subscriber.

Checked: undoChange(txn:) and Board.history do not read the change log (undo reads its own log from the board's events; history reads the board's event list), so the bound is safe for them.

Blocked: Extras' ChangeLog (2ba803a) can only trim by capacity on append. Replacing the log when the last subscriber leaves would break the normal flow (read the state and { cursor }, then subscribe) with RESYNC_REQUIRED. Asked Extras for a trim API (drop the entries through a cursor).

When it lands: call it with the oldest live subscriber's cursor; when no subscriber is live, decide with the coordinator what a stored read cursor gets. Tests: the log is empty (or minimal) after the last subscriber leaves; two subscribers keep from the older cursor; a resume after the trim gives RESYNC_REQUIRED. README "Watch changes" says what a reconnecting client gets.