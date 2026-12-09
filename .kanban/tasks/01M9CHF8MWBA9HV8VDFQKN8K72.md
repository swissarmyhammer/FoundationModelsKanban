---
assignees:
- claude-code
position_column: todo
position_ordinal: '9380'
title: IntegrationTests/Package.resolved is behind the root pins
---
Found in lane rkwp37w (2026-12-08): IntegrationTests/Package.resolved is behind the root Package.resolved on 6 packages. The README says to copy the root pins there. Align it (copy the root pins; check the nested package resolves and its tests run), and add a check that fails when the two differ, if the README's process allows it.