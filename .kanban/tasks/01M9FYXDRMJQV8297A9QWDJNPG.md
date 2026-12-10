---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9fyympwavqnsfnz4hz9cykg
  text: |-
    ### cause — confirmed by FolderWatch (folderwatch-5a, the new owner) and agentviewkit-0b, by reading
    - A rebuild on a stop starts the new stream at `sinceNow`, not at the old stream's last event id. The router then drops each later group of the old stream. So an event as a PATH can be lost.
    - The cover by design: when the new stream proves each still-watched folder with its marker, each receiver gets ONE batch with `compareReason: .live`, which holds the watched folder.
    - Kanban's PRODUCT handles this: BoardWatch (BoardEngine.swift:876) gives each batch to the receiver, and a batch with a compareReason makes the receiver compare each file of the directory. So the app misses no change. A test that waits for one exact file path can wait past its limit, also because the `.live` batch comes only after the marker proof (slower under load).
    - FolderWatch fix in work: card "A stream rebuild starts at the old stream's last event id" (replays the gap). Pin it when it lands.
    - Kanban: unit tests that prove logic after a file event move to a fake events seam; a test that must use real FSEvents waits for the EFFECT (the board read), not one path.
    - Not verified by FolderWatch yet: that every still-watched folder gets a new marker on a remove-rebuild. If not, it is a FolderWatch bug.
  timestamp: 2026-12-10T12:30:49.564281+00:00
- actor: claude-code
  id: 01m9g1tpm6820eqhdne537wvbz
  text: |-
    ### second cause — the shared FAKE loses events too (2026-12-10)
    Most unit tests do not use real FSEvents: they share the fake `FolderWatcher.testHosts` over `GivenFolderEvents.shared` (FolderWatch test support). `give(changeAt:)` sends an event only to the streams that run at that moment, and a new stream does not replay older event ids (real FSEvents does). So an event given while the shared watcher has no running stream for the test's folder (another test swapped the stream, or the folder's watch has not started yet) is lost, and the wait runs to its 60 s limit. Seen in: ChangeCursorTests.watcherChangeIsAfterEarlierCursor, BoardWatcherTests.appearingBoardIsLoadedAndWatched, UnreadableRelatedBoardTests.changeOfFilesLoadsAgain, BoardWatcherTests.mergedLinesUpdateTaskAndHistory. Fix in each: its own GivenFolderEvents, and give the event only after its stream started (a gate). Class fix: every unit test that gives an event owns its fake, or the fake replays (asked FolderWatch).
  timestamp: 2026-12-10T13:21:06.182262+00:00
- actor: claude-code
  id: 01m9g1tzp2r019w1t0rfzxvjv5
  text: 'FolderWatch (folderwatch-5a): the fix is card 3yr7m0t. GivenFolderEvents will keep its given events and replay to a new stream each event after that stream''s sinceWhen under its paths, as FSEvents does; the rebuild fix (start at the old stream''s last event id) is tested through it. When its main id comes: pin it, and then the per-test fakes may go back to the shared fake if that is simpler. Until then, a fake per test.'
  timestamp: 2026-12-10T13:21:15.458977+00:00
- actor: claude-code
  id: 01m9g2jf6fdd4j6wv4aqvfvxpq
  text: 'Coordinator (2026-12-10): FolderWatch 3yr7m0t changes the protocol: `FolderEventService.startStream(watching:from:groupingLatency:on:delivering:)` with `from: FolderStreamStart` (`.now` or `.after(FSEventStreamEventId)`), no default. Each Kanban type that implements FolderEventService breaks at that pin (UnheldBoardTests'' fake in lane/unload, StreamEndSignal in lane/strictpins, and each fake of this card). Write the seam for the new form when the pin moves.'
  timestamp: 2026-12-10T13:34:05.007811+00:00
- actor: claude-code
  id: 01m9g36xqzda6zbmvq8ydqj757
  text: 'FolderWatch (folderwatch-5a): the open question is closed. On a remove-rebuild, each kept folder gets exactly one `.live` compare batch from the new stream (a new test on its branch stream-replay; it passed also on the code before the fix, so this is today''s behavior). So Kanban''s product is covered today. The fix (the rebuilt stream replays from the old stream''s last event; the fake replays as FSEvents) is in its full run; the main id follows.'
  timestamp: 2026-12-10T13:45:15.263627+00:00
- actor: claude-code
  id: 01m9g4rnfdq977295d85hcf8sv
  text: 'Coordinator: the same FolderWatch pin move (3yr7m0t, `startStream(from:)`) also adds a protocol requirement `func flush()` on `FolderEventStream` (the old stream is flushed before the new one starts after its last id). Each Kanban test type that implements a STREAM needs it: UnheldBoardTests.swift (on main and in the lanes) and StreamEndSignal.swift (lane/strictpins). Test code only; at the pin move.'
  timestamp: 2026-12-10T14:12:25.197842+00:00
- actor: claude-code
  id: 01m9gbzcn4g4c5phfwg30gdwq6
  text: |-
    ### unblocked — FolderWatch main 9f4e7d9 (2026-12-10)
    - A rebuilt stream starts after the last event that reached the router; FSEvents replays the gap as PATHS (duplicates can come).
    - GivenFolderEvents keeps its events and replays them to a new stream after its start id, sorted, on its queue (`log(_:)`, `giveLate(_:)`, `onHistory(_:)`).
    - `TestGate.waitForArrival()` ends on cancel and records "never arrived".
    - BREAKING: `startStream(watching:from:…)` with `FolderStreamStart`; new requirement `FolderEventStream.flush()`. Kanban's fakes that implement them: UnheldBoardTests.swift, StreamEndSignal.swift (now on main), OwnFolderEvents.swift, and each other fake service/stream in Tests.
    - Do: pin 9f4e7d9 (in the coordinator's window), add the two to each fake, and then the per-test fakes may go back to the shared one where simpler. Read FolderWatch's README paragraph on compare batches and check Kanban's handling.
    Order: after lane/extras379 and lane/close merge.
  timestamp: 2026-12-10T16:18:25.572077+00:00
position_column: todo
position_ordinal: 9d80
title: Unit tests lose real FSEvents events on the shared test watcher (3 timeouts in 3 lanes)
---
Three unit tests timed out at the 60 s file-event limit in three different lanes on 2026-12-10, each in code the lane did not change:
- UnreadableRelatedBoardTests.changeOfFilesLoadsAgain (lane/strictpins, local, load high)
- ScanCacheTests.newRepoFolderIsFound (lane/gate, local, load average 42)
- BoardWatcherTests.mergedLinesUpdateTaskAndHistory (lane/unload, remote m3u1)
Each passes alone. All wait for a REAL FSEvents event through the shared test watcher `FolderWatcher.testHosts`.

Possible cause (not proven): FolderWatch 72392472 rebuilds the stream of the still-watched folders on a stop when stale paths ≥ live paths; an event between the old stream's end and the new stream's start may be lost. If so, that is a PRODUCT fault too (in the app, a board can miss a change while another folder's watch stops). Asked FolderWatch (agentviewkit-0b) whether a rebuild can lose events (FSEvents sinceWhen / event id should cover the gap).

Do: (1) get FolderWatch's answer; if it can lose events, it is a FolderWatch card, and Kanban pins the fix. (2) Kanban unit tests: each test that proves Kanban logic after a file event uses a fake events service (a seam) that delivers the event; real FSEvents only in IntegrationTests. List each unit test that waits for a real event, and move them.