---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cr18wwxc7vyyc71vyw6sa8
  text: 'Also pin FolderWatch main f3a6b46 (or later) in this lane (agentviewkit-0b, 2026-12-09, ^afd0rnm there): the stream start runs OFF the FolderWatcher actor and the event-id reads are shared, so a slow FSEventStreamStart no longer blocks adds whose folder the running stream covers. It does not yet coalesce single adds of new folders (a FolderWatch card will). Kanban''s scan places already use watch(folders:) once ^2azxksm is on main.'
  timestamp: 2026-12-09T06:32:12.444761+00:00
- actor: claude-code
  id: 01m9da33z0q621yacz3k7bpb9j
  text: 'CHANGE (FolderWatch''s owner, 2026-12-09): FolderWatch main from ed8d268 to 5afe8a1 (dd07265 and f3a6b46 included) LEAKS directory descriptors over long runs. Do NOT pin f3a6b46 or dd07265; stay on 3256d473 or older until FolderWatch sends a new id.'
  timestamp: 2026-12-09T11:47:47.296845+00:00
position_column: todo
position_ordinal: '9580'
title: Pin Multitool 838ee7b9 and guard the release of a session view
---
Multitool main 838ee7b9 (2026-12-08): the leaked GraphQL library types now hold only a WEAK reference to one owner of the composed resolvers, so a released or closed endpoint frees each group and its graph (the fix for ACPAgent's blocker aClosedSessionReleasesItsKanbanGraph; cause found by Kanban). Pin Multitool 838ee7b9 or later (check its Extras/registry needs) and commit Kanban's release tests (kept at /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsKanban/09267410-32b0-43e5-aa62-e69d15a14871/scratchpad/SessionReleaseTests.swift): a view of an open host, its catalog group, and a ComposedGraphQLSchema of the group are each released. Leave OUT the plain buildSchema test (the library's own cycle; the report /tmp/sah-shared/graphql-schema-leak-report.md covers it). Can go with ^rvhax8p (the next pin lane).