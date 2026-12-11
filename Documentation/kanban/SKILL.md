---
name: kanban
description: Do the next task of the kanban board. Use when the user says "kanban", "/kanban", "next task", "what's the next task", or "pick up work". Gets the next ready task from the board, moves it to doing, does the work, and moves it to review.
license: MIT OR Apache-2.0
compatibility: Requires the `graphql` tool of a host such as FoundationModelsMultitool, with the group `kanban` of FoundationModelsKanban.
metadata:
  author: swissarmyhammer
  version: "1.0.0"
---

# Kanban

Do the tasks of the kanban board.

## Use the board for all task tracking

- The board is your todo list. Do not use TodoWrite, TaskCreate, or a different task tool. Use only the group `kanban` of the `graphql` tool. The board is the one record for all agent sessions.
- A subtask is one line of a GFM checklist (`- [ ]` or `- [x]`) in the `body` of the task. Put the checklist in the body when you add the task. To check off one subtask or to change its text, use `updateChecklistItem`. To add one subtask, use `addChecklistItem`. To remove one subtask, use `removeChecklistItem`.

## Call the tool

The board is the group `kanban` of the `graphql` tool. Send one GraphQL document in `query`. The document selects the group, and then its fields:

- A query: `{ kanban { <field>(<arguments>) { <fields> } } }`.
- A mutation: `mutation { kanban { <field>(input: { ... }) { <fields> } } }`.

The fields of the group:

| Field | What it does |
|---|---|
| `list` | Reads a page of tasks, in board order. Arguments: `filter`, `first`, `after`, `board`. |
| `show` | Reads one task: its fields, body, dependencies, and comments. Arguments: `id`, `board`. |
| `search` | Ranks the tasks for a query. Arguments: `query`, `filter`, `first`, `after`, `board`. |
| `board`, `boards` | Reads a board, or a page of the boards: for example its columns, `nextTask`, and `history`. |
| `node`, `nodes`, `checkLinks`, `viewer`, `cursor` | Reads a node by its URI, the broken links, the caller, or the cursor of the newest change. |
| `add` | Makes a task. Input: `title`, `body`, `column`, `ordinal`, `assignees`, `tags`, `dependsOn`, `board`, `priority`. |
| `update` | Changes the given fields of one task. A `column` moves the task to the end of that column. Input: `id`, `title`, `body`, `assignees`, `addTags`, `removeTags`, `dependsOn`, `column`, `priority`, `ifVersion`. |
| `move`, `complete` | Moves a task to a column, or to the last column. |
| `assign`, `unassign`, `tag`, `untag` | Adds or removes assignees or tags. |
| `copy`, `reject` | Copies a task, or sends it back with a comment. |
| `trash`, `restore`, `trashTasks`, `restoreTasks`, `moveTasks` | Moves one task or a list of tasks to the Trash, back, or to a column. |
| `emptyTrash` | Removes the tasks and the comments in the Trash for good. |
| `addComment`, `addChecklistItem`, `updateChecklistItem`, `removeChecklistItem` | Changes the comments and the checklist of a task. |
| `undoChange`, `redoChange` | Reverses a transaction, or an undo. |

The columns, the actors, the tags, the comments, and the board have fields with their full names, for example `addColumn`, `updateTag`, and `trashComment`.

```graphql
{ kanban { board { name summary { total ready done } } } }
```

```json
{"data":{"kanban":{"board":{"name":"my-project","summary":{"done":0,"ready":0,"total":0}}}}}
```

The block after each document shows the part of the response that the example is about. The response can have more, for example the transaction of a call that writes.

- An error has `message` and `extensions.code`, for example `NOT_FOUND`. When an error has `extensions.correction`, the `message` is for a person, and the correction tells you how to correct the call. `INVALID_PAGE_SIZE`, `INVALID_CURSOR`, and `INVALID_QUERY` can have a correction. When an error has no correction, the `message` tells you how to correct the call.
- Use the names that the group gives. Each field, argument, and input field has one name. A wrong name, for example `description` for `body`, `labels` for `tags`, `status` for `column`, or `Title` for `title`, gives `GRAPHQL_VALIDATION_FAILED`, and nothing runs. The error has `extensions.correction`: it names the wrong name, asks "Did you mean …?" with the real name when one is near or when the group knows the wrong name (for example `description` → `body`, `done` → `complete`), and then lists all the names of that position. Take the real name from it, and send the document again.
- Read the warnings in `extensions.warnings` after each call. A warning tells you that the call did the work in a different way than you asked. Each warning has a `message` and a `code`. The call is done, and its changes are written.
- Each mutation takes one `input` argument, and `input` is required. A mutation with no field to give takes `input: {}`, for example `mutation { kanban { undoChange(input: {}) { ops } } }`.
- All mutation fields of one document are one transaction. `undoChange` reverses all of the transaction.
- To learn the fields of the group, send the introspection query that the description of the `graphql` tool gives.
- Each field has an operation mark with its facts, which the rule checks of the host read. A query reads. A mutation changes the board, and only `emptyTrash` and `collectBoards` delete data for good. No field uses the network or sends a message.

## The board

- The board is in the `.kanban/` folder at the top folder of the git worktree (`git rev-parse --show-toplevel`). Each worktree has its own board. Commit `.kanban/` with the code. Thus the task changes go on the branch of the code, and git merges the boards when it merges the branches.
- A query on a repo that has no board gives an empty board, and it writes no file. The first mutation makes the board, with the columns `todo`, `doing`, `review`, and `done`. The board name is the name of the folder.
- Outside git, the board is in the nearest folder, from the working directory up, that has a `.kanban/` folder. When no folder has one, the first mutation makes `.kanban/` in the working directory. The key of that board is its board ID (a ULID).
- The warning `BOARD_IN_SUBFOLDER` tells you that a `.kanban/` in a subfolder of the repo is not used. Tell the user to run `collectBoards`. The warning `BOARD_ID_SHARED` tells you that two folders have the same board ID, for example a copied folder. Tell the user.
- A `.kanban/` folder of the old Rust kanban gives `INCOMPATIBLE_BOARD`. Do not change that folder. Tell the user to remove it. Remove it only when the user tells you to remove it.
- `boards` does not show a related repo with a Rust `.kanban/` folder. The call continues, and the warning `INCOMPATIBLE_BOARD` names that repo. Only a call that names that board stops with the error `INCOMPATIBLE_BOARD`.
- A call names the current board, unless an input `board` field or a full `kanban://` URI names a different board.
- Each session has its own actor. Your changes have your actor, so `undoChange` with no `txn` reverses only your work.

## Add tasks

`add` puts a task at the end of the first column. Put the subtasks in the body as a checklist. The examples of this skill run in order on one board, so the later examples use these tasks.

```graphql
mutation {
  kanban {
    login: add(input: { title: "Fix the login bug", tags: ["bug"], body: "- [ ] Find the cause\n- [ ] Add a test" }) {
      title column { name } tags { name } progress { completed total }
    }
    docs: add(input: { title: "Write the docs", tags: ["docs"] }) { title column { name } }
  }
}
```

```json
{"data":{"kanban":{"docs":{"column":{"name":"To Do"},"title":"Write the docs"},"login":{"column":{"name":"To Do"},"progress":{"completed":0,"total":2},"tags":[{"name":"bug"}],"title":"Fix the login bug"}}}}
```

- An `add` with no `assignees` assigns your actor, when your actor was on the board before the call.
- Each `id` in a response is a full URI, for example `kanban://github.com/owner/repo/task/<ULID>`. Each task also has a `shortId`. When you name a task in text, write `^` and the `shortId`, for example `^rc9rb4g`. Copy the `shortId` from the response. Do not make a short form of the ULID yourself.

## Process

### 1. Get the next task

`nextTask` of the board gives the first ready task in board order: the column order, then the place in the column. A ready task is live and not done, and no dependency blocks it. Add a filter to choose the work.

```graphql
{ kanban { board { nextTask(filter: "#bug") { id title ready } } } }
```

```json
{"data":{"kanban":{"board":{"nextTask":{"ready":true,"title":"Fix the login bug"}}}}}
```

### 2. Take the task

There is no claim operation. The agents themselves decide which agent does which task. Two agents can get the same task from `nextTask`, so take the task immediately: assign yourself, and move the task to `doing`. A comment with no `actor` has your actor as its `author`. Thus the first comment also gives you your actor.

```graphql
mutation { kanban { addComment(input: { task: "fix-the-login-bug", body: "Picked up." }) { author { name } } } }
```

```json
{"data":{"kanban":{"addComment":{"author":{"name":"agent"}}}}}
```

Your actor in these examples is `agent`. Use the name or the id of your own actor.

```graphql
mutation {
  kanban {
    assign(input: { id: "fix-the-login-bug", actor: "agent" }) { title }
    move(input: { id: "fix-the-login-bug", column: "doing" }) { column { name } assignees { name } }
  }
}
```

```json
{"data":{"kanban":{"assign":{"title":"Fix the login bug"},"move":{"assignees":[{"name":"agent"}],"column":{"name":"Doing"}}}}}
```

### 3. Read the task

Read the body, the checklist, and the comments. The comments record the work of the agents before you. Do not repeat an approach that a comment says did not work.

```graphql
{ kanban { show(id: "fix-the-login-bug") { title body column { name } comments { body } } } }
```

```json
{"data":{"kanban":{"show":{"body":"- [ ] Find the cause\n- [ ] Add a test","column":{"name":"Doing"},"comments":[{"body":"Picked up."}],"title":"Fix the login bug"}}}}
```

### 4. Do each subtask, and check it off immediately

After each subtask, check it off with `updateChecklistItem`. Do not wait to check off many subtasks together. `item` is the index of the subtask (`0` or `"0"` is the first) or its text. A part of the text is enough when only one subtask has it. `checked: true` checks the subtask, and `checked: false` unchecks it. A second call with the same value changes nothing. The call does not change the other lines of the body.

When you find more work during the task, add a subtask with `addChecklistItem`, for example `addChecklistItem(input: { id: "fix-the-login-bug", text: "Add a regression test" })`. `text` is the text of the subtask, without a box. No `before` and no `after` put the subtask after the last subtask. `after: 0` puts it after the first subtask, and `before: "Find the cause"` puts it before that subtask. Send one call for each subtask. The call does not change the other lines of the body.

When a subtask is not necessary, remove it with `removeChecklistItem`, for example `removeChecklistItem(input: { id: "fix-the-login-bug", item: "Add a test" })`. `item` is the index or the text of the subtask, the same as in `updateChecklistItem`. The call removes the line of the subtask and does not change the other lines of the body. An `item` that names no subtask gives `NOT_FOUND` with the list of the subtasks, and the call writes nothing. Do not remove a subtask to hide work that is not done.

```graphql
mutation {
  kanban {
    updateChecklistItem(input: { id: "fix-the-login-bug", item: "Find the cause", checked: true }) {
      progress { completed total }
    }
  }
}
```

```json
{"data":{"kanban":{"updateChecklistItem":{"progress":{"completed":1,"total":2}}}}}
```

### 5. Record the progress

Add a comment with `addComment`, as in step 2. Record the milestones, the approaches that did not work and why, the facts that you did not expect, and the blockers. The next agent reads them.

### 6. Move the task to review

Move the task to `review` when each subtask is `- [x]`. Do not use `complete`: it moves the task to `done` and skips the review. Then stop, and tell the user that the task is ready for `/review`.

```graphql
mutation { kanban { move(input: { id: "fix-the-login-bug", column: "review" }) { column { name } } } }
```

```json
{"data":{"kanban":{"move":{"column":{"name":"Review"}}}}}
```

## Task refs

An input or an argument that takes a task accepts each of these refs:

| Ref | Example |
|---|---|
| The full URI | `kanban://github.com/owner/repo/task/01KT6SA4911JQPK09YQRC9RB4G` |
| The full ULID | `01KT6SA4911JQPK09YQRC9RB4G` |
| The short id: the last 7 characters of the ULID, in lowercase | `rc9rb4g` |
| The short id with `^` | `^rc9rb4g` |
| The stored form `<type>/<id>` | `task/rc9rb4g` |
| The slug of the title | `fix-the-login-bug` |
| A ULID prefix that only one task has | `01KT6SA49` |

```graphql
{ kanban { show(id: "fix-the-login-bug") { title } } }
```

```json
{"data":{"kanban":{"show":{"title":"Fix the login bug"}}}}
```

All the ULIDs of the board start with `01`, so the prefix `01` names more than one task:

```graphql
{ kanban { show(id: "01") { title } } }
```

```json
{"errors":[{"extensions":{"code":"AMBIGUOUS_ID"}}]}
```

- Only the full URI can name a task on a different board. Each other ref names a task of the current board, or of the board that the `board` field names. A short ref never names a task on a different board.
- A ULID or a short id wins over a title slug.
- Two tasks can have the same short id or the same title slug. Then the ref names the first match: a live task before a task in the Trash, then the lowest ULID. The response gives a warning.
- A ULID prefix that two or more tasks have gives `AMBIGUOUS_ID`. The message lists the matching ids. Send the full id.
- A column or an actor ref is its slug or its name, for example `doing` or `Doing`.
- A tag ref is its name, `tag/<id>`, or its URI. The id of a tag is the key of its name, percent-encoded: the tag `C#` has the id `c%23`. A name finds a tag by its key only, so `c%23` is a name, never the id of `C#`. To give an id, write `tag/<id>`: `tag/c%23` names the tag `C#`. Two names with the same key are one tag: `Bug Fix`, `bug_fix` and `bug-fix` name one tag, and `c++`, `c#` and `c` are three tags.

## Dependencies

A dependency blocks a task when it is not done, or when it leads back to the task through dependencies. A dependency on a task in the Trash never blocks: `dependsOn` lists it, with `trashedAt` set, and `blockedBy` does not. A task is done when it is in the last column (the column with the highest `order`).

- Put the dependencies in `dependsOn`. `blockedBy` is an output field only.
- A dependency on a task of the same board can be each ref of the table above. A dependency on a task of a different repo must be the full `kanban://<board-key>/task/<ULID>` URI.
- `blockedBy` in a response lists the dependencies that block the task. A dependency that does not resolve is not in it.
- A dependency that no loaded board has blocks the task, and `unresolvedDependsOn` shows its URI. The write gives a warning: `DEPENDENCY_BOARD_NOT_FOUND` for a board that the tool cannot find, or `DEPENDENCY_TASK_NOT_FOUND` for a task that a found board does not have.
- A dependency on a task that `emptyTrash` removed for good is in `unresolvedDependsOn`, and it does not block the task.
- A dependency that makes a cycle gives `DEPENDENCY_CYCLE`.
- A full task URL in the body is also a dependency. A task URL in a code block, in inline code, or in a heading is not a dependency.

```graphql
mutation {
  kanban {
    ship: add(input: {
      title: "Ship the release",
      dependsOn: ["write-the-docs", "kanban://github.com/example/other/task/01J00000000000000000000000"]
    }) { ready virtualTags blockedBy { title } unresolvedDependsOn }
    announce: add(input: { title: "Announce the release", dependsOn: ["write-the-docs"] }) { dependsOn { title } }
  }
}
```

```json
{"data":{"kanban":{"announce":{"dependsOn":[{"title":"Write the docs"}]},"ship":{"blockedBy":[{"title":"Write the docs"}],"ready":false,"unresolvedDependsOn":["kanban://github.com/example/other/task/01J00000000000000000000000"],"virtualTags":["BLOCKED","MEDIUM"]}}},"extensions":{"warnings":[{"code":"DEPENDENCY_BOARD_NOT_FOUND"}]}}
```

When the docs task is done, the announce task is ready. The ship task stays blocked, because its other dependency does not resolve. `blockedBy` is empty, so read `unresolvedDependsOn`.

```graphql
mutation { kanban { move(input: { id: "write-the-docs", column: "done" }) { title } } }
```

```json
{"data":{"kanban":{"move":{"title":"Write the docs"}}}}
```

```graphql
{
  kanban {
    announce: show(id: "announce-the-release") { ready }
    ship: show(id: "ship-the-release") { ready blockedBy { title } unresolvedDependsOn }
  }
}
```

```json
{"data":{"kanban":{"announce":{"ready":true},"ship":{"blockedBy":[],"ready":false,"unresolvedDependsOn":["kanban://github.com/example/other/task/01J00000000000000000000000"]}}}}
```

`update` with `dependsOn` replaces the list. A dependency that the new list does not have is removed, also its URL in the body.

```graphql
mutation {
  kanban {
    update(input: { id: "ship-the-release", dependsOn: ["write-the-docs"] }) { ready dependsOn { title } unresolvedDependsOn }
  }
}
```

```json
{"data":{"kanban":{"update":{"dependsOn":[{"title":"Write the docs"}],"ready":true,"unresolvedDependsOn":[]}}}}
```

## Virtual tags

The tool calculates these tags. A filter uses them as `#READY`, `#DONE`, and so on. A real tag cannot have one of these names.

| Tag | The task |
|---|---|
| `READY` | is live and not done, and no dependency blocks it. |
| `BLOCKED` | is live, and a dependency that is not in the Trash is not done or leads back to the task. |
| `CONFLICT` | has a conflict block in its body, from a merge of two body changes. |
| `TRASHED` | is in the Trash. A list shows a task in the Trash only with `is:trashed` in the filter. |
| `DONE` | is live, and it is in the terminal column: the last column. |
| `HIGH` | is in the first third of the open tasks, in board order. |
| `MEDIUM` | is in the second third of the open tasks. |
| `LOW` | is in the last third of the open tasks. |

BLOCKING is not a virtual tag: `#BLOCKING` is an ordinary tag filter. To find the work that blocks a task, read its `blockedBy`.

## Pages

`list`, `search`, `boards`, `checkLinks`, and the `tasks`, `history`, `columns`, `actors`, `tags`, and `virtualTags` of a board, the `tasks` of a column, an actor, or a tag, and `Task.timeline` give a page of 10 items: `items`, `nextCursor` while more items follow, and `total`, the count of the items of the whole list that match the filter (for `search`, the query and the filter). The lists of a task are plain lists, for example `comments`, `tags`, `dependsOn`, and `blockedBy`. Give `first` for another page size; there is no maximum. A `first` larger than the list gives the whole list in one call, for example `{ kanban { board { columns(first: 100) { items { name } nextCursor } } } }`; a `nextCursor` that is not null tells that more items follow. Give the `nextCursor` of a page as `after` to get the next page. A cursor that is not a cursor of the list, also a cursor of another list, of another filter, or of another board, gives `INVALID_CURSOR`, and a `first` below 1 gives `INVALID_PAGE_SIZE`.

## Filters

`list`, the `tasks`, `nextTask`, and `history` of a board, and the `tasks` field of a column, an actor, or a tag take one `filter`. `search` takes the same syntax in `query`. There is no `column`, `tag`, or `assignee` argument: write the term.

The terms of a query:
- `word`: A plain word. It goes into the ranking. Inside an "or" or a "not", it is also a test of the text.
- `"two words"`: A phrase. The text of a match must have these words one after the other. It also goes into the ranking.
- `#<tag>`: The items with this tag. The same as `tags:<tag>`. Letter case does not count, and a space, a `-` and a `_` are the same: `#bug-fix` finds `Bug Fix`.
- `^<id>`: The item with this id. The same as `id:<id>`.
- `@<moniker or id>`: A cross reference. The items that refer to the item with this moniker or this id. The other item can be of any noun.
- `<key>:<value>`: The items whose metadata `key` has this value.
- `after:<date>`, `before:<date>`: A range on `updated`. `after:` includes its day, and `before:` does not.
- `created:<date>`, `updated:<date>`: A date, or a range with `..`. The two days are in the range. One of them can be absent: `updated:2026-12-01..`.
- `is:<key>`: The key is true. The same as `<key>:true`.
- `not:<key>`: The key is false, or the item does not have the key.

The operators of a query:
- `a b`: And. A space between two terms is "and".
- `a && b`: And.
- `a || b`: Or.
- `!a`, `-a`: Not.
- `( a b )`: A group.

The rules of a query:
- "Not" binds before "and", and "and" binds before "or": `a b || !c` is `(a b) || (!c)`.
- A `-` must touch its term. A `-` alone is ignored, and `follow-up` is one word.
- A value can be in quotes, directly after its sigil or its `:`. Example: `@"Fix login"`, `#"two words"`, `folder:"/Users/me/my app"`.
- A term with a sigil (`#x`, `^x`, `@x`) is never a plain word, and its meaning does not depend on the items of the catalog. When no item has the tag, the id or the cross reference, the term matches no item, and its exclusion excludes no item. To search for the word, write it in quotes: `"@Test"`, `"#include"`.
- The date form is `YYYY-MM-DD`. A day starts at midnight of the time zone of the caller.
- Two tags are the same when they differ only in letter case and in their separators. A space, a `-`, a `_` and each other white space are one separator, a run of separators is one, and a separator at the start or at the end does not count. Each other character stays: `Bug Fix`, `bug-fix` and `bug_fix` are one tag, and `c++`, `c#` and `c` are three tags. The rule is `TagKey` of FoundationModelsExtras, and it is the rule of each noun.

On a board:

- A task refers to its column, its assignees, its tags, its comments, and the tasks that it depends on. `column:todo` or `@todo` gives the tasks of a column, `@alice` the tasks of an actor, and `@fix-the-login-bug` the tasks that depend on that task.
- An id is a URI, a ULID, a short id, or a slug. The slug of a task title is also an id, for example `^fix-the-login-bug`. A shared short id or title slug matches each task that has it.
- A virtual tag is a tag: `#READY`.
- A tag matches by its key: letter case does not count, and a space, `-` and `_` are the same, so `#needs_review` and `#Needs-Review` find one tag. Each other character stays: `#c++`, `#c#` and `#c` are three tags.
- `type` is the node type: `type:task`, `type:column`, `type:tag`, `type:actor`, `type:comment`, or `type:board`. Use it with `history`.
- `search` ranks, and a plain word of its `query` only ranks there. A `filter` tests each item, so the text must have each plain word; this is also true for the `filter` of `search`. Thus `list` and `search` can give different tasks for the same words.
- A filter matches as you type: when its last term is a plain word with no "not", that word also matches the start of a word, so `tes` finds a task with the word `tests`. Each other plain word must be a whole word.
- A list with no filter gives each task that is not in the Trash, also the done tasks, in board order. Use `!#DONE` for the open tasks. `is:trashed` lists the Trash. Each list has one order: the tasks in the Trash that the filter keeps come first, the newest trash id first; then the live tasks in board order. The cursor keeps this order across the pages. A task in the Trash has `trashedAt` and `trashID`.
- A filter that is empty or only white space is no filter.
- A page of `search` also gives `rows`: one row for each item, in the same order, with `id`, `noun` (`task`), `title`, `snippet`, and `matchedKeys`. The `snippet` of a task is always null.
- `search` never gives a task in the Trash. A query or a filter of `search` that names `trashed` gives `INVALID_QUERY`: "The Trash is a list: use list tasks with is:trashed."
- The column, the assignees, and the tags of a task also give `<noun>.id` (the full id) and `<noun>.name` (the name), for example `column.name:"In Progress"` and `tag.name:bug`.
- A query or a filter that does not parse gives `INVALID_QUERY`, with the place of the problem in `start` and `end`.
- A person can still be typing the end of a query, so at the end only, the query ignores these:
  - An operator with no term after it: `#bug &&`, `#bug ||` and `#bug !` are `#bug`.
  - The word `and`, `or` or `not` after a term with a sigil or a key, or after a group: `#bug or` is `#bug`. After a plain word it is a plain word: `login or` has two words.
  - A key of the syntax with no value (`after:`, `before:`, `created:`, `updated:`, `is:`, `not:`): `#bug after:` is `#bug`.
  - A `(` with nothing after it: `#bug (` is `#bug`.
- Then each `(` that is still open at the end closes: `(#bug` is `(#bug)`.
- Each other problem at the end is still an error: a `)` with no `(` (`#bug )`), a wrong date (`#bug after:soon`), a range that ends before it starts, and a query of which nothing is left (`||`).
- In the middle of a query, an operator `&&`, `||` or `!` with no term after it, an empty group, and a key of the syntax with no value are errors: `(#bug &&)`, `() #bug`, `after: #bug`.

```graphql
{
  kanban {
    ready: list(filter: "#READY") { items { title } }
    done: list(filter: "#DONE") { items { title } }
    bugsInReview: list(filter: "#bug && column:review") { items { title } }
    afterDocs: list(filter: "@write-the-docs && !#DONE") { items { title } }
    high: list(filter: "#HIGH") { items { title } }
    mine: list(filter: "@agent") { items { title } }
  }
}
```

```json
{"data":{"kanban":{"afterDocs":{"items":[{"title":"Ship the release"},{"title":"Announce the release"}]},"bugsInReview":{"items":[{"title":"Fix the login bug"}]},"done":{"items":[{"title":"Write the docs"}]},"high":{"items":[{"title":"Ship the release"}]},"mine":{"items":[{"title":"Ship the release"},{"title":"Announce the release"},{"title":"Fix the login bug"}]},"ready":{"items":[{"title":"Ship the release"},{"title":"Announce the release"},{"title":"Fix the login bug"}]}}}}
```

## Priority

A task has no priority field. The place of the task in its column is its priority. `HIGH`, `MEDIUM`, and `LOW` come from that place. To change the priority, move the task with `move` and `before` or `after` a different task. Give only one of `before`, `after`, and `ordinal`: two of them give `CONFLICTING_PLACEMENT`.

A `priority` input also moves the task in its column, and gives the warning `PRIORITY_IS_POSITION`:

| `priority` value | Move |
|---|---|
| `urgent`, `critical`, `high`, `P0`, `P1`, `true` | to the top of the column |
| `low`, `P3`, `P4` | to the end of the column |
| `medium`, `normal`, `P2`, and each other value | no move |

```graphql
mutation {
  kanban {
    move(input: { id: "announce-the-release", column: "todo", before: "ship-the-release" }) { title }
    add(input: { title: "Fix the crash", tags: ["bug"], priority: "urgent" }) { title }
  }
}
```

```json
{"data":{"kanban":{"add":{"title":"Fix the crash"},"move":{"title":"Announce the release"}}},"extensions":{"warnings":[{"code":"PRIORITY_IS_POSITION"}]}}
```

```graphql
{ kanban { list(filter: "column:todo") { items { title virtualTags } } } }
```

```json
{"data":{"kanban":{"list":{"items":[{"title":"Fix the crash","virtualTags":["READY","HIGH"]},{"title":"Announce the release","virtualTags":["READY","HIGH"]},{"title":"Ship the release","virtualTags":["READY","MEDIUM"]}]}}}}
```

## Tags

- `tag` and `untag` add and remove tags. `add` takes the first `tags` of a new task. `update` takes `addTags` and `removeTags`, and changes only the tags that it names. A tag that the board does not have is made.
- A `#tag` in the body is also a tag. `untag` also removes it from the body.
- A `#tag` marker starts at the start of a line, or after a space, an opening bracket or a quote. It ends at the next space, and the characters `. , ; : ! ? ) ] } " '` at its end are not part of the tag. So `#bug,` and `(#bug)` are the tag `bug`, `#done.` is the tag `done`, and `#c++` is `c++`. The key of a tag name keeps a mark at its end, so the tag `done.` is not the tag `done`, and no marker names it: use `tag`.
- `updateTag` with a `name` of a new key renames a tag. The old name then points to the new tag. A name with the same key changes only the display name.

```graphql
mutation {
  kanban {
    tag(input: { id: "fix-the-crash", tags: ["release"] }) { tags { name } }
    untag(input: { id: "fix-the-crash", tags: ["bug"] }) { tags { name } }
  }
}
```

```json
{"data":{"kanban":{"tag":{"tags":[{"name":"bug"},{"name":"release"}]},"untag":{"tags":[{"name":"release"}]}}}}
```

## Undo and redo

- `undoChange(input: {})` with no `txn` reverses your newest transaction that is not undone. Your actor is the actor of your session, so `undoChange` does not reverse the work of a different session.
- `redoChange(input: {})` reverses your newest `undoChange`.
- `history` of the board lists the transactions, newest first. To reverse a given transaction, give its `txn`: `undoChange(input: { txn: "<txn>" })`.
- A later change to the same data gives `UNDO_CONFLICT`. Read the later transactions in the message before you use `force: true`.
- `emptyTrash` cannot be undone. `undoChange` with its `txn` gives `NOTHING_TO_UNDO`, and `undoChange(input: {})` never reverses a transaction before it.

```graphql
mutation { kanban { add(input: { title: "A wrong task" }) { title } } }
```

```json
{"data":{"kanban":{"add":{"title":"A wrong task"}}}}
```

```graphql
mutation { kanban { undoChange(input: {}) { ops } } }
```

```json
{"data":{"kanban":{"undoChange":{"ops":["undoChange"]}}}}
```

```graphql
{
  kanban {
    board { history(first: 2) { items { ops undone } } }
    list(filter: "is:trashed") { items { title } }
  }
}
```

```json
{"data":{"kanban":{"board":{"history":{"items":[{"ops":["undoChange"],"undone":false},{"ops":["addTask"],"undone":true}]}},"list":{"items":[{"title":"A wrong task"}]}}}}
```

```graphql
mutation { kanban { redoChange(input: {}) { ops } } }
```

```json
{"data":{"kanban":{"redoChange":{"ops":["redoChange"]}}}}
```

```graphql
{ kanban { show(id: "a-wrong-task") { title } } }
```

```json
{"data":{"kanban":{"show":{"title":"A wrong task"}}}}
```

## The Trash

`trash(input: { id })` moves a task to the Trash, and `trashTasks(input: { ids })` moves a list of tasks in one transaction. `restore` and `restoreTasks` put them back. A column, a comment, a tag, and an actor have `trash<Noun>` and `restore<Noun>` too; only an empty column can go to the Trash. `emptyTrash` removes the tasks and the comments in the Trash of one board for good, and it cannot be undone: with `input: {}`, each task in the Trash with its comments, and each comment in the Trash; with `input: { board }`, the same in the Trash of that board; with `ids`, only those tasks with their comments, and each one must be in the Trash, else it gives `NOT_IN_TRASH` and writes nothing. It never removes a column, a tag, or an actor: they stay in the Trash, and `restoreColumn`, `restoreTag`, and `restoreActor` put them back. Such an id in `ids` gives `NOT_PURGEABLE`, and the call writes nothing. Its input type is `EmptyTrashTasksInput`. It gives `{ count ids }` with only the removed tasks and comments, and the `removed` of its change lists the removed ids.

Use the names of the fields of this skill. A wrong name gives `GRAPHQL_VALIDATION_FAILED` with the near names and the names of the fields, and the call does no work:

```graphql
mutation { kanban { createTask(input: { title: "Fix the typo" }) { title } } }
```

```json
{"errors":[{"extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}
```

A removed parameter of the old Rust kanban, for example `project` or `due`, gives the same error with the fields of the input:

```graphql
mutation { kanban { add(input: { title: "Fix the typo", project: "docs" }) { title } } }
```

```json
{"errors":[{"extensions":{"code":"GRAPHQL_VALIDATION_FAILED"}}]}
```

## Guidelines

- Do each subtask. Do not skip a subtask, and do not check it off before you do the work.
- When a task is blocked or not clear, record it in a comment.
- Run the tests after each subtask.
- Move the task to review only when each subtask is done and the tests pass.
- When you find new work, add a new task. Do not keep it only in your memory.
