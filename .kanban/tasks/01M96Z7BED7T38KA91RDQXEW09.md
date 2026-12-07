---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m973gvs977yzszf23xf6e7rg
  text: |-
    ## Measurement (2026-12-06, one run, no package code)

    A C program makes a new folder, starts a stream on it, and writes one file directly after the start. The latency (0.05 s) and the flags are those of `SystemFolderEvents`. The two starts alternate, so the load is almost the same for both. Each number is a count of 64 changes, the same count as in the Multitool measurement. 16 streams start together. A stream stays open until its first change comes, or 144 s, which is the longest event delay that was measured on this computer (`TestFolderRoot.swift`). Later marker files prove that the stream is alive. The load average was 62 to 90.

    | Volume | "since now": lost | newest event id: lost |
    |---|---|---|
    | Normal volume (`/private/tmp`) | 0 of 64 | 15 of 64 |
    | APFS disk image | 14 of 64 | 30 of 64 |
    | APFS disk image with `.fseventsd/no_log` | 0 of 64 | 15 of 64 |

    - "Lost" means: the change did not come in 144 s, but a later marker came on the same stream. No lost change had a flag that tells the receiver to scan again.
    - Each stream started, and each stream gave an event.
    - The newest event id lost more changes than "since now" on each of the three volumes. This does not agree with the Multitool result (2 of 64 with "since now", 0 of 64 with the newest id).
    - Some changes came after a later marker, with a larger event id: 12 and 6 with "since now", and 4 with the newest id. Thus events do not always come in the order of the writes.

    ## Limits

    - No volume with a confirmed history was found. A stream at a past id gave the old event in 0 of 3 tries on the normal volume and in 0 of 3 tries on the first disk image. On the other images it came in some tries, and it can be a late live event. The disk images got no `.fseventsd` log files.
    - In the tries with a past id, a later change came in 24 of 24. Thus "a stream with a past id gives no event at all" of divergence.md section 29 was not seen in this measurement.
    - The result is one run on a busy computer. The counts of lost changes are near 16 and 32, so it is possible that full groups of 16 are lost together. This is not proved.
    - An earlier run stopped each stream at the first marker. Its counts are not valid, because a late change counted as lost.
  timestamp: 2026-12-07T01:57:31.049541+00:00
- actor: claude-code
  id: 01m9753gm36zb8yf6xcfjcv9xp
  text: |-
    Proposed design (2026-12-06), not decided. No code is changed.

    Measurement with "since now", 64 new folders for each marker and volume, limit 144 s, one run, load average 33 to 88. After the marker event came, one change was made in the folder.
    - New file in the folder: no marker event in 16 of 64 cases on the normal volume, 0 of 64 on an APFS disk image. No change lost after the marker event.
    - `utimes`, extended attribute, or `chmod` on the root, or a file in `.git`: each marker event came, and no change was lost, on both volumes.
    - New file in a folder of our own on the same stream: each marker event came, but 16 of 64 changes of the watched folder were lost on the normal volume. An event of one folder does not prove a different folder.
    - One stream over 16 folders, `chmod` of each root, change two folders down: 0 of 128 lost, and each marker event came.

    Design: each watched root is "not watched" until an event of the root itself comes. The watcher does a `chmod` of the root with its own mode, again after pauses that double, with no end. At the event, the root is "live", and its receiver compares the folder one time. A new stream needs a new proof of each root. The marker event goes to no feed. The state is visible to the host.

    Open: the place of the code (Extras or Kanban), and the form of the visible state (Swift API or GraphQL).
  timestamp: 2026-12-07T02:25:10.787981+00:00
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