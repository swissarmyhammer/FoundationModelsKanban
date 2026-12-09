---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9e4yma1s5yaw63feysdrckq
  text: |-
    ### review — findings
    - evidence: build complete (swift build --build-tests). review sha bc2cf0d2..409504b9: engine 0 findings (14 attempted, 0 failed, 0 skipped); README.md and divergence.md had no validator. Hand checks: 5 findings — Tests/FoundationModelsKanbanTests/ReadmeExamplesTests.swift (README example 1 not examined), divergence.md §50 (does not name §17), IntegrationTests/Package.swift (literal org prefix), migration file ACPAgent section, migration file TestudoApp section.
    - next: correct the 5 items on branch break/one-watcher. Then review again. The worktree has uncommitted changes after 409504b9 (AppHostCountTests.swift); this review does not include them.
  timestamp: 2026-12-09T19:37:11.745755+00:00
- actor: claude-code
  id: 01m9e5r9wzf1kckdntfahtwxrh
  text: |-
    ### implement — changed (follow-up of 409504b9)
    - The decision (coordinator, ACPAgent, TestudoApp): the host package of the process (FoundationModelsACPAgent) makes the one host, one time, with the one FolderWatcher of the process. README, divergence.md §50, and the KanbanHost doc comment say this.
    - Second-host warning: new Sources/FoundationModelsKanban/Tool/LiveAppHosts.swift (the FolderWatch 8a4459c LiveCounts pattern: a Mutex count, onChange actions for tests). Each host of init(watchingWith:) adds 1 at init, removes 1 at deinit; a second live one logs a Log.kanban warning that names the fix (each build, stops nothing). Rule: more than one live host (the decision of 2026-12-09). A host with a HostConfiguration (tests, KanbanHost.testProcess) is not counted — the same opt-out as a FolderWatcher of a fake service.
    - Tests: AppHostCountTests (.serialized; each test waits for no live app host first, limit FolderEventWait.timeLimit): README example 1 code runs with a fake events service + expectReadmeContains of its 3 lines; watcher identity; count +1/-1; a test host not counted; a second live host warns once with the fix text; no warning after a release.
    - Review items: the README example test (above), §50 names §17 and what IntegrationHost does now, IntegrationTests/Package.swift uses a swissArmyHammerOrg constant. The two migration-file items were fixed by the coordinator; I also updated its What-changed bullets to the decision and the warning.
    - evidence: /tmp/sah-build-remote swift test: Test run with 2085 tests in 183 suites passed after 42.938 seconds; no warning from this package's files. IntegrationTests (from a copy named FoundationModelsKanban): Build complete.
    - next: /review of the follow-up commit.
  timestamp: 2026-12-09T19:51:13.055861+00:00
- actor: claude-code
  id: 01m9e6chb9247bxj8ffcmrqahx
  text: |-
    ### review — findings
    - evidence: build complete (swift build --build-tests, 11.01 sec). review sha 409504b9..65e8f807: engine 0 findings (7 attempted, 0 failed, 0 skipped); README.md and divergence.md had no validator; 5 tool rules declined LiveAppHosts.swift and AppHostCountTests.swift (not in main), and a hand run of the same tools gave 0 findings. The 5 items of 409504b9 are really fixed. Hand checks: 5 findings — Sources/FoundationModelsKanban/Tool/LiveAppHosts.swift (docs say a host with a HostConfiguration is not counted; the logger decides), divergence.md §50 (the same text), divergence.md §50 (LiveCounts is in FolderWatch 056040f, not 8a4459c), README.md example 1 (the text says the host package gets the session; the code says each user), Tests/FoundationModelsKanbanTests/Tool/AppHostCountTests.swift (test name says the app makes the host; also IntegrationHost doc).
    - next: implement the 5 open items of "Review Findings (2026-12-09 13:55)", then review again.
  timestamp: 2026-12-09T20:02:16.041536+00:00
- actor: claude-code
  id: 01m9e6kzeppcd68m5xevbf3fcc
  text: |-
    ### implement — changed (the review of 65e8f807: 5 wrong statements)
    - 1) LiveAppHosts type doc, liveAppHostCount doc, init(configuration:watchingWith:warningTo:) summary: the warningTo: logger decides the count, not the configuration. Same cause fixed in the testProcess doc (SharedFolderEvents.swift), the AppHostCountTests suite doc and the name of testHostIsNotCounted.
    - 2) divergence.md §50 'The warning of a second host' and 'Tests': a host with no warningTo: logger is not counted; the tests of the count give a logger.
    - 3) §50: the count came in FolderWatch 8a4459c (liveSystemWatcherCount), LiveCounts in 056040f; the pin 3256d47 has neither, so the pattern is copied.
    - 4) README example 1: the text says the host package makes the watcher and the host one time when the process starts and each user of the host gets a session; the code comments are '// The host package:' and '// Each user of the host:' (same in the KanbanHost doc sample).
    - 5) AppHostCountTests: hostPackageHostWatchesWithGivenWatcher, 'A host that the host package makes ...'; IntegrationHost doc says the host package.
    - evidence: /tmp/sah-build swift test --filter 'AppHostCountTests|ReadmeExamplesTests|KanbanHostTests' (builds the tests): Test run with 51 tests in 3 suites passed after 0.895 seconds; no warning from this package's files. 5 items ticked on the main board.
    - next: /review of the new commit.
  timestamp: 2026-12-09T20:06:19.862846+00:00
depends_on:
- 01M9DD5ZCJN2NVH6DNRR5V2K7M
position_column: done
position_ordinal: fffd80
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

## Review Findings (2026-12-09 13:33)

> Scope: `review sha bc2cf0d2..409504b9` (commit 409504b9 on branch break/one-watcher, worktree FoundationModelsKanban-lanes/kbonewatch) — reviewed the diffs only — lines this change added or modified. 13 file(s) reviewed, 4 not reviewed. Engine counts: 0 findings, 14 attempted, 0 failed, 0 skipped.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

Hand checks (the engine did not examine README.md and divergence.md; the migration file is outside the repo):

- [x] `Tests/FoundationModelsKanbanTests/ReadmeExamplesTests.swift` `hand/readme-examples` — No test examines the new lines of README example 1: `let folderWatcher = FolderWatcher()` and `let host = KanbanHost(watchingWith: folderWatcher)`. `ExampleBoard` gets its session from `KanbanHost.testProcess`, not from `KanbanHost(watchingWith:)`. Add constants for the two lines, a test that makes the host with the same code (with a fake events service), and `expectReadmeContains` for each line.
- [x] `divergence.md` §50 `hand/divergence-truth` — §50 names §16 and §34 as the sections that it corrects. §17 (item "The host.") also says that `IntegrationHost` configures `KanbanHost.shared` one time. `IntegrationHost` now makes its own `FolderWatcher` and its own host, and it does not call `configure`. Name §17 in §50 too, and tell what `IntegrationHost` does now.
- [x] `IntegrationTests/Package.swift` `hand/no-magic-values` — The FolderWatch URL has the literal org prefix `git@github.com:swissarmyhammer/`. The root manifest holds this prefix in its constant `swissArmyHammerOrg`. Add a constant for the prefix, with a doc comment that names the root constant, as `productPackageName` and `folderWatchPackage` do.
- [x] `scratchpad/one-watcher-migration.md` section "FoundationModelsACPAgent" `hand/migration-truth` — The section says that `makeRegistry(context:)` calls `KanbanHost.shared.session(...)`, and it adds `context.kanbanHost`. FoundationModelsACPAgent (main) does not call `KanbanHost` in `makeRegistry`. The real uses are: `KanbanOperationTool.sessionToolFactory` (a static let over `sessionToolFactory(host: .shared)`) in `Sources/FoundationModelsACPAgentKanban/KanbanOperationTool+Session.swift`; `KanbanBoardContentSource.init(host: KanbanHost = .shared)` in `Sources/FoundationModelsACPAgentKanban/KanbanBoardContentSource.swift`; both are used in `Sources/acp-agent/AgentComposition.swift`. The agent also makes its own watcher, `HostFolderWatcher.shared = FolderWatcher()` in `Sources/FoundationModelsACPAgent/Agent/HostFolderWatcher.swift`. Write the section for these real call sites, and tell that `HostFolderWatcher.shared` becomes the one watcher that the agent gives to `KanbanHost(watchingWith:)`.
- [x] `scratchpad/one-watcher-migration.md` section "TestudoApp" `hand/migration-truth` — The section says that TestudoApp reads folders with no session (Spotlight and the board list) through `KanbanHost.shared.readBoard/boardStamp/boardChanges`. `TestudoApp/Sources` has no such call. Those reads are in `KanbanBoardContentSource` of FoundationModelsACPAgent. The real TestudoApp sites are the three `KanbanHost.shared.session(...)` calls and the doc comments in `Sources/TestudoKit/StubGraphQL/StubKanbanHandler.swift`, and the doc comment in `Sources/TestudoKit/State/AppAgent.swift`. Write the section for these real sites.

Checks that passed:
- `/tmp/sah-build swift build --build-tests`: "Build complete!".
- No `KanbanHost.shared`, `KanbanHost/shared`, alias, or "shared host" text in Sources, Tests, IntegrationTests, README.md, or Documentation (SKILL.md has no host text). divergence.md keeps the old text only in §16, §17, §34 (history) and in §50.
- No `FolderWatcher()` call in Sources. The only match is the code sample in the doc comment of `KanbanHost`.
- `KanbanHost.testProcess` is in the test target only (`Tests/.../Observe/SharedFolderEvents.swift`). Sources has no static host and no static watcher.
- `KanbanGraph.init(root:…, watchingWith:)` has no default watcher and is internal. `KanbanHost.init(configuration:watchingWith:)` is internal. `public init(watchingWith:)` has a doc comment.
- The table "Each use" of the migration file: each row names a real member with the correct signature and the correct `try`/`await` (`session`, `configure`, `readBoard`, `boardStamp`, `boardChanges`, `purgedFiles`, `watchedFolders`, `watchedFolderChanges()`, `FolderWatcher.states`).
- §50 pin claim: `IntegrationTests/Package.resolved` and `Package.resolved` pin FolderWatch at the same revision 3256d47.

Note: the worktree has changes that are not in commit 409504b9 (`Tests/.../Tool/AppHostCountTests.swift`, new at 13:34, and changes to `SharedFolderEvents.swift` and `KanbanHostTests.swift` that use `liveAppHostCount` and `warningTo:`). Sources in the worktree does not have these members. This review does not include these changes.

## Review Findings (2026-12-09 13:55)

> Scope: `review sha 409504b9..65e8f807` (commit 65e8f807 on branch break/one-watcher, worktree FoundationModelsKanban-lanes/kbonewatch) — reviewed the diffs only — lines this change added or modified. 7 file(s) reviewed, 4 not reviewed. Engine counts: 0 findings, 0 confirmed, 0 refuted, 7 attempted, 0 failed, 0 skipped.

> 2 file(s) not reviewed — excluded by an ignore rule:
> - `.kanban/ (from .reviewignore)` — 2 file(s)

> 2 file(s) not reviewed — no validator matched:
> - `README.md` — no validator matches this file
> - `divergence.md` — no validator matches this file

> The engine reads files from the main checkout. Main does not have the two new files, so these tool rules declined them: `code-hygiene/disallowed-constructs-swift`, `code-hygiene/function-length-swift`, `code-hygiene/idioms-swift`, `code-hygiene/magic-numbers-swift`, and `code-hygiene/missing-docs-swift`, each for `Sources/FoundationModelsKanban/Tool/LiveAppHosts.swift` and `Tests/FoundationModelsKanbanTests/Tool/AppHostCountTests.swift`. For `KanbanHost.swift`, `SharedFolderEvents.swift`, and `ReadmeExamplesTests.swift`, the tool rules read the old form in main. Thus each of these five files got a hand check (below).

Hand checks:

- [x] `Sources/FoundationModelsKanban/Tool/LiveAppHosts.swift` `hand/doc-truth` — Three docs say that a host with a `HostConfiguration` is not in the count: the type doc of `LiveAppHosts` ("A host that a test makes with a ``HostConfiguration`` is not in the count"), the doc of `KanbanHost.liveAppHostCount` ("A host with a ``HostConfiguration``, for example a host of a test, is not in the count"), and the summary of `KanbanHost.init(configuration:watchingWith:warningTo:)` in `Sources/FoundationModelsKanban/Tool/KanbanHost.swift` ("Such a host is not in ``liveAppHostCount``"). This is not correct. `AppHostCountTests.makeAppHost` makes a host with `HostConfiguration()` and a logger, and that host is in the count. The `warningTo:` logger decides the count (`isAppHost = logger != nil`), not the configuration. In each of the three docs, write that a host is in the count when it has a logger: a host of `init(watchingWith:)`, or a host of the internal init with a `warningTo:` logger.
- [x] `divergence.md` §50 `hand/divergence-truth` — The item "The warning of a second host" says: "A host that a test makes with a `HostConfiguration` is not in the count and logs no warning". The item "Tests" says: "a host with a configuration is not counted". `AppHostCountTests.makeAppHost` makes a host with a `HostConfiguration` and a logger, and that host is in the count and logs the warning. In the two items, write that a host with no `warningTo:` logger is not in the count, and that the tests of the count give a logger.
- [x] `divergence.md` §50 `hand/divergence-truth` — The item "The warning of a second host" names "FolderWatch 8a4459c, `LiveCounts`". FolderWatch 8a4459c has no `LiveCounts`: its count is `FolderWatcher.liveSystemWatcherCount`, in `FolderWatcher.swift`. `LiveCounts` comes in FolderWatch 056040f ("fix(counts): the review of the live counts", origin/main). The pin of this package (FolderWatch 3256d47, in `Package.resolved`) has neither. Name 056040f for `LiveCounts`, and tell that the pin of this package does not have it.
- [x] `README.md` section "1. Open a board in a folder" `hand/readme-truth` — The text before the code says that the host package "does this when the process starts, and then gets a session for the folder that you choose from the host". The code says a different thing: the comment `// Each user of the host that the host package gives:` is above `host.session(...)`. Also, the text says "one time" and "when the process starts", and the comments of the code say the same again. Make the text short and the same as the code: the host package makes the one `FolderWatcher` and the one `KanbanHost` one time when the process starts, and each user of that host gets a session for a folder.
- [x] `Tests/FoundationModelsKanbanTests/Tool/AppHostCountTests.swift` `hand/doc-truth` — The test name "A host that an app makes watches with the folder watcher that the app gives" says that the app makes the host and gives the watcher. The decision of this commit is that the host package makes the host and gives the watcher, and the app makes neither. Change the name to say the host package. The doc comment of `IntegrationHost` in `IntegrationTests/Tests/FoundationModelsKanbanIntegrationTests/Support/IntegrationHost.swift` has the same cause ("as an app makes them"). Correct it too.

Checks that passed:
- `/tmp/sah-build swift build --build-tests` in the worktree: "Build complete! (11.01 sec)".
- The 5 items of the review of 409504b9 are really fixed: `AppHostCountTests.readmeExampleOneRuns` runs the code of README example 1 with `FolderWatcher(events: QuietFolderEvents())`, and `expectReadmeContains` examines the constants `readmeWatcherLine`, `readmeHostLine`, and `readmeSessionLine`; §50 names §17 and says that `IntegrationHost` makes the one watcher and the one host and does not call `configure`; `IntegrationTests/Package.swift` has `swissArmyHammerOrg` with a doc comment that names the root constant (the root `Package.swift` has `swissArmyHammerOrg`); the migration file (session scratchpad `one-watcher-migration.md`) names the real ACPAgent sites (`HostFolderWatcher.shared`, `sessionToolFactory(host:)`, `KanbanBoardContentSource.init(host:)`, `AgentComposition.swift`) and the real TestudoApp sites (`StubKanbanHandler.swift`, `AppAgent.swift`).
- Concurrency of `LiveAppHosts`: the count is a `Mutex`. `add` reads and increments the count in one lock, so of two hosts made at the same time on two threads, only one sees another live host and logs. `remove` runs only when `isAppHost` is `true`, and `isAppHost` is `true` only when `add` ran, so the count does not go below zero. The `deinit` of the actor `KanbanHost` is nonisolated; it reads only the `nonisolated let isAppHost` and the `Mutex`, so it is correct on each thread. The actions of `onChange(_:)` run outside the locks.
- The warning: it comes only when another counted host is alive (`others > 0`, read in the lock), and its text names the fix ("give the one host of the process to each package"). It stops nothing. The rule "more than one live host" has a named source (the decision of 2026-12-09). No other limit or number.
- `KanbanHost.init(configuration:watchingWith:warningTo:)` is internal. `KanbanGraph.init`, `HostFixture.makeHost`, and `KanbanHost.testProcess` give no logger, so their hosts are not counted.
- Each place in Tests that makes a counted host is in `AppHostCountTests`: `makeAppHost`, `readmeExampleOneRuns`, and `appHostWatchesWithGivenWatcher`. `ReadmeExamplesTests` makes no host. `IntegrationHost.host` is the one counted host of the integration test process (a different process). Thus no suite that runs in parallel with the `.serialized` suite changes the count.
- `AppHostCountTests` is deterministic: no repeat runs; `waitForNoAppHost` waits on the change actions with no poll, with the existing time limit `FolderEventWait.timeLimit` (`Tests/FoundationModelsKanbanTests/Observe/FolderEventWait.swift`); `withExtendedLifetime` holds each host until its expectation.
- Hand run of the tool rules on `LiveAppHosts.swift`, `AppHostCountTests.swift`, `KanbanHost.swift`, `SharedFolderEvents.swift`, and `ReadmeExamplesTests.swift` of the worktree: swiftlint 0.65.0 (`no_magic_numbers` with `allowed_numbers: [0, 1, -1, 100]`, `function_body_length` and `closure_body_length` at 250, `force_unwrapping`, `implicitly_unwrapped_optional`, `force_try`, `force_cast`, `unused_optional_binding`, `unowned_variable_capture`, `legacy_constructor`) and `swift format lint --strict` (`AllPublicDeclarationsHaveDocumentation` and the 7 rules of `idioms-swift`): 0 findings. No `print`, `debugPrint`, `dump`, or `#file`. Each new declaration has a doc comment, but not the `LogHandler` witnesses of `RecordingHandler`; the test fakes do the same (`FakeFileVersionSource`).