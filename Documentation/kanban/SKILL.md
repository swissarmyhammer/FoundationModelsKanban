---
name: kanban
description: Do the next task of the kanban board. Use when the user says "kanban", "/kanban", "next task", "what's the next task", or "pick up work". Gets the next ready task from the board, moves it to doing, does the work, and moves it to review.
license: MIT OR Apache-2.0
compatibility: Requires the `tools.kanban` function of a code-mode host such as FoundationModelsMultitool, with the `KanbanOperationTool` of FoundationModelsKanban. The model calls it in the `runCode` tool.
metadata:
  author: swissarmyhammer
  version: "1.0.0"
---

# Kanban

Do the tasks of the kanban board.

{% include "_partials/sah-findings-are-requirements" %}

## Use the board for all task tracking

- The board is your todo list. Do not use TodoWrite, TaskCreate, or a different task tool. Use only `kanban`. The board is the one record for all agent sessions.
- A subtask is one line of a GFM checklist (`- [ ]` or `- [x]`) in the `body` of the task. Put the checklist in the body when you add the task. To check off one subtask or to change its text, use `updateChecklistItem`. To add one subtask, use `addChecklistItem`. To remove one subtask, use `removeChecklistItem`.

## Call the tool

In the `runCode` tool, the `kanban` tool has one function for each operation, for example `tools.kanban.listTasks({ filter })`:

| Function | What it does | Parameters |
|---|---|---|
| `listTasks` | Reads a page of tasks, in board order. | `filter`, `board`, `limit`, `cursor` |
| `showTask` | Reads one task: its fields, body, dependencies, and comments. | `id`, `board` |
| `searchTasks` | Ranks the tasks for a query. | `query`, `filter`, `board`, `limit`, `cursor` |
| `addTask` | Makes a task. | `title`, `body`, `column`, `ordinal`, `assignees`, `tags`, `dependsOn`, `board`, `priority` |
| `editTask` | Changes the given fields of one task. A `column` moves the task to the end of that column. | `id`, `title`, `body`, `assignees`, `addTags`, `removeTags`, `dependsOn`, `column`, `priority`, `ifVersion` |
| `trashTask` | Moves the task to the Trash. `removeTask` and `deleteTask` are its other names. | `id` |
| `restoreTask` | Puts the task back from the Trash. | `id` |
| `tagTask`, `untagTask` | Adds or removes the given tags. | `id`, `tags` |
| `run` | Runs one GraphQL document, for all other work, for example `emptyTrash` to empty the Trash. | `query`, `variables`, `operationName` |

A list and a search give `items` and `nextCursor`: give the `nextCursor` as `cursor` for the next page.

The last section of this skill shows the operations in one script.

For each other work, `run` runs one GraphQL document: `query` is the document, and `variables` is an object, or a string that holds a JSON object. The result is the GraphQL response: `data`, `errors`, and `extensions`.

```js
const r = await tools.kanban.run({ query: `{ board { name summary { total ready done } } }` });
return { board: r.data.board, errors: r.errors ?? [], warnings: r.extensions?.warnings ?? [] };
```

```json
{"board":{"name":"my-project","summary":{"done":0,"ready":0,"total":0}},"errors":[],"warnings":[]}
```

- Each error of `run` has `message` and `extensions.code`, for example `NOT_FOUND`. The error of each other function is one JSON object, `{"code": ..., "message": ..., "correction": ...}`, and then one line for each warning of the call. When an error has a correction, the `message` is for a person, and the correction (`extensions.correction` of a `run` error, `correction` of the error of each other function) tells you how to correct the call. `INVALID_PAGE_SIZE`, `INVALID_CURSOR`, `INVALID_QUERY` and `SUBSCRIPTION_NOT_IN_TOOL` can have a correction. When an error has no correction, the `message` tells you how to correct the call.
- Read the warnings after each call: `extensions.warnings` of a `run` answer, and `warnings` of the answer of each other function. A warning tells you that the call did the work in a different way than you asked. Each warning has a `message` and a `code`. The call is done, and its changes are written. When a function gives an error, its text also names the warnings of the call.
- Each mutation takes one `input` argument, and `input` is required. A mutation with no field to give takes `input: {}`, for example `mutation { undoChange(input: {}) { ops } }`.
- All mutation fields of one document are one transaction. `undoChange` reverses all of the transaction.
- To learn the schema, query `__schema` or `__type`.
- Each root field has an operation mark with its facts, which the rule checks of the host read. A query reads. A mutation changes the board, and only `emptyTrash` and `collectBoards` delete data for good. No field uses the network or sends a message.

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

`addTask` puts a task at the end of the first column. Put the subtasks in the body as a checklist. The examples of this skill run in order on one board, so the later examples use these tasks.

```js
const r = await tools.kanban.run({
  query: `mutation($checklist: String!) {
    login: addTask(input: { title: "Fix the login bug", tags: ["bug"], body: $checklist }) {
      title column { name } tags { name } progress { completed total }
    }
    docs: addTask(input: { title: "Write the docs", tags: ["docs"] }) { title column { name } }
  }`,
  variables: { checklist: "- [ ] Find the cause\n- [ ] Add a test" }
});
return r.data;
```

```json
{"docs":{"column":{"name":"To Do"},"title":"Write the docs"},"login":{"column":{"name":"To Do"},"progress":{"completed":0,"total":2},"tags":[{"name":"bug"}],"title":"Fix the login bug"}}
```

- An `addTask` with no `assignees` assigns your actor, when your actor was on the board before the call.
- Each `id` in a response is a full URI, for example `kanban://github.com/owner/repo/task/<ULID>`. Each task also has a `shortId`. When you name a task in text, write `^` and the `shortId`, for example `^rc9rb4g`. Copy the `shortId` from the response. Do not make a short form of the ULID yourself.

## Process

### 1. Get the next task

`nextTask` gives the first ready task in board order: the column order, then the place in the column. A ready task is live and not done, and no dependency blocks it. Add a filter to choose the work.

```js
const r = await tools.kanban.run({ query: `{ board { nextTask(filter: "#bug") { id title ready } } }` });
const t = r.data.board.nextTask;
if (!t) return { next: null };
return { title: t.title, ready: t.ready };
```

```json
{"ready":true,"title":"Fix the login bug"}
```

### 2. Take the task

There is no claim operation. The agents themselves decide which agent does which task. Two agents can get the same task from `nextTask`, so take the task immediately: assign yourself, and move the task to `doing`. A comment with no `actor` has your actor as its `author`. Thus the first comment also gives you your actor id.

```js
const t = (await tools.kanban.run({ query: `{ board { nextTask(filter: "#bug") { id } } }` })).data.board.nextTask;
const c = await tools.kanban.run({
  query: `mutation($id: ID!) { addComment(input: { task: $id, body: "Picked up." }) { author { id } } }`,
  variables: { id: t.id }
});
const me = c.data.addComment.author.id;
const r = await tools.kanban.run({
  query: `mutation($id: ID!, $me: ID!) {
    assignTask(input: { id: $id, actor: $me }) { title }
    moveTask(input: { id: $id, column: "doing" }) { column { name } assignees { id } }
  }`,
  variables: { id: t.id, me }
});
const moved = r.data.moveTask;
return { column: moved.column.name, mine: moved.assignees.some(a => a.id === me) };
```

```json
{"column":"Doing","mine":true}
```

### 3. Read the task

Read the body, the checklist, and the comments. The comments record the work of the agents before you. Do not repeat an approach that a comment says did not work.

```js
const r = await tools.kanban.run({
  query: `{ board { task(id: "fix-the-login-bug") { title body column { name } comments { body } } } }`
});
return r.data.board.task;
```

```json
{"body":"- [ ] Find the cause\n- [ ] Add a test","column":{"name":"Doing"},"comments":[{"body":"Picked up."}],"title":"Fix the login bug"}
```

### 4. Do each subtask, and check it off immediately

After each subtask, check it off with `updateChecklistItem`. Do not wait to check off many subtasks together. `item` is the index of the subtask (`0` or `"0"` is the first) or its text. A part of the text is enough when only one subtask has it. `checked: true` checks the subtask, and `checked: false` unchecks it. A second call with the same value changes nothing. The call does not change the other lines of the body.

When you find more work during the task, add a subtask with `addChecklistItem`, for example `addChecklistItem(input: { id: "fix-the-login-bug", text: "Add a regression test" })`. `text` is the text of the subtask, without a box. No `before` and no `after` put the subtask after the last subtask. `after: 0` puts it after the first subtask, and `before: "Find the cause"` puts it before that subtask. Send one call for each subtask. The call does not change the other lines of the body.

When a subtask is not necessary, remove it with `removeChecklistItem`, for example `removeChecklistItem(input: { id: "fix-the-login-bug", item: "Add a test" })`. `item` is the index or the text of the subtask, the same as in `updateChecklistItem`. The call removes the line of the subtask and does not change the other lines of the body. An `item` that names no subtask gives `NOT_FOUND` with the list of the subtasks, and the call writes nothing. Do not remove a subtask to hide work that is not done.

```js
const r = await tools.kanban.run({
  query: `mutation { updateChecklistItem(input: { id: "fix-the-login-bug", item: "Find the cause", checked: true }) { progress { completed total } } }`
});
return r.data.updateChecklistItem.progress;
```

```json
{"completed":1,"total":2}
```

### 5. Record the progress

Add a comment with `addComment`, as in step 2. Record the milestones, the approaches that did not work and why, the facts that you did not expect, and the blockers. The next agent reads them.

### 6. Move the task to review

Move the task to `review` when each subtask is `- [x]`. Do not use `completeTask`: it moves the task to `done` and skips the review. Then stop, and tell the user that the task is ready for `/review`.

```js
const r = await tools.kanban.run({ query: `mutation { moveTask(input: { id: "fix-the-login-bug", column: "review" }) { column { name } } }` });
return r.data.moveTask;
```

```json
{"column":{"name":"Review"}}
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

```js
const t = (await tools.kanban.run({ query: `{ board { task(id: "fix-the-login-bug") { id shortId } } }` })).data.board.task;
const ulid = t.id.split("/").pop();
const refs = [t.id, ulid, t.shortId, "^" + t.shortId, "task/" + t.shortId, "fix-the-login-bug"];
const titles = [];
for (const ref of refs) {
  const r = await tools.kanban.run({ query: `query($ref: ID!) { board { task(id: $ref) { title } } }`, variables: { ref } });
  titles.push(r.data.board.task.title);
}
const prefix = await tools.kanban.run({
  query: `query($ref: ID!) { board { task(id: $ref) { title } } }`,
  variables: { ref: ulid.slice(0, 2) }
});
return { titles, prefix: prefix.errors[0].extensions.code };
```

```json
{"prefix":"AMBIGUOUS_ID","titles":["Fix the login bug","Fix the login bug","Fix the login bug","Fix the login bug","Fix the login bug","Fix the login bug"]}
```

- Only the full URI can name a task on a different board. Each other ref names a task of the current board, or of the board that the `board` field names. A short ref never names a task on a different board.
- A ULID or a short id wins over a title slug.
- Two tasks can have the same short id or the same title slug. Then the ref names the first match: a live task before a task in the Trash, then the lowest ULID. The response gives a warning.
- A ULID prefix that two or more tasks have gives `AMBIGUOUS_ID`. The message lists the matching ids. Send the full id.
- A column or an actor ref is its slug or its name, for example `doing` or `Doing`.
- A tag ref is its name, `tag/<id>`, or its URI. The id of a tag is the key of its name, percent-encoded: the tag `C#` has the id `c%23`. A name finds a tag by its key only, so `c%23` is a name, never the id of `C#`. To give an id, write `tag/<id>`: `tag/c%23` names the tag `C#`. Two names with the same key are one tag: `Bug Fix`, `bug_fix` and `bug-fix` name one tag, and `c++`, `c#` and `c` are three tags.

## Dependencies

A dependency blocks a task when it is not done, or when it leads back to the task through dependencies. A dependency on a task in the Trash never blocks: `dependsOn` lists it, with `trashedAt` set, and `blockedBy` does not. A task is done when it is in the last column (the column with the highest `order`).

- Put the dependencies in `dependsOn`. The input name `blockedBy` also works, but `dependsOn` is the correct name.
- A dependency on a task of the same board can be each ref of the table above. A dependency on a task of a different repo must be the full `kanban://<board-key>/task/<ULID>` URI.
- `blockedBy` in a response lists the dependencies that block the task. A dependency that does not resolve is not in it.
- A dependency that no loaded board has blocks the task, and `unresolvedDependsOn` shows its URI. The write gives a warning: `DEPENDENCY_BOARD_NOT_FOUND` for a board that the tool cannot find, or `DEPENDENCY_TASK_NOT_FOUND` for a task that a found board does not have.
- A dependency on a task that `emptyTrash` removed for good is in `unresolvedDependsOn`, and it does not block the task.
- A dependency that makes a cycle gives `DEPENDENCY_CYCLE`.

```js
const r = await tools.kanban.run({
  query: `mutation {
    addTask(input: {
      title: "Ship the release",
      dependsOn: ["write-the-docs", "kanban://github.com/example/other/task/01J00000000000000000000000"]
    }) { ready virtualTags blockedBy { title } unresolvedDependsOn }
  }`
});
return { task: r.data.addTask, warnings: r.extensions.warnings.map(w => w.code) };
```

```json
{"task":{"blockedBy":[{"title":"Write the docs"}],"ready":false,"unresolvedDependsOn":["kanban://github.com/example/other/task/01J00000000000000000000000"],"virtualTags":["BLOCKED","MEDIUM"]},"warnings":["DEPENDENCY_BOARD_NOT_FOUND"]}
```

A full task URL in the body is also a dependency. A task URL in a code block, in inline code, or in a heading is not a dependency.

```js
const docs = (await tools.kanban.run({ query: `{ board { task(id: "write-the-docs") { id } } }` })).data.board.task;
const body = "Do this after " + docs.id + " is done.\n\nThe example `" + docs.id + "` is not a dependency.";
const r = await tools.kanban.run({
  query: `mutation($body: String!) { addTask(input: { title: "Announce the release", body: $body }) { dependsOn { title } } }`,
  variables: { body }
});
return r.data.addTask;
```

```json
{"dependsOn":[{"title":"Write the docs"}]}
```

When the docs task is done, the announce task is ready. The ship task stays blocked, because its other dependency does not resolve. `blockedBy` is empty, so read `unresolvedDependsOn`.

```js
await tools.kanban.run({ query: `mutation { moveTask(input: { id: "write-the-docs", column: "done" }) { title } }` });
const r = await tools.kanban.run({
  query: `{ board {
    announce: task(id: "announce-the-release") { ready }
    ship: task(id: "ship-the-release") { ready blockedBy { title } unresolvedDependsOn }
  } }`
});
return r.data.board;
```

```json
{"announce":{"ready":true},"ship":{"blockedBy":[],"ready":false,"unresolvedDependsOn":["kanban://github.com/example/other/task/01J00000000000000000000000"]}}
```

`updateTask` with `dependsOn` replaces the list. A dependency that the new list does not have is removed, also its URL in the body.

```js
const r = await tools.kanban.run({
  query: `mutation { updateTask(input: { id: "ship-the-release", dependsOn: ["write-the-docs"] }) { ready dependsOn { title } unresolvedDependsOn } }`
});
return r.data.updateTask;
```

```json
{"dependsOn":[{"title":"Write the docs"}],"ready":true,"unresolvedDependsOn":[]}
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

`tasks` (also the `tasks` of a column, an actor, or a tag), `searchTasks`, `history`, `Task.timeline`, the `columns`, `actors`, `tags`, and `virtualTags` of a board, `boards`, and `checkLinks` give a page of 10 items: `items`, `nextCursor` while more items follow, and `total`, the count of the items of the whole list that match the filter (for `searchTasks`, the query and the filter). The lists of a task are plain lists, for example `comments`, `tags`, `dependsOn`, and `blockedBy`. Give `first` for another page size; there is no maximum. A `first` larger than the list gives the whole list in one call, for example `{ board { columns(first: 100) { items { name } nextCursor } } }`; a `nextCursor` that is not null tells that more items follow. Give the `nextCursor` of a page as `after` to get the next page. A cursor that is not a cursor of the list, also a cursor of another list, of another filter, or of another board, gives `INVALID_CURSOR`, and a `first` below 1 gives `INVALID_PAGE_SIZE`.

## Filters

`tasks`, `nextTask`, `history`, and the `tasks` field of a column, an actor, or a tag take one `filter`. `searchTasks` takes the same syntax in `query`. There is no `column`, `tag`, or `assignee` argument: write the term.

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
- `searchTasks` ranks, and a plain word of its `query` only ranks there. A `filter` tests each item, so the text must have each plain word; this is also true for the `filter` of `searchTasks`. Thus `tasks` and `searchTasks` can give different tasks for the same words.
- A list with no filter gives each task that is not in the Trash, also the done tasks, in board order. Use `!#DONE` for the open tasks. `is:trashed` lists the Trash. Each list has one order: the tasks in the Trash that the filter keeps come first, the newest trash id first; then the live tasks in board order. The cursor keeps this order across the pages. A task in the Trash has `trashedAt` and `trashID`.
- A filter that is empty or only white space is no filter.
- A page of `searchTasks` also gives `rows`: one row for each item, in the same order, with `id`, `noun` (`task`), `title`, `snippet`, and `matchedKeys`. The `snippet` of a task is always null.
- `searchTasks` never gives a task in the Trash. A query or a filter of `searchTasks` that names `trashed` gives `INVALID_QUERY`: "The Trash is a list: use list tasks with is:trashed."
- The column, the assignees, and the tags of a task also give `<noun>.id` (the full id) and `<noun>.name` (the name), for example `column.name:"In Progress"` and `tag.name:bug`.
- A query or a filter that does not parse gives `INVALID_QUERY`, with the place of the problem in `start` and `end`.

```js
const login = (await tools.kanban.run({ query: `{ board { task(id: "fix-the-login-bug") { assignees { id } } } }` })).data.board.task;
const filters = {
  ready: "#READY",
  done: "#DONE",
  bugsInReview: "#bug && column:review",
  afterDocs: "@write-the-docs && !#DONE",
  high: "#HIGH",
  mine: "@" + login.assignees[0].id
};
const lists = {};
for (const [name, filter] of Object.entries(filters)) {
  const r = await tools.kanban.run({
    query: `query($filter: String!) { board { tasks(filter: $filter) { items { title } } } }`,
    variables: { filter }
  });
  lists[name] = r.data.board.tasks.items.map(t => t.title);
}
return lists;
```

```json
{"afterDocs":["Ship the release","Announce the release"],"bugsInReview":["Fix the login bug"],"done":["Write the docs"],"high":["Ship the release"],"mine":["Ship the release","Announce the release","Fix the login bug"],"ready":["Ship the release","Announce the release","Fix the login bug"]}
```

## Priority

A task has no priority field. The place of the task in its column is its priority. `HIGH`, `MEDIUM`, and `LOW` come from that place. To change the priority, move the task with `moveTask` and `before` or `after` a different task. Give only one of `before`, `after`, and `ordinal`: two of them give `CONFLICTING_PLACEMENT`.

A `priority` input also moves the task in its column, and gives the warning `PRIORITY_IS_POSITION`:

| `priority` value | Move |
|---|---|
| `urgent`, `critical`, `high`, `P0`, `P1`, `true` | to the top of the column |
| `low`, `P3`, `P4` | to the end of the column |
| `medium`, `normal`, `P2`, and each other value | no move |

```js
const r = await tools.kanban.run({
  query: `mutation {
    moveTask(input: { id: "announce-the-release", column: "todo", before: "ship-the-release" }) { title }
    addTask(input: { title: "Fix the crash", tags: ["bug"], priority: "urgent" }) { title }
  }`
});
const todo = await tools.kanban.run({ query: `{ board { tasks(filter: "column:todo") { items { title virtualTags } } } }` });
return { warnings: r.extensions.warnings.map(w => w.code), todo: todo.data.board.tasks.items };
```

```json
{"todo":[{"title":"Fix the crash","virtualTags":["READY","HIGH"]},{"title":"Announce the release","virtualTags":["READY","HIGH"]},{"title":"Ship the release","virtualTags":["READY","MEDIUM"]}],"warnings":["PRIORITY_IS_POSITION"]}
```

## Tags

- `tagTask` and `untagTask` add and remove tags. `addTask` takes the first `tags` of a new task. `updateTask` takes `addTags` and `removeTags`, and changes only the tags that it names. A tag that the board does not have is made.
- A `#tag` in the body is also a tag. `untagTask` also removes it from the body.
- A `#tag` marker starts at the start of a line, or after a space, an opening bracket or a quote. It ends at the next space, and the characters `. , ; : ! ? ) ] } " '` at its end are not part of the tag. So `#bug,` and `(#bug)` are the tag `bug`, `#done.` is the tag `done`, and `#c++` is `c++`. The key of a tag name keeps a mark at its end, so the tag `done.` is not the tag `done`, and no marker names it: use `tagTask`.
- `updateTag` with a `name` of a new key renames a tag. The old name then points to the new tag. A name with the same key changes only the display name.

```js
const r = await tools.kanban.run({
  query: `mutation {
    tagTask(input: { id: "fix-the-crash", tags: ["release"] }) { tags { name } }
    untagTask(input: { id: "fix-the-crash", tags: ["bug"] }) { tags { name } }
  }`
});
return r.data;
```

```json
{"tagTask":{"tags":[{"name":"bug"},{"name":"release"}]},"untagTask":{"tags":[{"name":"release"}]}}
```

## Undo and redo

- `undoChange(input: {})` with no `txn` reverses your newest transaction that is not undone. Your actor is the actor of your session, so `undoChange` does not reverse the work of a different session.
- `redoChange(input: {})` reverses your newest `undoChange`.
- `history` lists the transactions, newest first. To reverse a given transaction, give its `txn`: `undoChange(input: { txn: "<txn>" })`.
- A later change to the same data gives `UNDO_CONFLICT`. Read the later transactions in the message before you use `force: true`.
- `emptyTrash` cannot be undone. `undoChange` with its `txn` gives `NOTHING_TO_UNDO`, and `undoChange(input: {})` never reverses a transaction before it.

```js
await tools.kanban.run({ query: `mutation { addTask(input: { title: "A wrong task" }) { title } }` });
const undo = await tools.kanban.run({ query: `mutation { undoChange(input: {}) { ops } }` });
const history = await tools.kanban.run({ query: `{ board { history(first: 2) { items { ops undone } } } }` });
const trashed = await tools.kanban.run({ query: `{ board { tasks(filter: "is:trashed") { items { title } } } }` });
const redo = await tools.kanban.run({ query: `mutation { redoChange(input: {}) { ops } }` });
const back = await tools.kanban.run({ query: `{ board { task(id: "a-wrong-task") { title } } }` });
return {
  undo: undo.data.undoChange.ops,
  history: history.data.board.history.items,
  trashed: trashed.data.board.tasks.items.map(t => t.title),
  redo: redo.data.redoChange.ops,
  back: back.data.board.task.title
};
```

```json
{"back":"A wrong task","history":[{"ops":["undoChange"],"undone":false},{"ops":["addTask"],"undone":true}],"redo":["redoChange"],"trashed":["A wrong task"],"undo":["undoChange"]}
```

## Forgiving names

`tasks`, `task`, and `searchTasks` are also root fields. Each one takes `board`, and no `board` reads the current board. `trashTask(input: { id })` moves a task to the Trash, and `trashTasks(input: { ids })` moves a list of tasks in one transaction. `restoreTask` and `restoreTasks` put them back. A column, a comment, a tag, and an actor have `trash<Noun>` and `restore<Noun>` too; only an empty column can go to the Trash. `emptyTrash` removes the tasks and the comments in the Trash of one board for good, and it cannot be undone: with `input: {}`, each task in the Trash with its comments, and each comment in the Trash; with `input: { board }`, the same in the Trash of that board; with `ids` (`id` is an alias), only those tasks with their comments, and each one must be in the Trash, else it gives `NOT_IN_TRASH` and writes nothing. It never removes a column, a tag, or an actor: they stay in the Trash, and `restoreColumn`, `restoreTag`, and `restoreActor` put them back. Such an id in `ids` gives `NOT_PURGEABLE`, and the call writes nothing. Its input type is `EmptyTrashTasksInput`. It gives `{ count ids }` with only the removed tasks and comments, and the `removed` of its change lists the removed ids. A feed with a filter keeps a removed id when its id and its type match, for example `type:task`.

The tool accepts a name that is close enough, for example `createTask`, `task_id`, `labels`, or `status`. It rewrites the name to the canonical name, and `extensions.rewrites` tells you the change. Use the canonical names of this skill: a name that is close to two names gives `AMBIGUOUS_NAME`. A removed parameter of the old Rust kanban (for example `project` or `due`) gives the warning `REMOVED_PARAMETER`, and the call ignores it.

## Guidelines

- Do each subtask. Do not skip a subtask, and do not check it off before you do the work.
- When a task is blocked or not clear, record it in a comment.
- Run the tests after each subtask.
- Move the task to review only when each subtask is done and the tests pass.
- When you find new work, add a new task. Do not keep it only in your memory.

## The operations in one script

This script adds a task with `addTask`, reads it with `listTasks` and a filter, and changes its tags with `editTask`.

```js
const added = await tools.kanban.addTask({ title: "Try the tool", tags: ["demo"] });
const page = await tools.kanban.listTasks({ filter: "#demo" });
const edited = await tools.kanban.editTask({ id: added.id, addTags: ["tried"], removeTags: ["demo"] });
return { listed: page.items.map(t => t.title), tags: edited.tags.map(t => t.name) };
```

```json
{"listed":["Try the tool"],"tags":["tried"]}
```
