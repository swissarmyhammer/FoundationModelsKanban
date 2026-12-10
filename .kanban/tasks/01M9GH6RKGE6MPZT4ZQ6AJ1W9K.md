---
assignees:
- claude-code
position_column: todo
position_ordinal: a280
title: Move unit tests that wait for real FSEvents to IntegrationTests
---
From card ^qwdjnpg, part (2), not done in lane/fwpin: list each unit test in Tests/FoundationModelsKanbanTests that waits for a REAL FSEvents event (a FolderWatcher with the real event service, not FolderWatcher.testHosts or a given fake), and move each that proves Kanban logic to a fake events seam; a test that must prove real FSEvents behaviour moves to IntegrationTests and waits for the effect (the board read), not one path. Real FSEvents timing under load made unit tests time out on 2026-12-10.