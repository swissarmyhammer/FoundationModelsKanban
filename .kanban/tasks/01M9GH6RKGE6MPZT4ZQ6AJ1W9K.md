---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9gjepr26nkmg9rr8wbp6t9e
  text: 'FolderWatch (folderwatch-5a, 2026-12-10), by reading: one more loss on the SHARED fake, in the fake only (the real watcher is not affected; FSEvents shows an id only after the event is logged, and FlushSync covers the old stream). GivenFolderEvents.give(changeAt:) raises lastEventID in one lock and keeps the event in a second lock; a parallel rebuild can read currentEventID = N before event N is kept, start the new stream `.after(N)`, and the router drops the old stream''s groups: the event is lost. Fix card in FolderWatch: currentEventID returns the newest KEPT id (gated test). Until it lands, a test that gives an event on the shared fake can lose it; own fake per test is the workaround (ReplacedRepoTests.viewReadsNewRepo got one with the 3421ef5 pin). When the fix lands: pin it, and per-test fakes may go back to the shared one.'
  timestamp: 2026-12-10T18:11:38.882571+00:00
position_column: todo
position_ordinal: a280
title: Move unit tests that wait for real FSEvents to IntegrationTests
---
From card ^qwdjnpg, part (2), not done in lane/fwpin: list each unit test in Tests/FoundationModelsKanbanTests that waits for a REAL FSEvents event (a FolderWatcher with the real event service, not FolderWatcher.testHosts or a given fake), and move each that proves Kanban logic to a fake events seam; a test that must prove real FSEvents behaviour moves to IntegrationTests and waits for the effect (the board read), not one path. Real FSEvents timing under load made unit tests time out on 2026-12-10.