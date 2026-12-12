---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gjepr26nkmg9rr8wbp6t9e
  text: 'FolderWatch (folderwatch-5a, 2026-12-10), by reading: one more loss on the SHARED fake, in the fake only (the real watcher is not affected; FSEvents shows an id only after the event is logged, and FlushSync covers the old stream). GivenFolderEvents.give(changeAt:) raises lastEventID in one lock and keeps the event in a second lock; a parallel rebuild can read currentEventID = N before event N is kept, start the new stream `.after(N)`, and the router drops the old stream''s groups: the event is lost. Fix card in FolderWatch: currentEventID returns the newest KEPT id (gated test). Until it lands, a test that gives an event on the shared fake can lose it; own fake per test is the workaround (ReplacedRepoTests.viewReadsNewRepo got one with the 3421ef5 pin). When the fix lands: pin it, and per-test fakes may go back to the shared one.'
  timestamp: 2026-12-10T18:11:38.882571+00:00
- actor: claude-code
  id: 01m9gpww8xe7nbmxq3way75e68
  text: |-
    FolderWatch main 443b891 (2026-12-10) fixes the fake's two races (kdk4wk1; w14hf59). BEHAVIOUR CHANGE of FolderWatchTestSupport: `GivenFolderEvents.currentEventID()` returns the newest KEPT id; a test that makes an event to mean "this already happened" must keep it with `log(_:)` or `give(_:)`, else its "before the watch" event can reach the sinks. New: `onKept(_:)`. After the pin, ReplacedRepoTests.viewReadsNewRepo and the other per-test fakes may go back to the shared fake.
    HOLD: 443b891 also carries 24efdde (the watcher's new executor), and Router saw two lost inbox events with a REAL shared watcher on it (FolderWatch card wx8vyy8, under investigation). Do not move the pin to 24efdde or later until wx8vyy8 is resolved, since a lost real event is a product fault for the app.
  timestamp: 2026-12-10T19:29:17.597091+00:00
- actor: claude-code
  id: 01m9gsweb6hbg1mcpqeyntnr1a
  text: 'FolderWatch (folderwatch-5a, 2026-12-10): the executor revert is on its main (eca3594), but wx8vyy8 is NOT resolved: Router saw batches that came apparently minutes late on 9bef2c3a, which never had the executor. Kanban stays on 3421ef5. 3421ef5 includes the 9f4e7d9 stream-replay change, which is one suspect; FolderWatch measures the write-to-batch time before and after it and will send the numbers.'
  timestamp: 2026-12-10T20:21:29.062617+00:00
- actor: claude-code
  id: 01m9gxbw03ck81xpmgrjf619j0
  text: 'FolderWatch (folderwatch-5a, 2026-12-10), measured: the minutes-long delay is the fseventsd of the build Mac m3u1 (about 151 GiB resident; a bare FSEvents stream there lost 7 of 8 writes for 120 s), not the replay change. FolderWatch main eca3594 is fine to pin; do not pin before 9f4e7d9. On a healthy Mac, back-to-back writes can still give only a compare batch (3-5 of 50 paths missed; ~155 ms median); Kanban handles a compare batch. The coordinator''s hold (note 85) stays until the coordinator ends it: asked. A unit test that waits for real FSEvents on m3u1 can fail because of that Mac.'
  timestamp: 2026-12-10T21:22:20.291905+00:00
- actor: claude-code
  id: 01m9ndh9r6gsgywcp290vvj2y9
  text: |-
    ### implement — no-change
    List of unit tests in Tests/FoundationModelsKanbanTests that wait for a REAL FSEvents event: EMPTY (the ^c8sf799 / ^zm7z94e lane commits already moved them to fakes).
    Grep evidence (checked 2026-12-12):
    - Every `FolderWatcher(` in Sources/ is only inside docs (`///`) except none constructed in code: Sources builds no FolderWatcher; `KanbanHost(watchingWith:)` and `KanbanGraph(... watchingWith:)` (required parameter, no default) take the watcher from the caller.
    - Every `FolderWatcher(` in Tests/FoundationModelsKanbanTests is `FolderWatcher(events: <fake>)` (GivenFolderEvents, QuietFolderEvents, HeldStartFolderEvents, StreamEndSignal, RefusingFolderEvents) or `.testHosts` (= FolderWatcher(events: GivenFolderEvents.shared)). The only literal `FolderWatcher()` is the README line string in AppHostCountTests (a text compare, the test runs the same code with QuietFolderEvents).
    - Every `KanbanHost(` in Tests passes `watchingWith:` a fake watcher (HostFixture.makeHost default .testHosts); every `KanbanGraph(` is either the `host:` form over a fixture host or the `watchingWith: folderWatcher` form from KanbanGraphTests.makeGraph (default .testHosts).
    - No test references FSEventStream, a real event service, or FolderWatcher.init(latency:).
    - The only real-FSEvents user is IntegrationTests/.../Support/IntegrationHost.swift (`KanbanHost(watchingWith: FolderWatcher())`), already in the nested package.
    Nothing to move; no file changed, no build needed.
  timestamp: 2026-12-12T15:21:53.158661+00:00
position_column: doing
position_ordinal: '80'
title: Move unit tests that wait for real FSEvents to IntegrationTests
---
From card ^qwdjnpg, part (2), not done in lane/fwpin: list each unit test in Tests/FoundationModelsKanbanTests that waits for a REAL FSEvents event (a FolderWatcher with the real event service, not FolderWatcher.testHosts or a given fake), and move each that proves Kanban logic to a fake events seam; a test that must prove real FSEvents behaviour moves to IntegrationTests and waits for the effect (the board read), not one path. Real FSEvents timing under load made unit tests time out on 2026-12-10.