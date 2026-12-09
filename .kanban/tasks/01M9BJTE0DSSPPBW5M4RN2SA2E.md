---
assignees:
- claude-code
position_column: doing
position_ordinal: '8380'
title: 'Tests: a unique temporary folder for each run, not the fixed /tmp/fmk-tests'
---
The tests write under the fixed folder /tmp/fmk-tests. Each account and each parallel run of a Mac share that folder: on the remote Mac it belonged to another account (1789 failures with NSCocoaErrorDomain Code=513 on 2026-12-08), and two lanes that run at one time write into the same folder. Use a folder with a unique part for each run (for example FileManager's temporary directory plus a UUID or the process id), and remove it at the end. Find each use of the fixed name. Hint from the coordinator (2026-12-08); not urgent.