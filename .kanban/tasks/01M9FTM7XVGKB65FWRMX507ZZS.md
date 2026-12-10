---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ftmaq3ehsv6483fra48jxf
  text: The three lines are the three test copies of the ToolContext setup (CodeModeTests.swift:80, AgentPlanPostTests.swift:120, KanbanOperationToolTests.swift:50). Lane strictpins (bc74f694) moves them into one helper, FormerDefaults.toolContext(of:postingTo:…), so after it merges this break is one line in that helper.
  timestamp: 2026-12-10T11:15:17.347444+00:00
- actor: claude-code
  id: 01m9g438ymzh1ykhq3pdvyv9rs
  text: 'Extras: working-directory is on Extras MAIN 7589cd8; the window is open (2026-12-10). Do it after lane/strictpins and lane/close merge, together with the Extras 9af311b pin of card w7qcgdy if it fits (7589cd8 is later and includes it if it is on main after 9af311b: check). Send Extras the main id.'
  timestamp: 2026-12-10T14:00:44.244702+00:00
position_column: todo
position_ordinal: 9c80
title: 'Extras working-directory break (c4d09aa): state workingDirectory at each MountSite and ToolContext'
---
Extras branch `working-directory` c4d09aa, held for the coordinator's window: `workingDirectory: URL?` with no default on MountSite's public inits, `ToolContext(sessionID:...)` and `childSite`. Kanban's lines: /tmp/sah-shared/extras-working-directory-breaks.md (## FoundationModelsKanban). Do it when it is on Extras main and the coordinator gives the window, after the open lanes (strictpins, gate, unload).