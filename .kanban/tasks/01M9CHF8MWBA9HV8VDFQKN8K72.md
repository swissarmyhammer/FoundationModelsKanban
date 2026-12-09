---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9ddbvygzb6dtaem8gdmdwp2
  text: 'Done in lane/toolsurface c17b3d77: IntegrationTests/Package.resolved now comes from `swift package resolve --package-path IntegrationTests` (run remotely from a folder named FoundationModelsKanban). It has 32 pins, and each one equals its root pin. The nested package no longer links Extras directly, so it needs fewer pins. New check ManifestTests.integrationPinsAreRootPins fails when a pin differs (seen RED on the old file). IntegrationTests remote: "✔ Test run with 2 tests in 2 suites passed after 10.378 seconds."'
  timestamp: 2026-12-09T12:44:59.728958+00:00
position_column: done
position_ordinal: fffa80
title: IntegrationTests/Package.resolved is behind the root pins
---
Found in lane rkwp37w (2026-12-08): IntegrationTests/Package.resolved is behind the root Package.resolved on 6 packages. The README says to copy the root pins there. Align it (copy the root pins; check the nested package resolves and its tests run), and add a check that fails when the two differ, if the README's process allows it.