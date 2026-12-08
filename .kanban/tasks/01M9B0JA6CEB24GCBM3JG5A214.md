---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9b0k4cv19y1ybt6zhxa5e9w
  text: This is part of the registry step of ^36r4bnk, which already plans to remove `BoardQuery.defaultQuery` (the registry gives the Trash default `not:trashed`). Do it there.
  timestamp: 2026-12-08T14:23:17.403351+00:00
position_column: todo
position_ordinal: '9580'
title: 'Remove Kanban''s own Trash default: the registry adds not:trashed'
---
MetadataRegistry 78b1a3b: each catalog hides an item in the Trash by default; the registry adds `not:trashed` in `applicableParts(of:)`, "so no package writes the term". Kanban still writes the same term in `BoardQuery.defaultQuery` (Sources/FoundationModelsKanban/Search/BoardQuery.swift), used by `BoardQuery?.matches(_:showingTrash:)` and by `TaskSearch` (MetadataSearcher defaultQuery). It is now a duplicate. Decide if Kanban removes it and uses the registry default only (the key name is `trashed` in both: `NodeSearchItem.Key.trashed` and `SearchMetadata.Key.trashed`). Found in ^za64aqb.