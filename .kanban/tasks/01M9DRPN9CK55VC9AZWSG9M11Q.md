---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9e36a3kmhxca9e53y9fz287
  text: |-
    Research done (lane kbonewatch, branch break/one-watcher).
    - KanbanHost.shared is the only product FolderWatcher() in Sources. The internal init(configuration:watchingWith:) stays internal; the new public init(watchingWith:) delegates to it with HostConfiguration().
    - The internal KanbanGraph test init had the default watchingWith: KanbanHost.shared.folderWatcher; its one caller (KanbanGraphTests.makeGraph) already gives .testHosts.
    - Tests already have the one watcher helper FolderWatcher.testHosts (fake events of GivenFolderEvents.shared). The tests that used KanbanHost.shared (readBoard, boardStamp, purgedFiles, boardChanges, the session of README example 1) need no real FSEvents.
    - IntegrationHost (IntegrationTests) used KanbanHost.shared; it now makes its own FolderWatcher.
    - README examples 1 and 6 and ReadmeExamplesTests (strings that the README must contain) change together. SKILL.md has no Swift sample of the host.
    - divergence.md §16 (one host, no public init) and §34 (the host makes the watcher) are superseded by a new section.
    - The kanban MCP tool writes the board of the main checkout; this lane writes its card with: sah tool kanban --cwd <lane> --actor claude-code (with no --actor, the OS user lookup hangs).
  timestamp: 2026-12-09T19:06:26.291708+00:00
- actor: claude-code
  id: 01m9e4m4xm48ftypqhyxc38sqp
  text: |-
    Implementation landed (TDD: KanbanHostTests.appHostWatchesWithGivenWatcher failed to compile with no KanbanHost(watchingWith:), then passed).
    - KanbanHost.shared removed. New public init(watchingWith:) delegates to the internal init(configuration:watchingWith:) with HostConfiguration(). KanbanGraph test init: watchingWith has no default.
    - Tests: new helper KanbanHost.testProcess (default configuration over FolderWatcher.testHosts) in Observe/SharedFolderEvents.swift; each KanbanHost.shared use moved to it. sharedHostIsOneObject and sharedHostUsesDefaultGroupingLatency removed (no shared host; the package makes no watcher).
    - IntegrationTests: IntegrationHost makes the one FolderWatcher() and the one host; IntegrationTests/Package.swift depends on the product FolderWatch (already pinned in IntegrationTests/Package.resolved, no change there).
    - README examples 1 and 6, the install text (FolderWatch product), divergence.md §50. SKILL.md has no host sample: no change.
    - Rebased on origin/main bc2cf0d2 before the full run (coordinator).
    - Dead end: swift build --package-path IntegrationTests in the lane folder fails (the .. path package gets the identity kbonewatch, not FoundationModelsKanban). Built from a copy in a folder named FoundationModelsKanban: Build complete, no warning from this package.
    - Client migration lines: /private/tmp/claude-501/-Users-wballard-github-swissarmyhammer-FoundationModelsKanban/09267410-32b0-43e5-aa62-e69d15a14871/scratchpad/one-watcher-migration.md
  timestamp: 2026-12-09T19:31:28.308942+00:00
- actor: claude-code
  id: 01m9e4m5gb691eyykrnnn8n15s
  text: |-
    ### implement — changed
    - evidence: 16 files — Sources/FoundationModelsKanban/Tool/KanbanHost.swift, Sources/FoundationModelsKanban/Tool/KanbanGraph.swift, Tests (KanbanHostTests, SharedFolderEvents, ReadmeExamplesTests, BoardStampTests, BoardSnapshotTests, EmptyTrashTests, KanbanGraphTests), IntegrationTests (Package.swift, IntegrationHost, BoardSmokeTests, CrossRepoDependencyTests), README.md, divergence.md. /tmp/sah-build-remote swift test: Test run with 2080 tests in 182 suites passed after 43.911 seconds; IntegrationTests build complete.
    - next: /review; merge to main only in the watcher window of the coordinator, then send the id to ACPAgent, TestudoApp, KanbanViewKit and the coordinator.
  timestamp: 2026-12-09T19:31:28.907501+00:00
- actor: claude-code
  id: 01m9e5r9f79y53jsme48htgr53
  text: |-
    ### implement — changed (follow-up of 409504b9)
    - The decision (coordinator, ACPAgent, TestudoApp): the host package of the process (FoundationModelsACPAgent) makes the one host, one time, with the one FolderWatcher of the process. README, divergence.md §50, and the KanbanHost doc comment say this.
    - Second-host warning: new Sources/FoundationModelsKanban/Tool/LiveAppHosts.swift (the FolderWatch 8a4459c LiveCounts pattern: a Mutex count, onChange actions for tests). Each host of init(watchingWith:) adds 1 at init, removes 1 at deinit; a second live one logs a Log.kanban warning that names the fix (each build, stops nothing). Rule: more than one live host (the decision of 2026-12-09). A host with a HostConfiguration (tests, KanbanHost.testProcess) is not counted — the same opt-out as a FolderWatcher of a fake service.
    - Tests: AppHostCountTests (.serialized; each test waits for no live app host first, limit FolderEventWait.timeLimit): README example 1 code runs with a fake events service + expectReadmeContains of its 3 lines; watcher identity; count +1/-1; a test host not counted; a second live host warns once with the fix text; no warning after a release.
    - Review items: the README example test (above), §50 names §17 and what IntegrationHost does now, IntegrationTests/Package.swift uses a swissArmyHammerOrg constant. The two migration-file items were fixed by the coordinator; I also updated its What-changed bullets to the decision and the warning.
    - evidence: /tmp/sah-build-remote swift test: Test run with 2085 tests in 183 suites passed after 42.938 seconds; no warning from this package's files. IntegrationTests (from a copy named FoundationModelsKanban): Build complete.
    - next: /review of the follow-up commit.
  timestamp: 2026-12-09T19:51:12.615776+00:00
- actor: claude-code
  id: 01m9e6kz1sxxfhzfmpt3yvendn
  text: |-
    ### implement — changed (the review of 65e8f807: 5 wrong statements)
    - 1) LiveAppHosts type doc, liveAppHostCount doc, init(configuration:watchingWith:warningTo:) summary: the warningTo: logger decides the count, not the configuration. Same cause fixed in the testProcess doc (SharedFolderEvents.swift), the AppHostCountTests suite doc and the name of testHostIsNotCounted.
    - 2) divergence.md §50 'The warning of a second host' and 'Tests': a host with no warningTo: logger is not counted; the tests of the count give a logger.
    - 3) §50: the count came in FolderWatch 8a4459c (liveSystemWatcherCount), LiveCounts in 056040f; the pin 3256d47 has neither, so the pattern is copied.
    - 4) README example 1: the text says the host package makes the watcher and the host one time when the process starts and each user of the host gets a session; the code comments are '// The host package:' and '// Each user of the host:' (same in the KanbanHost doc sample).
    - 5) AppHostCountTests: hostPackageHostWatchesWithGivenWatcher, 'A host that the host package makes ...'; IntegrationHost doc says the host package.
    - evidence: /tmp/sah-build swift test --filter 'AppHostCountTests|ReadmeExamplesTests|KanbanHostTests' (builds the tests): Test run with 51 tests in 3 suites passed after 0.895 seconds; no warning from this package's files. 5 items ticked on the main board.
    - next: /review of the new commit.
  timestamp: 2026-12-09T20:06:19.449953+00:00
depends_on:
- 01M9DD5ZCJN2NVH6DNRR5V2K7M
position_column: doing
position_ordinal: '80'
title: 'One watcher for each process: the host gets the app''s FolderWatcher (named break)'
---
The user's decision (2026-12-09, through the coordinator): ONE shared FolderWatcher for each app process. The Router found that `KanbanHost.shared` makes its own `FolderWatcher()`, which is one of four FSEvents streams in an app.

Shape:
- Remove `KanbanHost.shared`.
- Add `public init(watchingWith: FolderWatcher)` to KanbanHost; keep the configuration defaults inside it.
- `KanbanGraph.init(... watchingWith:)` loses its default, so the value is required.
- The product makes no `FolderWatcher()` of its own. Tests make their own watcher.
- Update the docs (README, SKILL.md if needed, divergence.md) and each doc comment that names `shared`.

This is a named break for ACPAgent and TestudoApp. Build it on branch break/one-watcher. Merge it to main only in the watcher window that the coordinator gives. Then send the id to ACPAgent, TestudoApp, KanbanViewKit and the coordinator.

Depends on r5v2k7m, because both change KanbanHost.