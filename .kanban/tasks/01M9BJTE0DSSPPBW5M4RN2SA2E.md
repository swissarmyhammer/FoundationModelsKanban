---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m9cj9wjyr7ye6ctz36k8zk01
  text: 'lane/tmpfolder 3f587b6a: run folder = the account''s temporary folder + `fmk-tests-<UUID>`; 2187 tests passed. Lead decision: keep /private/tmp (FSEvents in the account''s temporary folder were 60–144 s late once, card ^wphkeqk; one fast probe today does not prove it stays fast) and fix only the two faults: `/private/tmp/fmk-tests-<uid>-<UUID>` (per account, per process). The same for IntegrationTests (`fmk-integration-<uid>-<UUID>`). The IntegrationTests build fails on its old Extras pin: card ^qkn8k72.'
  timestamp: 2026-12-09T04:52:03.294988+00:00
- actor: claude-code
  id: 01m9cjq5g0grv9k95rmnhz4grj
  text: |-
    ### review — findings
    - evidence: engine `review sha 910c4ffc..e4adecfe` (lane/tmpfolder): 0 findings, 0 confirmed, 0 refuted, 7 attempted, 0 failed. The reviewer checked (a) to (f) of the coordinator: 4 findings — TestFolderRootTests.swift:41 (d: no test for the UUID part), TestFolderRoot.swift:13 (e: the FSEvents comment does not give the conditions of the probe), TestFolderRoot.swift:9 and :13 (f: sentences of about 50 and 44 words), TestFolderRootTests.swift:7 (f: a sentence of about 34 words). (a), (b), and (c) passed. No build was run (no remote build, as instructed).
    - next: implement the 4 items in the 2026-12-08 23:05 section on lane/tmpfolder, then review again.
  timestamp: 2026-12-09T04:59:18.400268+00:00
- actor: claude-code
  id: 01m9ck7tz4e232sgab6kmhffex
  text: |-
    ### implement — changed
    - evidence: commit 043dd72c on lane/tmpfolder (on origin/main d4cd3a35, after 43ee2a73). The 4 review findings are fixed. (1) The test `runFolderNameHoldsUserIDAndUUID` requires `fmk-tests-<getuid()>-` and then a value that `UUID(uuidString:)` accepts. (2) The doc of TestFolderRoot gives the record of ^wphkeqk: 0 of 4 events in 60 s, one after 144 s, 2.5 to 2.9 s in /private/tmp, a later probe with 8.63 s in both folders, fseventsd at 100 % CPU and restarted after the probes. The delay can occur again, so the folders stay in /private/tmp. (3, 4) Each doc sentence in TestFolderRoot.swift and TestFolderRootTests.swift has 25 words or fewer; the TestFolderGroup sentence (35 words, same file) and the FSEvents sentence in TemporaryGitRepo are split too. TestFolderRootTests 6/6 passed. Full suite with /tmp/sah-build-first: `✔ Test run with 2191 tests in 187 suites passed after 52.548 seconds.` Local `swift build --build-tests`: Build complete.
    - note: a full run that I stopped (for the rebase) left /private/tmp/fmk-tests-501-0A0C…; a stopped process runs no atexit. I removed it. The final run left no folder.
    - next: review.
  timestamp: 2026-12-09T05:08:24.676951+00:00
- actor: claude-code
  id: 01m9ck8a2b6zhkftbgx5e5fx2b
  text: 'On main at 043dd72c (43ee2a73 + 043dd72c; fast-forward). Full run (local): 2191 tests in 187 suites passed; no run folder left. Review: 4 findings, all fixed. The IntegrationTests part is not compiled until ^qkn8k72 (its old Extras pin).'
  timestamp: 2026-12-09T05:08:40.139648+00:00
position_column: done
position_ordinal: fff580
title: 'Tests: a unique temporary folder for each run, not the fixed /tmp/fmk-tests'
---
The tests write under the fixed folder /tmp/fmk-tests. Each account and each parallel run of a Mac share that folder: on the remote Mac it belonged to another account (1789 failures with NSCocoaErrorDomain Code=513 on 2026-12-08), and two lanes that run at one time write into the same folder. Use a folder with a unique part for each run (for example FileManager's temporary directory plus a UUID or the process id), and remove it at the end. Find each use of the fixed name. Hint from the coordinator (2026-12-08); not urgent.

## Review Findings (2026-12-08 22:56)

> Scope: `review sha 910c4ffc..e4adecfe` — reviewed the diffs only — lines this change added or modified. 3 file(s) reviewed, 0 not reviewed.

## Review Findings (2026-12-08 23:05)

> Scope: lane/tmpfolder `910c4ffc..e4adecfe`, the checks (a) to (f) of the coordinator, read by the reviewer (the engine above gave 0 findings). Passed: (a) the fixed name stays only as an example in three doc comments; no use in Tests, IntegrationTests, scripts, divergence.md, or the README. (b) the name is `fmk-tests-<getuid()>-<UUID>` (IntegrationTests `fmk-integration-<getuid()>-<UUID>`), made one time for each process (`static let` + `Result`). (c) `atexit` calls `rmdir(2)` only on the folder of this process (and its group folders), and only when it is empty. The tests use the `/tmp/...` form (`canonicalPath` of `/private/tmp`, and `"/tmp"` in TemporaryGitRepo).

- [x] `Tests/FoundationModelsKanbanTests/TestFolderRootTests.swift:41` check (d), per-process part — No test fails when the UUID part of the name of the run folder is removed, or when each process gets the same name. `runFolderNameHoldsUserID` checks only that one part of the name split at `-` is the user ID (`contains`), so the name `fmk-tests-501` passes. The per-process part is what the card requires (two lanes at one time). Make the test require the full form: the name starts with `fmk-tests-`, then the user ID, then `-`, and the rest gives a value with `UUID(uuidString:)`.
- [x] `Tests/FoundationModelsKanbanTests/TestFolderRoot.swift:13` check (e), FSEvents reason — The comment gives the probe of ^wphkeqk without the conditions that the card records. (1) The probe recorded 0 of 4 events in 60 s and one event after 144 s, not "after 60 to 144 s". (2) At that time fseventsd used 100 % CPU, before its restart on 2026-10-18. (3) A later probe on ^wphkeqk, after the move, gave the event after 8.63 s in both folders (the temporary folder of the account and `/private/tmp`). State these recorded facts, and state the reason for the decision: the delay occurred one time and can occur again, so the folders stay in `/private/tmp` (decision on ^rn2sa2e, 2026-12-09).
- [x] `Tests/FoundationModelsKanbanTests/TestFolderRoot.swift:9` check (f), STE — The sentence "A fixed shared folder such as `/tmp/fmk-tests` is not correct: … write in the same folder." has about 50 words. The sentence "A probe of card ^wphkeqk … after 2.5 to 2.9 s." (line 13) has about 44 words. STE permits a maximum of 25 words in a descriptive sentence. Divide each into sentences of 25 words or fewer.
- [x] `Tests/FoundationModelsKanbanTests/TestFolderRootTests.swift:7` check (f), STE — The sentence "Tests that the folders of the tests are in the run folder of ``TestFolderRoot``, that the run folder is in `/private/tmp`, and that its name holds the user ID of the account that runs the tests." has about 34 words. STE permits a maximum of 25 words in a descriptive sentence. Divide it into sentences of 25 words or fewer.