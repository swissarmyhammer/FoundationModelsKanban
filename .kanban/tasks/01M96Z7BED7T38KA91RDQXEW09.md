---
assignees:
- claude-code
position_column: todo
position_ordinal: '8180'
title: 'The FSEvents stream starts at "now": measure lost changes at its start'
---
`SystemFolderEvents.makeStream` (`Sources/FoundationModelsKanban/Observe/FolderEventService.swift`) starts each FSEvents stream with `kFSEventStreamEventIdSinceNow`. A change just after the start can be lost.

## Facts

- FoundationModelsMultitool measured its own watcher (reported on 2026-12-06 by the coordinator session). With "since now", it lost 2 of 64 changes at the start. With the id of the newest event as the start, it lost 0 of 64.
- The same work used a C program with none of our code: 24 streams, each on a new folder. Under load, some runs got no event for 12 s on all streams. One process got no event in 75 s, while three other processes got theirs in less than 4 s. `fseventsd` used 103% of a CPU.
- This package has a decision against a start at an event id: divergence.md §29, "No history replay". On the test machine, `fseventsd` can keep no history ("scan_old: bailing out ... dls 0x0", card ^4p9q125). Then a stream with a past id gives no event at all.
- This package compares each file one time after the load of a board (`BoardWatcher.compareEachFile()`), and after each change of the stream (`FolderStreams.scheduleCompare(ofFoldersOf:)`). These compares can find a change that the start lost. A change that comes after the compare and before the stream is active is not covered.
- No measurement of the loss exists for this package.

## Work

- Measure the lost changes at the start of a stream in this package, with "since now" and with the id of the newest event.
- The two results above do not agree. Find if the newest event id also gives no event on a volume with no history.
- Give the numbers to the user before a change of the decision in divergence.md §29.

## Acceptance

- The card has the measured numbers for the two starts.
- The start is changed, or divergence.md tells with numbers why it stays.
- `SystemFolderEventsTests.streamHasFoldersAndStart` checks the start that was selected. #bug