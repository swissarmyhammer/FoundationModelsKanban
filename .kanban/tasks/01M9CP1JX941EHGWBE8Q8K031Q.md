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
- actor: claude-code
  id: 01m9dgt9a0ym6r7gmbyyjfm7b7
  text: 'Also in this pin lane: registry main e71698c (the user''s decision "Match as you type", 2026-12-09): in SearchQuery.matches, the LAST plain, non-negated word of a query also passes as the START of a word ("rev" finds "review"); every other term stays whole. It changes Kanban''s uses: ChangeFilter.swift:74,96 (the change feed), TaskSelection.swift:34 (nextTask and a column''s live count), TaskPage.swift:48. Pin the registry e71698c or later; run the tests; for each test that expected the old whole-word miss for the last word, decide: adapt it (the rule is right for lists, nextTask and the feed) or report to the registry if the rule is wrong for that use. Update docs that state the old rule.'
  timestamp: 2026-12-09T13:45:17.888039+00:00
- actor: claude-code
  id: 01m9ds72a9hybbb6dfe9p7e3n7
  text: 'FolderWatch (agentviewkit-0b, 2026-12-09): the id to pin is main 0c0f2a0 (it contains a85c85a: a stop rebuilds the stream of the still-watched folders when stale paths ≥ live paths). Break in FolderWatchTestSupport.TestGate: `recordArrival()` and `blockUntilReleased()` are now only on `gate.entry`. A dropped gate that was never released makes the held call fail with an issue that names the gate. Kanban has its own TestGate (Tests/FoundationModelsKanbanTests/TestGate.swift), but ScanCacheTests, BoardFolderProofTests and KanbanHostTests also import FolderWatchTestSupport: check which TestGate each held call uses. `QuietFolderEvents(holdingFirstStartWith:)` is unchanged.'
  timestamp: 2026-12-09T16:12:05.321596+00:00
- actor: claude-code
  id: 01m9e1t7m2w2vsmpz55z4cjk9q
  text: |-
    lane/pins step 1 (coordinator): pinned Extras 96d8a91c, Multitool 0d7d35bd (later than 838ee7b9), CodeContext 1d00151 (exposure stated) in Package.resolved; Extras 96d8a91 in IntegrationTests/Package.resolved (it pins no Multitool/CodeContext). The registry stays 9447702, FolderWatch stays 3256d47 (not pinned now, as asked); no other pin had to move. Applied the prepared step: the old catalog check test `conforms` (GraphQLCatalogConformance.problems(tool:endpoint:), gone in Extras step 4) and its pinned problem lists are removed; groupConforms stays; divergence §49 updated. Added Tests/FoundationModelsKanbanTests/Tool/SessionReleaseTests.swift (view, catalog group, ComposedGraphQLSchema of the group each released; the plain buildSchema test is left out).
    ### implement — changed
    - evidence: /tmp/sah-build-remote swift test → "✔ Test run with 2080 tests in 182 suites passed after 59.895 seconds." A fresh build also shows 10 warnings "import of C++ module 'libgit2' appears within extern "C" language linkage specification" in .build/checkouts/swift-libgit2 (dependency, exact 1.9.7; the earlier runs were incremental and did not compile it).
  timestamp: 2026-12-09T18:42:21.954171+00:00
position_column: doing
position_ordinal: '80'
title: Pin Multitool 838ee7b9 and guard the release of a session view
---
Multitool main 838ee7b9 (2026-12-08): the leaked GraphQL library types now hold only a WEAK reference to one owner of the composed resolvers, so a released or closed endpoint frees each group and its graph (the fix for ACPAgent's blocker aClosedSessionReleasesItsKanbanGraph; cause found by Kanban). Pin Multitool 838ee7b9 or later (check its Extras/registry needs) and commit Kanban's release tests (kept at /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsKanban/09267410-32b0-43e5-aa62-e69d15a14871/scratchpad/SessionReleaseTests.swift): a view of an open host, its catalog group, and a ComposedGraphQLSchema of the group are each released. Leave OUT the plain buildSchema test (the library's own cycle; the report /tmp/sah-shared/graphql-schema-leak-report.md covers it). Can go with ^rvhax8p (the next pin lane).