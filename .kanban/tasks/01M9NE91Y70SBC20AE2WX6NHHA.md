---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9nfanyjvqkkv0rsmt9nykra
  text: |-
    ### implement - changed
    - SubscriberPosition (ChangeLogBound.swift) now moves over changes the filter leaves out: the feed calls appended(through:) after each log append; the relay's where-closure counts kept changes (PositionRun.keep), the relay marks delivery (PositionRun.delivered, also for a nil event), and the run arms after changes(after:) registered (so replay-kept changes hold). Only existing Extras API used (ChangeLog.append entry cursor, ChangeLogPosition, dropEntries).
    - RED: ChangeLogBoundTests narrow-filter test failed (RESYNC not given; log held). GREEN after fix. New SubscriberPositionTests (11 unit tests, no waits).
    - holdLog replaced by ChangeCursorTests.holdLog(on:boardAt:) = ChangeFeed.holdRead(at:) via graph.host.engine; ChangeLogBoundTests/ChangeFeedTests holder tests converted or removed (two live-holder tests duplicated read-hold tests). README bullet and divergence 60 narrow-filter bullet dropped, 60 bound/tests text updated.
    - Root suite 2225 tests passed (4 known issues pre-existing), IntegrationTests 2 passed, zero warnings.
    - Note: test class ReadHold in BoardFolderProofTests shadows the production ReadHold; tests qualify FoundationModelsKanban.ReadHold.
  timestamp: 2026-12-12T15:53:13.426228+00:00
position_column: doing
position_ordinal: '80'
title: 'A subscriber with a narrow filter holds the change log: advance its cursor over the changes that its filter leaves out'
---
Found while porting ^w7qcgdy (divergence.md §60). The cursor of a subscriber (SubscriberPosition) moves only with an event that its stream gets, and ChangeLog delivers to a subscriber only the changes that its filter keeps (the `where:` closure gets the event, not its cursor). So a subscriber whose filter leaves out each change holds the cursor of its start, and the bounded change log keeps every change after it until the subscriber leaves: unbounded growth for as long as such a subscriber lives (the gap that the bound was to close, for one filtered client).\n\nNeeded: advance the cursor of each live subscriber over the changes that its filter excludes, at each append (the feed knows the filter result of each change: ChangeFeed.startRelay's closure and ChangeFilter.applied), in order with the deliveries of its stream (a change that the filter keeps but the relay has not yet yielded must still hold). Test: a subscriber with a filter that keeps nothing lets the log drop (a resume from before the changes gives RESYNC_REQUIRED) with no other subscriber and no read in flight. Then drop the 'narrow filter holds' bullet of divergence.md §60 and README 'Watch changes', and the holder in the tests (ChangeLogBoundTests.holdCursor, ChangeCursorTests.holdLog) needs another way to hold a cursor (for example a subscriber that has a filter that keeps each change and that the test does not read: its position moves at the yield, so use a read hold, ChangeFeed.holdRead(at:)).\n\nDepends on ^w7qcgdy.