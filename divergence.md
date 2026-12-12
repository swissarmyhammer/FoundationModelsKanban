# Divergences: Swift code, plan.md, and the Rust kanban

This file records the results of a review by many agents. The review compares three things:

- The Swift code in this repo.
- The design in `plan.md`.
- The Rust kanban feature in `../swissarmyhammer` (crate `swissarmyhammer-kanban` and the kanban MCP tool).

Status: all 7 reviews are complete.

## How to read this file

- **Kinds of divergence:**
  - **A** — the code does not agree with the plan.
  - **B** — the code does not agree with Rust, and the plan does not say that the change is intended.
  - **C** — the plan says that the change is intended. Section 9 lists these items briefly.
- **Path prefixes:**
  - `S/` = `Sources/FoundationModelsKanban/`
  - `T/` = `Tests/FoundationModelsKanbanTests/`
  - `R/` = `../swissarmyhammer/crates/swissarmyhammer-kanban/src/`
- **Questions:** Section 10 has the questions for you. Each question has a number (Q1, Q2, ...). Other sections point to these numbers.
- **Bugs:** Section 11 lists the bugs that need no decision.

---

## 1. Task dependencies

### 1.1 Dependencies between boards (the main new feature)

Rust has no dependencies between boards. In Rust, `depends_on` is a list of task ids in one board. `R/cross_board.rs::transfer_task` only moves or copies a task, and it copies `depends_on` with no change, so the ids then point to nothing.

The basic path in Swift works. A task can depend on a task in a different repo. The edge is stored as a full `kanban://` URI. The task stays blocked until the other task is done. A watcher on the other board keeps `ready` current. A cycle across two boards gives `DEPENDENCY_CYCLE`.

| # | Requirement in the plan | Status | Evidence |
|---|---|---|---|
| R1 | `dependsOn` can point to a task in any board (§3.1, §6.6) | Done. The input must be a full `kanban://` URI. There is no short form for a different board. | `S/GraphQL/TaskMutations.swift:198-200`, `S/Identity/RefResolver.swift:303-312` |
| R2 | An edge in the same board is a local ref. An edge to a different board is a full URI. | Done, tested | `T/CrossRepo/CrossRepoWriteTests.swift:443,453` |
| R3 | An unknown target counts as not done (§3.3 rule 4) | Done. In one board it is tested (`T/Derived/ReadinessTests.swift:89`). Across boards, only a board that is not found or not loaded is tested (`T/CrossRepo/CrossRepoReadTests.swift:156`). No test covers a missing task on a board that is found. | `S/Derived/Readiness.swift:148-149` |
| R4 | A tombstoned target is ignored (§3.3 rule 3) | Done. It is not tested across boards. | `S/Derived/Readiness.swift:207-213` |
| R5 | `blocks` is the reverse of `dependsOn`, and BLOCKING means "some live task depends on it" (§3.1, §6) | **Missing across boards.** Q1 removes this requirement. | `S/Derived/Readiness.swift:221-229` |
| R6 | `blockedBy` and `ready` across boards | Done, tested | `S/GraphQL/QueryResolvers.swift:512-536` |
| R7 | A cycle across boards gives `DEPENDENCY_CYCLE`. The commit locks each board that the check read. | Done, tested for 2 boards. A test for 3 or more boards is missing. | `S/Derived/DependencyWalk.swift`, `T/CrossRepo/CrossRepoCycleTests.swift` |
| R8 | A task URL in the body is a dependency, also across boards (§6.1) | Done. Only a unit test covers it. | `S/Derived/DependencyMarkers.swift:145-150` |
| R9 | Load a related board only when the call reaches it (§5.4) | **Different.** Each call loads all boards that the dependencies reach, through each step. This is also true for `{ board { name } }`. | `S/Tool/Commit.swift:409-410`, `S/Tool/KanbanGraph.swift:597-612` |
| R10 | Find boards by a scan: git repos, non-git folders, and path refs (§6.6) | Done, tested | `S/CrossRepo/BoardLocator.swift` |
| R11 | Each loaded board has a watcher (§5.6, §6.7) | Done, tested | `S/Tool/KanbanGraph.swift:761-775` |
| R12 | Undo of a transaction that changed many boards (§6.5) | Done, tested. See X5 and X6 below. | `S/GraphQL/UndoMutations.swift:192-201` |
| R13 | A later edge to a node that the undo would tombstone is a conflict (§6.5) | **Same board only** | `S/GraphQL/UndoMutations.swift:260-271` |
| R14 | The filter `^kanban://<other>/task/…` matches the dependents (§6.3) | Done, tested | `S/Filter/FilterEvaluator.swift:383-386` |
| R15 | `column`, `tags`, `assignees`, and `author` stay in one board | Done. Tested for `column` (`T/Mutations/ColumnActorTests.swift:345`) and in the resolver (`T/Identity/RefResolverTests.swift:275`, `otherURIGivesRemoteRef`). The resolver test uses a task URI. It tests the general rule `acceptingRemote: false`, not `tags`, `assignees`, or `author`. No test covers `tags`, `assignees`, or `author` with a URI of a different board. | `S/Identity/RefResolver.swift:59,308-310` |
| R16 | `node(id:)` reads a different repo | Done, tested | `T/CrossRepo/CrossRepoReadTests.swift:147` (`nodeReadsRelatedBoard`) |
| R17 | The agent can learn about the feature (§12 item 10) | **Missing.** §12 item 10 makes introspection the way to learn the schema, but the schema has no field descriptions. Thus introspection does not tell that `dependsOn` takes a full `kanban://` URI of a different board. The tool description agrees with item 10. | `S/GraphQL/Schema.swift:862` |

These are the problems that the review found. Each one was checked by reading the code.

- **X1. The other repo does not see the link (Q1 — DECIDED: remove `blocks` and BLOCKING, so this is not a problem).**
  - `dependents(from:)` looks only at slots in its own board.
  - Example: `app#Y` depends on `lib#X`. In `lib`, `X` has no BLOCKING tag, `blocks` is `[]`, and `#BLOCKING` does not find `X`.
- **X2. A dependency that cannot resolve is not shown (Q2).**
  - `dependsOn` and `blockedBy` drop each target that no loaded board has, but `ready` stays false.
  - Example: a typo in the URI, a missing repo, or an old key after a repo move. The task is BLOCKED with `blockedBy: []`, and the agent cannot see which URI to remove.
  - Rust keeps an id in `blocked_by` when the id goes missing after the write, for example after a merge (`R/task_helpers.rs:158-173`). Rust removes the id on a delete or an archive.
- **X3. A URI to a different board is not checked when it is written (Q3).**
  - In the same board, a URI to a missing task gives `NOT_FOUND`. A URI to a missing task on a different board is stored with no error. With X2, a typo blocks the task for good, and nothing shows why.
- **X4. A board that the call reached by a path never resolves by key.**
  - A board that the call reached only by a path to a folder outside the scan places (for example `board: "/x/notes"`) does not go into the scan index (`S/Tool/KanbanGraph.swift:703-721`). A path into a folder that the scan finds is in the index.
  - Example: a task on that board is done, but a task that depends on it stays BLOCKED. `node(id:)` gives null. Undo with no `board` field, of a transaction that also changed that board, gives `NOT_FOUND`. Undo with `board: "/x/notes"` works.
- **X5. Undo across boards can reverse part of a transaction, with no error.**
  - `boards(of:)` changes each key to the first copy in scan order (`S/GraphQL/UndoMutations.swift:192-201`). Then the undo field drops each board where the reverse wrote no events (`:119`).
  - Example: a write to a second worktree of `lib`. The undo looks at the first copy, finds nothing, and reverses only the current board.
  - **Second copy of the home board (closed by ^wwntbag):** the `boards` value of an event holds only the keys of the other boards, so a transaction that wrote two worktrees of one repo names the key of neither copy. The undo now also looks for each copy with the key of the board where it found the transaction (the scan, the host table, and the `boards` input), and it reverses the transaction in each copy that holds events of it.
- **X6. Undo has no conflict check across boards.**
  - Example: call 1 adds `lib#X`. Call 2 adds `app#Y`, which depends on `X`. `undo(call1)` gives no `UNDO_CONFLICT`. It tombstones `X`, and `Y` becomes READY with no warning.
- **X7. `undeleteTask` can bring back a cycle.**
  - The cycle check runs only when `dependsOn` or the body changes (`S/GraphQL/TaskMutations.swift:303-305`, `S/GraphQL/UndoMutations.swift:289-298`). `undeleteTask` calls `setDeleted` (`S/GraphQL/ColumnActorMutations.swift:443-453`), which does no cycle check.
  - Example: A→B→C, then delete B, then add C→A, then undelete B. The result is the cycle A→B→C→A, with no error. This can occur in one board or across boards.
- **X8. A cycle across boards that comes from a merge does not block.**
  - `hasDependencyPath` follows only edges in the same board (`S/Derived/Readiness.swift:144-151,175-181`).
  - Example: `a` depends on `B#b`, and `b` is done and depends on `A#a`. Then `a` is READY, and `nextTask` returns it. Plan §5.3 step 5 says that each task in a cycle is blocked.
- **X9. One related board that cannot be read makes every call fail (Q7).**
  - `EventLogError` is not a `KanbanError`, so `execute` throws. This occurs also for `{ board { name } }`.
- **X10. Each call scans again for a key that has no board.**
  - The "not found" result lasts for one call only (`S/Tool/Commit.swift:409`). Git runs again on each call for repos whose key read failed (`S/CrossRepo/BoardLocator.swift:174-193`).
- **X11. Two non-git folders with the same name cannot depend on each other.**
  - Both folders get the key `local/<name>`, so the URI resolves to the current board and gives `NOT_FOUND`. §12 item 26 accepts shared keys, but it does not name this result.
- **X12. The change feed stops when one related board cannot load (Q7).**
  - `publishLiveChanges` loads the dependency boards again. If one board fails, it logs the error, returns, and sends nothing (`S/Tool/KanbanGraph.swift:433-446`).
  - Subscribers then lose all changes of the current board, also changes that have no relation to the broken board. Plan §6.7 says that a `Change` goes out at once. No test covers this.
- **X13. The watcher of a related board can watch the whole repo directory.**
  - When the related repo has no `.kanban/`, the watcher watches the repo directory (`S/Tool/KanbanGraph.swift:785-787`).
  - Plan §6.6 "Trust of a path ref" (plan.md:809-813) says that the tool reads only `<folder>/.kanban/` and `git`. That rule is written for path refs, but X13 also applies to boards that the scan finds. The tool only reads, so the risk is low, but the plan does not say this.

Missing tests for dependencies between boards:

- A related board that cannot be read (X9, X12).
- A dependency on a tombstoned task of a related board.
- A body marker that closes a cycle through a related board.
- An end-to-end marker dependency on another board that changes `ready`.
- `updateTask(dependsOn:)` that drops a target on another board also removes its URL from the body.
- A `^<task on another board>` filter on `changes` and `history`.
- A cycle across three or more boards.
- A board that the call reached by a path (X4), undo on a second copy (X5), and the undo conflict across boards (X6).
- No test in `IntegrationTests/` uses two repos side by side.

### 1.2 Dependencies in one board

- **D1. A task URL in a code block is a dependency (Q5).**
  - Plan §6.1 names no exception for code, so the code agrees with the plan text. The two marker kinds do not have the same rules.
  - Tag markers skip fenced blocks and headings (`S/Tags/TagMarkers.swift:88-98`) and inline code (`:121-156`). Dependency markers do not skip them (`S/Derived/DependencyMarkers.swift:32-36,65-93`).
  - An example URL in a code block can block a task or cause `DEPENDENCY_CYCLE`.
- **D2 (B). A self-dependency.**
  - Rust accepts it on write. Swift refuses it.
  - A task that is not done and depends on itself is BLOCKED in both Rust and Swift (only after a merge in Swift). Today it is also BLOCKING in both; Q1 removes BLOCKING.
  - A done task that depends on itself is BLOCKED in Swift (the cycle rule, plan §5.3 step 5), but not in Rust (`R/task_helpers.rs:158-173`).
- **D3 (B). An unknown local ref in the `dependsOn` input gives `NOT_FOUND`.**
  - Rust gives `TaskNotFound` for a short form that matches no task (`R/dispatch.rs:121-132,291-310`).
  - For a full ULID that matches no task, Rust removes the id on write, with no error (`builtin/definitions/depends_on.yaml`, `swissarmyhammer-fields/src/validation.rs:124-150`). Swift refuses it.
- **D4 (C). Delete and undelete.**
  - Rust delete and archive remove the edge from each dependent for good (`R/task/delete.rs:41-55`, `R/task/archive.rs:56-68`). Swift keeps the edge, so `undeleteTask` makes the dependents blocked again.
  - Plan §3.3 rules 2 and 3 give this result.

This behavior agrees with the plan:

- `dependsOn` is the union of edges and markers.
- `updateTask(dependsOn:)` removes the edges and the URLs that the new list drops.
- A dependency on the task itself is refused.
- The done column is the column with the highest `order`. Two columns with the same order sort by slug.
- A tombstoned target is ignored.
- An unknown target blocks.
- A cycle in one board from a merge blocks each task in the cycle.

---

## 2. Next task

Path: `S/GraphQL/QueryResolvers.swift:329-332` → `S/GraphQL/TaskSelection.swift:46-54` → `S/Derived/Readiness.swift:258-272`.

| Step | Swift | Rust `R/task/next.rs` | Plan |
|---|---|---|---|
| Candidates | READY tasks: live, not in the terminal column, no blocking dependency. The filter also applies. | Not terminal, ready, filter (:52-70) | Same as Swift |
| Column sort | `(order, slug)`. A task with no live column shows in the first column. | Sort by `order` (:105-107). Two columns with the same `order` keep the list order, which can change from one load to the next. | `(order, slug)` |
| Order in a column | Ordinal, then ULID | Ordinal. A tie keeps the list order. | Ordinal. §7.3 names the ULID tie-break. |
| Priority tier | Not used. This is correct, because the tiers come from the same order. | none | Not asked for |
| Unknown dependency | Blocks | Blocks | Blocks |
| Tombstoned dependency | Ignored | Not blocked. Delete and archive remove the edge (`R/task/delete.rs:41-55`). An id that goes missing for a different reason blocks (`R/task_helpers.rs:142-151`, through `R/task/next.rs:117`). | Ignored |
| Dependency on another board | Done only when the target is in the terminal column of a loaded board | n/a | §6.6 |
| Cycle in one board | Each task blocked | Not handled | Each task blocked |
| Cycle across boards | **Not blocked (X8)** | n/a | Each task blocked |
| Nothing ready | `null` | `null` | `null` |

In one board, the review found no case where Swift returns a blocked task, skips a ready task, or uses an order that is different from the plan.

**Performance.** For each task, `isReady` walks the graph again for each done dependency (`S/Derived/Readiness.swift:147`), and nothing keeps the result. This can be slow on a large board.

**Missing tests for `nextTask`:**

- The only dependency is tombstoned.
- A cycle in one board, and a cycle across boards.
- A dependency on another board that is done, not done, or on a board that is not found. The current tests check `ready`, not `nextTask`.
- Two tasks with the same ordinal.
- Two columns with the same `order`.
- A task in a tombstoned column.
- All tasks are blocked.
- A board with one column.
- A task with CONFLICT.
- The filters `#READY`, `#BLOCKED`, and `^<blocked id>`.

---

## 3. Virtual tags

Swift: `S/Derived/VirtualTags.swift`. Rust: `R/virtual_tags.rs`.

| Tag | Plan | Swift | Rust | Divergence |
|---|---|---|---|---|
| READY | live, not done, all dependencies done | :87-88 | :197-250 | Rust has no tombstones. Delete and archive remove the edge, so the task is not blocked. Swift ignores the tombstone (intended). The result is the same, but undelete differs (D4). |
| BLOCKED | live, at least one dependency not done | :89-90 | :308-361 | The same as READY for a tombstoned dependency. A done task can be BLOCKED in both. |
| BLOCKING | live, not done, some live task depends on it | :91-92 | :252-306 | A done dependent counts in both (Q4). Swift does not count dependents on other boards (X1). |
| CONFLICT | body has a conflict block | :93-94 | none | New |
| DELETED | tombstone, hidden unless the filter names it | :95-96 | none (Rust has archive) | New |
| DONE | live, in the terminal column | :97-98 | none (Rust has `excludeDone`) | New |
| HIGH / MEDIUM / LOW | the third of the open tasks, in board order | `S/Derived/PriorityTier.swift:28-30` | none | New |

- **Reserved names.** A real tag cannot have a virtual tag name, in any case. In Rust, a real tag `ready` also matched `#READY`. In Swift, `#ready` matches only the virtual tag. This agrees with the plan.
- **Ready and done.** A done task is not READY as a tag, but the `ready` Boolean and `summary.ready` count it as ready. Rust does the same. Thus `summary.ready` is not equal to the count of `#READY`.
- **Column states.** There are no virtual tags for each column state (TODO or DOING) in Rust or in the plan. The `%column` filter atom does this job.
- **Metadata that Swift does not have (Q19).** Rust has a color, a description, and commands for each tag:
  - READY `0e8a16`
  - BLOCKING `d73a4a`, with `show_dependents` (not needed after Q1)
  - BLOCKED `e36209`, with `show_blockers`
- **Bug.** The doc comment `S/Derived/VirtualTags.swift:7-8` says "case-sensitive", but the match does not use case (:51-57). The test `slugIsCaseSensitive` tests only `rawValue`. The test `virtualTagCaseInsensitive` (`T/Filter/FilterEvaluatorTests.swift:285`) shows that the match ignores case, so the doc comment is wrong.
- **Missing tests:**
  - BLOCKING with a dependent on another board (not needed after Q1).
  - BLOCKING with only a done dependent: only implicit in `T/Filter/FilterEvaluatorTests.swift:274` (not needed after Q1).
  - A self-dependency on an open task: the virtual tag BLOCKED (D2). The BLOCKING part is not needed after Q1. `selfDependencyBlocks` (`T/Derived/ReadinessTests.swift:201`) checks only the blockers, on a done task.
  - A tombstone with CONFLICT.
  - The priority tags on a board with no live column.

---

## 4. Parameter names and synonyms

The goal: each argument and each input field has **one canonical name**, plus synonyms, so that an agent that is "close enough" gets a working call.

**Principle from the user: be VERY FORGIVING.** An agent that calls the tool must get the best chance of success. This applies to all inputs, not only to names: names, value shapes, refs, and the values that Rust accepts. When Swift can find one clear meaning, it does the work and does not give an error. Swift gives an error only when the input has two meanings, or no meaning, or when the work is not safe (for example, Q6). Section 14 lists the decisions to check against this principle.

**Rule from the user: be forgiving on synonyms.** The tables in 4.2 and 4.3 are the minimum, not the full list. When a name that an agent can send has only one possible meaning in that position, accept it. Refuse a name only when it can mean two different fields (`AMBIGUOUS_NAME`) or when it means no field.

- **Connection `nodes` (from the "very forgiving" principle).** Each connection type, for example `TaskConnection`, also has `nodes`: the list of the edge nodes. Agents often send `{ nodes { … } }` in place of `{ edges { node { … } } }`.

The matcher (`S/GraphQL/NameMatcher.swift`, `S/GraphQL/NameRewrite.swift`, and the alias table at `S/GraphQL/Schema.swift:1002-1013`) tries these steps in this order:

1. Exact match.
2. Case and style fold (camelCase, snake_case).
3. Singular or plural.
4. Word order and verb synonyms (mutations only).
5. Alias table.
6. One changed, added, or removed letter, for names of 4 or more letters (`S/GraphQL/NameMatcher.swift:132-134,299-311`).

When two or more names match at the same step, the matcher gives `AMBIGUOUS_NAME`. Most Rust keys work. In table 4.2, 11 different Rust MCP names fail. Some of them (`column`, `task`, `task_id`) fail in more than one position. N3, N4, and N5 add more names that fail. `task_id` goes to the wrong field on `updateComment` and `deleteComment`, or gives a duplicate `id`. `update tag {id, name}` runs but has a different effect.

### 4.1 Gaps in the mechanism

- **N1 (B, a gap in the plan). The names in `variables` are not changed (Q8).**
  - The rewrite changes only the document text (`S/GraphQL/NameRewrite.swift:450-498`). `variables` go to the engine with no change (`S/GraphQL/Schema.swift:1093-1101,1216-1221`).
  - When a script sends a whole `input` object as a variable (`addTask(input: $input)`), no alias and no fold applies to the names in it. Scalar variables in a literal `input` (the code-mode example, plan.md:1011-1014) are not affected.
- **N2 (A). The alias table is global, not for each field (Q9).**
  - Plan §4.5 says that the aliases are "next to each field".
  - The global entry `task_id → id` sends the task ref to the comment `id` on `updateComment` and `deleteComment`. The result is a duplicate `id` (the call fails) or a call on the wrong node. Rust has a rule that prevents this (`R/parse/mod.rs:186-219`).
- **N3 (A/B). There are no query verbs at the root (Q10).**
  - `getTask`, `listTasks`, `getBoard`, `listColumns`, `search`, and `next` all fail. Step 4 applies only to mutations.
- **N4 (C). `createBoard` and `newBoard` fail (Q11).** The plan names this rule (plan.md:365,372: "`create` never maps to `init`"). Q11 reverses the plan rule.
  - The never-list stops `create → init`, and the verb synonyms map `new` to `add` (`S/GraphQL/NameMatcher.swift:50,90`). So `newBoard` gives `addBoard`, which does not exist. Rust maps `create` and `new` to `init` (`R/types/operation.rs:58`).
- **N5 (B). The error message for a name that does not match is weak (Q12).**
  - The message suggests only names with a similar spelling. It does not list the fields of the type.
  - A removed Rust parameter gives a general validation error with no "use X" hint. This applies to `project`, `due`, `scheduled`, `exclude_done`, `page`, `detail`, `include_counts`, `model`, and `attachments` (`R/dispatch.rs:633`). (`avatar` is not a Rust MCP parameter: dispatch reads only `id`, `name`, and `ensure` for `add actor`, `R/dispatch.rs:908-916`.)
- **N6 (B). A list sent as a JSON string is not split (Q13).**
  - Rust accepts `"[\"a\",\"b\"]"` for `tags`, `depends_on`, and `assignees`. In Swift, this text becomes one bad value: one bad tag name for `tags`, one ref that does not resolve for `dependsOn`, and one actor that does not exist for `assignees`.
- **N7. Enum values.** The public schema has no input enum, so the enum code never runs for an agent call. It runs only for the internal `patch` mutation (`S/GraphQL/PatchSchema.swift:71-78,85`) and in tests.

### 4.2 Rust names that fail today

| Mutation or field | Swift name | Rust name that fails | Result |
|---|---|---|---|
| `assignTask`, `unassignTask` | `actor` | `assignee` | FAILS |
| `moveTask` | `before`, `after` | `before_id`, `after_id` | FAILS |
| task operations, `Board.task` | `id` | `task` | FAILS |
| `addTask`, `moveTask` | `column` | `col` | FAILS (3 letters, no alias) |
| column operations | `id` | `column` | FAILS |
| `addComment` | `task` | `task_id`, `taskId` | FAILS |
| `updateComment`, `deleteComment` | `id` | `task_id` | FAILS (duplicate `id`) when `id` is also sent, as Rust does (`R/dispatch.rs:1222`); **WRONG TARGET** when only `task_id` is sent |
| `updateComment`, `deleteComment` | – | `task` | FAILS (unknown field). Rust also accepts `task` here (`R/parse/mod.rs:206`). |
| `renameTag` | `from`, `to` | `update tag {id, name}` | **WRONG EFFECT.** `updateTag` runs and changes only the display name; the slug does not change. Rust renames the tag and the `#old` markers (`R/tag/update.rs:76-98`). Rust keeps the ULID id and changes `tag_name`. See C4. |
| `tasks`, `searchTasks` | `first` | `page_size`, `top_k` | FAILS |
| mutation | `unassignTask` | `remove_assignee` | FAILS (no synonym) |
| `updateTask` | – | `column` | FAILS. Rust ignores this key. Swift refuses the whole call. |

### 4.3 Proposed synonyms for names that agents often send (Q9)

| Agent sends | Where | Map to |
|---|---|---|
| `name`, `subject`, `summary` | task inputs | `title` |
| `notes`, `details`, `message`, `comment`, `text`, `description` | all inputs | `body` |
| `state`, `status`, `lane`, `col`, `columnId`, `column_id`, `to`, `toColumn` | `addTask`, `moveTask` | `column` |
| `before_id`, `beforeId`, `beforeTask` / `after_id`, `afterId`, `afterTask` | `moveTask` | `before` / `after` |
| `assignee`, `actorId`, `actor_id`, `user`, `who` | `assignTask`, `unassignTask` | `actor` |
| `assignTo`, `owner`, `owners` | task inputs | `assignees` |
| `author`, `user` | `addComment` | `actor` |
| `task_id`, `taskId` | `addComment` | `task` (an alias for this type only) |
| `task`, `ref`, `uri`, `key`, `<type>Id`, `<type>_id` | inputs for that node type | `id` |
| `dependencies`, `dependency`, `depends`, `deps`, `blockers`, `prerequisites`, `blockedBy` (Q14) | task inputs | `dependsOn` |
| `labels`, `label` | task inputs | `tags` |
| `tag`, `old`, `oldName` / `name`, `new`, `newName` | `renameTag` | `from` / `to` |
| `top_k`, `topK`, `limit`, `page_size`, `count`, `size` | `tasks`, `searchTasks`, `history` | `first` |
| `cursor` | `tasks` | `after` |
| `transaction`, `txnId`, `txn_id`, `id` | `undoChange`, `redoChange` | `txn` |
| `path`, `board`, `key`, `repo` | `board(id:)` | `id` |
| `getX`, `showX`, `readX`, `fetchX` / `listX`, `findX`, `queryX` / `search` / `next` | root query | singular field / plural field / `searchTasks` / `nextTask` |
| `createBoard`, `newBoard` | mutation | `initBoard` |
| `removeAssignee` | mutation | `unassignTask` |
| `undo` / `redo` | mutation | `undoChange` / `redoChange` |
| `created_at`, `updated_at`, `count`, `total` | selection | `created`, `updated`, `totalCount` |
| `priority`, `prio`, `urgent` | inputs | a move in the column, with a warning (P2) |

### 4.4 Gaps in plan §4.5

The plan:

- does not say that the rewrite applies to `variables`;
- gives its alias examples with no field scope (`task_id → id`, plan.md:366), although it says that the aliases are next to each field (plan.md:373);
- has a never-list rule that blocks `createBoard`;
- has no rule for query verbs at the root;
- does not have `remove_assignee` in its verb list;
- does not list the Rust names that Swift renamed;
- accepts the default "did you mean" message;
- does not say what `blockedBy` does as an input name.

---

## 5. Behavior of GraphQL operations

The schema agrees with the §4.1 sketch and the §4.2 table. Each of the 21 error codes in §4.4 exists and is used.

These are the differences from Rust that the plan does not name (Q16):

- **O1. `addActor(ensure: true)`.**
  - Rust updates the name, the color, and the avatar when they are different. Swift writes nothing (`S/GraphQL/ColumnActorMutations.swift:242-244`).
  - Swift also returns a tombstoned actor as it is, and does not make it live.
  - `AddActor` in Rust updates the name, the color, and the avatar (`R/actor/add.rs:80-101`), but through the MCP tool only the name can change (`R/dispatch.rs:908-916`).
- **O2. `tagTask` and `untagTask` with an empty list.** Rust gives an error. Swift writes nothing. A test records this, but the plan does not.
- **O3. A `before` or `after` ref that names no task.** Rust puts the task at the end of the column. Swift gives `NOT_FOUND`.
- **O4. `null` on a required field.** `null` clears `title` and the column `name`, and they then read as `""`. The same path also clears the actor `name` (`S/GraphQL/ColumnActorMutations.swift:114`) and the tag `name` (`S/GraphQL/TagMutations.swift:53,130-132`). Rust ignores `null` for these fields (Q17).

---

## 6. Graph and identity

- **G1 (A). The resolver accepts a column or actor name, not only the slug.** For example, `In Progress` resolves to `in-progress` (`S/Identity/RefResolver.swift:341-344`). The plan says "the slug" (Q18).
- **G2 (A). `node(id:)` accepts short forms in a fixed type order.** The order is task-or-comment (one step), board, column, actor, tag (`S/Identity/RefResolver.swift:29,33,140-148`). When a column and a tag have the same slug, the column wins. The plan gives no order.
- **G3 (B). A short id that two nodes share.**
  - Rust returns the first task. Swift gives `AMBIGUOUS_ID` (`S/Identity/ShortID.swift:109-112`, `S/Identity/RefResolver.swift:411-424`).
  - Swift checks tasks and comments, live and tombstoned (`S/Identity/RefResolver.swift:399-424`), so a tombstone can make the short id of a live task ambiguous. This also applies to the filter `^id` (Q20).
- **G4 (A). A git failure that is not "no repo" stops the board from opening.**
  - `S/Identity/BoardKey.swift:198-201,242-245` throws `gitFailed`. The plan says that a board always opens, with the `local/` fallback.
- **G5 (B). The actor `avatar` and the board `model` are removed.** §2.2 does not name them (Q19).
- **G6 (B). No terminal column on a board with no live column.** Rust falls back to `"done"`. Swift then treats no task as done. The impact is low.
- **G7 (B). An ordinal text with an odd number of characters gives `INVALID_ORDINAL`.** Rust ignores the last digit. There is no effect at replay.
- **G8 (B). Rust `transfer_task` (move or copy a task to a different board) has no Swift equivalent.** The plan does not remove it (Q21).

The six node types, the edges, the URI and local-ref forms, the slug rules, the mint rule, and the ordinal algorithm agree with the plan. The ordinal code gives the same bytes as the Rust crate `fractional_index` 2.0.2.

---

## 7. Storage and undo

- **S1 (A/B). Swift log files use the same paths as the Rust changelog files (Q6).**
  - Rust keeps a `.jsonl` changelog next to each entity (`swissarmyhammer-entity/src/io.rs:193-199`). Examples: `.kanban/columns/todo.jsonl` and `.kanban/tasks/<ULID>.jsonl`. These are the Swift log paths of §5.2.
  - Plan §12 item 11 says that the old Rust files are `.yaml` or `.md` and are ignored. This is not correct.
  - On a Rust board, these things occur:
    - Swift reads each Rust line, fails, and logs a warning for each line.
    - The auto-init of Swift appends its events into Rust files.
    - A Rust tool that runs at the same time appends to the same files, and it does not take the lock.
  - This repo has a Rust `.kanban`.
  - The board log is different: `boards/board.jsonl` in Rust, `board.jsonl` in Swift. Thus the locator (plan §12 item 13) does not see a Rust board as enabled, and Swift auto-inits on it.
  - Plan §2.2 ("Diff-patch changelog") already shows that Rust has a changelog. Thus §12 item 11 also disagrees with §2.2.
- **S2 (A). The `.gitattributes` and `.gitignore` rules are not added to existing boards (Q22).**
  - `S/Events/EventLog.swift:137-150` writes these files only when they do not exist.
  - A Rust board can have `**/*.jsonl merge=kanban-jsonl` (the `swissarmyhammer/.kanban` board has it), and its `.gitignore` has no `.lock` line (both repos). Thus git does not use the `union` merge for the Swift logs, and git does not ignore `.lock`.
- **S3 (A). Event ids are in order inside one call, but not from one call to the next.**
  - Each call starts from a new random ULID (`S/Tool/Commit.swift:31-37,62-66`).
  - Two calls in the same millisecond, or a clock that moves back, can put a later `set` before an earlier one. They can also put an undo before its target.
- **S4 (A). One bad property makes replay drop the whole line.**
  - A value with the wrong kind makes the decode throw, and `S/Events/Replay.swift:143-150` drops the full line.
  - The plan says that replay never refuses a log, and that a schema change needs no upgrade step.
- **S5 (A). "All or nothing" covers only errors that the code catches, not a crash (Q23).**
  - The code appends in place, with no fsync. A crash between two files keeps part of a transaction.
- **S6 (B). The lock waits with no time limit (Q24).**
  - `LockedFile.waitForLock` in `S/Events/BoardLock.swift` waits for `flock(LOCK_EX)` with no time limit. A process that holds the lock and stops responding makes each Swift mutation stop responding too.
  - The wait blocks no thread of the Swift cooperative pool (task ^vm0j67z). `EventLog.lock()` and `EventLog.lock(sortedByKey:)` are async. They try `flock(LOCK_EX | LOCK_NB)` first. When the lock is busy, a thread of its own (`Thread.detachNewThread`) waits with `flock(LOCK_EX)` and resumes the caller. Thus many commits that wait for one lock cannot take all pool threads and stop the commit that holds the lock. The lock order of `lockOrder(of:)` does not change.
  - A cancel of the waiting task does not stop the wait. The thread always resumes the caller, and the caller gets the lock and releases it. Thus a cancel does not leak the lock.
  - Rust defines `lock()` with `try_lock` and `LockBusy` on the same `.kanban/.lock` file (`R/context.rs:690-708`). But only tests call it, so the Rust mutations take no lock.
- **S7 (A). The watcher can miss files when a tool moves a whole directory.** FSEvents can report only the directory.
- **S8 (A). The `boards` list cannot name a second copy of the same repo.** An undo reverses only one copy. See also X5.

---

## 8. Tags, filter, and search

- **F1 (A/B). The `^` filter does not match by the slug of the task title (Q25).**
  - Rust matches `^fix-login-bug` (`R/task_helpers.rs:871-883`). Swift accepts only ULID forms.
  - Rust keeps only one task for each title slug (`build_slug_index`, `R/task_helpers.rs:750-761`). When two tasks have the same title slug, the last task wins.
  - Plan §6.3 says that "a filter that works on the Rust tool must give the same result". The plan is not consistent here.
- **F2 (A). The plan allows `^^short` in a filter, but the grammar refuses it (Q25).** Rust also refuses it.
- **F3 (A). A shared short id in `^id` gives `AMBIGUOUS_ID` (Q20).** The plan says that a value that names nothing gives an empty result. Rust matches each task whose ULID has that short id, and the tasks that depend on one of them (`R/task_helpers.rs:818-824`).
- **F4 (A). The parser does not use the structure that the plan gives.**
  - The code uses hand loops, not `Many`, because `Many` and `OneOf` catch the errors of their parts. An error after an operator then loses its position (`S/Filter/FilterParser.swift:19-23`).
  - The code does not use `Lazy`, because `Lazy` is deprecated and not `Sendable` (`:152-154`).
  - A parse that succeeds gives the same result. The error positions are better than with `Many`. Update the plan.
- **F5 (B). A tag marker continues through `_` (Q26).**
  - In Swift, `#needs_review` gives the tag `needs-review`. Rust stops at `_` and gives `needs`.
- **F6 (B). A tag that a marker creates gets a lowercase name (Q26).**
  - In Swift, `#Bug` gives the name `bug`. Rust keeps the case.
- **F7 (B). A tag slug joins runs of `-` and removes a `-` at the end.**
  - `#a--b` gives `a-b`. Rust keeps `a--b`.
- **F8 (B). The `#`, `@`, and `%` values become slugs before the match.** Thus `@claude_code` matches `claude-code`. Swift finds more matches than Rust.
- **F9 (B). Tag order.** Rust sorts the tags. Swift gives the edges first, then the markers in text order.
- **F10 (B). Line breaks.** Swift also breaks lines at a lone `\r`, U+2028, U+2029, and U+0085. Rust breaks only at `\n`.
- **F11 (B). The position of a filter error counts characters. Rust counts bytes.** The error is now `INVALID_QUERY` of the registry (§41); the unit stays.
- **F12 (B). Removed fields (Q19).**
  - The board summary does not have `total_actors`, or `task_count` and `ready_count` for each column.
  - `Progress` has `fraction`, not `percent`.

These items agree with Rust: the auto color (the same FNV-1a hash and palette), the checklist count, the fence, heading, and inline-code rules for tag markers, and the precedence of the filter grammar.

---

## 8a. The tool, the public API, the package layout, and the tests (§7–§11)

- **The public API agrees with §7.2.** It has `KanbanGraph.init(root:actor:locator:embedder:)`, `execute`, `subscribe`, `close`, `schemaSDL`, and `KanbanTool.init(graph:)`.
- **The tests that §7, §9, §10, and §11 ask for are present.** These include:
  - the `anyOf` schema;
  - code mode with an object and with `JSON.stringify`;
  - the Qwen integration test (removed later, §47);
  - the serial gate;
  - the shuffle and replay property test;
  - 2000 files with the peak worker count;
  - the subscription union rewrite;
  - `SUBSCRIPTION_NOT_IN_TOOL`;
  - moving a repo;
  - two copies of one repo;
  - the undo scope;
  - unknown and new properties.

  The other missing tests are the tests that sections 1–3 list.
- **§8 layout (A).** The code has more files than the plan lists. None of them conflicts with the plan. The plan does not list:
  - `CrossRepo/RelatedBoards.swift`
  - five `Observe/Change*.swift` files
  - `Tool/Commit.swift`
  - `Log.swift`
  - other helper files in `Identity/`, `Derived/`, `Events/`, `Filter/`, `Undo/`, and `GraphQL/`
  - `Model/Node.swift` and `Body/BodyLines.swift`
  - the `IntegrationTests/` package

  Update §8 to list them.
- **§5.4 step 2 (A).** Related boards load on each call, also when the call does not read them. See R9 and X9.
- **Board location agrees with Rust.** Both use `<working dir>/.kanban`. For the current board, neither searches the parent directories. (The Swift locator does scan the parent directory of the repo for related boards, plan §12 item 13.)

---

## 9. Intended differences that the plan names (C)

For completeness only. These need no decision.

- **Interface:** GraphQL replaces the `verb noun` parser. `create` and `new` map to `add`, but `createBoard` and `newBoard` map to `initBoard` (Q11). Cursor paging replaces page numbers.
- **Removed:** projects, perspectives, attachments, archive (now `delete`/`undelete`), `due`, `scheduled`, and the `tag`, `assignee`, `column`, and `excludeDone` list parameters.
- **Identity:** tag ids are slugs, and all slugs are lowercase. Comments are full nodes. The URI form is `kanban://<board-key>/<type>/<id>`. `board` is a reserved slug.
- **Tombstones:** a delete makes a tombstone, with no cascade. A dependency on a tombstone is ignored.
- **Tags:** a rename makes a redirect. Tags come from edges plus markers. A task URL in the body is a dependency.
- **Readiness:** a cycle is refused when written. In a merged cycle, each task is blocked.
- **New items:** the virtual tags CONFLICT, DELETED, DONE, HIGH, MEDIUM, and LOW, and the `INVALID_ORDINAL` and `CONFLICTING_PLACEMENT` errors.
- **Filter:** `$project` is removed. `%column`, `~type`, and URL atoms are added.
- **Search:** it uses `MetadataSearcher`. Done tasks are hits.
- **Storage:** an event log with union merge, unified diffs for body edits, and an undo from `undoes` with no stored stack. GraphQL subscriptions replace the Rust watcher and change events, and an FSEvents watcher with signatures keeps the graph live. Locks for each board, `BOARD_BUSY`, and the rollback of a failed commit by an appended abort record are new.

---

## 10. Questions for you

All 26 questions have a decision. Section 11 lists the changes to the code and to the plan that the decisions cause.

### Dependencies between boards

**Q1. How does a board find the tasks on other boards that depend on its tasks (BLOCKING and `blocks`)?** (X1)

**DECIDED:** We do not need dependencies in two directions. Keep only `dependsOn` and `blockedBy`. Remove the `blocks` field and the BLOCKING virtual tag from the plan and the code, in one board and across boards.

- Reason: BLOCKING is for a human who wants to make less work. An agent does the blockers until they are done. It does not need the reverse view.
- Result: X1 is no longer a problem. The "BLOCKING" rows and tests in sections 1–3 do not apply. The change is in section 11.

**Q2. How do we show a dependency that cannot resolve?** (X2)

**DECIDED:** Add the field `Task.unresolvedDependsOn: [ID!]!`. It lists each `dependsOn` target that no loaded board has, as a URI. `blockedBy` stays `[Task!]!`. A target that cannot resolve still blocks the task (§3.3 rule 4).

**Q3. Do we check a URI to a different board when it is written?** (X3)

**DECIDED:**

- The board is found and the task is missing: give `NOT_FOUND`. **REPLACED by P3:** accept the URI, show it in `unresolvedDependsOn`, and give a warning.
- The board is not found: accept the URI, because the repo can be absent on this machine. `unresolvedDependsOn` (Q2) then shows it.

**Q4. Does a done dependent keep a task BLOCKING?** **NOT NEEDED:** Q1 removes BLOCKING.

**Q5. Is a task URL in a code block, inline code, or a heading a dependency?** (D1) **DECIDED:** No. Use the same rule as for tag markers: skip task URLs in fenced code blocks, inline code, and headings.

**Q6. How does Swift live next to an existing Rust `.kanban` board?** (S1) This is a large risk.

**DECIDED (final, replaces the first decision and C2, E2, E3):** Swift does not delete, import, or change a Rust board. The user must remove the Rust board (or ask Claude to delete it). Swift only finds it and reports it.

- When a `.kanban/` contains Rust files, Swift does not open it and does not write to it. The error says: "There is an incompatible board at `<path>/.kanban`. Remove it, then try again."
- Swift stops early: the check runs before any read or write. Swift does not try to continue around the board.
- This applies to every `.kanban/` that Swift opens: the current board and each related board. Swift never makes a new board in a `.kanban/` that has Rust files. (This is an exception to Q7: an incompatible related board stops the call, and does not give only a warning.)
- **DECIDED (user, option B, ^nxrqcgn): `Query.boards` does not stop at an incompatible related board.** The scan of `boards` looks in the parent folder of the repo, and many sibling repos still have a Rust `.kanban/`. Thus a stop would make `boards` fail in normal use.
  - `boards` does not load the incompatible copy: the load stops at the check of `.kanban/`, before it reads a file. The list does not show the copy.
  - The call continues. The response has one warning with the code `INCOMPATIBLE_BOARD`, the same code as the error (EXTRAS-9 rule 8). The warning names the key and the `.kanban/` directory of the copy, and tells the user to remove the board.
  - Only a call that names that board stops with `INCOMPATIBLE_BOARD`: a board ref, the `board` field of a mutation, or a dependency on a task of that board. When one call lists the board and also names it, the call stops.
- How Swift finds a Rust board: `.kanban/` contains a Rust-only path, for example `boards/`, `*.yaml` or `*.md` entity files, `perspectives/`, `views/`, `projects/`, `.gitconfig`, `search-cache.sqlite3`, `undo_stack.yaml`, or `mcp*.log`.
- There is no git check and no check for a running Rust server.
- The plan must change §12 item 11. It says now that Rust files are ignored.

**Q7. When a related board cannot be read, do the call and the change feed continue?** (X9, X12)

**DECIDED:** Yes.

- The call continues. Each dependency on that board counts as not done and shows in `unresolvedDependsOn` (Q2).
- The response has a warning that names the board.
- The change feed keeps sending the changes of the boards that load.

### Parameter names

**Q8. Does the name rewrite also apply to the names in `variables`?** This includes nested objects and arrays. **DECIDED (default, the user has no preference):** Yes, at all depths. This follows the goal "close enough just works". The input type of each variable gives the target type.

**Q9. Do we use aliases for each input type, and do we accept the synonym table in 4.3?** **DECIDED:** Yes. Use a global table for names that are safe everywhere, and a table for each input type for names like `task_id`. Use the synonym table in 4.3.

**Q10. Do we add query verbs at the root?** These are `get`, `show`, `read`, and `fetch` (singular field), `list`, `find`, and `query` (plural field), `search` (`searchTasks`), and `next` (`nextTask`). **DECIDED:** Yes.

**Q11. Do `createBoard` and `newBoard` map to `initBoard`?** There is no `addBoard`, so there is no conflict. **DECIDED:** Yes.

**Q12. When no name matches, does the error list the canonical field names of the type, and does each removed Rust parameter get a "removed, use X" message?** **DECIDED:** Yes.

**Q13. Do we split a JSON array that is sent as a string for the list fields?** **DECIDED:** Yes, as Rust does. **REVERSED (2026-12-09, the user's ruling "Merge; strict values too"; §49):** a JSON array in one string is one item, not a list.

**Q14. Is `blockedBy` as an input name a synonym for `dependsOn`, or is it an error?** **DECIDED:** It is a synonym for `dependsOn`, because the agent means a dependency.

**Q15. What do we do with `priority` in an input?** Priority comes from the task order. **DECIDED:** Give an error that says "use `moveTask` with `before`/`after`, or filter with `#HIGH`".

### Operation behavior

**Q16. Which Rust behaviors do we keep?** (O1–O3)

**DECIDED:**

- `addActor(ensure: true)` updates the name, the color, and the `avatar` (Q19) when they are different, and makes a deleted actor live again. Rust also updates the avatar (`R/actor/add.rs:80-101`).
- `tagTask` and `untagTask` with an empty list write nothing and return the task. There is no error.
- An unknown `before` or `after` ref gives `NOT_FOUND`. **REPLACED by P1:** the task goes to the end of the column, with a warning.

**Q17. What does `null` on `title` or a column `name` do?** **DECIDED:** Ignore it, as Rust does. `null` on a required text field means "no change". The call works, and the field keeps its value.

**Q18. Can a column or actor ref be the display name, not only the slug?** (G1) **DECIDED:** Yes. Keep the current code, and write the rule in plan §3.2.

**Q19. Do we add back these Rust fields?**

- The actor `avatar`.
- The board `model`.
- The summary values `total_actors`, `task_count`, and `ready_count`.
- `percent` in `Progress`.
- The color and the description of each virtual tag.

**DECIDED:** Add all of them back.

- The actor `avatar` and the board `model`.
- `total_actors` in the board summary, and `task_count` and `ready_count` for each column.
- `percent` in `Progress`, next to `fraction`.
- A color and a description for each virtual tag (BLOCKING is removed by Q1).

**Q20. What does a short id that two nodes share give?** (G3, F3)

**DECIDED:** Use the first match, as Rust does. There is no `AMBIGUOUS_ID` for a 7-character short id.

- To make "first" the same each time (Rust uses list order, which can change): a live node comes before a tombstone, then the lowest ULID. (Proposal, accepted in section 11.)
- This applies to mutations and queries. In a filter, `^short` matches each task with that short id, as Rust does.
- A ULID prefix that matches more than one ULID still gives `AMBIGUOUS_ID`. Rust finds the ambiguity (`R/types/short_id.rs:123-127`), but the mutation path changes it to `TaskNotFound` (`R/dispatch.rs:126-130`). Rust has no error code for an ambiguous id.

**Q21. Do we need a move or copy of a task to a different board (Rust `transfer_task`)?** (G8) **DECIDED:** Add it now.

- Add `moveTask(board:)` to move a task to a different board, and a `copyTask` mutation to copy a task to a different board.
- In the new task, a local ref becomes a full URI, so that the dependencies on the old board still resolve.
- Tags that the target board does not have are dropped, as in Rust (`R/cross_board.rs:212-230`). Rust keeps the assignees with no check (`:196-210`). E6 decided: Swift keeps all tags and makes each missing tag on the target board.
- A move tombstones the old task. E6 decided: the old task body gets a line that points to the new URI, so that dependents on the old board can find it.
- **Assignees after a move or a copy. DECIDED: option A** (task ^x020t0g). The rule above stays: the new task stores each assignee of the old board as the full URI `kanban://<old key>/actor/<slug>`. The transfer makes no actor on the target board. (Option B, which makes each missing actor on the target board as E6 does for tags, is not done, because it changes this rule.)
  - `Task.assignees` reads an assignee URI of a different board from the related board, in the same way as `dependsOn` reads a cross-board ref. The engine loads the board of each such URI (the requests of the cross-board refs). The actor shows with its own URI, its name, and its other fields. A tombstoned actor does not show.
  - The `@<slug>` filter matches a task whose assignee URI names an actor of a different board when the slug of the actor, or the slug of its name, is the slug of the value. `@<full actor URI>` of a different board matches each task with that assignee URI.
  - Forgiving: when the board of the actor cannot be read, the call continues with the BOARD_UNREADABLE warning (Q7). `Task.assignees` then leaves out that actor, and the `@<slug>` filter matches by the slug in the URI.
  - Change feed (task ^t3fzn6q): when a transaction of the board of the actor patches that actor (for example a rename, a delete, or an undelete), the change feed of the board of the task sends an update for each live task with that assignee URI, in the change of that transaction. The update comes also when no field value of the task changed (a rename keeps the actor id), so a subscriber reads the new values with `NodeUpdate.node`. A delete or an undelete also gives the `assignees` field change. This is the same path as the updates across boards for `blockedBy` and `ready` (plan.md §6.7).
- **Comments after a move. DECIDED: option A** (task ^yf3bpss). Keep the current behavior. A move does not copy the comments. Each comment stays on the old task (the tombstone): the comment stays live, and its `task` edge stays the old task. The new task has no comments. The line with the new URI in the body of the old task connects the two tasks. (Option B, which copies each comment to the new task in the same transaction, is not done.)
  - `Task.comments` of a tombstoned task gives an empty list (`S/Derived/BrokenMergeDisplay.swift`). Thus after a move, `Task.comments` of the old task is empty. To read a comment, use `Query.node` with the URI of the comment. `Comment.task` gives the old task. Test: `T/CrossRepo/CrossRepoTransferTests.swift` (`moveKeepsCommentsOnOldTask`).
  - One `undo` of the move makes the old task live again. Then `Task.comments` of the old task gives the comments again.
  - A copy also does not copy the comments. The old task stays live, with its comments.

### Storage and safety

**Q22. Do we add the missing `.gitattributes` and `.gitignore` lines to an existing board?** (S2) **NOT DONE (K10, section 15).** First decision, history only: Fix the lines. Add each missing Swift line. Replace a line that gives `*.jsonl` a different merge driver (for example the Rust `**/*.jsonl merge=kanban-jsonl`). Keep all other lines.

**Q23. Do we need crash safety (fsync, or a check at load) for transactions on many files?** (S5) **DECIDED:** Fix now.

- Call fsync on each log file after the appends of a transaction.
- At load, find each transaction (`txn`) that is not complete in all its files, and do not apply its events. Each event line of a transaction records the required field `files`: the local refs of all the log files that the transaction writes in this board, for example `"files": ["task/01M5…", "column/todo"]` (§43).
  - The load applies a transaction only when each named ref has a line with that `txn`. A file that the list does not name cannot make a transaction complete.
  - The hold warning names the missing refs of each held transaction.
  - The list is on each line of the transaction, so a union merge cannot lose it.
  - A line with no `files` list does not decode, and the read skips it as a bad line (plan §5.3).
  - Reason: the list tells which file is missing, and a line in a file that the list does not name cannot fill it.
  - Lines that a `collectBoards` call merges from a source keep their own `txn` and their own list. The list of the collect transaction names only the files that hold its new lines (the `collected` events and the link repairs). The merged lines are not part of the collect transaction.
  - **Changed (2026-10-22):** each line that a `collectBoards` call copies into the target also gets the field `copiedBy` with the `txn` of the collect. The line keeps its own `txn` and its own list, so this check treats it as before. When the collect fails, its abort record (plan §5.4 step 5.5) drops each event of the collect transaction and each line whose `copiedBy` names it, so a failed collect leaves no copied event in the target, and the source keeps its `.kanban/`. A retry has a new `txn`, so its copies apply. The order of the lines in a file does not matter. The read removes `copiedBy` from each line that it keeps, so the dedup of an event that two lines hold is unchanged. The check at load does not read `copiedBy`: when an abort record cannot be written, a copy whose own transaction is complete applies, and a retry of the collect dedups it by event.

**Q24. Does the lock have a time limit that gives `BOARD_BUSY`?** (S6) **DECIDED:** No. Keep the current behavior: the lock waits with no time limit.

### Filter and tags

**Q25. Do we support `^<title-slug>` (as Rust does) and `^^short` in a filter?** (F1, F2) **DECIDED:** Support both. Accept `^<title-slug>`, as Rust does, and `^^short`.

**Q26. Do we keep these tag rules?**

- A marker continues through `_` (F5).
- A tag that a marker creates gets a lowercase name (F6).

**DECIDED:** Keep both Swift rules, and write them in the plan. A marker continues through `_`, and a tag that a marker creates gets a lowercase name.

---

## 11. Bugs that need no decision, and changes from decisions

**Note from the user: `plan.md` will not be updated.** Each "Change the plan" line in this section is for information only. It shows where the plan and the code now differ. This file, not `plan.md`, records the decided behavior.

Changes from decisions:

- Q1: remove the `blocks` field and the BLOCKING virtual tag.
  - Change the code: `S/Derived/Readiness.swift:36,65,129,221-229` (the stored `dependents`), `S/Derived/VirtualTags.swift:17,91-92`, `S/GraphQL/QueryResolvers.swift:539-541`, `S/Observe/ChangeBuilder.swift:419` (`("blocks", ...)`), and `S/GraphQL/Schema.swift`. Fix the doc comments at `S/Derived/Readiness.swift:3,125` and `S/Derived/VirtualTags.swift:73`.
  - Change the tests: the BLOCKING and `blocks` tests, and also `T/Observe/ChangeBuilderTests.swift`, `T/GraphQL/NodeQueryTests.swift`, and `T/CrossRepo/CrossRepoReadTests.swift`, which use these fields.
  - Change the plan: §3.1, §4.1, §5.3 step 4, §6, §6.3, and §10 item 8. (Information only: `plan.md` will not be updated.)
  - Then BLOCKING is not a reserved tag name (C1).
- C1: `#BLOCKING` is an ordinary tag filter.
  - No code change in Swift other than Q1.
  - Change the skills: remove `#BLOCKING` and the word BLOCKING from `../swissarmyhammer/builtin/skills/kanban/SKILL.md:81` and `../swissarmyhammer/builtin/skills/finish/SKILL.md:58`. Plan §12 item 29 says that the skills are in `../skills`, but that repo has no kanban or finish skill. Change plan item 29 to name the correct repo.
  - Change the plan: §6.3. It says that a Rust filter gives the same result in Swift. Add: except `#BLOCKING`.
- Q2: add `Task.unresolvedDependsOn: [ID!]!`.
  - Change the code: `S/GraphQL/QueryResolvers.swift:512-536` and `S/GraphQL/Schema.swift`. Add tests for a typo in a URI, a missing repo, and a missing task on a loaded board.
  - Change the plan: §3.1 and §4.1.
- Q3 (changed by P3): check a `dependsOn` URI to a different board when it is written. A missing task on a found board does not fail the call: store the URI, and give a warning.
  - Change the code: `S/Identity/RefResolver.swift:303-312` (`remoteRef`) and `S/GraphQL/TaskMutations.swift:198-200`. Also check the task URLs in a body (markers). Add tests for both cases.
  - Change the plan: §6.6.
- Q5: dependency markers skip fenced code blocks, inline code, and headings.
  - Change the code: `S/Derived/DependencyMarkers.swift:32-36,65-93`. Use the same skip logic as `S/Tags/TagMarkers.swift:88-98,121-156`. The removal of a URL by `updateTask(dependsOn:)` must use the same rule. Add tests.
  - Change the plan: §6.1.
- Q6: find a Rust board and report it. Do not delete or change it.
  - Change the code: add one Rust-board check (the path list in Q6) before the first read, in `loadSession` (`S/Tool/KanbanGraph.swift:562`), so that it covers the current board and related boards (`loadRelatedBoard`, `:761-775`). Also check before Swift makes a new board (plan.md:814, and `prepareDirectory` in `S/Events/EventLog.swift:137-150`).
  - Add a new error code, for example `INCOMPATIBLE_BOARD`. The message: "There is an incompatible board at `<path>/.kanban`. Remove it, then try again."
  - Any `.kanban/` with Rust files (the current board or a related board): give the error before any read or write, and change no file.
  - Add tests: a Rust board as the current board gives the error and changes no file; a related Rust board gives the error; Swift does not make a new board in a `.kanban/` with Rust files.
  - Change the plan: §2.2, §4.4 (the new error code; the list has 21 codes now), §5.2, and §12 item 11.
- Q7: a related board that cannot be read does not stop the call or the change feed.
  - Change the code: `S/Tool/KanbanGraph.swift:761-775` (`loadRelatedBoard`) and `:433-446` (`publishLiveChanges`), and `S/Tool/Commit.swift:409-410`. Catch the error for each board, mark the board as not loadable, and add a warning to the response.
  - Add tests: a related board with no read permission; a related board with a broken log; a subscriber that still gets changes of the current board.
  - Change the plan: §6.6 and §6.7.
- Q8–Q15: parameter names.
  - Change the code: `S/GraphQL/NameRewrite.swift`, `S/GraphQL/NameMatcher.swift`, and the alias table at `S/GraphQL/Schema.swift:1002-1013`.
    - Q8: rewrite the keys in `variables` at all depths, by the input type of each variable.
    - Q9: move the aliases to a table for each input type. Keep a global table only for names that are safe everywhere. Add the synonyms in 4.3. Remove the global `task_id → id`. Also move the global aliases `assignee → assignees` and `status` (`S/GraphQL/Schema.swift:1008-1009`) to the tables for each input type. On `assignTask` and `unassignTask`, `assignee` maps to `actor` (4.3), so a global alias gives `AMBIGUOUS_NAME` or a wrong target.
    - Q10: add the root query verbs.
    - Q11: map `createBoard` and `newBoard` to `initBoard`.
    - Q12 (changed by P4): when no name matches, list the canonical fields of the type. Ignore each removed Rust parameter, and give a "removed, use X" warning.
    - Q13: split a JSON array in a string for list fields. (Reversed by §49.)
    - Q14: add `blockedBy` as a synonym for `dependsOn` on input types.
    - Q15 (replaced by P2 and K15): `priority`, `prio`, and `urgent` move the task in its column by the fixed value table in K15 (section 15), with a warning. A bare number or an unknown value makes no move.
  - Add tests: each row of the tables in 4.2 and 4.3, in the document text and in `variables`.
  - Change the plan: §4.5.
- Q16: operation behavior.
  - Change the code: `S/GraphQL/ColumnActorMutations.swift:242-244`. With `ensure: true`, update the name, the color, and the `avatar`, and undelete the actor. Add tests.
  - Change the plan: §4.2. Write the three rules of Q16 there, with the third rule from P1 (an unknown `before`/`after` ref puts the task at the end of the column, with a warning).
- Q17: `null` on a required text field (`title`, column `name`) is ignored.
  - Change the code: the update mutations in `S/GraphQL/TaskMutations.swift`, `S/GraphQL/ColumnActorMutations.swift` (column and actor `name`), and `S/GraphQL/TagMutations.swift` (tag `name`). Change the tests `T/Mutations/AddUpdateTaskTests.swift:651-660` and `T/Mutations/ColumnActorTests.swift:382-390`.
  - Change the plan: §4.2, §6, and §11 (the rule "`null` clears a field").
- Q18: no code change. Write in plan §3.2 that a column or actor ref can be the display name.
- Q19: add back the Rust fields.
  - Change the code: `S/Model/ActorNode.swift` and the actor mutations (`avatar`); `S/Model/BoardNode.swift` and `BoardInput` (`model`); `S/Derived/Summary.swift` (`totalActors`, and `taskCount` and `readyCount` for each column); `S/Derived/Progress.swift` (`percent`); `S/Derived/VirtualTags.swift` (color and description); `S/GraphQL/Schema.swift`. Add tests.
  - Change the plan: §4.1 and §6.
- Q20: a short id that two nodes share resolves to the first match.
  - Change the code: the canonical short-id branch of `S/Identity/ShortID.swift:109-112` (keep the prefix branch), `S/Identity/RefResolver.swift:127-129,384-424` (`checkShortIDIsUnique`, `ulidRef`), `S/Filter/FilterEvaluator.swift:322-326` (match all), and `S/GraphQL/Errors.swift:24-26,124,162,264-270` (`sharedShortID`). Fix the doc comments at `S/Filter/FilterEvaluator.swift:7-8`, `S/Observe/ChangeFeed.swift:112`, `S/Observe/ChangeFilter.swift:63`, `S/Observe/ChangeSubscription.swift:44`, and `S/GraphQL/TaskSelection.swift:8,44`. Also fix the doc comments that name `sharedShortID` or `AMBIGUOUS_ID` at `S/Identity/RefResolver.swift:21,36,381-382,409` and `S/Filter/FilterEvaluator.swift:44,95,121,316,320`. Order: live before tombstone, then lowest ULID.
  - Change the tests: `T/Identity/SharedShortIDTests.swift`, `T/Identity/ShortIDTests.swift:134` (`sharedShortIDIsAmbiguous`), and `T/GraphQL/KanbanErrorTests.swift:135-156`.
  - Change the plan: §3.2 and §6.3. In §4.4, keep `AMBIGUOUS_ID` for ULID prefixes and names.
- Q21: add a move and a copy of a task to a different board.
  - Change the code: a `board` field on `moveTask`, and a new `copyTask` mutation in `S/GraphQL/TaskOperationMutations.swift`. Write events on both boards in one transaction, under the locks of both boards. Change local refs to full URIs. Make each missing tag on the target board (E6). A move adds a line to the old task body that points to the new URI (E6).
  - Add tests: move and copy across two repos; dependencies still resolve after a move; dependents on the old board; undo of a move across boards.
  - Assignees (option A, see Q21): `Task.assignees` and the `@` filter read an assignee URI of a different board from the related board. Tests: `T/CrossRepo/CrossRepoTransferTests.swift`. The change feed sends an update for the task when the old board changes the actor (`S/Observe/ChangeBuilder.swift`). Tests: `T/CrossRepo/RemoteAssigneeFeedTests.swift`.
  - Comments (option A, see Q21): no code change. A move keeps each comment on the old task (the tombstone), and the new task has no comments. Test: `moveKeepsCommentsOnOldTask` in `T/CrossRepo/CrossRepoTransferTests.swift`.
  - Change the plan: §4.2 and §6.6.
- Q22: **NOT DONE (K10).** Rust boards are refused (Q6), so no existing board has the bad git files. The text below is history only. Fix the git files of a board.
  - Change the code: `S/Events/EventLog.swift:137-150` (`prepareDirectory`). Change the test `T/Events/EventLogTests.swift:270-279`, which now checks that an existing file is not changed.
  - Change the plan: §5.2.
- Q23: crash safety for transactions on many files.
  - Change the code: `S/Events/EventLog.swift:158-167` (fsync after append), `S/Events/Event.swift` (the list of the files of the transaction), `S/Events/Replay.swift` / `S/Events/Loader.swift` (skip a transaction that is not complete), and `S/Observe/LiveGraph.swift:165` (`reload`, which reloads one node and so must also check the transaction).
  - Add tests: a transaction with one file cut off is not applied; a complete transaction is applied.
  - Change the plan: §5.1, §5.3, §5.4, and §5.6.
- Q24: no code change. Write in plan §5.4 that the lock waits with no time limit.
- Q25: the filter accepts `^<title-slug>` and `^^short`.
  - Change the code: `S/Filter/FilterParser.swift:35-37,221-223` (allow `^` after `^`) and `S/Filter/FilterEvaluator.swift:397-408` (`isReferenced`: match the slug of the task title). In a filter, `^<title-slug>` matches all tasks with that slug (C3). Rust keeps only the last task (`R/task_helpers.rs:750-761`).
  - C3 also accepts a title slug as a task ref in a mutation or a query for one task (first match). Rust does not do this: `resolve_task_ref` accepts only a ULID or a short id (`R/dispatch.rs:121-132`). Change the code: `S/Identity/RefResolver.swift` (a new title-slug step, after the ULID and short-id steps). Open point: see E4 in section 13 (the resolve order).
  - Add tests for both forms, for a shared title slug in a filter, and for a title-slug ref in a mutation.
  - Change the plan: §3.2 (the title-slug ref), and §6.3 (the grammar, the list of id forms, and the note that "match all" is different from Rust).
- C4: `updateTag` with a `name` whose slug is different does a `renameTag`.
  - Change the code: `S/GraphQL/TagMutations.swift:113-128` (the resolver and the doc comment). Add tests: a new slug makes a redirect and changes the markers; the same slug changes only the display name.
  - Change the plan: §4.2 and §6. Plan.md:306 says "`updateTag` does not change the slug", and plan.md:576 says "A display name does not change a slug, so `updateTag` accepts the name `Done`". C4 changes both.
  - Open point: see E1 in section 13 (the edge cases).
- Q26: no code change. Write in plan §6 that a marker continues through `_`, and that a tag that a marker creates gets a lowercase name.

Bugs:

- X4: a board that was reached by a path does not go into the key index.
- X5: undo across boards reverses part of a transaction. It must write nothing when it cannot reach a board.
- X6: undo has no conflict check across boards.
- X7: `undeleteTask` and undo of a delete do not run the cycle check.
- X8: a cycle across boards does not block.
- X10: the scan runs again on each call for a key that has no board.
- X13: the watcher of a related board must watch only `.kanban/`, or the plan must say why it watches the repo directory.
- §8: list the files that the plan does not list.
- S3: event ids do not always increase from one call to the next. Start each call after the largest id in the log.
- S4: replay drops the whole line for one bad value. Skip only that value.
- The doc comment in `S/Derived/VirtualTags.swift:7-8` says "case-sensitive", but the match does not use case.
- R17: the tool description does not mention dependencies between repos. The schema has no field descriptions.
- R18 (new): the public resolver does not accept the stored local form `<type>/<id>` (for example `task/01K6Z3…`, `column/todo`, `tag/bug`).
  - The logs store each ref in this form (`LocalRef`), and plan.md:392 shows it in a `dependsOn` example. Only the internal `patch` mutation parses it (`LocalRef(parsing:)`, `S/Identity/LocalRef.swift:85,190`).
  - `RefResolver` treats each text that is not a `kanban://` URI as a short form (`S/Identity/RefResolver.swift:213-216`). For a task, `task/01K6…` is not a ULID form, so `ulidRef` finds nothing (`:347-348`). For a column, an actor, or a tag, the slug rule makes `column/todo` into `column-todo` (`:341-346`), which names no node. The result is `NOT_FOUND`. This was found by reading the code; no test was run.
  - Fix ("very forgiving"): in `RefResolver.target(of:)`, accept `<type>/<id>` as a ref in the default board (or the board of `board:`), the same as a URI with the key of that board. The `<id>` part takes each short form of that type (a full ULID, a short id, `^short`, a ULID prefix, a slug, or a name). A type that is not the expected type gives `NOT_FOUND`, the same as a URI of the wrong type.
  - Add tests: `task/<ULID>`, `task/<short id>`, `column/todo`, `tag/bug`, and `actor/<slug>` resolve; `column/todo` where a task is expected gives `NOT_FOUND`; `node(id: "task/<ULID>")` gives the task.
- R18a (new, DECIDED): the tag list of `addTask`, `updateTask`, `tagTask`, and `untagTask` does not use the resolver for a text that is not a URI. Each such text goes to the tag name rule (`TagName(normalizing:)`). Thus `tags: ["tag/bug"]` makes or names the tag `tag-bug`, not the tag `bug`. Found during R18.
  - Decision ("very forgiving"): a tag text that starts with `tag/` is the stored local form. The text after `tag/` is the tag name or the slug, so `tag/bug` names the tag `bug`, and makes it when the board has no such tag. The type segment ignores case (`Tag/Bug` gives the tag name `Bug`), and white space at the two ends of the text and of the slug is ignored, the same as R18.
  - A text with `/` that does not start with `tag/` stays a tag name, for example `area/backend` (tag name `area/backend`, slug `area-backend`). A text that starts with a different node type, for example `column/todo`, also stays a tag name.
  - `tag/` with no slug gives `INVALID_TAG_NAME` with the text as the caller wrote it.
  - The check uses the same split as R18 (`RefResolver.localID(inStoredLocalForm:ofType:)`), in `RefResolver.tag(named:includingTombstones:)` (`S/GraphQL/TaskMutations.swift`).
  - Tests: `Tests/FoundationModelsKanbanTests/Mutations/StoredTagRefTests.swift`.
- F9 (section 15): sort `Task.tags` by slug.
- S7 (section 15): a directory path inside `.kanban/` starts the full compare (`S/Tool/Commit.swift:346`).
- R19 (new, found by ^5aqhn98): the canonical path of a board changed when its folder was removed, and one `swift test` run stopped with the assertion "The view holds the engine of the board at …, and has no session of it" (`KanbanGraph.publish(_:skipping:)`).
  - Cause: `URL.canonicalPath` was `resolvingSymlinksInPath().path`. Foundation removes `/private` only while the path without `/private` exists. git gives the real root `/private/tmp/…/my-project`, so its canonical path was `/tmp/…/my-project` while the folder existed, and `/private/tmp/…/my-project` after the removal. A change round reads the path of the board two times (the engines and the sessions of the view). When a test removed its folder between the two reads, the keys did not agree.
  - Fix: the canonical path is the real path (`realpath(3)`) of the nearest item of the path that exists, then the parts that do not exist. `/private` is removed when a link at the root points to the top folder (for example `/tmp` to `/private/tmp`). That check reads only the link, so the path does not change when the folder goes away. The path of a folder that exists is the same as before.
  - The assertion stays: it is correct, because each loaded engine must have a session in the round.
  - Test: `Tests/FoundationModelsKanbanTests/CrossRepo/CanonicalPathTests.swift`.
- The missing tests listed in sections 1–3 (K14: keep all, as one test task). Leave out only "a related board that cannot be read", because the Q7 tests cover it. The fixes for X4, X5, and X6 each need their test from that list.

---

## 12. Open points from the double check

The double check found four points where the decisions conflict, or where a decision is not complete. The user decided all four points (see DECIDED in each point).

**C1. What does `#BLOCKING` give after Q1?**

- The Rust skills use `#BLOCKING` (`../swissarmyhammer/builtin/skills/kanban/SKILL.md:81`, `../swissarmyhammer/builtin/skills/finish/SKILL.md:58`).
- Plan §6.3 says that a Rust filter gives the same result in Swift.
- After Q1, BLOCKING is not a virtual tag and not a reserved name. Then `#BLOCKING` matches only a real tag named `blocking`, and that is usually nothing.
- Options: (a) `INVALID_FILTER` with a message that BLOCKING is removed; (b) `#BLOCKING` matches nothing, with no error; (c) keep BLOCKING as a reserved name only, so that no real tag can take it.
- **DECIDED:** none of the options. BLOCKING is not special in Swift. `#BLOCKING` is an ordinary tag filter, and a user can make a real tag named `blocking`. Do not add a special error or a reserved name. The user said that the skills never had to use BLOCKING. (The Rust tool has BLOCKING, `R/virtual_tags.rs:254-262`, so the skills work with Rust now.) When Swift replaces the Rust tool, remove BLOCKING from the skills, and use `#BLOCKED` or the dependencies. The change list is in section 11.

**C2. Q6 (delete an old Rust board) does not work on the real boards as written.** **REPLACED:** the final Q6 decision removes the delete. Swift only finds an incompatible board and stops with an error. The text below is history only.

- `FoundationModelsKanban/.kanban/search-cache.sqlite3` is git-ignored, so git never tracks it. `.kanban/mcp.17281.log` is untracked. With the rule "git tracks all of them", Swift always refuses this repo.
  - Proposal: the git check skips git-ignored files, and Swift deletes them with no check. Treat `mcp*.log` the same way.
- The detection list does not name `projects/`, `views/`, or `.gitconfig`. `.gitconfig` holds the Rust merge drivers.
  - Proposal: delete `.gitconfig`. Keep only `.gitattributes` and `.gitignore`, and fix them (Q22).
- A related board (another repo) can also be a Rust board. A write that reaches it through a dependency would then delete that repo's data.
  - Proposal: delete a Rust board only for the current board of the call. For a related board, do not delete; treat its dependencies as not found (Q7).
- **DECIDED:** accept all three proposals.
  - The git check skips git-ignored files and `mcp*.log` files. Swift deletes them with no check.
  - Swift also deletes `.gitconfig`, `projects/`, and `views/`. It keeps `.gitattributes` and `.gitignore`, and fixes them (Q22).
  - Swift deletes a Rust board only when it is the current board of the call. Swift does not change a related Rust board. Its dependencies are "not found", and the response gives a warning (Q7).

**C3. A title slug that two tasks share in the filter (Q25 and Q20).**

- Rust keeps only one task for each title slug, and the last task wins (`R/task_helpers.rs:750-761`).
- Q20 says "first match" for a short id in mutations, and "match all" in a filter.
- Options for `^<title-slug>`: (a) match all tasks with that slug, as for a short id in a filter; (b) use the first match (live before tombstone, then lowest ULID).
- **DECIDED:** use the Q20 rule for a short id. In a filter, `^<title-slug>` matches all tasks with that slug. In a mutation or a query for one task, it uses the first match (live before tombstone, then lowest ULID).

**C4. `updateTag {id, name}` with a new name.**

- In Rust, this call renames the tag: the slug changes, and the `#old` markers change (`R/tag/update.rs:76-98`).
- In Swift, the call runs, but it changes only the display name. The slug stays. An agent that uses the Rust form thinks that it renamed the tag, but it did not.
- Options: (a) when `updateTag` gets a `name` whose slug is different, do a `renameTag` (a redirect, plan §6.2); (b) keep the current behavior, and add a warning in the response that says to use `renameTag`; (c) keep the current behavior with no warning.
- **DECIDED:** (a). When `updateTag` gets a `name` whose slug is different from the current slug, it does a `renameTag` (a redirect, plan §6.2). When the slug is the same, `updateTag` changes only the display name.

---

## 13. Open points from the second check

The second check found these points. The decisions in sections 10 and 12 do not answer them. Each point has a proposal.

**E1. The edge cases of C4 (`updateTag` with a new slug).**

- The new slug already exists. `renameTag` then merges the old tag into that tag (`S/GraphQL/TagMutations.swift:250-253,267-268`).
- The new slug is reserved (`board`) or is a virtual tag name (for example `Done` gives `done`). `renameTag` then gives `INVALID_TAG_NAME` or the virtual-tag error.
- The same call also sets `color` or `body`.
- After C4, a display name whose slug is different from the tag slug cannot be set. Example: the tag `bug` cannot get the display name "Defect".
- Proposal: do the same as `renameTag` in all cases (merge, and the same errors). Apply `color` and `body` to the tag at the end of the rename. Accept that a display name must give the same slug.
- **DECIDED:** accept the proposal. `updateTag` with a new slug does the same as `renameTag`: a merge into an existing tag, and the same errors. `color` and `body` go to the tag at the end of the rename. Add tests for the merge, the reserved slug, the virtual tag name, and `color` in the same call.

**E2. A write to a related board that is a Rust board.** **REPLACED:** the final Q6 decision. Any incompatible `.kanban/`, also a related one, stops the call with an error. The text below is history only.

- C2 says that Swift does not change a related Rust board. But some writes name a board directly: a mutation with `board:` (for example `S/GraphQL/ColumnActorMutations.swift:238`), and Q21 `moveTask(board:)` and `copyTask`.
- Plan.md:814 makes a new board in a related repo that does not have one. A Rust board has `boards/board.jsonl`, not `board.jsonl`, so Swift does not see it as a board. Then the write adds Swift events into the Rust files.
- Q3 gives `NOT_FOUND` when the board is found and the task is missing. It is not clear if a dependency on a task in a related Rust board gives `NOT_FOUND` or is accepted.
- Proposal: a write that names a related Rust board gives the Q6 error (`RUST_BOARD_NOT_CLEAN`, or a new code), and changes nothing. Do not make a new board where Rust files are. A `dependsOn` URI to a related Rust board is accepted, as for a board that is not found (Q3), and shows in `unresolvedDependsOn`.
- **DECIDED:** accept the proposal. A write that names a related Rust board gives the Q6 error and changes nothing. Swift never makes a new board in a `.kanban/` that has Rust files (change plan.md:814). A `dependsOn` URI to that board is accepted and shows in `unresolvedDependsOn`. Add tests for a mutation with `board:`, for `moveTask(board:)`, for `copyTask`, and for a `dependsOn` URI.

**E3. A Rust MCP server that is running.** **REPLACED:** the final Q6 decision. Swift deletes nothing, so a running Rust server is not a risk. Its `mcp*.log` file is one of the signs of an incompatible board. The text below is history only.

- A file `mcp.<pid>.log` shows that a Rust kanban MCP server runs. One runs now in this repo (`.kanban/mcp.17281.log`). After Swift deletes the Rust board, that server can write Rust files again (S1).
- Proposal: refuse the delete when an `mcp.<pid>.log` file belongs to a live process. The error tells the user to stop the Rust server.

**E4. The resolve order for a title-slug ref (C3).**

- C3 accepts a title slug as a task ref in a mutation. A ref field that takes many types (G2) can then match a task title slug and a column or tag slug.
- Proposal: in a field that takes only tasks, try the ULID, then the short id, then the title slug. In a field that takes many types, a title slug comes last, after all other slugs.
- **DECIDED:** accept the proposal. Add tests: a title slug in a task field; a title slug that is the same as a column slug in `node(id:)` gives the column.

**E5. Three rows of table 4.2 have no fix in table 4.3.**

- `updateTask` with `column`: Rust ignores the key, and Swift refuses the whole call.
- Column operations with `column` in place of `id`: Rust accepts `column` for get, update, and delete column (`R/dispatch.rs:442,446,457`). Table 4.3 maps `<type>Id` and `task` to `id`, but not `column`.
- `updateComment` and `deleteComment` with `task_id` or `task`: Rust needs `task_id` for each comment operation (`R/dispatch.rs:1222`). After Q9 removes the global `task_id → id`, the Rust form fails on an unknown field.
- Proposal:
  - Map `column` to `id` on column operations (4.3).
  - On `updateTask`, give an error that says "use `moveTask` with `column`". Do not ignore it, because an agent that sends it wants a move.
  - On `updateComment` and `deleteComment`, accept `task_id` and `task` and ignore them, because the comment `id` alone finds the comment. (Option: check that the comment is on that task, and give `NOT_FOUND` if not.)
- Then add these rows to 4.3, so that the tests in section 11 (Q8–Q15) can pass.
- **DECIDED:** forgive all (not the proposal).
  - `updateTask` with `column` also moves the task to that column (at the end), in the same transaction. This is different from Rust, which ignores the key.
  - Column operations map `column` to `id`.
  - `updateComment` and `deleteComment` accept `task_id` and `task`. Swift checks that the comment is on that task, and gives `NOT_FOUND` if not.
  - Add these rows to 4.3. Add tests for each row, in the document text and in `variables`. Change plan §4.2 (`updateTask`) and §4.5.

**E6. The two proposals in Q21 (move and copy across boards).**

- A tag marker in the body makes the tag on the target board.
- A move adds a line to the old task body that points to the new URI.
- Proposal: accept both. Then add them to the Q21 change list in section 11.
- **DECIDED:** accept both.
  - A move or a copy keeps all tags. Swift makes each missing tag on the target board (this is different from Rust, which drops them).
  - A move adds a line to the old task body that points to the new URI.
  - Add tests for both. Change the Q21 change list in section 11.
- **Comments of a moved task. DECIDED: option A** (task ^yf3bpss, see Q21). The comments stay on the old task (the tombstone). A move copies no comment. The line with the new URI in the old task body lets a reader go from the old task to the new task.

---

## 14. Decisions to check against "be VERY FORGIVING"

These decisions give an error where a forgiving rule can do the work. Each point has a proposal. The user must decide each point.

**P1. An unknown `before` or `after` ref (Q16).**

- Now: `NOT_FOUND`. Rust puts the task at the end of the column (O3).
- Proposal: do as Rust does. Put the task at the end of the column, and give a warning that names the ref.
- **DECIDED:** accept the proposal. This replaces the third rule of Q16. Change the Q16 change list in section 11 and plan §4.2. Add a test.

**P2. `priority` in an input (Q15).**

- Now: an error that says "use `moveTask` with `before`/`after`".
- Proposal: do the work. `high`, `urgent`, or `1` moves the task to the top of its column. `low` or a large number moves it to the end. `medium` makes no move. The response gives a warning that says the position in the column is the priority.
- **DECIDED:** accept the proposal. This replaces Q15. Change the Q15 line in section 11 and the `priority` row in 4.3. Add tests for `high`, `urgent`, `1`, `low`, `medium`, and a large number.

**P3. A `dependsOn` URI to a missing task on a board that Swift found (Q3).**

- Now: `NOT_FOUND`.
- Proposal: accept the URI. It shows in `unresolvedDependsOn` (Q2) and blocks the task, and the response gives a warning. A typo then does not stop the agent, and the agent sees the problem.
- Risk: a typo blocks the task until someone fixes it.
- **DECIDED:** accept the proposal. This replaces the first rule of Q3. A URI to a missing task is stored, shows in `unresolvedDependsOn`, blocks the task, and gives a warning. The same applies to a task URL in the body. Change the Q3 change list in section 11 and plan §6.6.

**P4. An input field that matches no name, or a removed Rust parameter (Q12, N5).**

- Now: the whole call fails, with a list of the fields of the type, or a "removed, use X" message.
- Proposal: for a removed Rust parameter (`project`, `due`, `scheduled`, `exclude_done`, `page`, `detail`, `include_counts`, `attachments`), ignore it and do the call, with a warning. For a name that matches nothing, keep the error, because Swift cannot know what the agent wanted to set.
- **DECIDED:** accept the proposal. This changes Q12: a removed Rust parameter is ignored, and the response gives the "removed, use X" text as a warning. A name that matches nothing still fails, and the error lists the canonical fields of the type. Add a test for each removed parameter.
- **DECIDED (^164tehz):** when the value of a removed parameter is a variable, and the document reads that variable at no other place, the rewrite also takes out the definition of the variable. When no definition stays, the rewrite takes out the parentheses too. A read in an argument, in a directive, or in a fragment that the operation spreads keeps the definition. The value of the variable in `variables` stays; the engine ignores it.
- **CHANGED (FoundationModelsExtras 1935608, 2026-11-10):** a variable that the caller defined and did not read no longer keeps its definition. The GraphQL toolkit takes out the definition before validation and gives an `UNUSED_VARIABLE` warning. Thus validation does not fail the call, also for a `null` value of a non-null type. Extras owns this rewrite, so this package follows it.
- **CHANGED (FoundationModelsExtras 1935608 and d5a812f, 2026-11-10):** the same toolkit rewrite forgives two more mistakes before the parse and validation, each with a warning. A raw line break in a quoted string reads as `\n` (`RAW_NEWLINE_IN_STRING`). A variable declared `String` whose every read is an `ID` position reads as `ID`, and the other way round (`VARIABLE_TYPE_COERCED`). Thus the endpoint can give these codes and `UNUSED_VARIABLE` in `extensions.warnings`.

**P5. A ULID prefix that matches more than one ULID (Q20).**

- Now: `AMBIGUOUS_ID`.
- Proposal: keep the error, because the input has two meanings. Add the matching ids to the error, so that the next call can succeed.
- **DECIDED:** accept the proposal. `AMBIGUOUS_ID` lists the matching ids and titles. Add a test.

**Warnings (DECIDED with P1–P4).** Use one list for all warnings in the response (for example, `extensions.warnings`). Q7, P1, P2, P3, and P4 write to it. Change plan §4.4. Add tests that each warning shows in the response.

---

## 15. Work that we can NOT DO

**DECIDED by the user:**

- 15.1: keep all features. K1, K2, K3, K4, and K5 stay as decided in sections 10–14.
- 15.2: cut only K10 (Q22 is not done). K6, K7, K8, K9, and K11 stay as work to do.
- 15.3 and 15.4: decided one item at a time:
  - G6: accept. No work.
  - G7: accept. No work.
  - F7: accept. No work.
  - F8: accept. No work.
  - F9: fix. Sort `Task.tags` by slug, as Rust does. Add a test.
  - F10: accept. No work.
  - F11: accept. No work.
  - S7: fix. In `S/Tool/Commit.swift:346`, a path that is a directory inside `.kanban/` starts the full compare, the same as `.kanban/` itself. Add a test that moves `.kanban/tasks/` and checks that the live graph changes.
  - X11: accept. No code work.
  - K13: not done. `plan.md` will not be updated (see the note at the start of section 11).
  - K14: keep all the missing tests of sections 1–3, as one test task in section 11.
  - K15: keep P2, with a fixed value table (case does not matter). `urgent`, `critical`, `high`, `P0`, `P1`, and `urgent: true` move the task to the top of its column. `low`, `P3`, and `P4` move it to the end. `medium`, `normal`, and `P2` make no move. A bare number, or any other value, makes no move. Each case gives a warning. Add a test for each row of the table.
  - K16: keep E5 as decided. `updateComment` and `deleteComment` accept `task_id` and `task`, check that the comment is on that task, and give `NOT_FOUND` if not. Rust also fails in this case (`R/comment/update.rs:44`, `R/comment/delete.rs:41`).

This section lists the work in sections 10–14 that we can drop. The reasons: the user is the only user of `.kanban`; an agent does the work and does not need extra views; git is the backup; and Swift now refuses an old Rust board (Q6). Each item has a recommendation. "Cut" means: do not do the work, and write no plan change for it.

### 15.1 Features to cut

- **K1. Q21 + E6: move and copy of a task to a different board.** This is a large feature: one transaction on two boards under two locks, a URI rewrite, tag creation, a pointer line, and undo across boards. An agent can do the same with `addTask` on the other board and `deleteTask` on the old board. **Recommendation: cut.** (G8 then stays as a known difference from Rust.)
- **K2. Q19: add back the Rust fields** (`avatar`, `model`, `totalActors`, `taskCount`, `readyCount`, `percent`, and the color and description of each virtual tag). An agent does not need them: it can count with a query, and colors are for a human UI. **Recommendation: cut.** Then Q16 does not update `avatar`.
- **K3. Q23: crash safety** (fsync, and a list of the files in each transaction line, with a check at load and in `LiveGraph.reload`). A crash in the middle of a transaction is rare, and git can restore. This change touches the event format and the loader. **Recommendation: cut.** S5 stays as a known limit.
- **K4. C3 + E4: a title slug as a task ref in a mutation.** Rust does not do this. It adds a new resolve step and an order rule. Agents get ids from each response. **Recommendation: cut.** Keep `^<title-slug>` in the filter only (Q25), because Rust has it.
- **K5. Q8: rewrite the names in `variables` at all depths.** The user had no preference. Agents send literal arguments in most calls. **Recommendation: keep**, because of the "very forgiving" principle. (Cut it if the work is large.)

### 15.2 Bugs and fixes to cut

- **K6. X5 and S8: undo on a second copy (worktree) of the same repo.** This needs two copies of one repo, both with boards, and a transaction across them. **Recommendation: cut.** Write it as a known limit.
- **K7. X6: undo conflict check across boards.** The undo in one board has the check. Across boards, the result is only that a dependent becomes READY. **Recommendation: cut.**
- **K8. X4: a board reached by a path outside the scan places does not go into the key index.** This needs a `board: "/some/path"` outside the scan. **Recommendation: cut.**
- **K9. Performance items: X10 (the scan runs again for a missing key), R9 (all related boards load on each call), and the `isReady` walk.** No one measured a problem. **Recommendation: cut until a measurement shows a problem.** Update nothing.
- **K10. Q22: fix the git files of an existing board.** The bad merge line comes from Rust boards, and Swift now refuses Rust boards (Q6). A Swift board already gets the correct files. **Recommendation: cut.**
- **K11. X13: the watcher of a related board that has no `.kanban/` watches the repo directory.** It only reads. **Recommendation: cut.**

### 15.3 Items that need no work (accept as they are)

- **K12. Small differences from Rust: G6, G7, F7, F8, F9, F10, F11, S7, X11.** These have a low impact, and no agent depends on them. **Recommendation: accept them, and do no work.**
- **K13. Plan updates for the layout (§8a) and for F4.** These are document changes only. The user said not to change the plan now. **Recommendation: cut.**
- **K14. The long lists of missing tests in sections 1–3.** Many tests cover items that the cuts above remove, or that Q1 removes. **Recommendation: keep only the tests for the work that we do. Each change in section 11 already lists its tests.** Cut the separate lists.

### 15.4 Simpler forms of decided work

- **K15. P2: `priority` moves the task.** Simpler: ignore `priority` and give a warning (the option "Ignore + warning" in P2). The move needs rules for many value forms. **Recommendation: keep P2 as decided only if the user wants it; the simple form is less work.**
- **K16. E5: the comment check.** Simpler: accept `task_id` and `task` on `updateComment` and `deleteComment`, and ignore them, with no check that the comment is on that task. **Recommendation: use the simple form.**

---

## 16. Many ACP agent sessions in one process

**The use:** one ACP agent process runs many sessions at the same time. Each session has its own working directory (`CatalogContext.workingDirectory`). Many sessions can use the same repo, a worktree of the same repo, or a subfolder of a repo. All sessions are in the same process.

**The design now:**

- Plan §9 item 4 makes one `KanbanGraph` in `ToolCatalog.makeRegistry(context:)`. That function runs once for each session. Thus N sessions make N engines.
- A `KanbanGraph` has one current board (`root`), and it loads the related boards itself (`relatedBoards`, `S/Tool/KanbanGraph.swift:84`). Each engine has its own live graph, file watchers, serial gate, change feed, and search index.
- The session actor is fixed when the engine starts. The default is the OS user (plan §6, plan.md:582).

**The problems that this gives.** Each one was checked against the code and the plan:

- **M1. The same board is loaded many times.** Two sessions in one repo give two live graphs of the same board, with two watchers, two search indexes (with embeddings), and two serial gates. Each related board is also loaded once for each session. The memory and the watcher count grow with the session count.
- **M2. A write in one session reaches another session late.** A write is safe, because the commit compares the file signatures under the board lock (`S/Tool/Commit.swift:512`). But session B sees the write of session A only after FSEvents reports it. Until then, B gives an old `nextTask`, old `ready` values, and an old change feed.
- **M3. Two agents can take the same task.** `nextTask` is a read. Two sessions that call it at the same time get the same task, and both start it. This is true also with one shared engine, because the read and the later `moveTask`/`assignTask` are two calls.
- **M4. `undo` crosses sessions.** `undo` with no argument reverses the newest transaction of the session actor (plan.md:762). When all sessions use the default actor (the OS user), an `undo` in session B can reverse the work of session A.
- **M5. A session in a subfolder makes a new board.** The board is always `<working dir>/.kanban/`, and the tool does not search up (plan §3.2). A session that starts in `repo/Sources/` sees an empty board. Its first write makes a new board in `repo/Sources/.kanban/`, apart from the board of the repo.
- **M6. Worktrees have separate boards with the same key.** A session in each worktree of one repo has its own `.kanban/`, with the same key. Their boards join only through git (union merge). Until a merge, each agent sees only its own copy. Related refs with that key go to the first copy in scan order (plan §12 item 26). This is the design of the plan, but with many agents in worktrees it decides what each agent can see.

**Proposal: one host object for the process, and one light view for each session.**

- **`KanbanHost`** (a new public actor), made one time when the agent process starts, and given to each session through `CatalogContext`:
  - It keeps one engine for each board, by the real path of its `.kanban/` directory. Each engine has one live graph, one watcher, one serial gate, one search index, and one change feed.
  - It keeps the board locator and the scan index, one time for the process.
    - It keeps a reference count for each board. ~~A board unloads when no session needs it, or at `close()`.~~ **Replaced by the cache rule below:** a loaded board stays in memory until the host closes.
- **`host.session(workingDirectory:actor:)`** gives a `KanbanGraph` view for one session:
  - The current board is the board of the working directory. The actor is the actor of the session.
  - The public API does not change: `execute`, `subscribe`, `close`, and `KanbanTool.init(graph:)`. `close()` of a view releases its references and does not stop a board that another session uses.
  - A write in one session goes to the shared engine, so each other session sees it at once (M1, M2).
- **Locks across boards:** a call that writes more than one board takes the gates of those boards in a fixed order (by path), so two sessions cannot deadlock.
- **Changes in FoundationModelsACPAgent** (a separate change in that repo): make the host one time at process start, add it to `CatalogContext`, and in `makeRegistry(context:)` call `host.session(workingDirectory: context.workingDirectory, actor: <session actor>)`.

**DECIDED (the user):** accept the host design. "We really don't want one process loading up the same board multiple times, and we really want each session to know and work on its default board from its cwd."

- One process loads each board one time only (M1, M2).
- **Hard rule from the user: "it's really important to me that each board, its file watchers — are only loaded once per process."** The design must make a second load impossible, not only unlikely:
  - **One host for each process.** `KanbanHost.shared` is the only way to get a host. There is no public `init`. Thus two hosts cannot exist in one process.
  - **One identity for each board.** The host keys each board by the file identity of the board folder (the device and inode of the folder that holds `.kanban/`), not by its path text. Thus a symlink, `/tmp` against `/private/tmp`, a `..` in the path, or a different letter case on APFS gives the same board.
  - **One engine for current and related boards.** A board that is the current board of one session and a related board of another session is the same engine. The host has one table of engines. The split today, between the current session (`loadState`) and `relatedBoards` in `S/Tool/KanbanGraph.swift:74,84`, goes away.
  - **One watcher for each board.** The engine owns the watcher, and a board never has two watchers. This includes the watcher on the repo folder before `.kanban/` exists (X13). By the ruling of 2026-12-09 below ("Keep in memory, stop watching"), the watcher runs while a session view holds the board: it stops when the last view lets go, and it starts again when a view holds the board again. The engine stays in memory between them.
  - **Load once under concurrency.** Two sessions that open the same board at the same time wait for one load. The host keeps the load task in its table before the first `await`.
  - **Hard rule from the user: "it's also important to me that the boards are fully cached in memory."**
    - A loaded board stays in memory until the host closes. A board does not unload when its last session closes.
    - **Ruling of the user, 2026-12-09: "Keep in memory, stop watching"** (card ^r5v2k7m). The board stays in memory, as above, but its file watches run only while a session view holds it: the board of the working directory of the view, and each related board that a call or a change round of the view loaded. When the last view that holds a board closes, the `.kanban/` watcher of the board and the `git init` watch of a board outside git stop. A stop that comes while the watcher moves to `.kanban/` returns only after the move ended and the new watcher stopped (card ^aq41nrr). When a view holds the board again, its watches start first, then the engine compares each file with memory and reads again only the files that changed, were added, or were removed while no watcher ran. This compare ends before the first read of the board: the host gives the hold to the view only after the compare (also for a related board, and also in a change round). Reason: TestudoApp measured, in one run of 3364 tests, that the watched folders of `KanbanHost.shared` went up in a line from 11 to 756 (362 boards, two folders each), and with the directory descriptors of FSEvents the process came to about 20,000 descriptors, so that the start of a stdio MCP server failed with `EMFILE`.
    - A read (a query, `nextTask`, a filter, search) reads no file and runs no `git`. It uses only memory.
    - The file watcher is the only way that changes from outside the process reach memory.
    - **What the code does now, checked against this rule:**
      - **Good:** the live graph, the events, and the bodies of a loaded board are in memory (`LiveGraph`). A loaded related board stays loaded (`relatedBoards`, `S/Tool/KanbanGraph.swift:84`).
      - **Gap 1, `git` on reads:** a board ref or a `dependsOn` URI that names no known board starts a new scan on each call (`S/Tool/KanbanGraph.swift:720`, X10). The scan runs `git` in each repo that it finds. With P3, a URI with a typo is stored, so each call that reaches that task runs the scan again. Fix: keep the "not found" result in memory, and scan again only when a watcher sees a new folder in a scan place.
      - **Gap 2, lazy first load:** the current board loads at the first call of a session, not when the session starts (`S/Tool/KanbanGraph.swift:543-551`). Thus the first call waits for the load.
        - **DECIDED: detect and load at session start, and wait.** `host.session(workingDirectory:actor:)` does these steps before it returns:
          1. `git rev-parse --show-toplevel` in the working directory gives the top folder of the worktree. Not in a git repo: no board, and each kanban call gives `NOT_A_REPO`.
          2. A repo with no commit gets the empty first commit (M8).
          3. The key: the `origin` remote, else `local/<root commit>` (M7).
          4. The host finds the engine of `<worktree top>/.kanban/` by file identity, or makes it (one watcher).
          5. The host loads the board content (the logs, the graph, and the search index) if it is not loaded yet, and waits for the load. A second session on the same board waits for the same load.
        - Then the board is in memory before the first kanban call. A board that cannot load (for example an incompatible Rust board, Q6) makes the session start fail with that error.
        - Related boards still load when a call first reaches them, and then stay in memory.
        - Add tests: the board is loaded when `host.session` returns; two sessions that start at the same time load the board one time; a Rust board makes `host.session` fail.
  - **Rule from the user: "I want the board to be in memory all the time with write through — and file watch detection to allow manual poking of files."**
    - Memory is the source for each read. A write goes to the log files and to memory in the same commit (write through). The code does this now: the commit appends under the lock, and then the working copy becomes the live graph (`S/Tool/Commit.swift:525-552`).
    - The file watcher brings each change from outside the process into memory: a manual edit, a `git pull`, a merge, or another process. S7 (a moved folder) is a fix for this path.
    - The commit also compares the file signatures of the board under the lock before it writes (`S/Tool/Commit.swift:537-540`). This is a safety net for a manual edit that the watcher has not reported yet. Keep it.
  - **Rule from the user: "we do need our board load to be as parallel as possible."** What the load does now, and what to change:
    - **L1. Git and the file load run one after the other.** The key read (and the first commit, M8) run before the load starts. The log does not store the key, so the load does not need it. Change: after `git rev-parse --show-toplevel` gives the folder, run the key read, the watcher start, and the file load at the same time.
    - **L2. Six stages with a barrier after each.** The loader reads the files of one node type at a time: board, actors, columns, tags, tasks, comments (`S/Events/Loader.swift:44,109-119`). Each stage waits for its slowest file before the next stage starts. But each file folds alone (`log.readLog(of:)`, `:171`). Only the join needs the stage order. Change: one worker pool reads and folds all files of all types; then the join runs in stage order, in memory. This removes five barriers.
    - **L3. The directory listings run one after the other** (`:151-156`, one for each node type). Change: list the six folders at the same time.
    - **L4. The search index runs after the load.** `loadSession` loads the graph, then calls `updateSearch()` and waits (`S/Tool/KanbanGraph.swift:567-577`). `MetadataSearcher.update(items:)` waits until the embeddings of all tasks are done. Change: start the search update as soon as the task nodes exist, at the same time as the event merge and the other work.
      - **DECIDED: the session is ready when the graph is loaded.** `host.session(...)` waits for the files, the graph, the event list, and the keyword index (BM25 and trigram). It does not wait for the embeddings. They finish in the background, and `searchTasks` uses the keyword scores until then (`MetadataSearcher+Search.swift:92-95`). Add a test: `host.session` returns before a slow embedder finishes, and `searchTasks` gives keyword hits at once.
    - **L5. Related boards load one at a time.** The loop answers one board request at a time (`S/Tool/KanbanGraph.swift:604-607`). Change: load all requested boards at the same time.
    - **L6. Sessions on different boards must load at the same time.** The host must not hold its actor during a load. It keeps a load task for each board in its table, and the load runs outside the actor.
    - Add tests: the worker observer shows that the files of all types are read in one pool; two boards load at the same time; the key read and the file load overlap.
      - **Gap 3, readiness is not cached (closed by ^zmyzzfw):** `ready` and `nextTask` walked the dependency graph again on each call (K9). Now `LiveGraph` keeps a `ReadinessCache` (`S/Derived/ReadinessCache.swift`). A read with no change uses the kept result. After a change, the cache computes again only the changed tasks and the tasks that depend on them, also across boards.
      - **Gap 4, one FSEvents stream for each watched folder (closed by ^swk9c8n):** the system gives a small number of FSEvents streams to all processes together (about 36 free streams on one test machine). Each board, scan place, folder of a path ref, and board that cannot load had its own stream, so a process with many sessions and related boards could run out of streams, and then a board did not see manual edits. Now the host keeps one stream for all its folders, and a router gives each event to the watcher of each folder that holds its path. The stream and the router are in the package FolderWatch (card ^rwsx52k), and the rules of a change of the stream here are those of the pin 9fc716e3 (§57). A stream starts at "now" and reads no history of FSEvents in these cases: no stream runs; the new stream replaces a silent stream (§29); the new stream watches a volume that an earlier silent stream of this watcher marked (§29); or the id of the system is 0 and the running stream gave no event. Any other stream that replaces the running stream reads the history of FSEvents after a start id, and asks for the full history. The start id is the id of the newest event that the router took from the old stream. When the old stream started after an id, and gave no event or did not end its history, the start id is that same id. The start id is at most 1 000 000 event ids (`FolderWatcher.historyLookbackLimit`) below the last event id of the system. When the old stream started at "now" and gave no event, the start id is at that limit. The new stream starts first. Then the router drops each later group of the old stream, except its flags of lost events and its changes of a watched path (`WatchRoot`), and the old stream flushes (`FSEventStreamFlushSync`) and ends. An event can come two times, one time from each stream, and a new folder gets no event from before its add. The new stream does not rest on that flush: when fseventsd is behind, the flush does not wait for an event that fseventsd read before the start of the new stream and did not send yet. A probe with no package code measured this (^wphkeqk). The new stream of the probe started at "now" and read no history. The probe lost the event of a write 0.5 s before the switch in 3 of 8 switches, and lost 0 of 8 events with no switch. §57 says when a folder keeps its proof after a change of the stream, and when its receivers compare it.
        - **DECIDED (the user, ^wphkeqk): fewer stream changes.** Each change of the stream can lose an event, and each FSEvents call gives work to fseventsd (one test run made 2348 streams in 24 minutes, because each add and each remove made a new stream). The rule now:
          - A remove makes a new stream only when the paths of the stream with no watched folder are at least as many as the paths that are still watched (`FolderWatcher`, "The changes of the stream"). Else the stream keeps the path of the removed folder, and the router gives no event of a path that no watcher has. When the last folder is removed, the stream ends.
          - An add makes a new stream only when the running stream does not watch the new folder. A folder in a watched folder, and a removed folder whose path the stream keeps, make no new stream. A new stream watches only the folders of the watchers (the paths of removed folders go away at that time).
          - The adds that wait while a stream starts share the next new stream: a start reads the folders of each watch that is in the router at that time (`FolderWatcher`, "The changes of the stream"). This adds no delay to an add.
          - Not chosen: a stream on a common parent folder. The parent of the test folders is the temporary folder of the user (about 190,000 entries, and other processes write there), and the parent of sibling repos can be the home folder. fseventsd must then send each event of that tree, which gives it more work, and more flags for dropped events. Also not chosen: a debounce with a timer. Each add must wait until the stream watches its folder (the caller writes just after the add), so a timer adds its delay to each add; the shared start above already collects the adds that come during a slow FSEvents call.
          - The compare batch after a change of the stream stays, so a change loses no event of a folder that the old stream watched. §57 replaces this rule: a folder that keeps its proof gets no compare batch for the change of the stream, and §57 ("What this package gives up") names the cases that lose a change.
          - Now (card ^rwsx52k): the stream, the router, and these rules are in the package FolderWatch, and the tests are `StreamChangeTests` there. The router keeps no list of recent event ids, so an event that two streams both give comes two times, and each receiver compares it with its known state. After a change of the stream, each folder needs a new proof, and the proof gives the compare (`FolderCompareReason.live`). §57 replaces the last sentence: at a stream change for a new folder, a live folder keeps its proof, except in the cases that §57 names ("When a folder does not keep its proof").
          - Tests before the move: `FolderStreamsTests.removeMakesNoNewStream`, `addInWatchedFolderMakesNoNewStream`, `addOfRemovedFolderMakesNoNewStream`, `switchAfterRemoveLosesNoChange`, and `waitingAddsShareOneStream` count the stream starts of a fake `FolderEventService`. The watcher of a scan place and the watcher of a folder that a path ref named compare the mark of each repo with the mark that the scan or the record saw, and take only the changes that the events of those files give (`RepoMark.changes(ofRepoAt:from:to:)`, `BoardIndex.resolving(_:)`, `PathRefRecord.isExpired(by:)`): a new board log or new commits of a repo whose key git read forget no key. Each FSEvents call is a synchronous message to fseventsd, so `FolderStreams` is an actor that runs on its own serial queue (^4p9q125): no FSEvents call holds a thread of the Swift cooperative pool, and an async caller waits for the change with no blocked thread. Thus a slow fseventsd does not stop the other tasks of the process. Change the plan (information only, plan.md stays frozen): plan §5.6 says that each loaded board starts its own FSEvents stream.
      - **Gap 1, late events after a scan (closed by ^4p9q125):** FSEvents gives an event id when fseventsd reads the change from the kernel, not when the change occurs. Thus a file watcher can give a change that occurred before its add, and before a scan, after the scan ended. Then the scan index was stale, and the next read scanned again and read keys again. Now each scan records the state of the files of each repo before it reads the keys (`ScanMarks`, `S/CrossRepo/ScanMarks.swift`): the folder, the `.git` entry, the git config, the branch refs, and the board log. A change whose files are the same as the scan saw them does not make the index stale. A late repo event stands for the files of the repo that are different from the marks (`BoardIndex.resolving(_:)`, ^69fjadc). Thus the late event of a new repo folder, after a write to its board log, reads only the board log again and makes no new scan.
      - **Gap 5, a new repo at the path of a loaded related board (closed by ^0nkvw6d):** a session view kept the first engine that it loaded for the path of a related board. When a user moved the repo away and made a new repo at the same path, the host read git again and loaded a new engine (a new folder identity), but the view still read the old board for the path ref. Now the view puts the engine of the new repo in the place of the old engine of that path (`KanbanGraph.record(_:)`).
        - **DECIDED (the forgiving choice): the subscribers of the view move to the feed of the new board.** A subscriber that observed the path before the change keeps its stream, and gets the changes of the new board from then on (`SessionFeeds.replace(_:forBoardAt:)`, `ChangeFeed.moveSubscribers(ownedBy:to:)`). The stream does not end, so the agent does not need to subscribe again. The subscribers of the other views stay on the old feed until each view loads the new board. A subscriber whose stream ends during the move goes away from the feed where it is. When the new feed is finished, the move ends the stream.
        - **The view sends no change of the old board.** The engine of the old repo is not closed, because the host keeps each loaded board until it closes. It keeps the path of the folder, so its changes come to the view with the same path as the new board. Each `BoardChanges` now holds the identity of the engine that made it, and the view keeps only the changes of the engine that it holds for each path.
        - Known result (changed by Gap 6): the engine of the old repo stayed in memory, and its watcher stayed on the path of the folder, until the host closed. Gap 6 retires that engine.
      - **Gap 6, the engine of a replaced repo read and wrote the files of the new repo (closed by ^1yg0p73):** after Gap 5, the engine of the old repo still ran. Its `root` was still the old path, and its file watcher (FSEvents, by path) still saw that path. Thus it applied the log files of the new repo to its old live graph, and a view that still held it wrote to `<path>/.kanban/` of the new repo.
        - **DECIDED (the safe choice): the host retires an engine whose folder is not at its root path any more, and does not follow the folder.** The root path of an engine is fixed: each view keys its related boards and its feeds by that path, and the change feed sends each change by that path. To follow the folder to its new path, each of these tables would have to move. A retired engine is out of the table of the host, so a later call that reaches the old folder at its new path loads a new engine with the new root path. The board is on disk, so no data is lost.
        - `BoardEngine.isAtRoot` compares the identity of the folder at the root path (one `stat`) with the identity of the engine. `BoardEngine.retire()` stops the watcher with `BoardWatch.stop()`, with no wait for the task of the watch (the same rule as `adopt(_:)`, ^je3gkw8), and keeps the change feed open. `KanbanHost.retire(_:)` takes the engine out of the table, and then calls `retire()`. No step of the retirement waits for the serial gate of an engine. `retire()` waits only for a move or a stop of the watcher that runs, with the stream start of that move; it does not wait for a start of `startWatching(in:)` (^aq41nrr).
        - The host retires an engine at two moments: when it loads a new engine whose root path is the root path of an engine whose folder moved away (`KanbanHost.retireEngines(replacedBy:)`), and when the watcher of the old engine gives a batch: the engine checks `isAtRoot` before it reads the changed files and again before it stores the result, and on a mismatch it retires and tells the host (`BoardEngine.readsRoot()`). The host keeps the retired engine weakly, and `KanbanHost.close()` closes it, so that its subscriptions end.
        - **DECIDED (the forgiving choice): a view that still holds a retired engine routes to the right engine, and the write is not lost.** Before each call and before each change that it sends, the view follows each engine whose folder moved away (`KanbanGraph.followMovedBoards()`): the board of the working directory resolves again (the new repo at the working directory), and a related board takes the engine of the folder that is now at its path, with its subscribers (`record(_:)`, the Gap 5 rule). A related board that cannot load at its path any more goes away from the view, and the streams of its subscribers end (`SessionFeeds.remove(forBoardAt:)`).
        - When the repo is replaced during a call, `admit` refuses the commit before it writes (`MovedBoards`). The view follows the move and runs the call again on the new engine (`KanbanGraph.followingMovedBoards(_:)`). When a folder of the call moves during each of 3 runs, the call stops with an I/O fault (`EventLogError.fileSystem`) and writes nothing.
        - Tests: `KanbanHostTests.movedEngineAppliesNoFileOfNewRepo` and the "engine of the old repo" tests in `ReplacedRepoTests`.
      - **Note, writes check the files:** each write compares the signature of every log file of each locked board under the lock (`S/Tool/Commit.swift:537-540`). This reads file metadata (one `stat` for each file), not file content. It is what keeps a write safe against another process or a `git pull`. It applies to writes only.
  - **Tests:** a test opens many sessions on the same repo, on a symlink to it, and on a sibling repo that the first repo also reaches as a related board. It then checks that the host has exactly one engine and one watcher for each board. A second test opens two sessions at the same time and checks that the board loads one time.
- Each session has its default board from its working directory. A call that names no board goes to that board.

**Open points (each needs a decision):**

- **M3 → a claim operation.** Proposal: add `claimNextTask(filter:, column:)`. Under the gate and the board lock, it finds the next ready task, assigns the session actor, and moves the task to the given column (default: the column after the first). It returns the task, or `null`. Two sessions then never get the same task. This also works across processes, because the commit checks the signatures under the board lock.
  - **DECIDED: do nothing.** No claim operation, and `nextTask` does not change. The agents coordinate themselves.
- **M4 → a distinct actor for each session.** Proposal: the ACP agent gives each session its own actor (for example `<agent name>-<session id>`, with the display name of the agent). Then `undo` with no argument stays in its session, and the board shows which session did each change. Option: keep one actor, and scope `undo` to the session instead.
  - **DECIDED: an actor for each session.** The ACP agent passes `<agent name>-<short session id>` (with a readable display name) to `host.session(workingDirectory:actor:)`. No change in this package. Known result: old session actors stay in `Board.actors`.
- **M5 → find the board of a subfolder.** Proposal: when `<working dir>/.kanban/` does not exist, search up to the top-level folder of the git repo, and use the first `.kanban/` that exists. When none exists, use the top-level folder of the repo for auto-init. A folder that is not in a git repo keeps the current rule. This changes plan §3.2 ("the tool does not search up").
  - **DECIDED (final, the user): a board exists only in a git repo, at the top folder of the repo.** "`.kanban` is always repo top — there is no such thing as a kanban without a repo — remove all the 'local kanban' complexity." This replaces the decision below where they differ.
    - The board of a session is `<repo top>/.kanban/`, for each working directory in the repo. In a worktree, the repo top is the top folder of that worktree (M6).
    - A working directory that is not in a git repo has no board. Each call gives a clear error, for example `NOT_A_REPO`: "The kanban needs a git repo. `<path>` is not in a git repo."
    - **Remove:**
      - boards in folders that are not git repos, and the locator code that finds them (commit `afca516`, task `^fv1dcq3`);
      - a `board:` path to any folder (commit `107ffed`, task `^8dy1xz2`): a path must be in a git repo, and it names the board of that repo;
      - the key `local/<folder-name>` for a folder outside git and for a subfolder of a repo;
      - a `.kanban/` in a subfolder.
    - **Results:** X11 does not apply to non-git folders any more. G4 (a git failure stops the board from opening) is now the correct behavior, because there is no `local/` fallback for a folder outside git.
    - **M7 DECIDED: the key of a git repo with no usable `origin` remote is its root commit.** The user: "we will need to be able to provide an identifier for a kanban in a repo with no remote."
      - The key is `local/<root commit>`, with the first 12 hex digits of the root commit of `HEAD` (`git rev-list --max-parents=0 HEAD`). When the history has more than one root commit, use the lowest SHA, so the key is the same each time.
      - The key is unique, and it does not change when the folder moves or is renamed. All clones and worktrees of the repo have the same key, as for a repo with a remote.
      - Known results: when the repo later gets an `origin` remote, the key changes to the remote key (as for any remote change, plan §12 item 4). A branch with a different history (an orphan branch) gives a different key.
      - **M8 DECIDED: a repo with no commit gets a first commit.** The user: "just make a first commit."
        - When the repo has no commit, Swift makes one empty first commit before it reads the key. Then the root commit exists, and the key is `local/<root commit>` from the start. The key does not change later (except when a remote is added).
        - The commit must not take the files that the user staged. Thus Swift does not use `git commit`. It makes the commit from the empty tree (`git commit-tree <empty tree> -m "Initial commit" -m "Kanban-Root-ID: <new ULID>"`), and sets the current branch to it (`git update-ref HEAD <commit>`). The index and the working files do not change.
        - **DECIDED (^pwpn97e): the first commit is unique for each repo.** The message has the subject `Initial commit` and a trailer `Kanban-Root-ID: <ULID>` with a new ULID. Without the ULID, two new repos that get the first commit in the same second, with the same author, get the same commit hash, and thus the same key. Then a board sees the tasks of the other board as its own, a cross-board ref gives `NOT_FOUND`, and undo, which finds the home board by its key in the host table (^wwntbag), can find the wrong board. The ULID makes each first commit different, also with the same author and the same time.
        - Test fixtures that make their own first commit before the engine starts (`IntegrationTests/.../Support/TemporaryGitRepo.swift`, `ReadmeExamplesTests.ExampleBoard`) keep that commit. Each one puts a unique value in its message, so its key is unique also without the engine.
        - When git cannot make the commit (for example, the branch cannot be set), the call gives an error that says why.
        - **DECIDED: a missing identity does not stop the first commit.** The author and the committer are `user.name` and `user.email` of the repo config, then of the global and the XDG config (when libgit2 can read them). When a value is missing or empty, the commit uses the macOS user: the full name (`NSFullUserName()`, or `NSUserName()` when it is empty) and the email `<short user name>@users.noreply.testudo.group`. In the App Sandbox, `~/.gitconfig` is usually not visible, so without this fallback a sandboxed app cannot open a session in a new repo.
        - There is no key that the user sets (no `kanban.key` in git config, and no key file).
        - Add tests: a new repo with no commit gets one empty commit and a `local/<root commit>` key; staged files stay staged and are not in the commit; a repo with commits gets no new commit.
  - **DECIDED: always the top folder of the repo.** In a git repo, the board of a session is always `<repo top>/.kanban/` (from `git rev-parse --show-toplevel`), for each working directory in the repo. A `.kanban/` in a subfolder is ignored. Outside a git repo, the board is `<working dir>/.kanban/`, with no search up. The key of the board is the key of the repo. Add tests: a session in a subfolder uses the repo board; a `.kanban/` in a subfolder is not used; a folder outside git keeps its own board.
- **M9 → boards in bare folders, a board ID, collect, and link repair.** The user: "we need to support kanban in git repos and in bare folders. this will mean that a bare folder repo needs to have a stored identifier or name to allow kanban uri linking." This replaces the M5 rule "a board exists only in a git repo" where they differ.
  - **DECIDED: where the board is.**
    - In a git repo, the board is always `<repo top>/.kanban/`. This does not change (M5, M6).
    - Outside a git repo, the board is in the nearest folder, from the working directory up, that has a `.kanban/`. When no folder has one, the board is `<working dir>/.kanban/` (made on the first write). The user: "actually let's make .kanban search up ... that'll work a bit more like how other dotfolders work, and our collect can bail us out." This replaces the "no search up" rule for folders outside git. When boards in subfolders were made by mistake, `collectBoards` combines them.
    - When a session in a git repo finds a `.kanban/` in a subfolder below the repo top, calls use the board at the repo top. The response gives a warning that names the subfolder board and tells the user to run `collectBoards`.
  - **DECIDED: each board has a board ID in its log.**
    - `initBoard` writes one event on the board node with a new ULID, also in a git repo. A board with no ID gets one on its next write. A load never writes.
    - A board has these names. Each one resolves to the board:
      - the board ULID, as a bare ULID: `kanban://<ULID>/<type>/<id>`. A git key always has a `/`, so the two forms cannot be confused;
      - the git key (`origin`, else `local/<root commit>`), while the board is in a repo;
      - each old name that the board log records (see below).
    - When a merge gives a board log with more than one ID event (two clones that each ran `initBoard`), each ID stays a name. The lowest ULID is the primary ID.
    - **Stored refs use the git key when there is one, else the ULID.** This applies to `dependsOn`, an assignee URI, and the tombstone line of a moved task. The input accepts each name.
    - When the engine sees that the git key of the board changed (a new remote, or `git init` above the folder), it records the old git key as an old name on the next write.
      - A loaded engine takes the new key with no restart: when the scan or an expired path-ref record reads a key from git that is not the key of the engine, the engine uses the new key. The key before the change stays a name: the next write records an old git key as an old name, and an old board ID key (a `git init` in a bare folder) as a board ID. Thus the next write does not make a second board ID.
      - The current board of a session outside git takes the git key in the same way. The host watches the parent folder of the board folder. When that watcher sees a change of the board folder, of its `.git` entry, of its git config, or of the parent folder itself, and the board folder has a `.git` entry, the host reads the key from git one time. Thus a read runs no `git`.
    - The host keeps an index of all names (ULIDs, git keys, old names) for each board that it scanned. The scan reads the board node log of each candidate folder one time. The watcher keeps the index current.
    - `Query.boards` and the related-board scan also find sibling folders that have a `.kanban/` and no `.git`.
    - When a scan finds two folders with the same board ULID (for example, a copied bare folder), calls work, and the response gives a warning that names both paths.
  - **DECIDED: `collectBoards(sources:, target:, dryRun:)`.** It combines each source `.kanban` into the target `.kanban`. A source is any folder or board ref.
    - **Changed (endpoint version `2`):** the call takes one required `input` object of the type `CollectBoardsInput`: `collectBoards(input: { sources: [...], target: "...", reach: true, dryRun: true })`. `repairLinks` takes `RepairLinksInput` in the same way: `repairLinks(input: { boards: [...], reach: true, dryRun: true })`.
    - Collect adds the event lines of each source node log to the target node log with the same name, the same as a git union merge. Tasks and comments keep their ULIDs. Columns, tags, and actors with the same slug become one node. Replay decides a field that both boards changed by the event order, and the result lists each such conflict and the value that won.
    - The target board log gets one `collected` event for each source. It holds each board ID, each git key, and each old name of the source, and the source path, the time, and the actor. These become old names of the target.
    - **Changed (2026-10-19):** collect also adds to the target board log each line of the source board log whose `txn` is the `txn` of a merged line. Then each merged transaction has a line in each file that its list names (Q23), and a fresh load of the target applies it. Without this, a load holds each source transaction that also wrote the source board log (for example the first `addTask`, which makes the board). The target keeps its own board ID, git key, and name. A merged board line does not change them. The source values are only in the `collected` event. After the merged board lines, the collect transaction writes one board patch that sets back the name and the git key of the target, and removes each board ID that the target did not have. Its event id is larger than each merged event id, so it wins in the event order. `dryRun` makes the same merge and writes nothing.
    - When the target has no board, collect makes it (with a new ULID). In a git repo the target must be the repo top.
    - Collect locks all the boards and checks that each is compatible (a Rust board stops it with `INCOMPATIBLE_BOARD`). The write is crash safe.
    - Collect removes each source `.kanban` folder after the write.
    - **Changed (2026-10-22):** each line that collect copies into the target carries `copiedBy` with the `txn` of the collect (Q23). A failed write keeps each source `.kanban` folder, and its abort record drops each copied line, so the target shows no event of the failed call. A retry copies the events again with a new `txn`.
    - Collect is final. `undo` does not reverse it. `dryRun: true` reports the slug merges, the conflicts, and the link repairs, and writes nothing.
    - Collect runs `checkLinks` and `repairLinks` on the target. It repairs other reachable boards only when the reach option is set. It always reports the old-name links that it finds in other boards.
  - **DECIDED: `checkLinks` and `repairLinks`.**
    - `checkLinks` (read only) reads the stored refs of the named boards (`dependsOn`, assignee URIs, task URLs in bodies, tombstone lines) and puts each one in a class: **ok**, **old name** (with the current name of the board), **dangling** (no reachable board has the name), or **missing node** (the board is found, the node is not).
    - An old-name link works at read time (readiness and reads use the board that has the old name), and `checkLinks` gives a warning for it.
    - `board(id:)` with an old name gives the board that has it now, with its current names.
    - `repairLinks` rewrites each old-name link to the current name. It writes only to the boards that the call names; the reachable boards are an option. It is a normal transaction: one `undo` reverses it, and `dryRun: true` lists the changes first. It does not change a dangling link.
- **M6 → worktrees.** Proposal: keep the plan rule (each worktree has its own board, joined by git). Option: all worktrees of one repo use the board of the main clone, so that all agents see one board at once. Then the board is not on the branch of the worktree.
  - **DECIDED (final, replaces the decision below): each worktree has its own board, on its own branch.** The user: "I want the kanban commits to travel with the code commits, so I actually want the kanban to be in the worktree, not the main checkout — and we'll merge up kanbans."
    - The board of a session is `<top folder of its worktree>/.kanban/` (from `git rev-parse --show-toplevel`). In the main clone, it is the top folder of the main clone.
    - Task changes are on the branch of the worktree, and they are committed with the code. Boards join when the branches merge (union merge of the log lines, plan §5.2).
    - The host loads each worktree board one time (its folder has its own file identity). Two sessions in the same worktree share one engine. Two worktrees are two engines, because they are two sets of files.
    - All worktrees have the same key. A URI with that key, in a session of that repo, names the current board of the session (plan §12 item 26: the current key resolves to the current directory). From a different repo, it names the first copy in scan order.
    - Known results: agents in different worktrees see the changes of each other only after a merge. Two agents can work on the same task (M3 is "do nothing").
    - The merge depends on S3 (event ids that increase from one call to the next), because the replay order after a union merge is the order of the event ids. S3 is in the bug list of section 11.
    - A bare repo works: each worktree has its own top folder.
    - Add tests: a session in a worktree uses the worktree board; two worktrees are two engines with the same key; a git merge of two worktree branches gives the union of both boards.
  - ~~**DECIDED: all worktrees use the board of the main clone.**~~ (Replaced.) A session in any worktree of a repo reads and writes `<main clone top>/.kanban/` (the folder above `git rev-parse --git-common-dir`). With the host, this is one engine for the whole repo, and each agent sees each change at once. This replaces "the top folder of the worktree" in the M5 decision. Known result: task changes are written in the working copy of the main clone, not on the branch of the worktree. Plan §12 item 26 ("a related key resolves to the first copy in scan order") then applies only to separate clones, not to worktrees. Add tests: two sessions in two worktrees share one engine and see each change at once; a write from a worktree goes to the main clone's `.kanban/`.

## 17. English filters: the filter agent

**REMOVED (2026-12-07, decision of the user, by the coordinator: "i just want to type words in a box and have it treated as a filter. i want the filter language to be shared and generic").** No model translates a sentence into a filter. The query `translateFilter`, the type `FilterTranslation`, the filter agent, its prompt, its name check, the `filterModel` of the host and of `KanbanGraph`, and the codes `FILTER_MODEL_MISSING` and `FILTER_AGENT_FAILED` are gone. The words in a filter box are a filter of the registry language. The text below records the old decision only.

**DECIDED (2026-10-23, a request from KanbanViewKit for the user).** This adds to plan §6.3 and §7.2. The user asked for a small coding agent for the filter language in the engine, not in `KanbanTool`.

A person can type English where a filter goes, for example "bugs that alice has not finished". The filter agent of the engine writes a filter statement from it, for example `#bug @alice !#DONE`. The first client is the filter field of KanbanViewKit (its plan §6.9).

- **In the engine, not in the tool.** The agent is part of `KanbanGraph`. `KanbanTool` does not use it: the agent of a session writes the filter language directly.
- **The host gives the model.** `KanbanGraph(..., embedder: ..., filterModel: (any LanguageModel)? = nil)`, in the same way as the embedder (plan §6.4). With no model, `translateFilter` gives the error `FILTER_MODEL_MISSING`, and the filter language works as before.
- **The query.** `translateFilter(board: ID, text: String!): FilterTranslation!`, with `FilterTranslation { filter: String, message: String, attempts: Int! }`. It is a query: it writes nothing, it is not in the event log, and it pushes no undo entry. When `text` already parses, the engine gives it back with `attempts: 0` and does not call the model.
- **A smart prompt.** The system prompt is a resource of the package, not text in the code. It holds:
  - the grammar of the filter language, each sigil, each operator, the precedence and the implicit AND;
  - each virtual tag and its meaning, and the rules of the default selection. The virtual tags are the cases of `VirtualTag.allCases`: `READY`, `BLOCKED`, `CONFLICT`, `DELETED`, `DONE`, `HIGH`, `MEDIUM`, and `LOW`. `BLOCKING` is not a virtual tag (Q1, C1): `#BLOCKING` is an ordinary tag filter;
  - tested examples of English and the filter statement for each one. Each example is also a test, so it cannot go out of date (the same rule as the tool description, plan §7.1).
- **The vocabulary of the board, on each call.** The engine adds to the prompt the live names of the board: each tag (slug, name and description), each actor (slug and name), and each column (slug, name and board order). It also adds the actor of the caller, so that "my tasks" and "me" become `@<actor>`. Thus the model uses only names that exist, and maps a word such as "finished" or "urgent" to the correct tag or virtual tag.
- **The loop.** The model writes one statement. The engine parses it and resolves each name against the board. A parse error, or a name that names nothing, goes back to the model as the `INVALID_FILTER` message (the position, the specific message and the corrected example), and the model writes again. The engine stops after 3 attempts. The first statement that parses and names only nodes of the board is the result. After 3 failed attempts, `filter` is null and `message` gives the last error.
- **The name check** (`FilterNameCheck`, card ^z794j91). The check parses the statement and reads each `#tag`, `@actor`, and `%column` atom, by name or by a URL of this board. It uses the one name resolution of the filter evaluator (`FilterNames`), so a name passes the check when the evaluator resolves it: a virtual tag of `VirtualTag.allCases` or a live tag after the rename redirect; a live actor by its slug or the slug of its name, or an actor of a different board that a task has as its assignee; a live column by its slug or the slug of its name. A URL of a different board, a `^id` atom, and a `~type` atom pass, because the check does not read them. The board has no projects (plan §2.2), so a `$project` atom gives the parse error of the removed sigil. The parser keeps the text of each atom (`ParsedFilter`), and the first atom in the text with a name that names nothing gives `INVALID_FILTER` at that atom (`FilterSyntaxError.Problem.unknownName`), for example "no tag named `featur`; the nearest tag is `feature`". The nearest name is the name of the board with the smallest edit distance (Levenshtein) to the slug of the name; it is close when the distance is at most 2 and smaller than the length of the name. The example of the message is the statement with the nearest name of the board in place of the atom, close or not; with no name of that kind on the board, it is the example atom of the kind. The filter of `tasks(filter:)` does not change: there, a name that names nothing gives no task.
- **"Me" for a caller that is not an actor of the board** (card ^pmbkng7). **DECIDED (2026-10-24, the user, option 2).** The session actor becomes a node of the board only on its first write (plan §6). Before that write, the vocabulary still tells the model to write `@<slug>` of the session actor for "me", "my", "I", and "my tasks". The decided behavior:
  - *The rule.* The name check accepts the slug of the caller actor in an `@` atom, also when the caller is not yet an actor of the board. The match is the same as for other names: the slug of the name in the atom, in any case, or the local id of an actor URL of this board. Thus "my tasks" of a new caller gives `@<caller slug>`, a valid filter that selects no task, and the model gets no `INVALID_FILTER` message that can change "me" to a different actor.
  - *Only the caller.* Only the slug of the caller actor gets this rule. Each other actor name that names nothing still gives `INVALID_FILTER`, with the same message and example as before. The caller is not a candidate for the nearest name.
  - *The path of the caller.* `FilterNameCheck(over:inBoard:for:)` takes the session actor of the call (`SessionActor?`, the same type as `FilterVocabulary.text(of:for:)`; `nil` is no caller actor). `FilterAgent` gives its caller to the check, so the same rule applies to a text that is already a filter (`attempts: 0`) and to each statement of the loop.
  - *The evaluator.* `tasks(filter:)` needs no rule: there, an `@` atom whose name names no actor matches no task and gives no error (`FilterEvaluatorTests`, "An assignee atom that names nothing matches nothing"). Thus `@<caller slug>` selects no task until the caller is an assignee.
  - *Not changed.* The prompt resource, the vocabulary text, the schema descriptions, and the golden SDL file do not change.
  - *Tests.* `FilterNameCheckTests`: each form of the caller slug passes (the slug, the slug in uppercase, and the actor URL of the board) for a caller that is not an actor of the sample board; an unknown actor that is not the caller gives the same `INVALID_FILTER` as with no caller actor. `FilterAgentLoopTests`: "my tasks" of a caller that is not an actor of the board gives `@<caller slug>` at once (`attempts: 1`, one call with the vocabulary of that caller), and the filter selects no task.
- **No memory.** Each call makes a new `LanguageModelSession`. A call does not see the earlier calls.
- **Tests.** Unit tests drive the loop with a scripted model: a correct statement at once, a parse error and then a correction, a name that does not exist and then a correction, and 3 failed attempts. A test in the nested `IntegrationTests/` package runs the examples of the prompt with a real model.
- **The engine part** (card ^9hqjwt8). These points record how the engine part works:
  - *The path of the model.* The model goes the same way as the embedder: `HostConfiguration.filterModel`, the `EngineLoad` of each board, and `BoardEngine.filterModel`. Each call gives the model of the engine of its current board to its `FilterAgent`, also for a `board` argument that names a different board: all engines of one host have the same model. The `KanbanGraph` init that takes `embeddingWith` is the internal init of the tests, so it gets `filterModel: (any LanguageModel)? = nil` next to `embeddingWith`. The public way for a host is `KanbanHost.configure(locator:embedder:filterModel:)`, where `filterModel` has the default `nil`, so each call of `configure(locator:embedder:)` stays correct.
  - *The board.* `board: ID` takes each board ref form of `Query.cursor`. No value gives the current board. The two queries share one read (`BoardStore.loadedView(ofBoard:)`).
  - *A text that is a filter of the board.* The text must parse and pass the name check. Then the call gives the text as the caller wrote it, `message: null`, and `attempts: 0` (`FilterTranslation.attemptsOfFilter`), and the model gets no call. A text that parses but has a name that names nothing goes to the model, the same as English.
  - *`FILTER_MODEL_MISSING`.* The message tells that the engine has no filter model and that the caller must send the filter language, and then gives the `INVALID_FILTER` message of the text (`KanbanError.filterModelMissing(filterError:)`). Thus a person who typed a filter with an error sees the position and the corrected example.
  - *The seam.* First, `FilterTranslator` was the seam for the loop, and `PendingFilterTranslator` called no model and gave `FILTER_MODEL_MISSING`. The loop (card ^6rxda32) replaced the two types: `FilterAgent` now calls `FilterAgentLoop` (see "The loop part" below).
  - *The tool description.* The description of the `kanban` tool does not name `translateFilter`, because the agent of a session writes the filter language directly.
  - *Tests.* `Tests/FoundationModelsKanbanTests/Filter/TranslateFilterTests.swift`, with `SpyLanguageModel`, a model that records each call and gives no answer: a filter of the board comes back with `attempts: 0`, writes nothing, and the model gets no call; English and a name that names nothing, with no model, give `FILTER_MODEL_MISSING` with the `INVALID_FILTER` error, and write nothing; with a model, English gives the statement of the model with `attempts: 1` and writes nothing (card ^6rxda32). `KanbanErrorTests` has the new code and its message.
- **The prompt** (card ^k1s3550). These points record how the system prompt works:
  - *The resource.* The prompt is `Sources/FoundationModelsKanban/Resources/FilterAgentPrompt.md`, a `.copy` resource of the `FoundationModelsKanban` target in `Package.swift`. `FilterAgentPrompt.load()` reads it from `Bundle.module` at run time. The type is internal: the library has no new public API.
  - *The sections.* The prompt has the rules of the answer (one statement and nothing more; only the names of the board; "me" is the caller actor that the vocabulary gives; read the `INVALID_FILTER` message and write again), a table of the atoms, the operators with the precedence and the implicit AND, a `## Virtual tags` table with one row for each case of `VirtualTag.allCases`, the rules of the default selection, and the examples. The vocabulary of the board (card ^j48gsq3) comes after the prompt.
  - *The examples.* An example is a line `English: <text>` with the line `Filter: <statement>` directly after it (`FilterAgentPrompt.englishLabel`, `FilterAgentPrompt.filterLabel`). `FilterAgentPrompt.examples` reads each pair. The examples use only the names of the sample board of `FilterEvaluatorTests` (the tags `bug`, `feature`, `docs`, and `defect`, the actors `alice` (Alice Smith) and `will`, and the columns `todo`, `doing` (In Progress), `review`, and `done`), and the prompt tells the model that the examples are on a sample board. No example says "me", because the result of "me" depends on the caller. The integration test of the examples (card ^sq21qxn) reads them with `FilterAgentPrompt.examples` through `@testable import`, so a new example needs no code change.
  - *One list of virtual tags.* The list stays in `VirtualTag.allCases`. A test reads the `## Virtual tags` table of the prompt with the same reader as the table of the `kanban` skill (`KanbanSkillTests.virtualTagNames(inTableOf:)`), and compares the names with `VirtualTag.allCases`. `BLOCKING` is in the prompt only as an ordinary tag (Q1, C1).
  - *Tests.* `Tests/FoundationModelsKanbanTests/Filter/FilterAgentPromptTests.swift`: the text of `load()` is the text of the resource file; the virtual tag table names each virtual tag in order; each English line has a filter line; the reader on a known text; and one test case for each example that parses with the filter parser, and one that passes the name check on the sample board with the parsed filter.
- **The vocabulary** (card ^j48gsq3). These points record how the vocabulary of the board works:
  - *The function.* `FilterVocabulary.text(of:for:)` is a pure function: the read view of the board and the session actor of the call (`SessionActor?`) give the Markdown text of the vocabulary. The loop of the filter agent (card ^6rxda32) adds the text after the system prompt. The type is internal: the library has no new public API.
  - *The parts.* The text starts with the heading `## The vocabulary of the board`. Then it has the parts `### Tags`, `### Actors`, `### Columns`, and `### The caller`. A name is the slug in code font, then the name in parentheses when the node has a name. A tag also has its description after a colon when its body is not empty. Each line break of the description becomes a space, so that each tag stays on one line. A list with no item has the line `- none`.
  - *The names.* The tags are the tags that `Board.tags` lists: each live tag that is not renamed (`Graph.boardTagSlots`). A renamed tag is not in the list, because the name check sends its name to the new tag. The actors are the live actors of the board. The columns are the live columns, numbered from 1 in board order (`ColumnOrder`), so that the model can find the first column and the terminal column.
  - *The order.* The tags and the actors are in slug order, and the columns are in board order. Thus two calls on the same board give the same text, and a test compares the full text.
  - *No project part.* The board has no projects (plan §2.2), so the text has no project part.
  - *No virtual tag part.* The system prompt has the table of the virtual tags (`VirtualTag.allCases`), so the vocabulary does not name them again.
  - *The caller.* With a caller actor, the part gives the slug and the name of the actor, and tells the model to write `@<slug>` for "me", "my", "I", and "my tasks". With no caller actor (`nil`), the part tells that these words have no meaning, and that the model must not write an `@` atom for them. The slug comes from the session actor, also when the actor is not yet a node of the board.
  - *Tests.* `Tests/FoundationModelsKanbanTests/Filter/FilterVocabularyTests.swift`, on the sample board of `FilterEvaluatorTests` with a name and a description on the tag `bug` and the column `backlog` (the order of `todo`, and a slug that sorts first): the full text with the caller actor `alice`; the full text with no caller actor; the full text of a board with no tags and no actors; and two calls that give the same text. `ReadinessFixture.addTag` has the new parameters `named` and `describedAs`.
- **The loop part** (card ^6rxda32). These points record how the loop works:
  - *The type.* `FilterAgentLoop` (`Sources/FoundationModelsKanban/Filter/FilterAgentLoop.swift`) is the loop. `FilterAgent` gives it the filter model and the name check of the board. The type is internal: the library has no new public API.
  - *The session.* Each call makes one new `LanguageModelSession(model:instructions:)`. The instructions are `FilterAgentPrompt.load().text`, a line break, and `FilterVocabulary.text(of:for:)` with the session actor of the call. The prompt ends with a line break, so a blank line comes before the vocabulary. The first prompt is the text as the caller wrote it. The `INVALID_FILTER` error of the text itself does not go to the model, because for English text it tells nothing useful.
  - *The attempts.* `FilterAgentLoop.attemptLimit` is 3. The engine reads each answer (see the next point) and runs `FilterNameCheck.check` on it. The first statement that passes gives `{ filter: <statement>, message: null, attempts: <n> }`. A statement that fails gives its `INVALID_FILTER` message (`KanbanError.message`: the position, the specific message, and the corrected example) as the next prompt, in the same session. After 3 failed statements, the result is `{ filter: null, message: <message of the last error>, attempts: 3 }`, and the model gets no fourth call.
  - *A forgiving read of the answer.* A model can wrap the statement. Before the check, the engine removes the white space around the answer, a code fence around it (also with a language after the opening fence, and also with no closing fence), the filter label `Filter:` of the prompt examples at its start, and a code span around it. The steps run again until a full round does not change the text, so the wraps can be in each order (for example a code span around the label, ``"`Filter: #bug`"``). A code fence starts with a line of 3 or more backticks and closes with a run of at least as many backticks at the end. A code span starts and ends with a run of the same number of backticks, and its content has no run of that number (so ```` "```#bug```" ```` on one line is a code span, and ``"`#bug` || `#feature`"`` is not one code span and does not change). The `filter` of the result is the statement after this read. No filter statement starts with these marks, so the read changes no statement that parses.
  - *A cancel of the call.* The call stops only for the cancel of its own task. When the task of the call is cancelled, the loop gives the `CancellationError` unchanged (or a new `CancellationError` when the model gives a different error for the cancel), not `FILTER_AGENT_FAILED`. `FilterAgentLoop.translate`, `FilterAgent.translate`, and the `translateFilter` resolver throw untyped errors for this, as many other resolvers of the schema do. The cancel cannot leave `KanbanGraph.execute` as a throw: the GraphQL executor catches each resolver error into the `errors` list of the response, and the toolkit gives an error that is not a `CodedError` the code `INTERNAL`. This is the nearest correct way: the agent and the resolver give the cancel unchanged, and the response of a cancelled call has `INTERNAL`, not the `FILTER_AGENT_FAILED` message that tells the caller to send the call again. The host of a cancelled tool call does not read that response.
  - *`FILTER_AGENT_FAILED`* (new code). An error of the model (the session throws, for example because the model is not available), or a prompt resource that the engine cannot read, gives `KanbanError.filterAgentFailed(reason:)`. The reason is the text of the error (`String(describing:)`). The error counts no attempt: the call gives this error and no `FilterTranslation`. The message: "The filter agent stopped before it wrote a filter: <reason> No attempt counts. Send the call again, or send the text in the filter language."
  - *The schema description.* The description of `Query.translateFilter` names the attempt limit, the null filter after the last failed attempt, and `FILTER_AGENT_FAILED`. The golden SDL file `Tests/Fixtures/kanban.graphql` has the same text. The description of the `kanban` tool still does not name `translateFilter`.
  - *The integration test* (card ^sq21qxn) calls `translateFilter` with a real model through `KanbanHost.configure(locator:embedder:filterModel:)`, and reads the examples with `FilterAgentPrompt.examples`. The loop needs no other API for it.
  - *Tests.* `Tests/FoundationModelsKanbanTests/Filter/FilterAgentLoopTests.swift`, on the board of `FilterVocabularyTests` with the caller actor `alice`: a correct statement at once gives `attempts: 1`; a parse error and then a correction give `attempts: 2`, and the second prompt is the `INVALID_FILTER` message; a name that names nothing and then a correction give `attempts: 2`; 3 failed attempts give no filter, the last error, `attempts: 3`, and no fourth call; two calls do not share a session; each wrapped answer gives the statement, also a code span around the label, a code fence on one line, a code span of two backticks, and a code fence of four backticks; an answer that is not one code span does not change; an error of the model gives `FILTER_AGENT_FAILED` and counts no attempt; a cancelled call gives the `CancellationError`, not `FILTER_AGENT_FAILED`, also when the model then gives an error. Each test compares the full translation and the full list of the calls (the instructions and the prompt entries of each call). `SpyLanguageModel` now plays a script of answers (`SpyModelAnswer`: a text or a failure) and records each call (`SpyModelCall`). `TranslateFilterTests` runs English with a model through the query. `KanbanErrorTests` has the new code and its message.
- **The integration test** (card ^sq21qxn). These points record how the test of the examples with a real model works:
  - *The test.* `IntegrationTests/Tests/FoundationModelsKanbanIntegrationTests/FilterAgentExampleTests.swift` has one test case for each example of `FilterAgentPrompt.load().examples`. Thus a new example of the prompt resource is tested with no code change. The model is Qwen 3.8 (`mlx-community/Qwen3.8-27B-mxfp4`), the same `PooledModel` as `ModelVariablesTests`. As in that test, a machine with no Metal device fails the test: it does not skip.
  - *No public API.* `swift test --package-path IntegrationTests` builds the debug configuration, which turns on testability for the root package. Thus `@testable import FoundationModelsKanban` reaches the internal `FilterAgentPrompt` and `FilterTranslation`, and the library has no new public API. A release build of the integration package (`-c release`) cannot compile the test. CI runs the debug build.
  - *The host.* `KanbanHost.configure(locator:embedder:filterModel:)` must run before the first session loads a board, and the suites of the integration package run at the same time in one process. Thus each integration test gets its sessions from `IntegrationHost.session(workingDirectory:actor:)`, which configures `KanbanHost.shared` one time, before the first session, with the default locator, no embedder, and the model as the filter model. The model tests share one `PooledModel` of the shared `ModelPool`, so the process loads the model one time.
  - *The fixture board.* For each example, the test makes a new git repo and adds the board through the GraphQL API: the actors `alice` (Alice Smith) and `will`, the column `doing` with the name In Progress, and tasks with each tag of the examples, in each column, open, done, blocked, and deleted. Most open tasks are in `todo`, so `%todo #LOW` selects a task. The board has no task with a conflict block, because only a merge of two logs makes one: `#CONFLICT` selects no task there.
  - *The checks.* The statement of the model must come back with no message. A second `translateFilter` call with the statement must give the statement back with `attempts: 0` and no message, so the statement parses and passes the name check. The task list of the statement must be the same full response as the task list of the statement of the example. The test does not compare the text of the two statements, because the model can write an equal statement in a different form.
  - *The record.* The attachment `translate-filter.json` of each test case holds the translation of the English text, with its attempts. The output of `swift test --attachments-path <folder>` names each attachment file.

## 18. Stale writes: `version`, `ifVersion`, and `STALE_WRITE`

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^3hrp4hv).** This adds to plan §4.1, §4.2, and §4.4. KanbanViewKit edits the title and the body of a task in place (its plan §3.4). Two editors can edit the same task, and the second write must not write over the first write with no warning.

- **The version of a node.** Each node type has the field `version: ID` on the `Node` interface. The version is the ULID of the last event of the node. Replay already sorts the events of a node by event id, so the fold records the id of the last event. No patch stores the version, and the log has no new field or counter. Each write of the node gives a new version. A write that changes nothing writes no event, so the version does not change. An abort record removes the events of its transaction before the fold, so a rolled-back write does not change the version. The version is null only for the empty board in memory of a repo with no board log.
- **`ifVersion` on `updateTask`.** `UpdateTaskInput` has the optional field `ifVersion: ID`. When it is set and it is not the current version of the task, the call gives `STALE_WRITE` and writes nothing: no event, so no undo entry. The check runs in the body of the call, under the commit retry loop, so it reads the same graph that the write changes.
- **`STALE_WRITE`.** The message names the task ref as the call wrote it, the given version, and the current version, and tells the caller to read the task again, or to send no `ifVersion` to write over the change.
- **No `ifVersion`.** The call works as before.
- **Forgiving input.** The check ignores the case and the spaces at the two ends of the version. A text that is not a ULID is never the current version, so it gives `STALE_WRITE` with the current version. The input aliases of `ifVersion` are `version`, `expectedVersion`, `baseVersion`, `ifMatch`, and `etag`.
- **`moveTask` has no `ifVersion`.** A move is never refused (KanbanViewKit D100). The schema validation refuses an `ifVersion` field in the input of `moveTask`.
- **Tests.** `Tests/FoundationModelsKanbanTests/Mutations/StaleWriteTests.swift`: the version is the id of the last event and a write changes it; the current version writes, also in lowercase with spaces; an old version gives `STALE_WRITE` and writes nothing, also through an alias; no `ifVersion` writes after a different write.

## 19. The transaction of a call in `extensions.txn`

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^2wt92qg).** This adds to plan §4.4 and §6.5. KanbanViewKit sends `undoChange(input: { txn: <id> })` and `redoChange(input: { txn: <id> })` for one transaction of the user (its plan §3.4, §6.4). Before this change, only `undoChange` and `redoChange` gave a `txn` (in their `Change`). A client had to read `Board.history` to find the `txn` of a different mutation.

- **The form: `extensions.txn`.** The response of a call that writes gives the ULID of its transaction in `extensions.txn`, beside `extensions.warnings` and `extensions.rewrites`. The schema does not change: no mutation result type gets a `txn` field. This is the form of the TestudoApp design (KANBAN-6: "The response gives the transaction id in `extensions.txn`"). The toolkit of FoundationModelsExtras already has the hook (`GraphQLRunContext.responseExtensions()`), so `KanbanContext` only gives the key.
- **The value.** The `txn` is the transaction of the events that the call wrote, so `undoChange(input: { txn: <that txn> })` reverses the call. The commit writes the events of the run that made the response: a call that runs again after a changed log makes a new response with the `txn` of the new run.
- **One document, one transaction.** A document with more than one mutation field is one transaction (plan §6.5). Its response has one `extensions.txn`, and each field wrote in it. This also holds for a call that writes to more than one board.
- **No write, no `txn`.** A call that keeps no patch gives no `txn`: a query, a field that the call refused (for example `STALE_WRITE` or `NOT_FOUND`), a `dryRun`, and a patch that changes nothing. A call that fails as a whole, for example with `BOARD_BUSY`, wrote nothing, so its response has no `txn`.
- **The response of `undoChange` and `redoChange`.** Their `extensions.txn` is the transaction of the undo or the redo itself, the same as their `Change.txn`. `Change.undoes` is the transaction that they reverse.
- **A subscription.** An event of `Subscription.changes` has no `extensions.txn`: each `Change` of the event has its `txn`.
- **Tests.** `Tests/FoundationModelsKanbanTests/Undo/ResponseTransactionTests.swift`: `addTask`, `updateTask`, `moveTask`, and `deleteTask` each give the `txn` of the events that they wrote; `undoChange` with that `txn` reverses the call; a document with three mutation fields gives the one `txn` of all its events; a query, a no-op `tagTask`, a stale `updateTask`, a `moveTask` of a missing task, and a `repairLinks` `dryRun` give no `txn`.

## 20. Lists of task ids: `moveTasks`, `deleteTasks`, and `undeleteTasks`

> **Replaced in part by §49 (2026-12-09).** The input aliases of `id` and the read of a JSON array in one string as a list are gone: GraphQL is strict, and a JSON array in one string is one item (the user's ruling "Merge; strict values too").

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^5yygn91; option A).** This adds to plan §4.2. In KanbanViewKit, a drag of many selected cards is one call, and the user can delete or archive many selected tasks (its plan §3.4). The TestudoApp design KANBAN-8 names the list mutations `moveTasks` and `deleteTasks`. The user said: "for KANBAN-8, moveTasks and deleteTasks are enough".

- **Three new mutations, with the KANBAN-8 names.** `moveTasks(input: MoveTasksInput!): [Task!]`, `deleteTasks(input: DeleteTasksInput!): [Task!]`, and `undeleteTasks(input: UndeleteTasksInput!): [Task!]`. GraphQL gives one result type to each field, so a field cannot give one `Task` for one id and a list for a list of ids.
- **The singular mutations do not change.** `moveTask`, `deleteTask`, and `undeleteTask` keep `id: ID!` and the result `Task`. graphql-swift refuses a `$id: ID!` variable in a `[ID!]!` position (the rule VariablesInAllowedPosition), so a list type on the singular `id` breaks the documents of today. Thus acceptance criterion 1 of the card changes to the plural name: `moveTasks(input: { id: [a, b, c], column: "doing", before: x })`.
- **`id` is `[ID!]!`, and it is forgiving.** One id that is not a list is a list of one (GraphQL input coercion). A JSON array in one string is a list (Q13). The input aliases of `id` are the aliases of a task ref and `ids`, `tasks`, `taskIds`, `refs`, `uris`, and `keys`. A task that the list names two times is in the result one time, at its first place. An empty list writes nothing and gives an empty list.
- **One transaction.** The call resolves each ref, and then writes each patch in one field body, so one `undoChange` with the `extensions.txn` of the call (§19) reverses all of it.
- **A ref that names no task.** The call writes nothing. One such ref gives `NOT_FOUND` with that ref. Two or more give `NOT_FOUND` with each ref, in the order of the list (`KanbanError.nodesNotFound`). A different error of a ref, for example `AMBIGUOUS_ID`, also stops the call.
- **The board.** The first ref names the board of the call. Each task is on that board: a URI of a task of a different board is a ref that names no task. `MoveTasksInput` has no `board` field, so a move of many tasks to a different board is not in this change.
- **The place of the block.** `moveTasks` puts the tasks as one block, in the order of the list. The first task goes to the place of the input, with the rules of `moveTask` (`ordinal`, `before`, `after`, or the end of the column; P1 for a ref that names no task). Each next task goes just after the task before it. No column puts the block in the column where the first task shows.
- **No version check.** A move is never refused (KanbanViewKit D100). `MoveTasksInput` has no `ifVersion` field.
- **The verbs `archive` and `unarchive`.** `archiveTasks` and `unarchiveTasks` are to name `deleteTasks` and `undeleteTasks` through the verb synonyms.
- **OPEN: the name rewrite ties the singular and the plural forms.** Step 4 of the name matcher of FoundationModelsExtras (`NameWords.mutationVariants`) puts the number forms in the same tier as the forms as written. Now that the schema has `deleteTask` and `deleteTasks`, the names `archiveTask`, `archiveTasks`, `restoreTask`, and `mvTask` each match two mutations and give `AMBIGUOUS_NAME`. The correction is in the toolkit: try the forms with the number as written first, and the number forms after them.
- **Tests.** `Tests/FoundationModelsKanbanTests/Mutations/TaskListMutationTests.swift`: a move before a neighbor in a different column, a move with no column, a move with no place, one id that is not a list, a repeated id, a delete and an undelete of a list, a JSON array in a string, an empty list, the `archiveTasks` and `ids` names, one transaction that one `undoChange` reverses for each of the three mutations, and refs that name no task. `ResponseTransactionTests` also runs `moveTasks` and `deleteTasks`.

## 21. Review: `rejectTask`, a move back with a comment

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^k4s5628; the user decision D92).** This adds to plan §4.2. The agent moves a task to Done itself, and the user does not accept each task (TestudoApp D92). The user can move a card back, with a comment that goes to the agent (D92 (e)). KanbanViewKit has the verb "reject with a comment" for this (its plan §3.4). The review has no accept verb.

- **One new mutation.** `rejectTask(input: RejectTaskInput!): Task`. The input has `id`, `comment`, `column`, `ordinal`, `before`, and `after`. Before this change, the client sent `moveTask` and `addComment` as two mutations.
- **The name `rejectReview`.** KanbanViewKit calls the verb `rejectReview {id, comment}`, so `rejectReview` is an alias of `rejectTask` in the `Mutation` table of `KanbanFieldAliases`. No verb synonym of the toolkit names `reject`, and no mutation name is one letter from `rejectTask`, so the alias names one mutation and gives no `AMBIGUOUS_NAME`.
- **One transaction.** The call adds the comment to the task and moves the task in one field body, so the `extensions.txn` of the call (§19) is the one transaction of both patches, and one `undoChange` removes the comment and moves the task back. The `changes` event of the call holds the new comment (`CREATED`) and the moved task (`UPDATED`).
- **The author.** The author of the comment is the session actor of the call. The input has no `actor` field.
- **The comment.** `comment` is `String!`: a call with no comment fails the schema validation (`GRAPHQL_VALIDATION_FAILED`) and writes nothing. A comment that is empty or holds only white space gives the new code `EMPTY_COMMENT` (`KanbanError.emptyComment`), and the call writes nothing. The decode of the input gives this error, before the resolver runs. The comment is stored as the caller wrote it. The input aliases of `comment` are `body`, `message`, `text`, `reason`, `feedback`, `note`, and `notes`. `RejectTaskInput` has no `body` field, so the `body` aliases of the tables that apply to each input do not apply there.
- **The column.** A `column` field has the rules of `moveTask`: a full URI, the slug, or a name, and a slug that no column has makes the column. No `column` gives the column before the column where the task shows, in board order (`ColumnOrder`): from Done to the column before Done, and from Review to the column before Review. No `column` on a task in the first column gives the new code `NO_PREVIOUS_COLUMN` (`KanbanError.noPreviousColumn`), with the task ref and the slug of the first column, and the call writes nothing.
- **The place.** The place fields `ordinal`, `before`, and `after` have the rules of `moveTask`, also P1 for a ref that names no task. No place puts the task at the end of the column. The input aliases of `id`, `column`, `before`, and `after` are the aliases of `MoveTaskInput`.
- **No board field.** The task stays on its board.
- **No version check.** A move is never refused (KanbanViewKit D100). `RejectTaskInput` has no `ifVersion` field.
- **Tests.** `Tests/FoundationModelsKanbanTests/Mutations/RejectTaskTests.swift`: a task in Done goes to the column before Done with the comment; `column: "doing"` moves the task to Doing; `before` with no column; the name `rejectReview`; one transaction that one `undoChange` reverses; the `changes` event; an empty comment, a comment of white space, and no comment write nothing; a task in the first column with no column writes nothing. `AliasTableTests` has the input aliases of `rejectTask`, and `KanbanErrorTests` has the two new codes.

## 22. The column trigger: `trigger` and `next` in the frontmatter of the column body

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^bgkcp8e; TestudoApp KANBAN-2, D29, D46, D47, D49).** This adds to plan §3.1 and §4.2. KanbanViewKit has the command "Set Column Trigger…" (its plan §3.2, §3.4). A trigger is a skill that runs when a task enters the column. The skill tells if the task moves to the next column when the skill ends, and the default is to move (D29). This package reads and writes the trigger. It does not run it: the `TriggerRunner` of KANBAN-1 does, in Step 3 (D46, D56).

- **The place: the frontmatter of the column body (KANBAN-2, D47).** The configuration is YAML frontmatter at the top of the column `body`: `trigger: <skill>` and `next: <true or false>`. The body is already Markdown in the event log, so the trigger has history, undo, and git merge. There is no new file and no new stored property. A frontmatter starts with a `---` line at the top of the body and ends at the next `---` line (`FrontmatterDocument.split(text:)` of FoundationModelsExtras). A `---` line with no closing `---` line is not a frontmatter.
- **The read: `Column.trigger: String` and `Column.next: Boolean!`** (`ColumnTrigger`). The YAML parser is `YAMLValue.parse(_:)` of FoundationModelsExtras, so this package has no new dependency. A body with no frontmatter, an empty frontmatter, no key, or `null` gives `trigger: null` and `next: true`. A `trigger` text has no white space at its ends, and text with no other character is no trigger. The read is forgiving: a `next` in quotes, for example `"false"`, `"No"`, or `"on"`, in any case, gives its Boolean.
- **A frontmatter that is not valid.** YAML that does not parse, a frontmatter that is not a mapping of keys, a `trigger` that is not text, and a `next` that is not true or false each give the default of the value: no trigger, and `next: true`. The read never fails. A write never stops for it: `addColumn` and `updateColumn` write the body, and the response gives the warning `INVALID_COLUMN_FRONTMATTER`. The warning names the column and the problem, with the line of the body when the parser gives it. Only a call that gives a body, a trigger, or `next` gets the warning, so a rename of a column with a bad body gives no warning.
- **The write: `trigger` and `next` in `AddColumnInput` and `UpdateColumnInput`.** The call writes them into the frontmatter of the body: the new body of the input, else the current body. The write changes only the line of the key (`FrontmatterLines`): it does not encode the YAML again, so each other key keeps its place, its form, and its comments, and the text after the frontmatter does not change. A key that the frontmatter has gets its new value in its place; a key that it does not have goes after the last line; a body with no frontmatter gets one. The indented lines after a key line are part of its value, so they go with the key, and a second line of the same key also goes. A frontmatter with bad YAML also gets the key line. The line end of a new line is the line end of the opening fence.
- **The value of a written `trigger`.** The plain text when YAML reads it back as the same text, else the text in double quotes: for example `yes`, `1`, and `a: b` go in quotes. A trigger has no white space at its ends.
- **`null` removes the key.** `trigger: null`, a trigger of empty text, and `next: null` remove the key. A frontmatter with no key left goes, so the body is the text after it; when that text itself starts with a `---` line, an empty frontmatter stays in front of it.
- **One change, one patch.** The call writes the body change as the one `edit` of its patch, so one `undoChange` of the `extensions.txn` (§19) gives back the body and the trigger before the call. `Column.trigger` and `Column.next` are tracked fields (`NodeUpdate.fields`), so the `changes` event of a write gives the body diff, the changed typed fields, and the new node.
- **The input aliases.** `skill`, `triggerSkill`, `onEnter`, and `onEntry` name `trigger`; `autoAdvance`, `advance`, `moveNext`, and `goNext` name `next`. The aliases apply to `AddColumnInput`, `UpdateColumnInput`, and the `Column` type.
- **Not in this change.** `wipLimit` and `moveColumn`, the rest of KANBAN-11. `Column.taskCount` is already a field (Q19).
- **Tests.** `Tests/FoundationModelsKanbanTests/Body/ColumnTriggerTests.swift` reads the trigger of each body form and writes each change of the keys. `Tests/FoundationModelsKanbanTests/Mutations/ColumnTriggerMutationTests.swift`: a column with no frontmatter; a body write; a body with bad YAML and its warning; `updateColumn` with a trigger and with a null trigger; `addColumn` with a trigger and `next: false`; the aliases `skill` and `autoAdvance`; the `changes` event; and one `undoChange`. `KanbanToolTests` runs the column trigger example of the tool description.

## 23. The history of one task: `Task.timeline`

**DECIDED (2026-10-23, a request from KanbanViewKit, card ^qysw43g; TestudoApp KANBAN-13, D45, D56).** This adds to plan §4.1 and §6.5. KanbanViewKit shows the history of one card: each move, each field change, and each comment, with the actor and the time. `Board.history` gives the transactions of the full board, so a client that wants one task reads each transaction of the board. `Task.timeline` gives the history of one task, and reads only the events of that task.

- **The field.** `Task.timeline(first: Int = 20, after: String): [TimelineEntry!]`. It is a plain list, the same as `Board.history`, not a connection. The default of `first` is the default page of `Board.history` (`TimelineArguments.defaultPageSize`). A negative `first` gives no entries, and an explicit `null` gives the default.
- **The entry.** `TimelineEntry` has `cursor`, `txn`, `at`, `actor`, `undone`, `kind`, `from`, `to`, `field`, `comment`, and `commentUpdate`. The new enum `TimelineKind` has `MOVE`, `FIELD`, and `COMMENT`. `commentUpdate` is an `UpdateKind`, and `field` is a `FieldChange`, the types of `Board.history`.
- **The reads: `NodeLogs` in the live graph.** The live graph keeps the events of the board grouped by node (`NodeLogs`), and `BoardSource.logs` gives them to a read view. A load groups the global event list by node. A commit merges its new events into the log of each node, in id order. An apply of changed files groups the global event list again. The timeline reads only the log of the task and the log of each of its comments, live or deleted (`Graph.allComments(ofTaskAt:)`), so a board with many tasks does not make the read slower. A board in memory only has no node logs, so the call groups the global event list of the working copy. `LiveGraphApplyTests` checks that the logs after a commit or an apply are the same as the logs of a fresh load.
- **The undone state.** `NodeLogs` also keeps the undo targets of the board (`UndoneState.targets(of:)`), so `TimelineEntry.undone` comes from the same rules as `Change.undone` (§6.5): `true` when a later transaction that is not undone reverses the transaction.
- **The fold.** The timeline folds each log one transaction at a time, in the order of the transaction ULIDs (`TransactionStep.steps(folding:for:)`), and compares the node just before and just after each transaction. A transaction whose events come before an event that the fold already applied, for example after a union merge of two branches, folds the events so far again in id order, the same as replay.
- **The values.** A `FIELD` entry gives only a stored field of the task (`TaskObject.storedFields`): `body` as a diff, `deleted`, `title`, and the `assignees`, `tags`, and `dependsOn` edges as the URIs that the log stores, with `added` and `removed`. It gives no read-time marker and no derived field, for example `ready`, `virtualTags`, or `blockedBy`. The column is not a `FIELD` entry: a change of the column gives a `MOVE` entry, with `from` and `to` as `Column` objects, live or deleted. A change of the ordinal only, a reorder in the same column, gives no entry. The add of a task gives a `MOVE` entry with `from: null`, and a `FIELD` entry from `null` for each stored field that it sets.
- **The comments.** A `COMMENT` entry gives the comment, live or deleted, and how it changed: `CREATED`, `UPDATED` with the diff of the comment body in `field`, `DELETED`, or `RESTORED` (`UpdateKind(from:to:)`, the rule of `NodeUpdate.kind`).
- **The order.** The newest transaction comes first. Inside one transaction, the move comes first, then the change of each stored field in field order, then the change of each comment in the order of the comment ULIDs.
- **The pages.** The cursor of an entry is `<txn>:<place>`, with the place of the entry in its transaction from zero (`TimelineCursor`). `after` takes a cursor or a txn, in any case and with spaces at its ends: a txn starts the page at the first entry of an older transaction. Text that is not a cursor reads as a txn, the same as `history(since:)`: the ULID text sorts in time order, so `after` never gives an error.
- **A change of this call.** The timeline reads the committed log, the same as `Board.history`, so a change of the same call is not in the list.
- **The actor.** `TimelineEntry.actor` and `Change.actor` share one resolve (`BoardView.envelopeActor(for:)`): a deleted actor gives the tombstone.
- **The input aliases.** `history`, `activity`, `events`, `log`, and `taskHistory` name `timeline` on `Task`. The aliases of the page size of a list name `first`, and `cursor` names `after`.
- **The tool description.** The description of the `kanban` tool tells how to read the timeline, with an example query (`KanbanTool.timelineExample`).
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Undo/TaskTimelineTests.swift`: the moves, the field changes, and the comments of a task with each actor; the added and removed members of a list field; the add, the body change, and the delete of a comment; the undone state; the pages with a cursor, with a txn in lowercase, and with a negative `first`; and a board with many tasks. `Tests/FoundationModelsKanbanTests/Events/NodeLogsTests.swift`: the grouping, the merge, and the undone state. `LiveGraphApplyTests` checks the logs after an apply, and `KanbanToolTests` runs the timeline example of the tool description.

## 24. The span of a filter error in `extensions.start` and `extensions.end`

**DECIDED (2026-10-24, a request from KanbanViewKit, card ^jwqww50).** This adds to plan §4.4 and §6.3. §41 replaces the code of this section: the error is now `INVALID_QUERY` of the registry (`SearchQueryError`), with the same keys `start` and `end` and the same unit. Read `INVALID_FILTER` below as `INVALID_QUERY`. The filter field of KanbanViewKit underlines the part of the filter that is not valid. Before this change, the place of the error was only in the message text (`at N..M: …`), so the kit read the numbers from that text.

- **The keys.** An `INVALID_FILTER` error gives `extensions: { code: "INVALID_FILTER", start: N, end: M }`. `start` and `end` are JSON numbers. They are the numbers of the message, so the message text does not change.
- **The unit.** `start` and `end` count Swift `Character`s (extended grapheme clusters) from the start of the filter text. This is the unit of `KanbanError.invalidFilter(position:)` and of the message (F11). An emoji is one character, also when it is two UTF-16 units: in `(#🐛 &&)`, the `&&` is at `start: 4, end: 6`, and in UTF-16 units it is at `5..<7`.
- **The end is exclusive.** The span is the half-open range `start..<end`. The message writes the same two numbers as `start..end`.
- **`FILTER_MODEL_MISSING`.** This error holds the `INVALID_FILTER` error of the text of `translateFilter` (§17), so it gives the same `start` and `end` as that error. No other case of `KanbanError` holds a filter error. A subscription with a filter that is not valid gives the same `INVALID_FILTER` error, with the keys.
- **Other errors do not change.** Each other error gives only `code` in `extensions`.
- **The toolkit.** `CodedError` of FoundationModelsExtras has the new requirement `extensionFields: [String: Map]`, with a default of no key, so the errors of each other package do not change. `GraphQLError.coded(as:)` puts the fields into `extensions` of a resolver error, and `CodedErrorJSON` writes them beside `code` in the response of a call that fails as a whole (`responseJSON`). `code` always wins over a field with the key `code`. `KanbanError.spanStartKey` and `KanbanError.spanEndKey` name the two keys.
- **The schema.** The schema has no description of the `INVALID_FILTER` error, so the schema text does not change.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `ErrorCoverageTests`: `tasks(filter:)` with `(#bug &&)` and with `(#🐛 &&)` gives the full error JSON with `code`, `start`, and `end`. `TranslateFilterTests`: a name that names nothing, with no filter model, gives the full `FILTER_MODEL_MISSING` error JSON with the span of the name. `KanbanErrorTests`: the fields of `INVALID_FILTER` and `FILTER_MODEL_MISSING`, no field for each other case, and the response of a call that fails with `INVALID_FILTER`. The tests of the toolkit are in `GraphQLResponseConventionTests` of FoundationModelsExtras.

## 25. Move a column: `moveColumn`

**DECIDED (2026-10-25, a request from KanbanViewKit, card ^gg42ftc; option (a) of the request).** This adds to plan §4.2. `UpdateColumnInput.order` is an integer sort key, and two columns with the same order sort by slug. When two neighbor columns have adjacent orders (for example 3 and 4), no integer is between them, so one `updateColumn` call cannot put a column between them. Before this change, the client changed the orders of many columns, with many writes and many undo steps.

- **One new mutation.** `moveColumn(input: MoveColumnInput!): Column`. The input has `id`, `before`, and `after`. Each field takes the forgiving column refs of `RefResolver`: a full URI, the stored form `column/<slug>`, the slug, or a name that gives the slug. An `id` that names no live column gives `NOT_FOUND`, and the call writes nothing. `addColumn(order:)` and `updateColumn(order:)` do not change.
- **One transaction.** The call writes one `set` of the order for each column whose order changes, in one field body, so one `undoChange` with the `extensions.txn` of the call (§19) gives back all the orders. This is the same as the list mutations of §20.
- **The place.** `after: X` puts the column directly after X. `before: Y` puts the column directly before Y. The board order for these rules is the order of the other live columns, without the moved column.
- **Two refs.** `moveTask` gives `CONFLICTING_PLACEMENT` for two place fields. `moveColumn` accepts `after` and `before` together when they name two neighbors: the column then goes between them. When they are not neighbors, the place is not clear, so the call gives `CONFLICTING_PLACEMENT` (the new case `KanbanError.conflictingColumnPlacement`, with the two refs as the call wrote them) and writes nothing. The resolver gives this error, not the decode of the input, because the check needs the board order. The error has its own message, because the message of the task error names `ordinal` and the end of a column.
- **Safety: the terminal column.** A column after the terminal column becomes the terminal column, and each task in it becomes done. Thus the call never puts a column there because of a typo or a missing field. This is different from `moveTask`, where the end of a column is a safe default. The forgiving rule of the project applies: an input that is ambiguous, meaningless, or unsafe gives an error.
- **No place.** No `before` and no `after` gives the new code `MISSING_PLACEMENT` (`KanbanError.missingColumnPlacement`, with the column ref as the call wrote it), and the call writes nothing. The message tells the caller to give `after` (put the column after this column) or `before`. No code of the catalog fits: `CONFLICTING_PLACEMENT` is for two places that do not agree, and `NOT_FOUND` is for a ref.
- **A ref that names no column (P1).** When the call gives two refs and one of them names no live column, the call uses the other ref, and the response gets the warning `NEIGHBOR_NOT_FOUND` for the bad ref, the same code as a task ref of `moveTask`. The warning tells which ref the call used. When no given ref names a live column, the call gives `NOT_FOUND` with the forgiving resolution of `RefResolver`: one bad ref gives `KanbanError.notFound` with that ref, and two bad refs give `KanbanError.nodesNotFound` with the two refs. The call writes nothing. One function, `Placement.neighborNotFoundWarning(for:on:moving:outcome:)`, gives the text for tasks and for columns.
- **No change.** A ref to the moved column itself, or a place where the column is now, writes nothing and gives no error. The response gives the column with no `extensions.txn`.
- **The renumber rule (`ColumnRenumber`).** The call keeps the orders of as many columns as possible. A set of columns can keep their orders when, for each two of them, the difference of the orders is at least the difference of their places in the new board order, so that the columns between them get different integers. The call keeps the largest such set. Of two sets of the same size, the set without the moved column wins, so that the neighbors keep their orders; then the first set in board order wins. Each other column between two kept columns gets an order that spreads the columns evenly between them (rounded down). A column before the first kept column, or after the last kept column, gets an order one step away for each place. The step is 1, the same step as `addColumn` with no order. Thus:
  - When an integer is between the orders of the two new neighbors, only the moved column changes. It gets the middle integer, rounded down.
  - When no integer is between them (adjacent orders, or the same order), the call changes the orders of as few columns as possible, and each other column keeps its place in the board order. An order can be negative: for example, a column that goes before a first column with order 0 gets the order -1.
  - After a move, no two live columns have the same order, so the board order does not depend on the slug tie. The rule applies to the full board, so a tie in a different part of the board also gets new orders in the same transaction. A move that does not change the place writes nothing, also when the board has a tie.
  - The terminal column is the column with the highest order. The terminal column changes only when the caller puts a column after the terminal column, or when the caller moves the terminal column. The schema description of `moveColumn` tells this.
- **The input aliases.** The aliases of a column ref (`column`, `columnId`, `ref`, `uri`, and `key`) name `id`. `beforeId` and `beforeColumn` name `before`, and `afterId` and `afterColumn` name `after`.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Mutations/MoveColumnTests.swift`: a move between neighbors with adjacent orders; a move into a gap, where only the moved column changes; a move after the terminal column; a move before the first column; `before` and `after` that are neighbors; neighbors with the same order, and a move before a neighbor with the same order; one transaction that one `undoChange` reverses; one bad ref beside a good ref, with the full warning and the column list; a move to the place where the column is, and a ref to the column itself, that write nothing. Each error test compares the full response and checks that the board did not change: no place (`MISSING_PLACEMENT`), one bad ref with no other ref and two bad refs (`NOT_FOUND`), `before` and `after` that are not neighbors (`CONFLICTING_PLACEMENT`), and an `id` that names no column (`NOT_FOUND`). `KanbanErrorTests` has the codes and the messages of the two new cases, `AliasTableTests` has the input aliases, and the golden file `Tests/Fixtures/kanban.graphql` has the new SDL.

## 26. The write actor: each change is written as the person who made it

**DECIDED (2026-11-06, step 4 of the "write each change as the person who made it" work, card ^jkdpkdk).** This adds to plan §6 ("Session actor") and §6.5. Before this change, each event had the fixed session actor of the view, also for a call that a person sent through the ACP GraphQL tunnel. Thus `Board.history`, `Task.timeline`, the change highlight of KanbanViewKit, and undo could not tell the person from the agent.

- **The write actor.** `GraphQLViewer.actor` of FoundationModelsExtras (`GraphQLActor { id, name, aliases }`) gives the person of a client. A call whose viewer has a person writes each event as that person. A call with no viewer (a model tool call, the direct caller) and a viewer with no person write as the session actor of the view, as before. The write actor is `BoardStore.sessionActor` of the call, so each place that records an actor uses it: the envelope of each event, the author of a comment, the author of `rejectTask`, and `translateFilter`.
- **The actor ref.** The ref of a person is `actor/<slug of the id>`: `local/wballard` gives `actor/local-wballard`, `_1a2b` gives `actor/1a2b`, and `external/abc` gives `actor/external-abc`. An id that gives an empty or reserved slug gives the error of the session actor (`INVALID_SLUG` or `RESERVED_SLUG`), and the call writes nothing. Two ids that differ only in punctuation (for example `a/b` and `a_b`) give the same ref; this is accepted.
- **The resolve order.** Each run resolves the person against the graph of the current board (`SessionActor.resolved(in:)`): (1) a node with the slug of the id; else (2) a live actor node of the person: its ref is the slug of an alias, or its `aliases` record the id or an alias, the lowest slot first; else (3) the slug of the id, for a new node. Thus a write under a new id with the old id as an alias goes to the node of the old id.
- **The actor node.** `Actor.aliases: [String!]!` (property `aliases`, a JSON array of text) records the ids of the person in sort order: the ids that the node records and the ids of the viewer. The first write of a person makes the node with `name` and `aliases`, in the transaction of the write. A later write sets only the name and the ids that changed, and writes no patch when nothing changed. The node of the session actor does not change after it exists, so a name that `updateActor` wrote stays. The `id`, `name`, and `aliases` of the `Actor` type have the form of the `Actor` type of FoundationModelsExtras; the kanban schema does not call `addActorType()`, because the board `Actor` type is a superset.
- **`Query.viewer`.** `viewer: Viewer!` with `type Viewer { actor: Actor! }`. The actor is the board actor node of the write actor of the call: the node that the changes of the caller reference, so `viewer.actor.id` equals `Change.actor.id` of a change of the caller. Before the first write of the actor, the field gives the actor as the next write makes it. The field writes no event.
- **Undo and redo with no `txn`.** `undoChange(input: {})` and `redoChange(input: {})` take the newest target of the write actor of the call: the resolved ref, the slug refs of the ids, and each node of the person (`SessionActor.ownRefs(in:)`). Thus the agent does not reverse a change of the person, and the person does not reverse a change of the agent. A call with a `txn` does not change.
- **Subscriptions.** A subscription keeps the write actor of its start: each event runs with the store of the start.
- **The version.** The change only adds fields, so the endpoint version stays "2".
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Tool/ViewerActorTests.swift`: a viewer person and no viewer; a viewer with no person; two actors in `Board.history`; the first write makes the node with the name and the ids; a name change writes one patch and no change writes none; `viewer { actor }` with and without a viewer; `viewer { actor { id } }` equals the `actor { id }` of a change of the same caller; undo with no `txn` by the agent and by the person; a write and an undo under an alias id; a write under an id that a node records as an alias. The golden file `Tests/Fixtures/kanban.graphql` has the new SDL.

## 27. A board in iCloud Drive: the merge of conflict versions

**DECIDED (2026-11-12, TestudoApp D179, card ^01M77PNRZ1RTK0B40E1Y1HZCQC).** This adds to plan §5.2 and §5.6. The default board of TestudoApp is `<iCloud Drive>/Testudo/Agents/.kanban/` (TestudoApp D178), so two Macs can write the same log file. iCloud then keeps conflict versions of the file. A person must never resolve such a conflict.

- **The rule.** The merge is the same rule as the `merge=union` git attribute and `EventMerge.merged`. `LogVersionMerge.merged` reads the current version and each conflict version. Each version loses its torn tail, the bytes after its last line feed, the same as a read of a log. A line with an event id is in the merge one time for each id, and an abort record one time for each transaction. When two versions have different bytes for the same id, the line of the current version wins. The lines with an id are in the order of their ids (ULIDs, so time order). A whole line that does not decode stays one time, after the lines with an id, so the merge removes no data.
- **The write.** `LogVersionMerge.merge(versionsAt:intoLogAt:)` reads the current version and writes the merged file in one `NSFileCoordinator` write (`.forMerging`), with one atomic write. This is the only write of a log that is not an append. It holds the board lock, so no append of this Mac is lost.
- **The resolve.** `EventLog.resolveConflicts(ofFilesAt:with:)` merges each `.jsonl` file that has conflict versions, and then marks the versions that it read resolved (`isResolved = true`). It calls `NSFileVersion.removeOtherVersionsOfItem(at:)` only when no new conflict version came in during the merge; the next check merges that version. A file of the board that is not a log (for example `.gitattributes`) keeps its current version. The package writes no derived file, so no derived file is merged. The call gets the board lock only when a file has a conflict version.
- **The detection.** Before the apply of each watcher batch, the engine checks the changed files of the batch in the board directory. A batch that holds the board directory (lost events, or the first compare after the start of a watcher) checks each file of the board. The check runs outside the serial gate. The write of the merge gives a new batch, and that batch applies the merged log. A failed merge is recorded with swift-log, and the next batch tries again. No `NSFilePresenter` is used.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Events/LogVersionMergeTests.swift`: each event one time in id order; a torn tail; a torn tail beside the whole line in a different version; an abort record; a line that does not decode; versions with no whole line; a merge of plain version files into a log and into a missing log; and the resolve with a `FileVersionSource` that a test controls: a log with conflicts, a log with none, a file that is not a log, and the board directory as the changed path. Only a ubiquitous item has real conflict versions, so the `NSFileVersion` glue (`ICloudFileVersions`) has no unit test.

## 28. A write runs a change round only in the session views of its board

**DECIDED (2026-11-12, TestudoApp ^qa2eddw, card ^01M79KFD29JW0HG5VEDQY44K7Y).** This adds to §16 and plan §6.7. `sample` in the TestudoApp test process showed that `KanbanHost.publish(_:)` sends each write to each session view of the process, and each view called the file system (`URL.canonicalPath`, a `realpath(3)` call, and `isAtRoot`, a `stat`) for each engine that it holds. With many boards and views, each write cost O(views) file system calls.

- **The route.** `KanbanGraph.publish(_:skipping:)` first compares the paths of the boards that the view loaded with the paths of the write. The check reads only memory. A view that loaded no written board runs no round: no board of the view changed, and the derived fields of its boards read only the boards that it loaded, so the round gives no change. The view tells that it logged each engine that it loaded, the same as a round with no change, so the host starts no new change log for them, and no cursor gets `RESYNC_REQUIRED`.
- **A moved board.** A view follows a board whose folder moved away only in a round. A new repo at the same path has the same path, so its first write runs a round in the view, and the view then follows the new repo.
- **The canonical root.** `BoardEngine.canonicalRoot` holds the canonical path of the root of the engine. The engine calculates it one time, at its start. The path does not change when the folder is removed (`URL.canonicalPath`), so the stored value stays correct. A round calculates the canonical path of the current board one time, not one time for each board of the view.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `KanbanHostTests.writeRunsRoundOnlyInViewsOfItsBoard`: 8 boards and 9 session views (two on the first board); one write runs one round in each of the two views of the written board and no round in the 7 other views (`KanbanGraph.changeRoundCount`), and the second view of the written board reads the write.

## 29. A new watched folder does not make each other folder compare all its files

**DECIDED (2026-11-12, TestudoApp ^qa2eddw, card ^01M79KFGE2NJ37APYA7QZZPJQD).** This changes the compare batch of §16 Gap 4 and the conflict check of §27. `sample` in the TestudoApp test process showed that each new `.kanban/` folder restarts the one FSEvents stream of the host, and that after each restart each watched folder compared all its files. With many boards, the cost grew as the square of the number of boards.

- **The compare batch waits.** §34 and §57 replace this rule. After a change of the stream, each folder gets its compare batch when an event proves the new stream, and not after a fixed time of 0.5 s. Many adds in a short time still share the compares, because only the newest stream can give a proof.
- **History replay.** This point rejected a start of the new stream at the last event id (`sinceWhen`). The reason was a problem on the test machine: fseventsd could keep no history for a volume ("scan_old: bailing out ... dls 0x0", card ^4p9q125). A stream with a past `since` then gave no event at all. `FSEventsCopyUUIDForDevice` gives a UUID for such a volume, so that call cannot find this problem. FolderWatch uses the call although it has this limit: with it, `SystemFolderEvents.hasEventLog(onDevice:)` tells if a volume has an event log. §34 says that the problem was not seen again. FolderWatch replaces the rejection: at the pin 9fc716e3, a stream that replaces the running stream reads the history after the last event of the old stream (§16 Gap 4 says from which id), except when it replaces a silent stream or watches a volume of one (§29). §57 names the changes that a folder with a kept proof can lose.
- **A volume with a log UUID and no history.** FolderWatch confirmed a fault (2026-12-11): on such a volume, a stream that starts after an event id gives nothing, not even the mark of the end of its history. A folder with a kept proof then stayed `.live` after a stream replacement, but it got no events. The fault was in FolderWatch from 8b999c7b on, so it was in the pin 9690da13. The pin 9fc716e3 fixes it (card ^424zgah). A replacement stream that gives no mark of the end of its history is silent. The watcher adds up the pauses of its markers. A stream is silent when two sums are reached: the pauses of all streams reach 60 s, and the pauses of the running stream alone reach 10 s. With one stream and the default grouping latency, this is after about 78 s (the 12th pause). Then the watcher takes each proof away, gives each receiver `compareReason: .eventsLost`, and starts a stream from now. Each folder then proves it again and gets `.live`. Until then a folder can show `.live` and give no event. A change in that time is first compared at the `.eventsLost` batch, at the replacement; the `.live` compare comes after it. The volumes of the silent stream count as volumes with no event log for the life of the watcher, so the watcher waits one time only. Detected late: when each add replaces the running stream before the stream waited its own 10 s (19 s of pauses with the default grouping latency), the silence is found only when one stream stays that long. With a different grouping latency, the times differ too. Not detected: a history that has its mark and leaves events out, a stream from now that gives nothing (its folders stay `.notWatched`), and a stream that stops to give events after its mark. This package changes no code for this: the batch `.eventsLost` already makes each receiver compare each file (`BoardWatcher`).
- **The conflict check.** The first batch of an engine that holds the board directory (the compare after the start of the watcher) checks each file of the board for iCloud conflict versions. A later such batch checks only the files that its apply read again (`EventLog.resolveConflicts(ofFilesAt:scanningBoardDirectory:with:)`). A conflict that comes with no change of the current file is merged at the next change of that file.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `LogVersionMergeTests.boardDirectoryWithoutScanChecksNoFile`. The tests of the compare are in §34.

## 30. Check off one subtask: `updateChecklistItem`

**DECIDED (2026-11-27, card ^89e0cyq).** This adds to plan §4.2 and §6 ("Progress"). The Rust kanban has no such mutation. Before this change, an agent read the body, changed `- [ ]` to `- [x]`, and sent the full body with `updateTask` (`Documentation/kanban/SKILL.md`, step 4). That was slow, and an agent could change other text by mistake. A toggle is not safe, because a call that is sent again undoes itself. Thus the mutation sets a target state, the same as `tagTask`, `assignTask`, and `completeTask`.

- **One new mutation.** `updateChecklistItem(input: UpdateChecklistItemInput!): Task`. The input has `id` (the task, each ID form of `updateTask`), `item: ID!`, `checked: Boolean`, `text: String`, and `board`. The card wrote `item: String!`; the decision of 2026-11-27 changed it to `ID!`, so that `item: 2` and `item: "2"` both work. For this, the `ID` scalar (`NodeID`) now also accepts an integer, in a literal and in the variables, as the GraphQL `ID` input rule gives. It reads text first, so a text id such as `0123456` stays the same text. This applies to each `ID` input of the schema. The field is nullable, the same as each other mutation field of the schema, so that an error gives `null` for this field only. The card wrote `Task!`; the schema rule wins.
- **The board.** A short task ref resolves in the board that `board` names, or in the current board. A full URI in `id` names its own board, and `board` is ignored. This is the rule of `updateTag` (and of `renameTag`, which answer K1 of the audit removed on 2026-12-07).
- **The item lines.** `ChecklistItem` (`Sources/FoundationModelsKanban/Derived/ChecklistItem.swift`) reads the items with the `BodyLines` line split, and `TaskProgress` counts the same items. Thus `progress` and the mutation always agree. A line, after its leading whitespace, is `- [ ]`, `- [x]`, or `- [X]`, alone or before a space and more text. `BodyLines` does not skip fenced code, so an item in a fenced code block counts, the same as in `progress` and in Rust.
- **The item match (`ChecklistItemMatch`).** The steps, in order: an index from 0 in range (white space around it is ignored); the exact text; the text with case and white space ignored; one prefix; one part of the text. The last three steps ignore case and white space. A ref that is a full checklist line, for example `- [ ] Add a test`, names the item by its text. The first step with one match names the item. Two or more matches at one step give the new code `AMBIGUOUS_ITEM` (`KanbanError.ambiguousChecklistItem`), with the matching items and their indexes. No match gives `NOT_FOUND` (`KanbanError.checklistItemNotFound`), with each item and its index, or with the way to add an item when the body has none. An index out of range goes on to the text steps, so it names an item whose text is that number. An empty ref names no item by text. In each error case the call writes nothing.
- **The change.** `checked` sets the state, and `text` sets the text after the box. The state that the item already has writes nothing and gives no error. An unchanged state keeps the marker, so `[X]` stays `[X]`; a new check writes `[x]`. The indent, the line break, and each other line stay byte for byte. A line break in `text` becomes one space, so that one item stays one line. An empty `text` leaves a bare box.
- **No field to change.** An input with no `checked` and no `text` gives the task with no change and the new warning `NOTHING_TO_CHANGE` (`ChecklistItemUpdate.nothingToChangeWarningCode`). The item ref is still matched, so a wrong ref still gives its error.
- **The write.** The call writes the body diff of `updateTask` (`TaskChange` with `.changed(newBody)`, through `WorkingCopy.write`). Thus undo, the change stream, the `#tag` markers, the dependency markers, and the timeline work with no new code. A body that does not change gives an empty patch, so the call records no transaction.
- **The names.** The `Mutation` aliases are `checkSubtask`, `updateSubtask`, and `checkItem`. The input aliases of `id` are the aliases of a task ref. `subtask`, `checklistItem`, `index`, and `line` name `item`. `done`, `isChecked`, `isDone`, `complete`, and `completed` name `checked`. `newText`, `title`, and `name` name `text`.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Derived/ChecklistItemTests.swift` (the parser and the line edit), `ChecklistItemMatchTests.swift` (each match step and each error), and `Tests/FoundationModelsKanbanTests/Mutations/ChecklistItemMutationTests.swift`: check, uncheck, the same state again (no write), a text change, each ref form, an int literal index, an ambiguous text, no match, `[X]` kept, an indented item, no field to change, the alias `checkSubtask`, and one `undoChange` of the call. `KanbanErrorTests` has the two new cases, `AliasTableTests` has the input aliases, and the golden file `Tests/Fixtures/kanban.graphql` has the new SDL.

## 31. Add one subtask: `addChecklistItem`

**DECIDED (2026-11-27, card ^cfts4qw).** This adds to plan §4.2 and §6 ("Progress") and to §30. The Rust kanban has no such mutation. Before this change, an agent added a subtask with `updateTask` and the full body. That was slow, and an agent could change other text by mistake.

- **One new mutation.** `addChecklistItem(input: AddChecklistItemInput!): Task`. The input has `id` (the task, each ID form of `updateTask`), `text: String!`, `checked: Boolean`, `before: ID`, `after: ID`, and `board`. The card wrote `before: String` and `after: String`; they are `ID`, the same as `item` of `updateChecklistItem` (§30), so that `after: 0` and `after: "0"` both work. The card wrote `Task!`; the field is nullable, the same as each other mutation field of the schema.
- **The board.** The card wrote "the same board field as the other task mutations". The task mutations that name a task by `id` have no board field. The input uses the `board` field of `updateChecklistItem` and `renameTag`: a short task ref resolves in the board that `board` names, or in the current board. A full URI in `id` names its own board, and `board` is ignored.
- **The text (`ChecklistItemDraft`, `Sources/FoundationModelsKanban/Derived/ChecklistItemAddition.swift`).** White space and line breaks around the text are removed. Then a marker at the start is removed: `- [ ]`, `- [x]`, `- [X]`, `[ ]`, `[x]`, `[X]`, or the bullet `-`. The marker must be alone, or before white space, so `-a` keeps its dash. A box gives the state when `checked` has no value. A box and a `checked` with a different state give the new code `CONFLICTING_ITEM_STATE` (`KanbanError.conflictingChecklistItemState`). A text that is empty after the marker gives the new code `INVALID_ITEM_TEXT` (`KanbanError.emptyChecklistItemText`). A line break inside the text gives `INVALID_ITEM_TEXT` (`KanbanError.multilineChecklistItemText`), because it is not one item. `updateChecklistItem` changes a line break in its `text` to a space; `addChecklistItem` gives an error, as the card says, so that an agent does not add two subtasks as one by mistake. The new line is `- [ ] <text>` or `- [x] <text>`.
- **The place (`ChecklistItemAddition`).** `before` and `after` use the match of `ChecklistItemMatch` (§30). `before` alone puts the new line before the line of that item. `after` alone puts it after the line of that item. A `before` and an `after` that name two items next to each other (the index of `before` is the index of `after` plus 1) are correct, and the new line goes after the line of the `after` item. Other pairs give `CONFLICTING_PLACEMENT` (`KanbanError.conflictingChecklistPlacement`), with the two refs. No place puts the new line after the line of the last item. The new item gets the indent of the item that names its place. A new line next to the last line of the body, which has no line break, gets the line break `\n`; else it gets the line break of that item.
- **A body with no checklist item.** An empty body becomes the new line alone. A different body gets the new line at its end, after one blank line: the call adds the line breaks that the body does not have at its end. A body that ends with a line break keeps a line break at its end. A body with no checklist item and a `before` or an `after` gives `NOT_FOUND`.
- **The match errors.** `KanbanError.checklistItemNotFound` and `KanbanError.ambiguousChecklistItem` now have a `field` value (the default is `item`), so that the message names the input field of the ref: `item`, `before`, or `after`. The `NOT_FOUND` message of a body with no checklist item now tells the agent to add an item with `addChecklistItem` and no `before` or `after`. Before this change it told the agent to use `updateTask`. This applies to `updateChecklistItem` too.
- **The same text.** A new item whose text another item has (with case and white space ignored, the third step of the match) is added. The call gives the new warning `DUPLICATE_ITEM_TEXT` (`ChecklistItemAddition.sameTextWarningCode`). The warning gives the index of the new item and the other items with their indexes in the new body, because a later text ref of these items gives `AMBIGUOUS_ITEM`.
- **The write.** The call writes the body diff of `updateTask` (`TaskChange` with `.changed(newBody)`, through `WorkingCopy.write`). Thus undo, the change stream, the `#tag` markers (a new marker gives the task the tag), the dependency markers, and the timeline work with no new code. The text errors come before the task lookup, so a text error with a wrong task ref gives the text error.
- **The names.** The `Mutation` aliases are `addSubtask`, `addItem`, and `appendSubtask`. The input aliases of `id` are the aliases of a task ref. `item`, `subtask`, `checklistItem`, `title`, and `name` name `text`. The aliases of `checked` are the aliases of §30. `beforeItem`, `beforeIndex`, and `above` name `before`. `afterItem`, `afterIndex`, and `below` name `after`.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Derived/ChecklistItemAdditionTests.swift` (each marker, the text errors, the end of the checklist, the indent, an empty body, a body with no checklist, `before` and `after` by index and by text, the same place, different places, a `before` that names no item, and the same text) and `Tests/FoundationModelsKanbanTests/Mutations/AddChecklistItemMutationTests.swift` (the end of the checklist, an int literal `after`, a marker in the text, a new `#tag` marker, the `DUPLICATE_ITEM_TEXT` warning, one `undoChange` of the call, the alias `addSubtask`, and a line break in the text). `KanbanErrorTests` has the new cases and the `field` messages, `AliasTableTests` has the input aliases, `EndpointConventionTests` has the new warning code, and the golden file `Tests/Fixtures/kanban.graphql` has the new SDL.

## 32. Remove one subtask: `deleteChecklistItem`

**DECIDED (2026-11-27, card ^2phwmd5).** This adds to plan §4.2 and §6 ("Progress") and to §30 and §31. The Rust kanban has no such mutation. Before this change, an agent removed a subtask with `updateTask` and the full body. That was slow, and an agent could change other text by mistake.

- **One new mutation.** `deleteChecklistItem(input: DeleteChecklistItemInput!): Task`. The input has `id` (the task, each ID form of `updateTask`), `item: ID!`, and `board`. The card wrote `item: String!`; it is `ID`, the same as `item` of `updateChecklistItem` (§30), so that `item: 1` and `item: "1"` both work. The card wrote `Task!`; the field is nullable, the same as each other mutation field of the schema.
- **The board.** The card wrote "the same board field as the other task mutations". The input uses the `board` field of `updateChecklistItem` and `addChecklistItem` (§31), which is the rule of `updateTag` (and of `renameTag`, which answer K1 of the audit removed on 2026-12-07): a short task ref resolves in the board that `board` names, or in the current board. A full URI in `id` names its own board, and `board` is ignored.
- **The item.** `item` uses the match of `ChecklistItemMatch` (§30). No match gives `NOT_FOUND` (`KanbanError.checklistItemNotFound`) with the current items and their indexes. Two matches at one step give `AMBIGUOUS_ITEM` (`KanbanError.ambiguousChecklistItem`). Each error writes nothing. There is no silent success, because the caller can have a wrong item.
- **The line remove (`ChecklistItemDeletion`, `Sources/FoundationModelsKanban/Derived/ChecklistItemDeletion.swift`).** The call removes the line of the item: its indent, its box, its text, and its line break. Each other line stays byte for byte. When the line of the item is the last line and has no line break, the line break of the line before it also goes away, as `DependencyMarkers.removing` does. A last line that has a line break goes away with its line break, and the line before it keeps its line break: `- [ ] a\n- [ ] b\n` becomes `- [ ] a\n`. The remove does not use `BodyLines.body(joining:with:)`, because that function also removes the line break before an emptied last line that has a line break. The remove of the only line gives an empty body. An indented item goes away with its indent; the items under it stay.
- **The write.** The call writes the body diff of `updateTask` (`TaskChange` with `.changed(newBody)`, through `WorkingCopy.write`). Thus one `undoChange` gives the line back, and the change stream, the `#tag` markers, the dependency markers, and the timeline work with no new code. A `#tag` marker that goes away with the line no longer gives the task that tag, unless a tag edge of the task also gives it, the same as an `updateTask` body change (`Graph.tagSlots(of:)`). The tag node stays. `KanbanContext.changeTaskBody(named:of:inBoard:_:)` holds this write path, and `updateChecklistItem`, `addChecklistItem`, and `deleteChecklistItem` all use it.
- **The `NOT_FOUND` message of a body with no checklist item.** §31 changed the message to "Add an item with addChecklistItem and no before or after, and then send the call again." That is not correct for `deleteChecklistItem`: a second call after an add removes the new item. The message is now "The body of the task has no checklist line, so no item can match. To add an item, use addChecklistItem with no before or after." It is correct for each checklist mutation.
- **The names.** The `Mutation` aliases are `deleteSubtask`, `deleteItem`, `removeChecklistItem`, `removeSubtask`, and `removeItem`. The input aliases of `id` are the aliases of a task ref. `subtask`, `checklistItem`, `index`, and `line` name `item`, the same as in `updateChecklistItem`.
- **Plan.md stays frozen.** This section records the decided behavior.
- **Tests.** `Tests/FoundationModelsKanbanTests/Derived/ChecklistItemDeletionTests.swift` (the first, a middle, and the last item, a last item with a line break, the only line, the other lines byte for byte, an indented item, an index, a part of the text, no match, two matches, and a body with no checklist item) and `Tests/FoundationModelsKanbanTests/Mutations/DeleteChecklistItemMutationTests.swift` (a text ref, an int literal index, the alias `removeSubtask`, one `undoChange` of the call, no match, and two matches). `KanbanErrorTests` has the new message, `AliasTableTests` has the input aliases, and the golden file `Tests/Fixtures/kanban.graphql` has the new SDL.

## 33. One search: the filter and the search use the query of the registry

**DECIDED (2026-12-06, card ^3kedb66).** This replaces the filter language of plan §6.3 and the result of `searchTasks` of plan §6.4. Where §1 to §32 name the sigils `%column`, `~type`, or `$project`, the form `^^short`, `FilterEvaluator`, or `TaskFilter`, this section is correct.

- **One definition.** `QUERY.md` of `FoundationModelsMetadataRegistry` defines the syntax. `SearchQuery` reads it. The schema gives `SearchQuery.syntaxSummary`, and the skill `Documentation/kanban/SKILL.md` gives `SearchQuery.syntaxGuide`. There is no old form: a column is `@todo` or `column:todo`, and a node type is `type:task`.
- **The item.** `NodeSearchItem` gives the metadata and the cross references of a node. `BoardQuery` holds the query and the default query. `^x` gives the node `x` only. `@x` gives the nodes that refer to `x`, for example the tasks that depend on a task.
- **Deleted tasks.** The default query is `not:deleted`. Only a query that names the key `deleted` turns it off. `#DELETED`, `^id`, and `type:task` do not.
- **The change feed.** The default query does not apply to the update that deletes a task. Thus a filter keeps the delete of each task that it selects, and `^id` shows the delete of its task. Before this change, a tag filter left out that delete.
- **A renamed tag.** A task with the old name of a renamed tag, as an edge or a marker, has the old name and the new name.
- **A tag name with `_`.** The tag of the marker `#needs_review` is `needs-review`. A filter matches a tag as it is, so `#needs_review` and `#needs-review` are different tags, and only `#needs-review` finds it.
- **`searchTasks`.** `searchTasks(query:, filter:, first:, after:)` gives `{ items { task } nextCursor unknownKeys }`. `first` is required. There is no score and no signal. `filter` only tests: each task must pass it, also each plain word of it, and it does not rank. The search of the registry takes it as `filter:` and applies it before the rank and the limit, so a page is full when enough tasks pass. The default query `not:deleted` applies unless the query or the filter names `deleted`. `unknownKeys` has the keys of the query and of the filter, and the cursor holds the two, so an `after` of another filter gives `INVALID_CURSOR`. A `query` that does not parse gives `INVALID_QUERY`, with the same `start` and `end` as `INVALID_FILTER` (§24). A `filter` gives `INVALID_FILTER`. A `first` less than 1 gives `INVALID_TASK`, and a wrong `after` gives `INVALID_CURSOR`.
- **Ranked and exact.** `tasks`, `nextTask`, `history`, and `changes` test each item, so a plain word is a test of the text. In `searchTasks`, a plain word only ranks. Thus they can give different tasks for a query with a plain word.
- **`translateFilter` (§17).** English text parses as plain words, so the parse no longer tells a filter from English. A text with a plain word goes to the filter model. With no model, it gives `FILTER_MODEL_MISSING`. A text with only structured terms and phrases in quotes comes back unchanged after the name check. A phrase in quotes is the way to search for words with no model. The model writes the new syntax: its instructions have `SearchQuery.syntaxGuide` as it is, and `FilterNameCheck` parses each statement with `SearchQuery` and refuses a plain word and a name that the board does not have. The check now also reads `^id`, `@<task>`, and `dependsOn:`. The user can still decide that a translation is an explicit action, and then this rule changes.
- **Removed.** `FilterParser`, `FilterExpr`, `ParsedFilter`, `FilterSyntaxError`, `FilterNames`, `FilterEvaluator`, `TaskFilter`, and the dependency `swift-parsing`.
- **The keyword index.** A search waits for the keyword index of the board of the call, and not for the embeddings. `MetadataSearcher.update` of the registry returns when its keyword index is ready, so `EmbeddedTaskCatalog` is removed. The embedding of a closed engine ends when the engine is released.
- **Short and long text.** The registry ranks two kinds of text. The trigram signal reads the short texts of a task: its id, its title, its tags, and its other metadata. BM25 and the embedding read the long text: the body and each live comment (`NodeSearchItem.renderBody(from:)`). Thus a word of a comment finds its task, also in `tasks(filter:)`. A task with no body and no comment has no embedding.
- **Tests.** `Tests/FoundationModelsKanbanTests/Search/BoardQueryTests.swift`, `TaskSearchTests.swift`, and `ChangeFilterTests.swift`, and the suites of the filter agent in `Tests/FoundationModelsKanbanTests/Filter/`.

## 34. A watched folder is live only after an event of the folder itself

**DECIDED (2026-12-06, card ^dqxew09).** A started FSEvents stream can give no events for some seconds, or for more than two minutes, and the system does not tell this. A change in that time was lost, and no state showed it. This replaces the compare after a fixed time of §29.

- **The measurement.** A C program with no code of this package made one change directly after the start of a stream, 64 times for each case, on a busy computer. The start "now" lost 0 of 64 changes on the normal volume and 14 of 64 on a disk image. The start at the newest event id lost 15 and 30. Thus no start is safe alone. At the pin 9fc716e3, a stream starts at "now" when no stream runs, when it replaces a silent stream, and when it watches a volume that an earlier silent stream of this watcher marked; any other stream that replaces the running stream reads the history of FSEvents (§16 Gap 4, §29). In §29, "a stream with a past `since` gives no event at all" was not seen again: a later change came in 24 of 24 tries.
- **The proof.** Each watched folder is "not watched" until an event of the folder itself comes from the running stream. Then the folder is "live", and its receiver compares the folder with its known state one time. This finds each change that the stream lost before the proof. After each marker event of the folder itself, 0 changes were lost. A marker in a different folder of the same stream did not prove the folder: 16 of 64 changes were lost. Thus each folder needs its own proof, and each new stream needs a new proof of each folder. §57 replaces the last part: at a new stream for a new folder, a live folder keeps its proof, except in the cases that §57 names ("When a folder does not keep its proof").
- **The marker.** The watcher sets the mode of the folder to the mode that it has (`chmod`). **This is a write to a folder of the user.** It changes the status change time of the folder. The mode and the modification time stay, there is no new file, and `git status` shows nothing. The watcher reads the mode directly before the write. When a person changes the mode between the two calls, the marker puts the old mode back.
- **Other markers, not chosen.** `chown` with -1 and -1, and a write of only the access time, gave no event. `chown` with the same owner and group gave the event, but it removed the set-group-ID bit of the folder. `utimes` can put back an old modification time. A new file shows in `git status` and in the change feed.
- **The timer.** Only a timer writes a marker, and never an event. Thus two watchers of one folder make no loop. The first pause is the grouping latency of the stream (`FolderWatcher.defaultGroupingLatency` of FolderWatch, which has a measured source), and each next pause is two times longer, with no end. An add of a folder starts the pauses again. A live folder gets no marker.
- **A marker that fails.** For example, the folder has a different owner. The state then gives the reason, and the receiver compares the folder one time (`FolderCompareReason.markerRefused`). The stream still watches the folder, and its events still apply.
- **The compare.** Each batch tells why it asks for a compare of each file (`FolderChanges.compareReason`: `.live`, `.eventsLost`, `.markerRefused`, `.folderAppeared`), and such a batch holds the watched folder itself as its last path, so each receiver compares each file of it. The paths have the form that FSEvents gives (`FolderWatcher.eventPath(of:)`). The watcher keeps no list of recent event ids, so a path can come two times; each receiver compares the files with its known state, so the second batch changes nothing.
- **The marker is no change.** The event of a marker goes to no receiver. When the mode, the owner, or the group of the folder is different, the event is a change.
- **The API.** `KanbanHost.watchedFolders` gives the state of each watched folder, and `KanbanHost.watchedFolderChanges()` gives the states after each change. There is no GraphQL field.
- **The files.** The package FolderWatch (`FolderWatcher`) holds the stream, the router, the service, and the proof (card ^rwsx52k). A process has one `FolderWatcher`: `KanbanHost` takes it as a parameter, and `KanbanHost.shared` makes the one of the process (`KanbanHost.folderWatcher`), which the host gives to each other package of the process.
- **Tests.** The tests of FolderWatch, with events and a clock that the test gives. Here, `BoardFolderProofTests` checks that a change with no file event comes to a board with the compare of the proof or of lost events. No test waits for the system.

## 35. The stream of a board folder gives each task that is not on the board

**DECIDED (2026-12-06, card ^031epas).** `KanbanHost.boardChanges(inFolder:)` gave `tasksRemoved` only for a task that its reader saw live before. A task that was made and deleted before the first batch gave no change, and a caller that knew the task from a read of its own kept it.

- **The rule.** `tasksRemoved` has each changed task that is not live after the change, also when the reader never saw it live. A new `.kanban/` gives the id of each tombstone too.
- **A file that went away.** When the log file of a new task goes away before a read, the path of the event tells of the task. When the batch names only the folder (lost events, or the compare of §34), nothing on the disk tells of that task, and the stream gives no change for it. `deleteTask` keeps the file, so this case comes only from a tool that removes files.
- **The caller.** An id can be unknown to the caller, and it can come again. The caller ignores an id that it does not know.
- **Other nodes.** A comment gives the id of its task in `tasksChanged`, and a column, a tag, and an actor give `boardChanged`, also when the node was made and deleted before the first batch. These cases were correct.

## 36. The noun `task` of the catalog contract in the endpoint

> **Replaced in part by §49 (2026-12-09).** `GraphQLNameRules.kanban` and each alias and verb that it read are gone; only the root fields of the noun stay.

**DECIDED (2026-12-07, card ^2mwyne6; design accepted by the coordinator).** The catalog contract of TestudoApp gives the noun `task` the names of each catalog noun.

- **Root fields.** `Query.tasks`, `Query.task`, and `Query.searchTasks` give the same result as the fields of `Board` with the same names. Each one takes `board`; no value reads the current board. The fields of `Board` stay.
- **The noun table.** `KanbanNoun.task` comes from `NounAliasTable.makeCatalog`, and `GraphQLNameRules.kanban` reads it. Thus `listTasks`, `allTasks`, `getTask`, `showTask`, `createTask`, `editTask`, and `deleteTask` reach their fields. `name` is an alias of `title`, and not of `id`, the same as for a session. There is no `diagnostics` query.
- **Remove.** The mutation `deleteTask` is now `removeTask`, and `deleteTask` is its alias. The list form `deleteTasks` is now `removeTasks`, and `deleteTasks` is its alias. The list form must change too: the name matcher of Extras tries the other number of a name (step 3) before the aliases (step 5), so with a field `deleteTasks`, the name `deleteTask` reached the list form. `undeleteTask` and `undeleteTasks` do not change. The general verb table of Extras maps `remove`, `rm`, `del`, and `archive` to `delete`, so the noun `task` has its own verb synonyms to `remove`: `archiveTask`, `rmTask`, `delTask`, and `deleteTask` give `removeTask`.
- **The page size.** The aliases `topK`, `pageSize`, `count`, and `size` of `first` are gone. `limit` stays, because the model tool uses it.
- **Not yet.** The conformance check of Extras needs the model tool, so it comes with the tool. The pages of 10 in the shared page type of Extras are a later card.

## 37. The Trash: `trash<Noun>` and `restore<Noun>`

**DECIDED (2026-12-07, card ^36r4bnk; decision of the user, design accepted by the coordinator).** The board follows the Trash of a Mac. This is step T1: the names only. §39 adds `emptyTrash` (step T2). Where §1 to §36 name `removeTask`, `deleteTask`, `undeleteTask`, the key `deleted`, the virtual tag `DELETED`, the field `deleted`, or the update kind `DELETED`, this section is correct.

- **The Trash.** The Trash is the tombstone of today: a `delete: true` patch. The log files do not change.
- **The mutations.** `trashTask`, `trashTasks`, `trashColumn`, `trashComment`, `trashTag`, and `trashActor` move a node to the Trash. `restoreTask`, `restoreTasks`, `restoreColumn`, `restoreComment`, `restoreTag`, and `restoreActor` put it back. The `input` types have the names of the fields, for example `TrashTaskInput`. A single form takes `id`; `trashTasks` and `restoreTasks` take the list in `ids` (the shared name of `docs/SHARED-SURFACES.md` of Extras), and `id` is an alias of `ids` there. `moveTasks` keeps `id`. An `input` type has no alias. Only an empty column can go to the Trash: a column with live tasks gives `COLUMN_NOT_EMPTY`. `removeChecklistItem` does not change: a checklist item is a line of a body, and it has no Trash.
- **The aliases.** `remove<Noun>` and `delete<Noun>` are aliases of `trash<Noun>`, also `removeTasks` and `deleteTasks`. The verbs `remove`, `delete`, `rm`, and `del` give `trash` before `task`, `column`, `comment`, `tag`, and `actor` (`KanbanNameRules`), so `rmTag` gives `trashTag`. The verbs `undelete`, `unarchive`, and `recover` give `restore`. `archive` gives nothing.
- **The key.** The metadata key of a task in the Trash is `trashed`. The default query is `not:trashed`, and only a query that names the key `trashed`, for example `is:trashed`, turns it off. `tasks(filter: "is:trashed")` lists the Trash in pages. The key `deleted` has no old form: `is:deleted` is an unknown key, so it lists no task and its key is in `unknownKeys`.
- **The node field.** The `trashedAt` field of the `Node` interface is the time when the node went to the Trash, in ISO 8601 and UTC, or null for a live node (the shared name of `docs/SHARED-SURFACES.md` of Extras). A `Change` tracks `trashedAt` in place of `deleted`. The query key stays `trashed`.
- **The virtual tag.** `TRASHED` marks a task in the Trash, and a tag cannot have the slug `trashed`.
- **The update kind.** `UpdateKind` has `TRASHED` in place of `DELETED`. `RESTORED` stays. The link field `TOMBSTONE` of `checkLinks` is `TRASHED`.
- **The tool.** `trash task` (facts `change`) runs `trashTask`, and `restore task` (facts `change`) runs `restoreTask`. The noun table gives `trash` the aliases `remove`, `delete`, `rm`, and `del`, so the op strings `remove task` and `delete task` still work. The catalog check states `remove task` → `trash task`.
- **Tests.** `Tests/FoundationModelsKanbanTests/Mutations/TrashTests.swift`, `NameMatcherTests`, `TaskNounTests`, and `KanbanOperationToolTests`.

## 38. One place for each verb alias: the noun table of the task

> **Replaced in part by §49 (2026-12-09).** `GraphQLNameRules.kanban` is gone, the board adds no verb alias to the noun table, and the endpoint reads no alias of the table.

**DECIDED (2026-12-07, card ^k2df97n; brief of the coordinator).** Extras is at 97e4e5f (step K1), which gives the table of a noun with a Trash.

- **The noun table.** `KanbanNoun.task` comes from `NounAliasTable.makeCatalog(singular: "task", plural: "tasks", trash: true)`. The shared table gives `trash` (aliases `remove`, `delete`, `rm`, `del`), `trashTask` (aliases `removeTask`, `deleteTask`), `restore` (aliases `untrash`, `putBack`), `restoreTask` (aliases `untrashTask`, `putBackTask`), `tag` (alias `label`), and `untag` (alias `unlabel`). Kanban adds only the verbs that the shared table does not give: `complete` with `done`, `finish`, and `close`, and `undelete`, `unarchive`, and `recover` after the aliases of `restore`. Where §36 and §37 say that Kanban changes the verbs or the root fields of the table by hand, this section is correct.
- **The verb synonyms.** `GraphQLNameRules.kanban` reads the aliases of `complete`, `tag`, `untag`, and `restore` from the noun table, and each alias gives its verb before each noun. Thus `doneTask` gives `completeTask`, `labelTask` gives `tagTask`, `unlabelTask` gives `untagTask`, and `undeleteColumn` and `untrashColumn` give `restoreColumn`. The name matcher reads only the first word of a mutation name as its verb, so the name rules take only the aliases of one word. `putBack` is two words, so it is not a verb synonym: `putBackColumn` gives no mutation, and only `putBackTask` (an alias of the root field that the shared table gives) reaches a restore. The name rules have no list of their own.
- **The tool.** The tool reads the same table, so `label task`, `unlabel task`, `untrash task`, `putBack task`, `undelete task`, `unarchive task`, and `recover task` reach `tag task`, `untag task`, and `restore task`. The catalog check gives no problem.
- **The page aliases.** `limit` for `first` and `cursor` for `after` of each list in pages, and `text` and `q` for `query` of `Board.searchTasks`, come from the arguments that the shared table gives to `Query.tasks` and `Query.searchTasks`; `findTasks` in `board { … }` comes from its root fields. The constants `NounAliasTable.Search.limit` and `.cursor` of Extras are internal, so Kanban reads the shared table, not the constants.
- **The list of a cursor.** Each cursor of Extras 97e4e5f holds the key of its list (`PageList` of Extras), and `ListPaging.page` checks it. The lists of the endpoint use that `PageList`, with the kind of the list as its name. The order value of a page no longer starts with the key of the list. A cursor of an older version is not a cursor: it gives `INVALID_CURSOR`.
- **A known issue.** The search cursor of the registry holds the query and the filter, not the board. So a cursor of `searchTasks` on one board runs on another board, and does not give `INVALID_CURSOR`. The registry adds `search(list:)` to fix it; until then, the page check of `searchTasks` marks that one part as a known issue (`TaskPageTests`).
- **Tests.** `TaskNounTests`, `NameMatcherTests`, `TrashTests`, `AliasTableTests`, `TaskPageTests`, `TaskTimelineTests`, and `KanbanOperationToolTests`.

## 39. Empty Trash: `emptyTrash` removes the nodes in the Trash for good

**DECIDED (2026-12-07, card ^36r4bnk; decision of the user, design accepted by the coordinator; the shape of Extras `docs/SHARED-SURFACES.md`, K1 97e4e5f).** This is step T2 of the Trash. Where §37 says that the catalog check states `remove task` → `trash task`, and where §38 says that the catalog check gives no problem, this section is correct.

- **The mutation.** `emptyTrash(input: EmptyTrashInput!): EmptyTrashPayload`, with `EmptyTrashInput { ids: [ID!], board: String }` and `EmptyTrashPayload { count: Int!, ids: [ID!]! }` (Extras e56d296: rule 7 holds for each mutation). Each field of the input is optional, and `input: {}` removes each task and comment in the Trash. `board` is the field of the kanban endpoint; the board has no layers, so the input has no `layer`. The shared noun table gives `id` as an alias of `ids`. It is the one mutation that removes a node for good, and it cannot be undone.
- **What it removes (decision of the coordinator, 2026-12-08).** Only tasks and comments. With no `ids`: each task in the Trash with each of its comments, and each comment in the Trash. `input: { board }` does the same for the Trash of that board. With `ids`: only the named tasks with their comments. Each named task must be in the Trash: a live task gives `NOT_IN_TRASH`, and the call writes nothing. A ref that names no task, but a column, a tag, or an actor (live or in the Trash), gives `NOT_PURGEABLE`, and the call writes nothing. A ref that names no node gives `NOT_FOUND`. `emptyTrash` never removes a column, a tag, or an actor: a column or a tag in the Trash stays in the Trash, and `restoreColumn` and `restoreTag` can still put it back; an actor is the author of its events. The payload gives the count and the full id of each removed task and comment, sorted by text. A Trash with nothing to remove writes nothing and gives the count 0.
- **The disk.** The `emptyTrash` field is a transaction of its own: its patches never share a transaction with a different field of the document, and its lines have the `ops` `["emptyTrash"]`. The call appends one board event to `board.jsonl` that sets `purged` to a list with one object for each removed node: `{"set":{"purged":[{"ref":"task/01…","txns":["<ULID>",…]}]},"node":"board",…}`. `txns` comes from the applied and the held events of the node at the time of the purge. The purge line goes last, in an append of its own, after each other line of the document, so it is on the disk only when each line of the run is. The board folds the lists of each `emptyTrash` event into one record. When the event is on the disk (fsync) and the live graph has the new state, the commit removes the log file of each removed node, under the lock of the board. A file that cannot be removed is recorded with swift-log, and the call goes on (the commit removes through the seam `EventLogWriter.removeLog(of:in:)`). This is the one write that removes a file of a node.
- **The purge wins.** A purged node is a task or a comment, whose ULID ref nothing makes again. Each event of a purged ref is read as purged, at any id, so a late event from a second Mac (a restore, an edit) cannot bring it back. The load and the apply of changed files read such a node as removed, also when its file is there, for example after a crash before the removal or after a merge. The load records a file of a purged node with swift-log. A purge on one Mac stays a purge on a second Mac after a merge.
- **The doctor.** `KanbanHost.purgedFiles(inFolder:) async throws -> [URL]` gives the log files of a board that a purge removed but that are on the disk again (the one rule `PurgeRecord.returnedFiles(among:of:)`, which the load also uses for its swift-log record). The package shows nothing; the doctor of FoundationModelsACPAgent calls it and shows one line for each file.
- **The record and the check.** The record is read only from board events whose transaction is complete. A held `emptyTrash` transaction does not apply.
- **The transactions.** The check of the transactions (divergence.md Q23) counts a purged file as a written file of each transaction in its `txns`. The rule is exact, because each line names its files (Q23) and the record names the transactions of the removed lines.
- **The response.** `extensions.txn` is the `txn` of the change in the feed: the transaction of the run when the run wrote in it, on this board or a related board, else the `emptyTrash` transaction, also of a related board.
- **Undo.** An `emptyTrash` transaction is final, as a `collectBoards` transaction is (M9): `undoChange` with its `txn` gives `NOTHING_TO_UNDO`, and `undoChange(input: {})` never reverses a transaction before it.
- **The feed.** The change of the transaction has the `ops` `["emptyTrash"]` and the actor of the call. Its `removed` lists the id of each node that it moved to the Trash, and then the id of each node that it removed for good. A removed node has no update, because the graph after the change does not have it. The update kinds stay `CREATED`, `UPDATED`, `TRASHED`, and `RESTORED`. A feed with a filter (`Board.history`, `Subscription.changes`) tests each removed id with an item that has only the ids of the node and its `type`, so `type:task` keeps the removed tasks, and the change stays when an update or a removed id stays; its `removed` then lists only the removed ids that the filter keeps. The stream of a board folder gives the removed tasks in `tasksRemoved`, as for each removed log file.
- **Dependencies (design E).** `dependsOn` lists a dependency on a task in the Trash, with `trashedAt` set. `blockedBy` never lists it, and it never blocks the task. A dependency on a purged task is in `unresolvedDependsOn`, and it does not block the task either; a dependency that no loaded board has and that is not purged still blocks.
- **The tool.** The tool has no `empty trash` operation: the coordinator holds each new operation of the tool until a decision (2026-12-08). The operation is kept on the branch `lane/T2-tool`. A model empties the Trash with `emptyTrash` in `run kanban`. The conformance test lists the one problem "The tool has no operation empty trash." until then.
- **Nullable results.** `trash<Noun>`, `restore<Noun>` (each noun) and `emptyTrash` give a nullable result (`Task`, …, `EmptyTrashPayload`), which the Trash column of Extras fcc36a2 accepts: an error in one field gives that field `null` and its error, and the other fields of the document keep their answers.
- **The catalog check.** The conformance test of the tool states the columns `.search` and `.trash`, and not `.layer`, so the shared check of Extras asks for no `layer` parameter on `emptyTrash` (nor on `trash task` and `restore task`). The problems that a later step or a decision corrects are listed in the test: `trashID` (the parameter of `restore task`, the input field of `restoreTask`, and the field of `Task`) comes with the newest-first order of the Trash, and `uncovered` of `Task` waits for a decision.
- **Not here.** The search index with live tasks only, `nouns:`, the default of the registry, `listPage`, the newest-first order of the Trash with `trashID`, and the name of `Change.removed` are later steps.
- **Tests.** `EmptyTrashTests`, `TrashDependencyTests`, `LiveGraphApplyTests`, `KanbanOperationToolTests`, and `EndpointConventionTests`.

## 40. Pages for the lists of a board, the boards, and the links

**DECIDED (2026-12-08, card ^wrkxh0c; decision of the user: "pagination is a parameter and should be standardized. ten was suggested as a default, not a fixed number so agents can ask for more").** `Board.columns`, `Board.actors`, `Board.tags`, `Board.virtualTags`, `Query.boards`, and `Query.checkLinks` give a page of the toolkit, the same as each other list of the endpoint. The plain lists are gone: no old field and no alias of the plain list stays.

- **The page.** Each field takes `first: Int = 10` (`ListPaging.defaultSize`) and `after: String`, and gives a nullable `<Item>Page` with `items` and `nextCursor`: `ColumnPage`, `ActorPage`, `TagPage`, `VirtualTagPage`, `BoardPage`, and `LinkCheckPage`. There is no maximum size: the shared `PageRequest` checks only that the size is 1 or more. A caller that needs the whole list gives a larger `first` in one call.
- **The order.** Each order is a keyset of the toolkit. The columns sort by `order`, then by slug (the board order). The actors and the tags sort by slug; before, they came in slot order. The virtual tags keep the order of their cases. The boards sort by key, then by path; before, they came in scan order. The links sort by board, task, field, and target, and then by the count of the same link before it, because a body can hold one task URL two times; before, they came by board in the order of the refs.
- **The list of a cursor.** The `PageList` of a list of a board holds the board key. The `PageList` of `boards` holds the `enabled` value, and that of `checkLinks` holds the sorted keys of the checked boards, so two refs that name one board give one list. A cursor of another list gives `INVALID_CURSOR`. `boards` checks the cursor before the scan, so a wrong cursor costs no scan.
- **The model tool.** No operation is added. A model reads these pages through `run kanban`.
- **Tests.** `BoardListPageTests` and `BoardsPageTests` run the page check of the toolkit (`GraphQLPageConformance`) on each list. §42 adds `virtualTags`: the check has a short form for a list of 2 to 10 items.

## 41. The registry step of the Trash: the search, the list, and the default of the registry

**DECIDED (2026-12-08, cards ^36r4bnk and ^jg5a214; the registry `main` 136be3b, the shared text of Extras `docs/SHARED-SURFACES.md`).** Where §8 (F11), §24, §33, §37, and §38 say that this package writes the default query `not:trashed`, that a bad filter gives `INVALID_FILTER`, that `is:trashed` searches the Trash, or that a `searchTasks` cursor of one board opens the search of another board, this section is correct.

- **The default.** The registry gives each catalog the default `not:trashed`. `BoardQuery.defaultQuery` is gone. A list calls `SearchQuery.matches(_:defaultQuery: nil)`, and the change feed calls `SearchQuery.matches(_:)`, which has no default, so the feed shows the move of a task to the Trash.
- **The search.** The search index has only the live tasks. The searcher has the plural `tasks`, so a `searchTasks` query or filter that names `trashed` (also `is:trashed || not:trashed`) gives `INVALID_QUERY` with the text of `Trash.searchCorrective(nouns:)`: "The Trash is a list: use list tasks with is:trashed." A plain `not:trashed` is the default, and it passes.
- **The search cursor.** `searchTasks` gives the registry the list `PageList("searchTasks", parts: [board key])`. `Query.searchTasks` is `Board.searchTasks` of the board that it names, so the two are one list. A cursor of another board, query, or filter gives `INVALID_CURSOR`. The known issue of §38 is gone.
- **The lists.** `Board.tasks`, `Query.tasks`, and the `tasks` field of `Column`, `Actor`, and `Tag` page with `SearchQuery.listPage` of the registry. It parses the filter, tests each task, puts the filter in the identity of the list, and gives `unknownKeys` only on an empty first page. The page size and the cursor are read before the filter, so `tasks(filter: "&&", first: 0)` gives `INVALID_PAGE_SIZE`. The id of a task in a cursor is its full URI.
- **One order of each list.** Each list of tasks gives the tasks in the Trash that the filter keeps first, by the trash id descending (`Trash.isNewer(_:than:)` of Extras), and then the live tasks in board order (the place of the column, the ordinal, the id). No term of the filter chooses the order (decision of the coordinator, 2026-12-08). The order value of a task holds its part and its place in the part (`Trash.pageID(trashID:)` for a task in the Trash), so one ascending keyset cursor holds the order across the two parts and across pages. A list with no task in the Trash is in board order.
- **A blank filter.** A filter that is empty or only white space is no filter, in each list, `nextTask`, `history`, `changes`, `Change.updates`, and the `filter` of `searchTasks` (`BoardQuery.filter(_:)`, the rule of `SearchQuery.listPage`). The `query` of `searchTasks` is required: an empty query gives `INVALID_QUERY`.
- **The trash id.** The `Node` interface has `trashID`: the ULID of the event of the last `delete: true` patch of the node, and null for a live node. `NodeFields.trashed` holds the time and the id of that event.
- **One code for a bad query.** A query or a filter that does not parse gives `INVALID_QUERY`, the code of `SearchQueryError` of the registry, with its text and its place in `start` and `end` (`KanbanError.query`). `INVALID_FILTER` and the example in the text are gone. The span rules of §24 and §8 (F11) stay with `INVALID_QUERY`: the keys `start` and `end`, counted in characters from 0, with `end` after the last character; a subscription with a filter that does not parse gives one response with `INVALID_QUERY` and ends.
- **The end of a typed query (card ^tsja7wy; the registry `main` 571be00).** A person can still be typing the end of a query (`QUERY.md` of the registry, "The errors"). At the end only, the registry ignores an operator with no term after it (`#bug &&`), a word operator after a structured term (`#bug or`), a `(` with nothing after it, and a key of the syntax with no value (`after:`). Then each `(` that is still open closes. Each other problem at the end is still an error: a `)` with no `(`, a wrong date, a range that ends before it starts, and a query of which nothing is left (`||`). In the middle of a query, an operator with no term after it, an empty group, and a key of the syntax with no value are errors. Thus an error of a `(` with no `)` does not occur. `BoardQueryTests` has one case for each of these rules.
- **The keys of a reference.** The column, the assignees, and the tags of a task give the keys `<noun>`, `<noun>.id`, and `<noun>.name` of `SearchMetadata.noun(_:id:name:)`, with the node type (`column`, `actor`, `tag`) as the noun, the full URI as the id, and the display name as the name. The cross references stay, so `@alice` and `column:todo` do not change.
- **No `trashID` input.** `trashID` is an output field only (decision of the coordinator, 2026-12-08). `restoreTask` has no input field `trashID`: a node has one copy in the Trash, so a trash id selects nothing. The tool operation `restore task` has no `trashID` parameter either. The noun table states this one time (`trashIdentity: .itemID`, §44), so the checks ask for no `trashID` input and state no omission.
- **Tests.** `TaskPageTests.rootSearchConforms` (no known issue), `TaskSearchTests`, `TrashTests`, `BoardQueryTests`, `KanbanErrorTests`, and `ErrorCoverageTests`.

## 42. The group `kanban` of the unified namespace, `EmptyTrashTasksInput`, and `total`

**DECIDED (2026-12-08, cards ^3wdfva9, ^1qmv827, ^n15s6zr, and ^86qt5k7; the first half of step 3 of the coordinator; Extras `docs/SHARED-SURFACES.md`, "The unified namespace", Extras `main` 90ad26f, the registry `main` af52c8f).** Where §39 names `EmptyTrashInput`, where §40 says that `virtualTags` has its own page tests, and where §41 names `KanbanOperationToolTests.trashExceptions`, this section is correct.

- **The group.** `KanbanGraph.catalogGroup` is the group `kanban` of the one GraphQL endpoint that a host composes. `KanbanOperationTool` gives it through `GraphQLCatalogGroupProviding`. The group has the owner `FoundationModelsKanban`, the form `catalog`, the noun table `KanbanNoun.task`, the scope `sessionFolder`, and the static SDL of the endpoint. It has changes: the standard query `cursor` and the feed `kanbanChanged`, which runs `changes`. The endpoint, its resolvers, and its root fields do not change: each field of the group runs a root field of the endpoint.
- **The standard fields.** They come from the noun table and the columns `.search` and `.trash`: `list` (`tasks`), `show` (`task`), `search` (`searchTasks`), `cursor`, `add` (`addTask`), `update` (`updateTask`), `trash` (`trashTask`), `restore` (`restoreTask`), and `emptyTrash`. Each one keeps the optional `board` argument of its root field. There is no `enable`, no `disable`, no `remove`, and no `diagnostics`.
- **The other fields.** The group declares each other root field with its verb and its noun (`GraphQLCatalogGroup.ExtraField`). A field of the noun `task` gets its verb as its name: `move`, `complete`, `assign`, `unassign`, `tag`, `untag`, `copy`, and `reject`. A field of another noun keeps its name, for example `addColumn` and `undoChange`. `board`, `node`, `nodes`, `boards`, and `viewer` are not a verb and a noun, so they keep their names, and `checkLinks` is on the noun `links`. `trashTasks` and `restoreTasks` take a list, so they are not the standard `trash` and `restore`, and `moveTasks` would have the name `move` of `moveTask`: these three state no verb, so they keep their names.
- **The search.** `searchTasks` gets its page from `MetadataSearcher.searchPage` of the registry (the one form of the standard `search`), with the list `PageList("searchTasks", parts: [board key])`, and gives the item of each hit. A text that is not a cursor, and a cursor of another list, give `PageError.invalidCursor` (`INVALID_CURSOR`), as before.
- **The unified search, part 2.** `TaskSearchPage` also gives `rows: [SearchRow!]!`: the row of each hit (`SearchHit.row(noun: "task")` of the registry, the singular noun of the noun table, §44), in the order of `items`. The search asks for no snippet, so `snippet` is always null. `SearchRow` is the shared type of Extras. The board has its own scalar `ID` (`NodeID`), so it adds the shared types of the unified search with `addUnifiedSearchTypes(rowID: \SearchRow.nodeID)` of Extras, and not with the `ID` scalar of `ToolkitID`. So the SDL also has `SearchSection`, `SectionError`, and `SearchResult`. `SearchRowTypeTests` compares each shared type with the SDL of the board.
- **The input of `emptyTrash`.** It is `EmptyTrashTasksInput`, the name `EmptyTrash<Nouns>Input` of the unified namespace, so that it does not clash with the input of another group. It is a rename with no alias: a document that names `EmptyTrashInput` in a variable fails.
- **`total`.** Each page type has `total: Int`. Each list of the board counts its whole list before it cuts the page, so `total` is the count of the items that the filter keeps, on each page. `TaskSearchPage.total` is the count of the tasks that match the query and the filter, on the first page only. On a later page it is null (card ^rvhax8p): the registry counts only the matches of that page and of the pages after it, and a count of all matches needs a second search. The shared text of `total` permits null.
- **`unknownKeys` of a search** (card ^rvhax8p). The shared text says that the keys are sorted, and that the list is empty unless a filtered first page is empty. The registry gives the keys in the order of the query, on each page. So `searchTasks` keeps them only on an empty first page, and sorts them. A filter key is a key of a `key:value` term of the query or of the filter.
- **The order of a search** (card ^rvhax8p). The tasks that a plain word or a phrase of the query finds come first, the best match first. The other tasks of the result follow, the newest `updated` first, and then by id. So a query with no plain word and no phrase gives the newest updated task first.
- **No field marks.** The endpoint has no table of field marks (`GraphQLFieldMarks.none`). A table from the field view would change the gate, so it is not in this half. §45 gives the table.
- **The checks.** `KanbanOperationToolTests.groupConforms` runs the group check of Extras beside the old catalog check, with no problem. The noun table states that a task keeps its id in the Trash (`trashIdentity: .itemID`, §44), so the checks ask for no input field `trashID` and no parameter `trashID` of `restore task`, and the tests state no omission. `KanbanOperationToolTests.trashExceptions` is gone. The old check keeps its list of pending problems of the tool: `uncovered` and the operation `empty trash`, which the hold on new tool operations does not allow (card ^66wzwkh).
- **The model.** The noun of the tool is `kanban`, so the `op` choice of `run kanban` is `run`, and the text of the `op` field is the text of Extras. The other operations keep their noun.
- **Tests.** `KanbanGroupTests`, `KanbanOperationToolTests`, `EndpointConventionTests`, `BoardListPageTests` (the shared page check of `virtualTags`), and `TaskPageTests`.

## 43. One stored form: the forms that the code writes

**DECIDED (2026-12-08, card ^ae1t09c; the decision of the user: "there is no need for backward compatibility").** The code reads only the forms that it writes. Where a section above says something different, this section is correct.

- **The `files` field of a line (Q23).** Each line records the sorted local refs of the log files of its board that the transaction writes. The field is a required list: a line that does not decode is skipped at load (plan §5.3). `Event.files` is a list of local refs. The check of a transaction is one rule: each file that a line of the transaction names must have a line of the transaction, or be a purged file of the transaction (§39).
- **Property names (plan §5.3).** A resolver reads only the current name of a property.
- **The slug check.** Only a mutation checks a slug (`LocalRef.checkSlugIsNotReserved`); replay does not.
- **A board with no board ID** is a new board. Its next write records a board ID.
- **Not changed (kept).** The stored form `tag/<id>` stays as a ref of a tag (the current form). The `INCOMPATIBLE_BOARD` guard stays (`EventLogError.incompatibleBoard`, Q6): it refuses the `.kanban/` folder of the Rust product and reads nothing from it. `NodeFields.unknownProperties` stays: it keeps a property of a newer line.
- **One id for each tag key (decision of the coordinator, 2026-12-08).** The id of a tag is always the key of its name, encoded (`TagID.id(forKey:)`, `LocalRef.tag(forKey:)`). So one key has one tag, and the lookup of a key reads the node with that id.
  - `addTag` with an `id` whose decoded key (`TagID.name(ofID:)`, then the tag key) is not the key of `name` gives `INVALID_SLUG` with the text "The id of a tag is the key of its name: use id <encoded key> or leave id out." (`KanbanError.tagIDNotNameKey`), and writes nothing. `addTag` with only an id takes the name from the decoded id.
  - A `name` with the key of a virtual tag (`addTag`, and the new name of `updateTag`) gives `INVALID_TAG_NAME` (`virtualTagName`) and writes nothing. One check reads a tag name and a tag id (`TagName.checkIsNotVirtual`).
  - `addTag` gives no `DUPLICATE_ID`: an id and a name of one key name one tag.
  - A rename keeps the rule. `updateTag` with a name of a new key makes the tag of the new key with the id of that key, or merges into the tag that has the key. The old tag keeps its id and its name, and gets only `renamedTo`, so its id is still the key of its name. A name of the same key changes only the display name. Thus a rename never makes a second tag of one key.
  - A real tag never has the name of a virtual tag, so the search gives each real tag of a task in its `tags`.
- **Tests.** `EventTests` (a line with no list or with a number does not decode), `TransactionCheckTests.loadSkipsLinesWithNoFileList`, `TagCompareRuleEndpointTests.idOfAnotherKeyIsRefused` and `virtualNameWithIDIsRefused`, `TagLookupTests`, and `KanbanErrorTests`.

## 44. The two-part error, the noun of a search row, and the Trash identity

**DECIDED (2026-12-08, card ^7nmhhmn; Extras `main` 4aec169, which holds 0b60d48 and 3c82ed2; the registry `main` 9447702, which holds af52c8f; Multitool `main` 139264c, because Multitool 5719888 does not compile with the session events of Extras 03fd268).** Where a section above says something different, this section is correct.

- **The two-part error of Extras.** An error has a text for a person (`message`) and a text for a model (`correction`, in `extensions.correction`). `SUBSCRIPTION_NOT_IN_TOOL` has the message "Live updates aren’t available here." Its correction is "The tool does not run a subscription. Use board { history(since: <txn>) } to get the changes after a known transaction." The page errors `INVALID_PAGE_SIZE` and `INVALID_CURSOR` also have a person message and the old text as the correction.
- **`KanbanError` gives the correction of a wrapped toolkit error.** `KanbanError.page` and `KanbanError.query` give the `correction` of the error that they hold. Each other case of `KanbanError` has one text and no correction.
- **The text of an error of the tool.** `KanbanToolError` keeps the `extensions.correction` of the endpoint error. Its text for the model (`description`) is the shared render of Extras, `CodedError.toolAnswer`: one JSON object with `code`, `message` and, when there is one, `correction`. Each warning of the same call follows on its own line, as before.
- **The query text of the registry.** A message of `INVALID_QUERY` quotes the part of the query as a JSON string, for example `A term is missing at "&&".`.
- **The noun of a search row.** `SearchRow.noun` is the singular noun of the noun table: `task`, not `tasks` (`SearchHit.row(noun:)`). The searcher keeps the plural `tasks` for the corrective of a search of the Trash.
- **The Trash identity.** A task keeps its id in the Trash, so the noun table states `trashIdentity: .itemID` (`NounAliasTable.makeCatalog(..., trash: true, trashIdentity: .itemID)`). The catalog contract then asks for no `trashID` input of `restore` and no `trashID` item field. The output field `Node.trashID` stays: the order of the Trash uses it.
- **The snippet function of `run kanban`.** A `runCode` snippet calls `run kanban` as `tools.kanban.run`, not `tools.kanban.runKanban`: the function name is the short model name of Extras (`ModelOperationName`), because `kanban` is the noun of the tool. The skill and the README show `tools.kanban.run`. The other functions, for example `tools.kanban.addTask`, do not change.
- **Tests.** `KanbanErrorTests`, `KanbanToolTests`, `KanbanOperationToolTests`, `TaskPageTests`, `TaskNounTests`, `KanbanSkillTests`, `CodeModeTests`, and `ReadmeExamplesTests`.

## 45. The operation mark of each root field

**DECIDED (2026-12-08, cards ^k6beqge and ^rkwp37w; Extras `main` 3fe3172, which holds 1fa4cfb, 4f4165f, fada08f, and c66f7ba).** Where §42 says that the endpoint has no table of field marks, this section is correct.

- **Why.** The gate of a host (`GraphQLGate`) gives each root field to the rule checks with the facts of the operations of its mark. A mutation field with no mark goes to the checks with each action fact (`change`, `delete`, `network`, `send`, and `delegate`), so a plain edit of a person waits for the judge model. A person's mutation gets the same checks as a model's: thus each field has its declared facts.
- **The marks.** `KanbanGraph.fieldMarks` is the table of marks that the group derives from the declared operations of the tool `kanban` (`GraphQLCatalogGroup.derivedFieldMarks(toolName:descriptors:operations:)`), and `catalogGroup` and `KanbanOperationTool.graphQLGroups` have the same table. Each root field of `Query`, `Mutation`, and `Subscription` has a mark with at least one operation. The tool of each operation is `kanban`.
- **One build.** The init of `KanbanGraph` builds the table one time and keeps it in a `let`; the table does not change after the init, so it is not a cache. The descriptors come from the operation types (`OperationDescriptor.descriptors(of:resolver:)`) and the declarations, so the build needs no graph and no tool. The derivation needs a group value, but it reads only the fields, the feeds, and the noun of the group: the group of the build gives no endpoint, because the graph does not exist yet, and has no SDL, because the print of the schema costs time and the derivation does not read it. A test can give the init its own build function (`derivingMarksWith`) to count the builds. Thus no value is `nonisolated(unsafe)`.
- **An unmarked field.** Since Extras c66f7ba the gate denies a mutation with no mark (`UNMARKED_MUTATION`), and the group check reports a query field with no mark. Each root field of the endpoint has a mark, so neither applies.
- **The operations of the tool.** A standard field gets the operations of the catalog contract that `KanbanOperationTool` has: `list` is `list tasks`, `show` is `show task`, `search` is `search tasks`, `add` is `add task`, `update` is `edit task`, `tag task`, and `untag task`, `trash` is `trash task`, and `restore` is `restore task`. The extra fields `tagTask` and `untagTask` get `tag task` and `untag task`.
- **The declared GraphQL-only operations.** Each other root field gets a declared operation with the exposure `.graphQL` (`KanbanFieldOperations.declarations`). A model does not see it, and the model tool gets no new operation. A declared extra field with a verb and a noun gets `<verb> <noun>`, for example `move task` for `moveTask` and `add column` for `addColumn`. A field with no verb and no noun names its operation (`KanbanFieldOperations.fieldOperations`): `board` is `show board`, `boards` is `list boards`, `node` is `show node`, `nodes` is `show nodes`, `viewer` is `show viewer`, `cursor` is `show cursor`, and `moveTasks`, `trashTasks`, and `restoreTasks` are `move tasks`, `trash tasks`, and `restore tasks`. The feed `kanbanChanged` (`Subscription.changes`) is `watch changes`.
- **The facts.** The board is local files, so no mark has `network`, `send`, or `delegate`. Also `moveTask` and `copyTask` to another board, `repairLinks`, and `collectBoards` only write local files.
  - A read (each query and the feed) is read-only, with the fact `read`.
  - An edit has the fact `change`: each add, update, move, complete, assign, tag, comment, checklist, column, actor, and tag edit, `undoChange`, `redoChange`, and `repairLinks`. `removeChecklistItem` is an edit of the body of a task, and `undoChange` reverses it, so it has only `change`.
  - A move to the Trash or back (`trash<Noun>`, `restore<Noun>`, `trashTasks`, `restoreTasks`) has only `change`, as the catalog contract states: the item stays on the board, and `restore` puts it back.
  - `emptyTrash` has only `delete`, as the catalog contract states. `collectBoards` has `change` and `delete`: it removes each source `.kanban` folder, and `undoChange` does not reverse it.
- **Not marked.** A field below a root field has no mark of its own. The board has only the content of the board, and each root field that reads it has its read operation.
- **Tests.** `KanbanFieldMarksTests` (`tableIsBuiltOnce` counts the builds of the table) and `KanbanGroupTests.endpointValues`.

## 46. The exposure of each operation: the board is GraphQL only

**DECIDED (2026-12-08, card ^z2tke57; TestudoApp `features/catalog-contract.md`, "How a tool is offered to a model"; the exposure half of step 3, on the branch `lane/step3-exposure` until the coordinator releases it).** Where §42 and the README say that a model sees an `op` choice of the tool, this section is correct.

- **The exposure.** Each operation of `KanbanOperationTool` states `exposure: .graphQL`: `list tasks`, `show task`, `search tasks`, `add task`, `edit task`, `trash task`, `restore task`, `tag task`, `untag task`, and `run kanban`. The descriptor of `run kanban` keeps the exposure when the tool gives it the shared GraphQL arguments.
- **The model view is empty.** `operationTool.hasModelOperations` is `false`, so the one mount of a host gives a model no `kanban` tool, no `runCode` function, and no `searchTools` entry. A model call of the tool gives the corrective that names the group `kanban` and the `graphql` tool: the tool states `graphQLGroup: "kanban"` (Extras 5078c03), because the group is not the plural of the noun.
- **The full list.** `perform(_:)` runs each operation of the full list (`OperationTool.perform`), as the resolver of a group field does. The tests of the operations run through `perform(_:)`.
- **The marks do not change.** The exposure is not a fact, so the mark of each root field (§45) stays the same.
- **The checks.** The group check gives no diagnostic: each operation states its exposure. The group check and the old check give the same results as in §42.
- **Tests.** `KanbanOperationToolTests` (`eachOperationIsGraphQLOnly`, `noModelOperation`, `groupDiagnostics`, `modelCallGivesGraphQLCorrective`) and `KanbanSkillTests`.


## 47. No model tool for the board: the group `kanban` of the `graphql` tool

**DECIDED (2026-12-08, the user's decision in TestudoApp `features/catalog-contract.md` main 1e06c3fd, "How a tool is offered to a model"; cards ^66wzwkh and ^22c7wgr, the second half of step 3).** Where §42, §44, §46, plan.md §7, and plan.md §9 say that a model calls a `kanban` tool, `run kanban`, `tools.kanban.*`, or `KanbanTool`, this section is correct.

- **The one door.** A model reads and changes the board with the `graphql` tool of its host (FoundationModelsMultitool), in the group `kanban`: `{ kanban { list(filter: "#bug") { items { title } } } }` or `mutation { kanban { add(input: { title: "x" }) { id } } }`. In a `runCode` script, `tools.graphql(query, variables)` runs one document and gives its `data`.
- **Removed.** The operation `run kanban` (`RunKanban`), the type `KanbanTool` (the model tool of one GraphQL document), and the type `KanbanArguments` go, with their tests. The `graphql` tool of the host runs each document, so the board has no tool of its own that runs a document. No alias stays. The model test of the integration package (`ModelVariablesTests`, the variables of a model call of `KanbanTool`) goes too. Thus the integration package runs no model, and `.github/workflows/ci.yml` gives no `integration-metallib-glob` to the shared workflow (card ^t8g968v). The integration package links FoundationModelsExtras only to state the caller of a test with a `GraphQLViewer` (§51). It loads no model with it.
- **Kept, and why.** `KanbanOperationTool` stays in its smallest form, with an empty model view. A host mounts it with the one mount of Multitool (ACPAgent: `SessionOperationMount`, which needs a `GraphQLEndpointTool & OperationDescribing`), and the mount takes only its group `kanban` (`GraphQLCatalogGroupProviding`) and its endpoint. The nine operations of the noun `task` (`list tasks`, `show task`, `search tasks`, `add task`, `edit task`, `trash task`, `restore task`, `tag task`, and `untag task`) stay as GraphQL-only operations: the operation marks of the root fields name them (§45), and the old check of the catalog contract reads their parameters and runs `list tasks` and `show task` with `perform(_:)` until step 4. A model call of the tool gives the corrective that names the group `kanban` and the `graphql` tool.
- **The marks do not change.** `run kanban` had no field, so no mark named it. Each root field has the same mark as in §45.
- **The agent plan.** The `graphql` tool runs each document in the task of the tool call. So `execute(query:variables:operationName:viewer:)` of `KanbanGraph` (the call of `GraphQLEndpoint`) reads the bound `ToolContext`, and posts the agent plan of each board whose tasks the call changed (plan.md §7.3). The direct call `execute(query:variables:operationName:)` posts nothing.
- **Names.** The `graphql` tool checks each document against the composed schema before the board runs it. So a wrong field name or a removed parameter of the Rust kanban gives `GRAPHQL_VALIDATION_FAILED` with the near names, and the board gives no `extensions.rewrites` and no `REMOVED_PARAMETER` for a document of the group. The direct call of the endpoint keeps its forgiving names.
- **The skill.** `Documentation/kanban/SKILL.md` shows the documents of the group. Each ```` ```graphql ```` block is one document, and the ```` ```json ```` block after it shows a part of its response. `KanbanSkillTests` runs each document in skill order with the `graphql` tool, and checks that the response holds each part.
- **Tests.** `KanbanOperationToolTests` (`operationsAreTaskOperations`), `CodeModeTests`, `KanbanSkillTests`, `ReadmeExamplesTests` (examples 3 and 4), `AgentPlanPostTests`, and `KanbanEndpointTests`.

## 48. No reader of an old name: the former names of the schema and the Rust parameters

> **Replaced in part by §49 (2026-12-09).** `GraphQLNameRules.kanban` is gone, and no former name reaches a field any more: `removeTask`, `deleteTask`, and `id` for `ids` fail the validation too. `oldNameOfExtrasGivesRewrite` and `NameMatcherTests` are gone.

**DECIDED (2026-12-09, card ^h2a9181; the user's rule, through the coordinator: no alias and no reader for an old form).** Where §20, §32, §37, §38, plan.md §4.5, plan.md §12 (items 19 and 21), Q12, P4, and N5 say that the board reads an old name, this section is correct.

- **The rule.** A former name of a field, an argument, or an `input` field of this schema is not an alias. A parameter of the Rust kanban MCP tool that the schema does not have is not a removed parameter with a warning. The name rewrite does not read these names, so a document with one of them gives `GRAPHQL_VALIDATION_FAILED` with the near names. The response has no `extensions.rewrites` and no warning for the name. The direct call of the endpoint and the `graphql` tool (§47) now give the same error.
- **How a former name was found.** A former name is a coordinate of an earlier version of `Tests/Fixtures/kanban.graphql` (each commit from a46ca015) or of the schema code before a46ca015 that the current schema does not have. A name that was never a coordinate of this schema is a name that a model can guess, and it stays an alias until the user decides what GraphQL is for us.
- **Removed from `KanbanFieldAliases`.** `removeTasks` and `deleteTasks` (aliases of `trashTasks`); `removeColumn`, `deleteColumn`, `removeActor`, `deleteActor`, `removeComment`, `deleteComment`, `removeTag`, and `deleteTag` (aliases of `trash<Noun>`); `undo` and `redo` (aliases of `undoChange` and `redoChange`); `deleteChecklistItem` (alias of `removeChecklistItem`); and `id` as an alias of `ids` in `TrashTasksInput` and `RestoreTasksInput`.
- **Removed from the verbs.** `remove` and `delete` no longer give `trash` before `column`, `comment`, `tag`, `actor`, and `task` (`KanbanNameRules`); `rm` and `del` still give `trash`. `delete` before `checklistItem` stays `delete`, so the general verb `delete` → `remove` of Extras does not give `removeChecklistItem`: the name matcher of Extras reads the verbs of a noun (`nounVerbSynonyms`) before the general verbs, and Kanban gives both. `undelete` is no longer an alias of `restore` in `KanbanNoun.task`, so `undelete<Noun>` gives no mutation and `undelete task` is no op string of the tool.
- **Removed: the Rust parameters.** `RemovedParameter` (`project`, `due`, `scheduled`, `exclude_done`, `page`, `detail`, `include_counts`, and `attachments`) goes, and `GraphQLNameRules.kanban` gives no removed parameters. The endpoint no longer gives `REMOVED_PARAMETER`. The code stays in FoundationModelsExtras (`GraphQLRemovedParameter`), which this package does not change.
- **Kept: the shared table of Extras.** The noun table of a noun with a Trash (`NounAliasTable.addingTrash` of Extras) gives `removeTask` and `deleteTask` to `trashTask`, `untrashTask` and `putBackTask` to `restoreTask`, `remove` and `delete` to the op `trash task`, and `id` to `ids` of `emptyTrash`. These are the names of Extras, and they stay. `untrash` and `putBack` were never names of this schema.
- **Kept: the names that a model can guess.** These were never coordinates of this schema, so they stay: `description`, `desc`, `text`, and `content` (`body`); `labels` and `label` (`tags`); `status`, `state`, and `lane` (`Task.column`); `history`, `activity`, `events`, `log`, and `taskHistory` (`Task.timeline`); `createdAt` and `updatedAt`; the verbs `done`, `finish`, `close`, `label`, `unlabel`, `untrash`, `unarchive`, and `recover`; `createBoard` and `newBoard`; `addSubtask`, `removeAssignee`, `addAssignee`, `rejectReview`, and `kanbanChanges`; and the other aliases of the fields, the arguments, and the `input` fields. `description` is a field of `VirtualTag` only, and `history` is a field of `Board` only.
- **Still reached by the rules of Extras.** Three former names still reach a field. No rule of Kanban can stop them, because each step that reads them comes before the verbs of step 5 of the name matcher of FoundationModelsExtras (`NameMatcher`), and the rules of Kanban (`GraphQLNameRules`) change only those verbs:
  - `removeTask` → `trashTask` (a mutation of this schema in 7 versions of the golden SDL) and `deleteTask` → `trashTask` (in 24 versions): the shared Trash table of Extras (`NounAliasTable.addingTrash`) gives them as aliases of the root field `trashTask`, and step 3 of the matcher (the alias table) reads them.
  - `id` → `ids` in `trashTasks` and `restoreTasks` (the field of `DeleteTasksInput`, `RemoveTasksInput`, and `UndeleteTasksInput`): step 4 of the matcher (the singular or the plural of the last word) reads `id` as the singular of `ids`.
  - Each response gives the rewrite in `extensions.rewrites` (`NameWithNoMatchTests.oldNameOfExtrasGivesRewrite`). Only a change of Extras can stop them.
- **What a client must do.** A document must use the current names: `trashColumn` (not `removeColumn` or `deleteColumn`), `trashTask` (not `removeTask` or `deleteTask`, which still work only by the table of Extras), `trashTasks` (not `removeTasks` or `deleteTasks`), `restore<Noun>` (not `undelete<Noun>`), `undoChange` and `redoChange` (not `undo` and `redo`), `removeChecklistItem` (not `deleteChecklistItem`), and `ids` in `trashTasks` and `restoreTasks` (not `id`).
- **Tests.** `NameWithNoMatchTests` (`oldNameGivesValidationError`: each old name that no rule of Extras reaches gives one validation error that names it, and the response has no `extensions`; `oldNameOfExtrasGivesRewrite`: the three former names above and their rewrites), `NameRewriteTests` (the warnings of a failed call, with the warning of an unread variable), `TrashTests`, `TaskNounTests`, `NameMatcherTests`, `TaskListMutationTests`, `KanbanOperationToolTests`, `FilterCompatibilityTests`, and `EndpointConventionTests`.

## 49. Strict names: one name for each field

**DECIDED (2026-12-09, card ^44q6605; the user's ruling "Refuse with a correction", through the coordinator).** GraphQL on the one endpoint `kanban` is strict. Each field, argument, and `input` field has one name. A wrong name fails the validation, and the error names the real name. Where §20, Q13, §36, §37, §38, §48, plan.md §4.4, §4.5, §5.4, §8, §11, and plan.md §12 (items 14, 16, 19, and 21) say that the endpoint reads an alias, a verb synonym, a query verb, a root field in `board { … }`, a name in a different case, style, number, or word order, a close spelling, or a JSON array in one string as a list, or that a response has `extensions.rewrites` or `AMBIGUOUS_NAME`, this section is correct.

- **Removed.** `GraphQLNameRules.kanban` (`KanbanNameRules.swift`), the alias tables `KanbanFieldAliases` (`FieldAliases.swift`), and the aliases and verbs that the board added to `KanbanNoun.task`. The endpoint gives no alias of a field, an argument, or an `input` field; no verb synonym (for example `createBoard`, `doneTask`, `labelTask`, `rmTag`, `untrashColumn`); no query verb (for example `getTask`, `listTasks`, `search`, `next`); and no root container, so `{ columns { … } }` does not move into `board { … }`.
- **The rules of the endpoint.** Extras from 9b9a029 (pinned: f5e364f) is strict too: no code rewrites a document. `GraphQLNameRules`, the `rules:` argument of `respond` and `subscribe`, `GraphQLEndpoint.nameRules`, `extensions.rewrites`, `AMBIGUOUS_NAME`, and the alias probes of the test kit are gone. Thus `KanbanGraph.strictNameRules` is gone too. A name in a different case, style, number, or word order, or with a close spelling (`Title`, `add_task`, `addTasks`, `taskAdd`, `titl`), and `id` in place of `ids`, fail the validation the same as each other wrong name. A variable that the operation does not read fails the validation, a raw line break in a quoted string is not read as `\n`, a variable declared `String` is not read as an `ID`, and a JSON array in one string for a list field is one item, not a list (where Q13 and N6 say otherwise, this section is correct).
- **The noun table.** `KanbanNoun.task` stays, because the group `kanban`, the resolver of `KanbanOperationTool`, and the conformance checks of Extras read it. It is the shared table of Extras (`NounAliasTable.makeCatalog(…, trash: true, trashIdentity: .itemID)`), and the board adds no alias. The endpoint does not read it. The tool has no model operation (§47); its resolver still reads the shared aliases of Extras, for example `label task`, `rm task`, `untrash task`, and `putBack task`. `done task`, `finish task`, `close task`, `unarchive task`, and `recover task` are no op strings any more.
- **The error of a wrong name.** The error has the code `GRAPHQL_VALIDATION_FAILED`, and the document does not run. The `message` is for a person: "This request uses a name that doesn’t exist." The `extensions.correction` is for a model (`GraphQLToolkitError.unknownName(correction:)`): it names the wrong name and its type, asks one "Did you mean …?" with the near real names when a real name is near in spelling (a shared word, or a small edit distance), and then lists all the names of the position, for example `Task has no field "titl". Did you mean "title"? The fields of Task are: id, body, …`. A wrong name of a type, for example `UndoInput`, keeps the message of the GraphQL engine and has no correction.
- **Far in spelling: the name hints of the group (card ^syjgmhy).** For some wrong names, the near search of Extras does not give the real name first. Most of these names are far in spelling from the real name. Some share a word with it: `createBoard` and `initBoard` share `board`, but the near search gives `updateBoard` first. The group `kanban` declares a name hint for each (`KanbanGraph.groupNameHints`, `GraphQLCatalogGroup(nameHints:)`): `Task.description` → `body`, `Task.labels` and `Task.label` → `tags`, `Task.status` and `Task.state` → `column`, `AssignTaskInput.assignee` → `actor`, and, on the root fields of the group, `done` → `complete`, `createBoard` → `initBoard`, and `removeTask` and `deleteTask` → `trash`. A key on `Mutation` names a field of the group, so its value is the name of the group (`complete`, `trash`), not the name of the endpoint (`completeTask`, `trashTask`). A hint only adds the real name to the "Did you mean …?" of the correction: the wrong name still fails. A wrong name for which the near search gives the real name first has no hint: the near search gives `initBoard` first for `newBoard`, so `newBoard` has no hint (`KanbanNameHintTests.nearNameShowsFirstInCorrection`). The host gives the hints of each group to the correction of a composed document (`composedNameHints`), so a model that uses the `graphql` tool gets them. A direct call of the endpoint (`KanbanGraph.execute`) gives no hint: its root fields have the names of the endpoint, and the endpoint has no map of its own.
- **The catalog contract.** The old conformance check of Extras (`GraphQLCatalogConformance.problems(tool:endpoint:…)`) asked the endpoint to read each alias of the noun table, so the strict endpoint gave one problem for each alias. Extras 96d8a91 (step 4 of the check) removes that check, and the test of it goes. The group check (`GraphQLCatalogGroupConformance.problems`) gives no problem (`KanbanOperationToolTests.groupConforms`).
- **The alias probes of EXTRAS-9.** The conformance check of the endpoint conventions (`GraphQLEndpointConformance.problems`) has no alias probe any more, so the test gives none.
- **Tests.** `NameWithNoMatchTests` (`wrongNameGivesValidationErrorWithRealName`: `description`, `status`, `labels`, `limit`, `getTask`, `createTask`, `editTask`, `doneTask`, `labelTask`, and `createBoard` give one validation error whose correction names the wrong name and lists the real name, and the response has no `extensions`; `oldNameGivesValidationError` has `removeTask`, `deleteTask`, and `id` in place of `ids`; `oldInputTypeGivesValidationError`: `UndoInput`), `NameRewriteTests` (`nearNameFailsWithCorrection`: a near name fails, and the correction asks for the real name in one "Did you mean" sentence), `KanbanNameHintTests` (each of the 11 hints of the group, through the `graphql` tool, gives one "Did you mean" with the real name), `ListInStringTests` (a JSON array in one string is one item), `TaskNounTests`, `SingleItemFieldTests` (`column`, `actor`, and `tag` at the root fail the validation), `TrashTests`, `PriorityInputTests` (only `priority`), `EmptyTrashTests`, `EndpointConventionTests`, and `KanbanOperationToolTests` (the group check only). `NameMatcherTests`, `AliasTableTests`, `AliasExecutionTests`, and `VariableRewriteTests` tested the removed tables, and they are gone. The tests of one alias each are gone too: `addSubtask`, `checkSubtask`, `removeSubtask`, `rejectReview`, `rmTasks` and `unarchiveTasks`, `findTasks`, `kanbanChanges`, `skill` and `autoAdvance`, `image`, the aliases of `ifVersion`, the forgiving names of `copyTask` and `repairLinks`, and the aliases of `id` of a single-item field.

## 50. One watcher for each process: the host package gives the host its FolderWatcher

**DECIDED (2026-12-09, card ^sg9m11q; the user's decision "ONE FolderWatcher for each app process", through the coordinator; the owner of the host decided the same day by the coordinator, FoundationModelsACPAgent, and TestudoApp).** `KanbanHost.shared` made its own `FolderWatcher()`. In an app, that watcher was one of four FSEvents streams: each package that watches folders made its own. Where §16 says that `KanbanHost.shared` is the only way to get a host and that the host has no public `init`, where §17 says that `IntegrationHost` configures `KanbanHost.shared`, and where §34 says that `KanbanHost.shared` makes the `FolderWatcher` of the process, this section is correct.

- **The rule.** The host package of the process (FoundationModelsACPAgent) makes the one host, one time, with the one `FolderWatcher` of the process. It gives that host to its kanban group and to the app, and it gives the same watcher to each package that watches folders. Other packages and the app do not make a `FolderWatcher` or a `KanbanHost`. This package makes no `FolderWatcher` of its own: no file of `Sources` calls `FolderWatcher()`.
- **Removed.** `KanbanHost.shared`. There is no deprecated name and no alias.
- **Added.** `public init(watchingWith folderWatcher: FolderWatcher)` of `KanbanHost`. The host gets the default configuration (`HostConfiguration()`: the git readers, the system clock, the system ULIDs, the default locator, no embedder, the log writer of the files, and the iCloud conflict versions). The initializer that takes a `HostConfiguration` stays internal, for the tests. `KanbanHost.folderWatcher` gives the watcher that the host package gave.
- **One host for each process.** Each host loads its own copy of a board, with its own file watchers. Thus the process has one host, and each session comes from it. The rule of §16 that a process loads each board one time is now a rule of the host package.
- **The warning of a second host.** The rule is "more than one live host of `init(watchingWith:)`" (the source: the decision of 2026-12-09). Each host with a `warningTo:` logger (each host of `init(watchingWith:)`) adds 1 to a count of the process at its `init` and removes 1 at its `deinit` (`KanbanHost.liveAppHostCount`, internal). When such a host is made while a different one is alive, the new host logs a warning on `Log.kanban` that names the fix: give the one host of the process to each package. The warning comes in each build, and it stops nothing. This is the pattern of FolderWatch for a second live `FolderWatcher` of the system service: its count came in FolderWatch 8a4459c (`FolderWatcher.liveSystemWatcherCount`), and its type `LiveCounts` came in FolderWatch 056040f. The pin of this package (FolderWatch 3256d47) has neither, so the pattern is copied, not used. The `warningTo:` logger decides the count, not the configuration: `init(watchingWith:)` gives `Log.kanban` to the internal initializer, and a host with no logger is not in the count and logs no warning, the same as a `FolderWatcher` of a fake service. The other tests give no logger; only the tests of the count give one.
- **The test initializer.** The internal `KanbanGraph.init(root:…, watchingWith:…)` has no default watcher. Each caller gives one.
- **The new shape.** The host package does this one time when the process starts:

  ```swift
  import FolderWatch
  import FoundationModelsKanban

  let folderWatcher = FolderWatcher()
  let host = KanbanHost(watchingWith: folderWatcher)
  ```

  It keeps the two values in names of its own. The users of the host then call `host.session(workingDirectory:actor:)`, `host.configure(locator:embedder:)`, `host.readBoard(inFolder:)`, `host.boardStamp(ofFolder:)`, `host.boardChanges(inFolder:)`, and `host.purgedFiles(inFolder:)` where they called them on `KanbanHost.shared`. The target that makes the watcher needs the product `FolderWatch` of the package FolderWatch.
- **What a client must do.** FoundationModelsACPAgent: make the one `FolderWatcher` and the one `KanbanHost` of the process (in its own `HostFolderWatcher.shared` and `HostKanban.shared`), and give the host to its kanban group and to the app. TestudoApp: use the host and the watcher that FoundationModelsACPAgent gives, in place of `KanbanHost.shared` and `KanbanHost.shared.folderWatcher`, and make neither.
- **Tests.** `AppHostCountTests` (a `.serialized` suite: the code of README example 1 runs, with a fake events service, and a session of its host reads an empty board, and the README has its three lines; the host of `init(watchingWith:)` watches with the watcher that the test gives; such a host adds 1 to the count, and its release removes 1; a host with no `warningTo:` logger is not counted, and the tests of the count give a logger to the internal initializer; a second live host logs one warning that names the fix, and the first logs nothing; a host made after the release of the first logs nothing). Each test that makes a host of `init(watchingWith:)` is in that suite, and each test of the suite first waits until no such host is alive, with the time limit of `FolderEventWait.timeLimit`. The tests that used `KanbanHost.shared` use `KanbanHost.testProcess`, a host with the default configuration over `FolderWatcher.testHosts`, the one watcher of the tests; it has no `warningTo:` logger, so it is not counted. `KanbanHostTests.sharedHostUsesDefaultGroupingLatency` is gone, because the package makes no watcher. The integration tests get their sessions from `IntegrationHost`, which makes the one `FolderWatcher` and the one host of the integration test process and does not call `configure` (§17 said that it configures `KanbanHost.shared`); thus the integration package depends on the product `FolderWatch`, with the same pin as `../Package.resolved`.

## 51. The direct door runs the gate: a call with no known caller is refused

**DECIDED (2026-12-10, card ^wj0tr5t; the user's rule "the gate fails closed for what it cannot resolve", through the coordinator in `/tmp/sah-shared/direct-endpoint-gate.md`; Extras 2ba803a, Multitool a7a795e).** Where §26, §47, §49, and the README say that a call with no viewer reaches each board with no check, this section is correct.

- **Why.** Before, only the composed endpoint `sah` of a host ran `GraphQLGate`. A host that called `KanbanGraph` directly, for example the app for an edit of a person, went around the gate.
- **The doors.** `execute(query:variables:operationName:)` and `execute(query:variables:operationName:viewer:)` go to one internal `execute`, and `KanbanOperationTool` uses the same one. It runs `GraphQLGate.check` before it loads a board and before any resolver runs. `subscribe(query:variables:operationName:viewer:)`, which the form with no viewer calls, runs the same check before the subscription starts.
- **The call of the gate.** The door calls the gate as the package doors of Multitool (`PackageDoorGate`) and the `graphql` tool of Extras do: `refusesUnknownCaller: true`; `isChildRun: ToolContext.current?.parentSessionID != nil`; the viewer of the call; the field marks of the endpoint (`fieldMarks`, §45); `checks: []`, because the checks of a host stay in the gate of the host; and the `nameHints` of the endpoint. The schema of the gate is one `GraphQLGateSchema` that the init builds from the public schema. The public schema does not change after the init, so this is not a cache, and the gate builds no schema for a call.
- **How a caller is known.** A person or a client gives a `GraphQLViewer`. A model run is the bound `ToolContext` of its tool call: a root run, or a child run (a session with a parent session). A call with no viewer and no bound `ToolContext` has no known caller.
- **What a person writes.** The caller states the person in the viewer, and gives it to each call:

  ```swift
  let person = GraphQLViewer(clientId: "mac", actor: GraphQLActor(id: "local/sam", name: "Sam"))
  let added = try await graph.execute(query: document, variables: [:], operationName: nil, viewer: person)
  ```

  A model run writes nothing more: the host runs the call in the task of the tool call, where its `ToolContext` is bound.
- **What the gate refuses.** A mutation of a call with no known caller gets `UNKNOWN_CALLER`. A query and a subscription field of such a call pass, because they change nothing (rule 3 of `GraphQLGate.check`). The other rules of the gate apply too: `CHILD_RUN` for a parent-only field in a child run, `PERSON_ONLY` for a person-only field with no viewer, `UNMARKED_MUTATION`, and, for a document that the gate cannot examine, `GRAPHQL_PARSE_FAILED`, `GRAPHQL_VALIDATION_FAILED`, and `GATE_CANNOT_CHECK`.
- **The ceilings of a document (card ^7xcvjv4, Extras 2c23d200 and later).** The gate also refuses, before the engine reads it, a document that is too large or that would stop the process in GraphQL 4.4.0. The numbers and their sources are in `docs/SHARED-SURFACES.md` of Extras, "THE CEILING OF A CALLER'S DOCUMENT"; this package adds no limit of its own.
  - `DOCUMENT_TOO_LARGE`: more than 1,048,576 bytes or 15,000 tokens; more than 30 selection sets one in the other, with each fragment where it is spread; a value that nests more than 10 lists and objects; more than 100,000 fields and values with each fragment written out; variables that the fields read more than 1,048,576 values of; more than 2 introspection lists one in the other; more than 100 names that the schema does not have, or more than 1,024 bytes of them.
  - `GRAPHQL_VALIDATION_FAILED`: a definition of a schema, a type, or a directive; two operations or two fragments with one name; an operation with no name beside another one; a fragment cycle.
  - `GRAPHQL_PARSE_FAILED`: a text that ends inside an escape of a string.
  - Calls that ran before and are refused now: each one past a limit above.
- **What `validate` does not check.** GraphQL 4.4.0 stops its check of the values at a list or object literal for a custom scalar (`priority: []`), or for an unknown directive argument on a fragment (`... @include(if: true, x: {})`). The gate uses the same check, so it lets such a document through, and the engine runs it: after that point an `input` field that no input has is dropped, and a wrong literal is `null`. So §49 is not true for the values of such a document. A check of a host gets the arguments that the resolver gets, so it sees what runs. This stays open in Extras (card ^hjdtbtm).
- **Slow calls inside the limits.** Measured on `main` with Extras 2c23d200 (debug build on m5u1, the second build Mac, one run each): 100 fields that read a variable of 10,000 ids take 13 s; 100 fields that read one string of 1,000,000 bytes take 21 s (a string counts as one value); 400 aliased introspection reads take 8 s and give 11 MB. No limit with a named source refuses them.
- **The schema of the gate (card ^7xcvjv4).** The endpoint gives `executableSchema`, the schema that runs its documents, and so does the endpoint of the schema-only group (§54). A host that makes its gate with `GraphQLGateSchema(endpoint:)` reads it. A gate that is made from the SDL alone refuses `addTask` and `updateTask` with no `priority` (`GATE_CANNOT_CHECK`), because the SDL cannot say that the input has no default. The composer of FoundationModelsMultitool makes the gate schema of each group from `group.endpoint(nil).executableSchema` since f39e1755 (this package pins the later 3529723d), so the `graphql` tool and the one endpoint `sah` let those calls run. Multitool 984ead5b and f70ff92d made that schema from the SDL of the group, and refused them.
- **Tests of the gate (card ^7xcvjv4).** `GateExecutableSchemaTests`: `addTask` and `updateTask` with no `priority`, as a literal input and as a variable, pass the gate of the live group and of the schema-only group; a gate from the SDL alone refuses them. `DirectDoorFaultTests`: equal operations, a text that ends inside `\u`, a schema definition or extension, and a chain of 70 fragments give an error from `execute` and from `subscribe` and do not end the process (exit tests); calls that would hang give `DOCUMENT_TOO_LARGE`. `EarlyStopGateTests`: after an early stop of `validate`, with a number that has no JSON form, or with the default of a variable, a check that denies the field stops the call.
- **A wrong key in a variable.** A key of an `input` variable that the input does not have is refused by the gate with `GATE_CANNOT_CHECK`, not with `GRAPHQL_VALIDATION_FAILED`: the gate coerces the value before the engine can give its correction. The `extensions.correction` has the text of the engine, which names the key, and it lists no field of the type (§49 and the README say that a wrong name lists them: that is for a name in the document). Extras behaviour since 2c23d200.
- **A denial is final.** The door gives the response of the gate for each code: `{"errors": [...]}` with no `data` and no `extensions.txn`. The `subscribe` door gives a stream with that one response, and the stream then ends. The document never goes to the engine: no call starts on a board, no resolver runs, and nothing is applied.
- **What changes in the errors.** The gate gives the error of a document that does not parse or validate, so the engine does not give it. Where §49 says otherwise, this is correct: the error has no `locations`; an error of the engine that names no wrong name, for example a required `input` field that is not given or a wrong type name such as `UndoInput`, has the `message` "This request can’t be run." and the text of the engine in `extensions.correction`. The gate refuses the document before any board loads, so the response has no warning about a board, for example no `BOARD_UNREADABLE` of a related board.
- **No door stays open.** No parameter, no default, and no flag in `Sources` turns the gate off. A test states its caller: a person viewer, a root model run, or a child run (`TestCaller` in the tests).
- **Tests.** `DirectDoorGateTests`: one mutation, `addTask`, through the direct door from the four origins. A person with a viewer, a root model run, and a child run add the task. An unknown caller gets `UNKNOWN_CALLER`, and a read of the board after it shows only the task that was there before. No call starts on the board for the denied mutation. Through the `subscribe` door, the same mutation of an unknown caller gets `UNKNOWN_CALLER`, and the board does not change.

## 52. The change log of a board has no bound

**DECIDED (2026-12-10, card ^q8k031q; the coordinator's decision: option (a), the `changes` contract stays, and no number).** Extras' `ChangeLog(capacity:)` has no default since Extras fcac2a8, and the former Kanban value 1024 cited that default (`HostConfiguration.defaultChangeLogCapacity`). The value and the configuration go.

- **The contract stays.** `Subscription.changes` gives one event for each transaction (`txn`, `at`, `actor`, `ops`, and `updates` with the values before and after), a client resumes after each change, and `undoChange(txn:)` names the transaction.
- **No bound.** The change log of a board keeps each change since the load of the board (`ChangeFeed.unbounded`, the largest `Int` as the capacity of the toolkit log), and the stream of a subscriber has no bound either (`.unbounded`), so a subscriber that reads slowly never falls behind. A board is fully in memory (the user's rule), and its event list also keeps each event since the load with no bound.
- **Why not the board's own event list.** The coordinator asked first for a resume from the event list of the board, with no second log. It cannot give the same events: the event list holds no change that a transaction of a related board gives this board (a cross-board update of a dependency or of an assignee), it orders the transactions by their ULIDs and not in the order that they came (a `git pull` brings older ULIDs later, so a resume by ULID misses them), and it has no value before and after of a batch of the file watcher.
- **A cursor that the log cannot resume.** A cursor of a different board, of an earlier run of the engine, or of a log that `ChangeFeed.restart()` replaced ends the stream with one error with the code `RESYNC_REQUIRED` (`GraphQLToolkitError.resyncRequired` of Extras). Its message is the reason, then "The changes after the cursor are lost. Forget the cursor and the state that you have.", then the steps of `GraphQLChangeFeedText.order`: read the state and the cursor again, and subscribe again. The stream gives no event before the error, and no partial stream.
- **Removed.** `HostConfiguration.changeLogCapacity`, `HostConfiguration.defaultChangeLogCapacity`, the `keepingChanges:` argument of the board engine and of the test host, `ChangeFeed.capacity`, and the `RESYNC_REQUIRED` of a subscriber that fell behind (`ChangeFeed.fellBehindReason`).
- **Tests.** `ChangeFeedTests.oldCursorResumesEachLaterChange` (a cursor 1025 changes old, one more than the former bound, resumes with each change, in order), `ChangeCursorTests.cursorOfOtherBoardNeedsResync` (a cursor of another board), `ChangeCursorTests.cursorOfEarlierRunNeedsResync` (a cursor of an earlier run of the engine), and `ChangeFeedTests.cursorOfReplacedLogNeedsResync` (a cursor of a log that `ChangeFeed.restart()` replaced). Each gives `RESYNC_REQUIRED`, and the message tells the client to forget the cursor and its state, and gives the steps of `GraphQLChangeFeedText.order` to read the board and subscribe again. `ChangeFeedTests.restartEndsLiveSubscriber`: `restart()` ends the stream of a live subscriber with `RESYNC_REQUIRED` and `ChangeFeed.restartReason`.

## 53. A public close of the host for the exit of the process

**DECIDED (2026-12-10, card ^tz2k7k4; FoundationModelsACPAgent card 30w4z4s, through the coordinator).** A process could crash at its exit (SIGSEGV after the last test of a full run of FoundationModelsACPAgent): a folder change during the exit started board work after other libraries of the process had stopped. The same risk is there when a person quits the app.

- **Added.** `public func close() async` of `KanbanHost` (it was internal), and `public struct KanbanHostClosedError`. The host package calls `close()` at the exit of the process, before the other libraries stop.
- **What a close does.** From its start, the host is closed: a new session, each new call and subscription of a session view, each new change stream of a folder (`boardChanges(inFolder:)`), and each hold of a board (also of a related board in a call) throw `KanbanHostClosedError` (a call does not run; it gives no GraphQL error response, because the caller cannot correct the call). A hold or a release queues no step of the board watches and calls no observer, and a step that runs does nothing. Then the close does these things, in this order: (1) it waits until each call that runs at the close, and the board load of each new session that runs at the close, has ended (a call ends as usual, or throws `KanbanHostClosedError` at its next hold of a board, and then writes nothing; a related board that moved and that the call cannot follow because of the close stays in the view; a session whose load ends after the start of the close closes the new engine and throws `KanbanHostClosedError`); (2) it starts these stops, each in a task of the host: of the watch of each scan place, of each board that could not load, of each folder that a path ref named, and of the folder of each current board outside git; the close of each engine (also of a load that runs now, and each retired engine), which stops its watcher, ends its subscriptions, and waits for the embeddings of its search; and the stop of the watcher of each change stream of a folder; (3) it waits until each task of the host and of its engines has ended. Each such task starts through one registry of the host (`HostTasks`): each of these stops, the task of each watch (also of a watch that a step stopped before), each step of the watches of a board or of the scan places, each load, each change stream of a folder, each relay of a subscription, and each call of the embedder of a search (`BoardEmbedder`, `HostTasks.runUnlessRefused`), also of a retired engine that no one keeps. From the start of the close, each new call of the embedder is refused (`BoardEmbedRefusal.closedHost`), and the search ranks by the keyword signals; a retired engine refuses each new embed too (`BoardEmbedRefusal.retiredBoard`): a search of a retired board gives a result with no new embedding. A task removes itself when it ends; the close waits until the registry is empty, also for a task that a task started during the wait (a task can start after the registry became empty and before the close goes on, so the close reads the registry again after each wake). A second close waits for the same calls and tasks as the first. A cancel of the task of one caller ends the waits of that caller only (§55): that close records the work that still runs and returns, also while a load, an embed, or a call never ends, and a close that no cancel ended returns only after each call and each task ended. The close does not stop the `FolderWatcher` of the host: the host package owns it, and other packages of the process share it.
- **After the close.** No task of the host or of its engines runs, and the observers get no call. A stopped engine does nothing with a batch: it checks the stop at the start, after the first conflict check, inside the gate before the apply, and before the second conflict check. The boards stay in memory until the host is gone, and a closed host stays closed. A read of a folder with no session (`readBoard(inFolder:)`, `boardStamp(ofFolder:)`, `purgedFiles(inFolder:)`) still works: it holds no watch and no engine.
- **A close from inside host work.** A close that a caller awaits from inside a call of a session view, the board load of a new session, a serial gate, a load, a step of the watches, a batch, or a call of an observer would never return: the close waits for that work. Each task of the registry, each call, and each session load runs with a task-local mark that holds the registry of its host itself (`HostTasks.runAsWork`, `HostTasks.isInsideWork`; the mark keeps the registry alive while the task lives, so a new registry at a reused address never counts), and a close of that same host stops the process at once with a precondition failure whose message tells this (`KanbanHostCloseError.insideHostWork`). A close of a different host from that work runs as usual. Swift copies the task-local mark into each `Task` that the work starts, and the host cannot know whether the work awaits that task; thus a close of the same host from such a task is refused too (the safe side: a close that the work awaits would never return). A close from inside host work that must run starts with `Task.detached`, which copies no mark, and the work does not await it. A session view that owns its host (a test view) and closes during one of its own calls closes the host after that call. A view that closes while only its change rounds run closes its host at once. A view that closes inside other host work (for example a change round) starts the close of its host in a `Task.detached` and returns before that close ends; a test awaits it (`KanbanGraph.waitForHostClose()`).
- **Tests.** `HostCloseTests` (a fake events service of its own, gates with named limits): after a close, the host keeps no watch in the folder watcher; a folder event of a board that a view holds, and of a board that no view holds, starts no conflict check and applies no batch (a probe watcher of the same folder gets the event); a batch held in its conflict check across the close ends before the close returns, and applies nothing after the check; the embeddings of a search have ended when the close returns; a close during a held call, and two closes at the same time (the second reached the host and waits for the first before the release, `BoardLoadObserver.hostCloseWillWaitForFirstClose`), return only after the call ended, and the call succeeds; a related load after the start of the close fails the call with `KanbanHostClosedError` and writes nothing; a close from inside a call is refused with `KanbanHostCloseError.insideHostWork`; a test view closed inside host work closes its host after it, and the test awaits that close and finds no watched folder; a call, a subscription, and a new session after the close throw `KanbanHostClosedError`. `HostCloseWorkTests`: a session whose load is held at the close throws `KanbanHostClosedError`, and after the close returns no observer gets a call and no task of the registry runs; a release step held at the close ends before the close returns, and no observer gets a call after it; the embed of a retired engine that no one keeps has ended when the close returns, and a retired engine refuses a new embed; a close of a second host from inside a call of the first host returns; a close of the host from a `Task` that a call of the same host started is refused; a change round held at the close, whose related board moved, logs nothing and keeps the related board in the view (`movedRelatedBoardInRoundAtCloseIsKept`; with no pass-up of `KanbanHostClosedError` in `followMovedRelatedBoard`, the round forgets the board; not checked: that the subscription of the view on that board stays open until the close ends it); a test view that closes during a held change round of its own closes its host (no watched folder, and a later call throws `KanbanHostClosedError`). `BoardFolderChangesTests`: `boardChanges(inFolder:)` after the close throws `KanbanHostClosedError` and starts no watcher. `UnheldBoardTests`: a close during a held start of a watcher fails the hold with `KanbanHostClosedError`, and leaves no watcher.

## 54. A schema-only form of the group `kanban`

**DECIDED (2026-12-10, card ^wnn4v6n; the coordinator's step 5, `/tmp/sah-shared/schema-only-group.md`).** After step 5 the agent composes the full schema of the one endpoint `sah` one time at start, before a session exists. Each package gives its group with no store.

- **The form.** `KanbanGraph.schemaOnlyGroup()` gives the group `kanban` with the same schema text (`PublicSchema().sdl`, the same as `KanbanGraph.schemaSDL`), field marks (`derivedFieldMarks()`), fields, feeds, and name hints (`groupNameHints`) as the `catalogGroup` of a view. Its endpoint is a `SchemaOnlyGraphQLEndpoint` of Extras (379c99a). Since Extras c2d9f075 (card ^tg05zz5) that type takes `executableSchema:`, and the package gives it the schema that its resolvers run on, built in Swift (card ^7xcvjv4, §51), never a schema from `buildSchema(source:)`. Before that pin, a private type of this package added the property. The endpoint has the name, the version (`KanbanGraph.schemaVersion`, which the view also gives), the scope, the schema, the marks, and the name hints of the endpoint of a view (`KanbanGraph.endpointNameHints`, which the view gives as `nameHints`; none: the group keeps `groupNameHints`, divergence §49; Extras 94180f6 compares the hints of the schema-only endpoint with the hints of the live endpoint, not with the hints of the group). It refuses each call and subscription with `STORE_NOT_BOUND`: the host binds the engine of a session at the call (`GraphQLCatalogGroup.with(endpoint:)`).
- **No store.** The call loads no board, starts no watch and no task, and reads no file.
- **Public.** `derivedFieldMarks()` and `group(marks:sdl:endpoint:)` are public, so that a host can make the group with its own endpoint.
- **Tests.** `SchemaOnlyGroupTests.schemaOnlyGroupIsCatalogGroup`: `GraphQLSchemaOnlyGroupCheck.problems(schemaOnly:live:liveEndpointNameHints:)` of Extras (6614ca1; since c2d9f075 it also compares the SDL of the executable schema with the SDL of the group) gives no problem against the `catalogGroup` of a view, with `KanbanGraph.endpointNameHints` as the hints of the live endpoint.

## 55. The watches of the folders that no session uses stop

**DECIDED (2026-12-10, card ^xgnsy06; FoundationModelsACPAgent card y022hpv, through the coordinator).** The leak check of ACPAgent found that after a session ends, the shared host still watches the folders of that session: the `.kanban/` of the board, and the scan places around it. In an app that runs for days, each folder that a session ever opened stayed watched. The rule of the user for the boards, "keep in memory, stop watching" (§16, card ^r5v2k7m), now holds for each watch of a folder that a session uses.

- **A dropped view.** ACPAgent did not call `KanbanGraph.close()` at the end of a session: it dropped the view, and the view kept its holds of the boards, so the watches of its boards never stopped. A view that goes away with no close now ends its subscriptions at once, and lets go of its boards and its folders in a task of the host (`deinit`, `HostTasks.startUnlessRefused`). The task holds the host and the holds, not the view. The close of the host waits for it, and after the start of the close no such task starts (the close lets go of each board itself). `close()` stays the clean end of a session: it ends the subscriptions at once, and it lets go of the boards and the folders when no operation of the view runs (at once, or when the last call, subscription start, or change round that runs now ends). The coordinator asks ACPAgent to call `close()` at the end of a session too.
- **Scan places.** The host counts the session views that use each scan place (by the canonical path of the place): each hold of the current board of a view counts one time for each place around the root of that board (`BoardLocator.places(around:)`). The release of the hold takes away the same places. When the count of a place goes to zero, its watch stops (its task is in the tasks of the host), and its scan index and the marks of that index stay. A scan with no session view (a call of the host itself) watches its places, as before. The host keeps one state for each place (its users, its watch, and the mark that the place needs a compare), and each start and each stop of the watch runs as one step of one chain for the place, as the steps of the watches of a board do (§16). A step reads the state when it runs.
- **The next use of a scan place.** When the count of a place that stopped its watch goes from zero to one, the host starts the watch of the place first, and then compares the place with the marks of its index, as a compare batch of the watcher does (`ScanMarks.changes(inPlaceAt:)`): the index forgets the key of each repo whose files changed while no watch ran (the folder, `.git`, the git config, the refs, the board log), and a new or removed repo folder makes the index out of date. Each other key stays, so the next scan reads git only for those repos; with no change, the index is current and serves with no scan. The host keeps the watch and compares the place in one step, so no call reads the index as current between them. Both end before the hold returns to the view, and a second view that uses the place during the start waits for it too. A start that ends after the last view let go stops its new watcher, and a use that comes during that stop gets a new watch after it. When the watch cannot start, the host compares the place one time, keeps the mark, and each later use tries the start and compares the place again.
- **Folders that a path ref named.** The host counts the session views that use each such folder: each view whose call named the folder by its path or by the key of its board. A view has one identity (`ViewUseOwner`) for each period of holds, and gets a new one in the same step in which it lets go of its holds, so a release removes no use of a call that started during the release. A release takes each watch that then has no user out of the tables of the host in one step, and only then stops the watches, so a call of a different view that comes during a stop gets a watch of its own, which the release does not stop. When the last user lets go, the watch of the folder stops, and its record stays. The next ref that names the folder, by its path or by the key (`pathCopy(namedBy:usedBy:)` reads the watched and the paused records), starts the watch again first, and then compares the folder with the mark of the record (`PathRefRecord.isExpired(by:)`): a folder whose repo changed reads git again. When the watch cannot start, the record stays paused, and the call reads git. A watch whose start ends when each user let go stops at once, and its record stays.
- **Boards that could not load.** The host counts the session views that asked for such a board, from before its load. When the last of them lets go, the host forgets the board and stops its watch: the next load reads the files again. When each of them let go before the host could mark the board, the host does not mark it.
- **The close and a cancel.** Each wait of `KanbanHost.close()` ends when its work is done, and at a cancel of the task of its caller. The close runs each stop that can wait (an engine that waits for a load, for the task of a watch, or for the embeddings) in a task of the host, and waits only for the running calls and for the registry of the tasks. A cancel of one caller ends no wait of a different caller. When a cancel ends the wait for the running calls and no other close waits for them, the stops start at once.
- **Tests.** `PlaceUseTests` (a folder watcher of its own over `QuietFolderEvents`, so no event comes, and only the check at the next use can find a change): three rounds of a session that scans and closes, and one session that a test drops, leave no watched folder and no task of the host; a repo that a scan place got while no session used it is found at the next use, and the key of no other repo is read again; a git remote that changed while no session used its place is read again; a place that two sessions with different roots use stays watched until the second one closes; a git init in a folder that a path ref named, while no session used it, gives the git key at the next use; a related board that could not load is forgotten when no session uses it, and the next use loads it again. Without the changes of this section, the tests of the new repo, the changed remote, the git init, the unloadable board, the left watches, and the two sessions (`sharedPlaceStaysWatched`, at its last expectation) fail. `PlaceUseTests` also checks that a dropped view ends its subscriptions, and that the drop of a view after the close of the host starts no task. `PlaceRaceTests` (gates with named limits): a second view of a paused place waits for the compare that the first view started; a start that ends after the last view let go stops its watcher; a view that uses the place during that stop gets a running watch; a place whose watch cannot start is compared again at each later use; a close of a view keeps the watch of a folder that a call of the view named during the close; a folder watch and a mark of an unloadable board whose only user let go during the start are not kept; a view that uses a board by its key keeps the folder watched after the view that named the path closed; a new session resolves the key of a paused record; while the first stop of a release waits, a call that names a second folder of the same release, or asks for a second unloadable board of it, keeps that folder watched; a second retire of an engine keeps the `git init` watch of the newer engine of its folder. `HostTasksTests`: the wait for the tasks of the host reads the registry again after a wake; a cancel of one caller of `close()` ends no other close; a cancel ends a close while a call, a load, or an embed never ends. Not checked: the process-wide route count of FolderWatch (`FolderWatcher.liveRouteCount` is one count for each process, and the tests of the suite run at the same time).

## 56. The close of a session view returns after the view let go

**DECIDED (2026-12-10, card ^jcjfgrf; FoundationModelsACPAgent card h3netq2).** `KanbanGraph.close()` released the boards of the view only when no operation of the view ran. With a change round, a call, or a subscription start in flight, it returned first, and the last operation released later. So after `await view.close()`, `<folder>/.kanban` was sometimes still watched.

- **The rule.** `close()` returns only after the view let go of each hold and each use, and the watches that the release stops have stopped. It waits for the running operations of the view, and for each release of the view that runs, also one that an earlier close started.
- **A watch that starts during the release.** When the host stops a watch of a scan place while a different caller starts it, the new watcher stops at the end of that start, and `close()` does not wait for it.
- **A release after the start of the close of the host.** After the start of `KanbanHost.close()`, a release stops no watch. The close of the host stops each watch, and when it returns with no cancel of its caller, they stopped.
- **A call that keeps the view open.** A call or a subscription start that comes before the release keeps the view open, as before. No release comes then, so each waiting close returns at once.
- **A cancel.** A cancel of the task that calls `close()` ends the wait of that call. The release runs in a task of the host (`HostWork.viewRelease`), so the cancel does not stop it, and `KanbanHost.close()` waits for it.
- **A close from inside work of the host.** It never waits for an operation of the view (`HostTasks.isInsideWork`), also not for one that starts while the close waits. The mark is of the host, not of the view, because a call of one view can hold the serial gate that a call of a second view waits for: a wait of the first call for the close of the second view would never end. The last operation of the view releases. Such a close waits only for the releases of the view that run, because a release waits for no operation and no serial gate. It waits with a signal of its own: the signal of the other closes stays pending while the view is closed and an operation runs. With one signal for both, a close from inside a call came to wait for a call that started later and needed the gate of the caller, when a second close closed the view again before the release ended.
- **Tests.** `ViewCloseWaitTests` (gates with named limits): a close during a change round returns after the board folder is not watched; a cancel ends a waiting close, and the view still lets go; a call that starts while a close waits ends the wait; a second close waits for a release that runs; a close from inside a call and from inside a change round returns at once; a close from inside a call that holds a gate returns after its release, also when a later call that needs the gate and a second close come before the release ends. `UnheldBoardTests` closes a view during its own call from a different task.

## 57. A new watched folder keeps the proofs of the live folders

**DECIDED (2026-12-11, card ^55vh0qe).** For a folder that keeps its proof, this replaces the rule of §16 and §34 that each new stream needs a new proof of each folder, and the compare of each folder after a change of the stream of §16 and §29. The rules are in the package FolderWatch (`FolderWatcher`, "The proofs that a new stream keeps"). The pin of this package is FolderWatch 9fc716e32f86b77e68e69c2e0d5901111c30f14e, in `Package.resolved` and in `IntegrationTests/Package.resolved`.

- **The rule.** When a new stream starts for the watch of one more folder, each live folder keeps its proof, except in the cases below. A folder that keeps its proof gets no marker, and its receivers get no proof batch. When each other watched folder is live and keeps its proof, only the new folder gets markers, and only its receivers get a compare at a proof. Before this change, at each add that started a new stream, the watcher wrote a marker to each watched folder, and each folder compared its files.
- **What the kept proof rests on.** No event shows the proof on the new stream. It rests on the history of FSEvents: the new stream starts after the last event that the old stream gave. When the old stream started after an id, and gave no event or did not end its history, the new stream starts after that same id.
- **When a folder does not keep its proof.** No folder or a different folder is at its path; the disk has the folder at a different path; its volume, or a volume that is mounted inside the folder, has no event log; the system cannot list the mounted volumes; the history of the new stream does not reach back, because the event id of the system went on by more than 1 000 000 (`FolderWatcher.historyLookbackLimit` of FolderWatch) after the id where the new stream must start, which the point before this one names (then no folder keeps its proof); the volume of the folder is in a silent stream of this watcher (the watcher counts it as a volume with no event log for its life, so a stream that watches it starts from now and keeps no proof, §29); or the new stream is not for a watch (it follows a stop of a watch, or a change of the watched folders, and no folder keeps its proof).
- **A moved folder.** After the start of each stream, the watcher opens each watched folder that exists, and each ancestor of an absent folder, one time, and reads its path on the disk. A folder that the disk has at a different path goes to that path, and its receivers get `eventsLost` or `folderAppeared` (a watch that still waits for its start gets no batch). A folder that is gone waits on its ancestor, and its receivers get one batch with the folder.
- **What this package gives up.** FolderWatch states it: for a folder that keeps its proof, a change is lost with no compare batch if FSEvents leaves it out of the history of the new stream, or if a parent of the folder moved away and back during the change of the stream and the folder changed while it was away.
- **A silent new stream.** The new stream can give nothing, not even the mark of the end of its history (a volume with a log UUID and no history, §29). It is no longer a case that this package gives up: FolderWatch replaces such a stream with a stream from now when the pauses of its markers reach 60 s over all streams and 10 s for the running stream alone (about 78 s for one stream with the default grouping latency). It takes each proof away, gives each receiver `eventsLost`, and each folder proves again. A folder can show `.live` with no events until then. Detected late: when each add replaces the stream before it waited its own 10 s (19 s of pauses with the default grouping latency), the silence is found only when one stream stays that long. The pin 9fc716e3 has this rule.
- **The API.** `FolderEventStream.flush()` is removed, so the two stream wrappers of the tests have no `flush()` now. `FolderEventService.hasEventLog(onDevice:)` is new, with the default `false`. `Sources` has no service and no wrapper of `SystemFolderEvents`, so this package forwards nothing.
- **Tests.** `BoardFolderProofTests.secondWatchKeepsFirstFolderLive`: a live board folder stays live when the host starts to watch one more folder. Without this pin, the test fails.

## 58. A cancel of a call stops its work

**DECIDED (2026-12-11, card ^d6y9p5z).** Before this change, `Task.cancel()` stopped no call: each call ran to its end, a cancelled mutation document committed each field, and the response had no error.

**Scope (2026-12-12, the user, relayed by the coordinator).** The basic cancel is: the check between the mutation fields of one request, and the one check before the one commit; a cancelled request commits nothing, and the answer reports how many fields ran. The per-loop cancellation points below are from earlier work. This change adds none and extends none; a later card removes them.

**How a mutation document commits.** The fields of one document run one after the other on one working copy, in memory. The commit writes one transaction, one time, after the last field. No field commits on its own. One check comes before that commit (`CommitSession.run`, the `checkingBeforeCommitWith` step): when the task of the call is cancelled, the commit is not made.

**An error in the middle of a document.** The field that fails keeps none of its patches. It is `null`, and its error is in `errors`. Each mutation field of the schema is nullable, so the fields after it run. The commit writes the changes of each field that did not fail.

- **A cancelled document commits nothing (all or nothing).** **DECIDED (2026-12-12, the user, relayed by the coordinator; main only).** This replaces the first rule of this section, which kept the fields that ran before the cancel. A mutation field that the cancel stops keeps none of its patches, and each later field stops at its start. The one check before the one commit then sees the cancel, so the call commits nothing: no field of the document, also not the fields that ran before the cancel. The answer is one `CANCELLED` error with the count, and no `data`. The session views and the subscribers get no change, because the call logged none. A document that no cancel reaches commits each field, as before. The rule holds for a cancel that comes after the last mutation field too, for example at a point in the selection of a result (`timeline`), or with no point after the last field: the check is after the run, and before the commit. A cancel that comes after the check, while the commit writes, does not stop the commit: it is one write, and a half commit is not allowed.
- **A run that the engine discards after the cancel keeps nothing.** The engine discards a run and runs the document again in two cases: a log of a board changed before the commit (the retry that ends in `BOARD_BUSY`), and the run asked for a related board that it did not have. Each run has its own count. When the cancel came before such a new run, each mutation field of the new run stops at its start: the count is 0, the run keeps no patch, and the call writes nothing, as for each cancelled document. The answer is then the response of the new run, with the error `CANCELLED` in each field. A cancel that is seen at the check before the commit comes before the commit attempt that finds a changed log, so such a document answers with the count of its run, and writes nothing. When the new run needs a read of git or a scan to load the related board, the cancel stops that read, and the call answers with one `CANCELLED` error and the count 0.
- **The count.** `extensions.mutationFieldsRan` of each `CANCELLED` error is the number of mutation fields of the document that ran before the cancel. A field with an error of its own ran. A field that the cancel stopped did not run. The fields run in the order of the document, so these are the first fields of the document. The fields ran on the working copy only: the count says how far the document came, not what is on the board.
- **Why one check is enough.** The store commits one time, so the rule costs one check before the commit, and no write is undone. A field with an error does not stop the commit of the fields before it (the first section): only a cancel does.
- **Where the work stops.** The rule: a loop has a point when the call or the board sets its length, and one item is an item of a list of the call, or a board, or work that reads a file, reads the whole board, or reads a body. The points are:
  - The start of each mutation field, of the root query fields `board`, `node`, `nodes`, `cursor`, `task`, and `viewer`, of each field that gives a page, of the single-item fields of a board (`task`, `column`, `actor`, `tag`, `nextTask`), and of the fields that read each task or each node of the board for one column or one task: `Column.taskCount`, `Column.readyCount`, and `Task.comments` (a board with 204 columns and 20 204 tasks: the two counts of each column took 4.3 s, debug build).
  - Each item of a list of the call: the `ids` of `nodes`, of the list mutations, and of `emptyTrash`, the moves and the trash steps of `moveTasks`, `trashTasks`, and `restoreTasks`, the assignees, tags (`tags`, `addTags`, `removeTags`), and dependencies of an input, the new tags of a body, the board refs of `checkLinks`, `repairLinks`, `undoChange`, and `redoChange`, and the `sources` of `collectBoards`.
  - Each board of a per-board loop of a call: the read of each source and of each of its log files, the links of each board of `checkLinks` and `repairLinks`, the repair of each board, the other boards of `collectBoards`, the boards of `Query.boards`, the boards that `repairLinks` with `reach` and `collectBoards` get from the scan, the folders that calls reached by a path (the search for a board by its key), and the boards that `undoChange` and `redoChange` search and write.
  - Each item of a loop over a board or its history: each task that `emptyTrash` reads for its comments and for its purge record, each node that `collectBoards` merges or finds in two boards, each task and each link of a link check, each rewritten link, each node, transaction, and body that `undoChange` and `redoChange` check, each task of a task list, of `nextTask`, and of `searchTasks`, each transaction, change, and node update of `history`, each step and comment of `timeline`, each dependency and edge that a change of a task removes, each tag of a copied task, and each column that `moveColumn` renumbers (two loops: the search for the columns that keep their orders, and the new order of each column).
  - **The purge.** The last point of `emptyTrash` is before the purge record of its last task. The record of all tasks is one patch, and no point follows it. A cancel at a point of the loop stops the field. A cancel after the loop is seen by the check before the commit, and the purge is not written: a cancelled document purges nothing. An uncancelled document purges all.
- **No point follows the last patch of a field.** A field can have points after its first patch: the loops of `merge` (`collectBoards`), `addCollected`, `rewrite` (`repairLinks` and `collectBoards`), `move` (`moveColumn`), `untag`, and `addMarkerTags` go on after earlier patches of the same field. A cancel there is right, because the engine discards the working copy of a field that throws (`runField`), and of a document that writes to many boards (`runAtomically`): a field keeps all of its patches or none, and a cancel in the write of `repairLinks` or `collectBoards` leaves each board as it was. After the last patch no point comes: a cancel that comes then is seen by the check before the commit, which writes nothing. So `collectBoards` makes its report before it writes.
- **A wait or a read before the commit.** A cancelled call that waits for the gate of a board leaves the queue. A cancel also stops a read of git or a scan for boards: of the board of the view when the view has none yet, and of a related board that the call loads. In each case the call does not throw, writes nothing, and answers with one `CANCELLED` error and the count 0.
- **A subscription start** that is cancelled before it holds the gate, or while it reads a board, gives a stream with the one `CANCELLED` response, which then ends.
- **The change round runs to its end.** The round that puts the committed changes into the change logs (`KanbanHost.publish`) runs in a task of its own, which the cancel of the call does not reach. A view whose round must scan for boards or read git thus logs the changes, and its subscribers get them. A cancelled document commits nothing, so the round has no change of it.
- **What a cancel does not stop.** The gate check, the parse, and the validation of the toolkit and of the GraphQL engine. The coercion of the variables by the engine, and the decode of the arguments of a field by Graphiti, which run before the resolver of the field: 100 fields that each read one variable of 10,000 ids return about 3 s after the cancel (debug 2.8 s, release 3.3 s; about 22 s with no cancel, debug). The fields of a node that follow one link (`Task.column`, `Comment.task`, `Comment.author`) and its plain lists (`assignees`, `tags`, `dependsOn`), which read the edges of one node. The introspection fields (`__schema`, `__type`, `__typename`), which the engine resolves: 400 aliased `__schema` reads run to their end (9 s debug, 5 s release) and give the full response. A loop that does constant work in memory for each item, with no read of a file: for example a filter or a sort over the nodes of one board, and the rest of the derivation of the read view (the columns, the sort of the tasks, and the dependencies of each task: one pass over the board, linear in the tasks), which the commit and the change round also use. The walks of the dependencies of a board are the exception: see "The dependency walks" below. The load of the log files of a board: all session views share the loaded board, and the commit uses the same code. The walk of the commits of a repo to find its key: the cancel is checked before it, not inside it. The search and the page of the tasks inside FoundationModelsExtras. The encode of the response. The commit and the change round: a half commit is not allowed. A cancel that comes after the check before the commit does not stop the commit, and the commit writes the whole document. The response has no error, unless a point in the selection of a result comes after the cancel, for example `timeline`; that field gives `CANCELLED` with the count of all the fields. In a release build the 800 fields of one `addTask` document run in less than 1 s, and the commit of 800 tasks takes about 1.5 s more. A wait for the file lock of a board that a different process holds.
- **The dependency walks.** Each task with a done dependency starts a walk over the dependencies, and a walk reads each task that it reaches. On a chain of done tasks the work for all tasks is quadratic. Measured on a debug build (m5u1, one run each, the first readiness of a board): a chain of 1 000 done tasks 0.30 s, 2 000 tasks 1.2 s, 4 000 tasks 5.3 s; 2 000 tasks that each depend on the three tasks before them (5 994 walks) 7.9 s. A change of the first task of the chain walks again for each task: 4 000 tasks 5.0 s. The rest of the derivation is linear: 20 000 tasks with no dependency 0.11 s, 40 000 tasks in a chain with no walk 0.33 s. So the computation of the readiness (`ReadinessState`) has one point for each task. This point cannot throw, because the derivation also runs where no error can be given: a cancel stops the computation, the readiness has the blockers of the tasks that it did walk for, the blockers of each other task walk when something asks for them, and the cache keeps nothing of that state. The answers stay the same as a full walk. The point reports to `KanbanCallObserver.reachedDerivationPoint()`, a different count from the points of the loops.
- **The sort of the transaction files.** The commit sorted the file list of the transaction (Q23) one time for each of its events. For 800 `addTask` fields that sort took most of 62 s (debug build). It now sorts one time for each transaction. The lines of the logs do not change.
- **Tests.** `CancelledDocumentTests`, `CancelledLoopTests` (the purge: a cancel at its last point and a cancel after it purge nothing; and one more item or one more board adds one point for each loop), `CancelledWriteTests` (the write of `repairLinks` and `collectBoards` with `dryRun` off, a cancel at the last point of a write, the boards that the scan reaches, and the loops of `undoChange` and `redoChange` over the boards of a transaction), `ReadinessCancelTests` (the points of the dependency walks), and `CancelledRunTests` (the reads of boards, no change for a subscriber from a cancelled document, a cancel after the last field, and the discarded runs), `CommitTests` (a check before the commit that throws writes nothing). A call whose write names a board that the first run did not load runs again after the write, so a count of the points of such a call has the points of each run. A test states the cancel as the number of a cancellation point (`CallCancellation.checkPoint()`, which reports to `KanbanCallObserver`), so it counts the work after the cancel and reads no clock.

## 59. A query runs on a snapshot of the board and holds no gate

**DECIDED (2026-12-11, card ^zn36fq4; step 1 of the estimate on ^d6y9p5z).** Before this change, each call held the serial gate of its board from before the run until after the commit and the publish. A slow query then made each write on the same board wait, and a query waited behind each mutation (a person's write behind a model's document).

- **Which document is a query.** The call parses the document and selects the operation as the gate of Extras does: the operation that `operationName` names, or the one operation of a document with no name. It reads the kind of that operation (`OperationDefinition.operation`), and no text of the document. Only a selected `query` runs on a snapshot. A mutation, a subscription, a document that does not parse, and a document with no selected operation run as before, with the gate (the gate of Extras refuses or answers the last two). GraphQL has one operation for each call, so a document is never both. The parse comes after the gate of Extras admitted the document, so it is within its ceilings.
- **What "consistent" means.** A query reads, for each board, one state: the state that `BoardEngine.readSession()` gives. The engine keeps the session of the board and the cursor of its change log as one value (`loggedSession`). The value changes in two cases only: when an operation has put its changes into the change log (`finishLogging()`), and when the log gets a new cursor and no operation puts its changes into the log. In detail:
  - **Never half of a commit.** A commit changes the live graph and its files first, and the change log after that. Until the log holds the changes of the commit, a query that starts gets the board from before the commit and the cursor from before the commit. After that it gets the whole commit and its cursor. The same holds for a batch of the file watcher.
  - **A query that started before a commit** answers from its snapshot, from its first field to its last. It never sees the commit, also when a field runs after the commit.
  - **The cursor** that the query gives (`Query.cursor`, `Board.cursor`, and the cursor of each history entry) is the cursor of the snapshot. It is the cursor of the log at the read, so `changes(after: cursor)` gives each change after the snapshot: the commit that the query did not see, and each later change, one time each (KANBAN-7: read the state and the cursor in one read).
  - **A query that starts after a write call returned** sees that write, and its cursor is newer. A write call returns after its changes are in the change log. A query that starts while the write call runs sees the board from before the write or from after it, and never part of it.
  - **Many boards.** Each board has its own snapshot. The board of the view is read when the call starts. A related board is read when the run loads it: before the first run for the cross-board dependencies, and again for each request that a run adds. The response is the response of the last run, which reads one set of snapshots. The snapshots of two boards are not of one instant: a query that reads two boards can see a commit of one and not of the other. This was already true for a related board whose gate the call did not hold.
  - **The snapshot is a copy of values** (the graph, the events, and the events of each node). Two things of the board are shared with the commits, and each is right for a snapshot: the readiness cache compares its inputs with the graph of each read and computes again from its kept state, so an old snapshot gets its own right answer (it can make the cache hold an older state, and the next read computes again); the search has one lock for each board (see "The search" below).
- **Which gates a call holds.** A query holds no gate: not the gate of its board, and not the gate of a related board. A mutation holds the gate of each board that it can commit to, as before, and reads the newest session of these boards. A related board that a mutation reads and does not commit to is read as the log holds it (`readSession()`), as before. The start of a subscription holds the gate of its board, and reads the newest session and the newest cursor of the log in one step: no commit runs while it holds the gate, so the state and the cursor are of one point. The file watcher applies a batch inside the gate, and it no longer waits for a query.
- **A run on a snapshot gives nothing back.** It does not call `replaceSession`, because a snapshot can be older than the session of the engine, and the live graph of the engine must never go back. The id source of the run is not kept either. A run mints one transaction ULID that no event uses, so a later call continues after the ULIDs of the calls that ran before it, not after those of the queries.
- **A query that writes.** No field of a query writes. If a run of a query document keeps a patch, the run is dropped (`QueryWrote`), and the call runs the document again with the gate, which commits the patch. Nothing is lost, and the answer is the answer of the run with the gate.
- **The search.** The searcher of a board keeps one catalog. A search puts the tasks of its snapshot into the catalog and then searches the catalog, and a commit puts the tasks of the board into the catalog. With no gate for a query, the two could come at the same time, and a search of an old snapshot could miss a task or rank a title of the new state. So `TaskSearch` has one gate (`exclusion`): a catalog update, and the update and the search of one call, are each one step, and steps run one at a time. A commit then waits for a search step that runs (one update and one search, not the rest of the document), and the commit is inside the gate of the board there. This is a remaining wait: see "What is left" below.
- **A cancel is unchanged.** A snapshot run has the same points and the same `CANCELLED` answer (divergence.md §58). It has no wait at a board gate to end. A search step that waits for another step leaves its queue at a cancel.
- **The observer.** `KanbanCallObserver.callDidStart()` is called for a snapshot call, before the call reads the board, and it is not inside a gate. A test that must hold a query in the middle of its run uses a test field of the schema.
- **What is left (steps 2 to 4 of the estimate on ^d6y9p5z).**
  - *Step 2, a mutation document outside the gate.* A mutation still holds the gate of its board from before its run until after its publish, so a person's write waits behind a model's slow mutation document, and the file watcher waits too. Needed: the document runs on a copy and takes the gate only to commit (the commit already runs the document again when a log changed: `CommitSession.maximumRuns`, then `BOARD_BUSY`); a version check of the session, so that a stale copy never replaces a newer one; a rule for a model document that the writes of a person starve (the limit that the user answers). The search step above is then also outside the commit.
  - *Step 3, `KanbanHost.publish`.* It holds the gate while it waits for the actor of each view, also for a busy one. Needed: a queue of change rounds for each view, or the change log off the view actor, with the order of the log kept (KANBAN-7).
  - *Step 4, the refusal of the gate.* `gateRefusal` runs on the view actor. Needed: make it `nonisolated`, because it reads only constants.
  - The trim of the change log by the oldest live subscriber (card ^w7qcgdy) must treat the cursor of a query in flight, and of a client that read and did not subscribe yet, as a read cursor: the old cursor of a long query is valid as long as the log keeps the changes after it.
- **Tests.** `QuerySnapshotTests`: a write on another view, a second query on the same view, and a query on another view run while a query is held in the middle of its run (a test field holds it) or while a mutation holds the gate (each proof is an arrival at a gate and the end of a task, with no clock); the held query answers with the tasks of its start and the cursor of its start; a query that starts after the write sees the write and has a newer cursor; a subscription after the cursor of the held query gets the write that passed it; a query that reads a related board whose gate a mutation holds does not wait; a query document whose field writes commits its write through the gate. `TaskSearchExclusionTests`: a search and a catalog update wait while a step of the search runs, and then they run.
