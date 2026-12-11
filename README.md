# FoundationModelsKanban

FoundationModelsKanban is a kanban task graph for Swift. You read and change
the graph with GraphQL: one document goes in, and one `{data, errors}`
response comes out. The package moves the kanban function of the Rust
`swissarmyhammer` tool to Swift. It gives a `KanbanGraph` engine and the group
`kanban` of the one GraphQL endpoint of a host, for in-process agents. Each board is an event
log in the `.kanban/` directory of the top folder of a git worktree, or of a
folder outside git. The port is not complete. See [plan.md](plan.md) for the
design and the port order, and [divergence.md](divergence.md) for the decided
changes to that design.

## Get started

The package has no command-line tool. You use it from Swift. It needs macOS 27
and Swift 6.2.

Add the package to the dependencies of your `Package.swift`:

```swift
.package(url: "https://github.com/swissarmyhammer/FoundationModelsKanban.git", branch: "main"),
```

Then add the `FoundationModelsKanban` product to your target. The host
watches folders with the one `FolderWatcher` of the process, so the package
that makes the host also adds the `FolderWatch` product of
[swissarmyhammer/FolderWatch](https://github.com/swissarmyhammer/FolderWatch)
and does `import FolderWatch`. The examples
below also give GraphQL variables as `Map` values. For these, add the `GraphQL`
product of [GraphQLSwift/GraphQL](https://github.com/GraphQLSwift/GraphQL) and
`import GraphQL`.

### 1. Open a board in a folder

The host package of the process (FoundationModelsACPAgent) makes the one
`FolderWatcher` and the one `KanbanHost` one time, when the process starts,
and gives the host to each package and to the app that need it. Other packages
and the app do not make a `FolderWatcher` or a `KanbanHost`. Each user of that
host gets a session for a folder:

```swift
import FolderWatch
import Foundation
import FoundationModelsKanban

// The host package:
let folderWatcher = FolderWatcher()
let host = KanbanHost(watchingWith: folderWatcher)

// Each user of the host:
let graph = try await host.session(
    workingDirectory: URL(filePath: "/path/to/my-project"),
    actor: nil
)
```

- In a git repo, the board is in the `.kanban/` directory of the top folder of
  the worktree (`git rev-parse --show-toplevel`). When `/path/to/my-project`
  is the top folder of a repo, the board is in `/path/to/my-project/.kanban/`,
  also for a working directory in a subfolder of the repo.
  In a linked worktree, the board is in the top folder of that worktree.
  A `.kanban/` in a subfolder of the repo is not used. Each response then
  gives the warning `BOARD_IN_SUBFOLDER`, which tells you to run
  `collectBoards`.
- Outside git, the board is in the nearest folder, from the working directory
  up, that has a `.kanban/` directory. When no folder has one, the first write
  makes `.kanban/` in the working directory. The key of such a board is its
  board ID (a ULID).
- When the scan finds two folders outside git with the same board ID (for
  example, a copied folder), the response gives the warning
  `BOARD_ID_SHARED`, which names the two paths.
- The host does not read, change, or replace a `.kanban/` of the old Rust
  kanban, for example a `.kanban/` with a `boards/` directory or `*.yaml`
  entity files. `session` then throws the error `INCOMPATIBLE_BOARD`, and so
  does each call that reaches such a board. Remove the old board, then try
  again.
- In a git repo with an `origin` remote, the key comes from the remote, for
  example `github.com/owner/repo`. In a repo with no remote, the key is
  `local/<root commit>`: the first 12 hex digits of the root commit of the
  repo, for example `local/c83fae4e58ce`. The key does not change when you move
  the folder or give it a new name. A repo with no commit gets one empty first
  commit on its current branch when the engine reads the key. This commit does
  not take your staged files. The author is the `user.name` and the
  `user.email` of the git config. When the config has no identity (for example
  in the App Sandbox, where `~/.gitconfig` is usually not visible), the author
  is the macOS user, with the email `<short user name>@users.noreply.testudo.group`.
- The package reads git with libgit2 in the process. It starts no `git`
  program, so it works in the App Sandbox and on a Mac with no developer
  tools. A folder whose git state cannot be read gets the key of a folder
  outside git.
- `actor` is the name of the actor of your changes. `nil` uses the name of the
  user of the operating system. Give each session its own actor, so that
  `undoChange(input: {})` with no `txn` stays in its session.
- `session` loads the board before it returns. A query on a folder with no
  `.kanban/` directory gives an empty board, and it writes no file.
- The first mutation makes the board. The new board has the default columns
  `todo` (To Do), `doing` (Doing), `review` (Review), and `done` (Done).

The host loads each board one time, also when many sessions
use the same repo, a symbolic link to it, or a subfolder of it. The board then
stays in memory, and while a session holds the board, a file watcher brings
each change from outside the process into memory. When the last session of a
board closes, its file watchers stop. When a session holds the board again, its
watchers start first, and then the board reads again only the files that
changed, were added, or were removed while no watcher ran. Each read of the
board, also of a related board, comes after that read of the files. A write of
one session shows at once in a read of each other session. The file watchers of
the host use the `FolderWatcher` that the host package gives to
`KanbanHost(watchingWith:)`. This package makes no `FolderWatcher` of its own.
The host package gives the same watcher to each other package of the process
that watches folders, so that the process has one FSEvents stream. Each host
loads its own copy of a board, so the process has one host too. When a second
host of `KanbanHost(watchingWith:)` is made while one is alive, the second host
logs a warning that names the fix. The warning stops nothing.
`host.watchedFolders` gives the state of each folder of that watcher. To give
the related boards more search roots, or to give the search an embedder, call
`await host.configure(locator:embedder:)` one time, before the
first session. A session is ready before the embeddings of its
board are done: until then, `searchTasks` ranks with the keyword index
only. When a session ends, call `await graph.close()`. It ends the
subscriptions of the session at once. The session lets go of its boards when no
work of it runs (a call, a subscription start, or the log of a change): at
once, or when the last such work ends. `close()` returns only after that, and
after the watches that no other session needs have stopped, with two
exceptions. When the host stops the watch of a folder around a board while a
different caller starts it, the new watcher stops at the end of that start, and
`close()` does not wait for it. After the start of `host.close()`, a session
that lets go stops no watch: the close of the host stops each watch.
`close()` also returns earlier in three cases. A new call or subscription of
the session that starts before the session let go keeps the session open. A
cancel of the task that calls `close()` ends its wait only: the session still
lets go. A close from inside work of the same host (for example from a call)
never waits for the work of the session, because that work can need what the
caller holds: the session lets go when that work ends. A view that you drop with
no close ends its subscriptions too, and lets go of its boards a moment later,
but `close()` is the clean end: you know when it happens. When no session uses a
folder any more, the host stops its watch and keeps what it
knows of it: the boards, the scan of the folders around a board, and what git
told about a folder that a path ref named. The next session that uses the
folder starts its watch again first, and then checks the files that changed
while no watch ran, before it reads what the host knows. This is also true for
a ref with the key of a board that an earlier path ref reached. A related board
that could not load is different: when no session uses it any more, the host
forgets it, and the next session that asks for it loads it again.

At the exit of the process, call `await host.close()` before the other
libraries of the process stop. From its start, a new session, each new call
and subscription of a session, each new `host.boardChanges(inFolder:)`, and each
board load throw `KanbanHostClosedError`. The close returns only after each call
and each session load that ran at the close has ended (a call ends as usual, or
throws `KanbanHostClosedError` at its next board load and writes nothing; a
session whose load ends after the start of the close throws
`KanbanHostClosedError`), and after each file watch, each change stream, each
embed of a search (also of a board that a new repo replaced), and each other
task of the host have ended. From its start, the search embeds nothing new and
ranks by its keyword signals. Then no task of the host runs, and no folder
change starts board work. A second close waits for the same work. A cancel of
the task that calls `close()` ends the waits of that call only: it returns, and
the work that still runs goes on. The close does
not stop the `FolderWatcher` that you gave to the host: other packages of the
process share it. Do not await the close from inside a call, an observer, or
other work of the same host, also not from a `Task` that such work started: the
close waits for that work, so it stops the process at once with a message that
tells this. To close the host from inside its work, use `Task.detached` and do
not await it there. The close of a different host from that work runs as usual.
A read of a folder with no session (`host.readBoard(inFolder:)`,
`host.boardStamp(ofFolder:)`) still works.

### 2. Add and list tasks

`execute(query:variables:operationName:viewer:)` runs one GraphQL document. It
gives the response (`{data, errors}`) as JSON text with sorted keys. A GraphQL
error does not throw: the response has it in `errors`.

A cancel of the task that calls `execute` stops the work (divergence.md §58).
The call does not throw for the cancel. Each field that the cancel stopped is
`null` and has the error `CANCELLED`, whose `extensions.mutationFieldsRan` tells
how many mutation fields of the document ran before the cancel. The call keeps
the changes of those fields, as it does when one field of a document has an
error. A field that the cancel stops in the middle of its work keeps none of its
patches: a field keeps all of its patches or none. There is one exception. When the engine must run the document again after
the cancel (a log of a board changed before the commit, or the run needs one
more related board), each field of the new run stops: the count is 0, and the
call writes nothing. A call that waits for the board or reads a board is stopped
too, and it writes nothing. Some work does not stop: the parse and the check of
a document, the introspection fields (`__schema`, `__type`), and the commit of
the fields that ran. A start of `subscribe` that is cancelled gives a stream with
the one error `CANCELLED`.

A query holds no gate (divergence.md §59). `execute` reads the selected
operation of the document: a `query` runs on a snapshot of the board, and a
mutation or a subscription holds the serial gate of its board, as before. So a
person's write does not wait for a slow query, and a query does not wait for a
mutation. A query reads one state of each board, never a part of a commit: the
state of the board when the query started, with the `cursor` of that state
(`{ cursor }`, `Board.cursor`). A write that commits while the query runs is not
in its answer, and `changes(after:)` with the cursor of the query gives it. A
query that starts after a write call returned sees the write. A mutation
document still holds the gate while it runs.

Each call states its caller. The direct door runs the gate of
FoundationModelsExtras before any resolver runs (divergence.md §51). A person
or a client gives a `GraphQLViewer`:

```swift
let person = GraphQLViewer(clientId: "mac", actor: GraphQLActor(id: "local/sam", name: "Sam"))
```

A model run has no viewer: the host runs its call in the task of the tool call,
where the `ToolContext` of the call is bound. A call with no viewer and no bound
`ToolContext` has no known caller. The gate refuses each mutation of that call
with `UNKNOWN_CALLER`, and the call applies nothing. A query of that call runs,
and a subscription of that call starts: the gate of Extras refuses only a
mutation of an unknown caller, because a query and a feed change nothing.

This mutation of the person adds the actor `alice`, and a task with the tag
`bug` that `alice` does. The title comes from a variable:

```swift
let added = try await graph.execute(
    query: """
        mutation($title: String!) {
          addActor(input: { id: "alice", name: "Alice" }) { name }
          addTask(input: { title: $title, tags: ["bug"], assignees: ["alice"] }) {
            title column { name } tags { name } assignees { name }
          }
        }
        """,
    variables: ["title": "Fix the login bug"],
    operationName: nil,
    viewer: person
)
```

The response:

```json
{"data":{"addActor":{"name":"Alice"},"addTask":{"assignees":[{"name":"Alice"}],"column":{"name":"To Do"},"tags":[{"name":"bug"}],"title":"Fix the login bug"}},"extensions":{"txn":"01JABCDEFGHJKMNPQRSTVWXYZ0"}}
```

The response of a call that writes gives the ULID of its transaction in
`extensions.txn`. Each call has a new ULID. Give it to
`undoChange(input: { txn: "<ULID>" })` to reverse the call. A call that writes
nothing, for example a query or a refused mutation, gives no `txn`.

Each field, argument, and `input` field has one name. Use the names of the
schema. A name that the schema does not have fails the validation with
`GRAPHQL_VALIDATION_FAILED`, and the document does not run. This is true for a
name in a different case or style (`Title`), number (`addTasks`), or word
order (`taskAdd`), for a close spelling (`titl`), and for a different word,
for example `description` for `body`, `labels` for `tags`, `status` for
`column`, or `createBoard` for `initBoard`. The `message` of the error is for a
person. Its `extensions.correction` is for a model: it names the wrong name,
asks one "Did you mean …?" when a real name is near in spelling, and then lists
all the names of that position, for example
`Task has no field "titl". Did you mean "title"? The fields of Task are: id, body, …`.
Through the `graphql` tool, the group `kanban` also names the real name of some
wrong names that are far in spelling, for example `description` → `body`,
`status` → `column`, and `done` → `complete` (`KanbanGraph.groupNameHints`). A
direct call of `execute` gives no such hint. A JSON array in one string for a
list field is one item, not a list. See divergence.md §49.

A wrong key in the value of a variable is different: the gate refuses it with
`GATE_CANNOT_CHECK`, and the correction names the key and lists no field
(divergence.md §51).

One case is different. A list or object literal for `priority`, or an unknown
argument of a directive on a fragment, stops the check of the values for the
rest of the document (GraphQL 4.4.0). After that point, an `input` field that
no input has is dropped, and a wrong value is `null` (divergence.md §51).

The door also refuses a document that is too large or that would stop the
process, with `DOCUMENT_TOO_LARGE`, `GRAPHQL_VALIDATION_FAILED`, or
`GRAPHQL_PARSE_FAILED`, before the engine reads it. For example: more than
15,000 tokens, more than 30 selection sets one in the other, more than 100
names that the schema does not have, or two operations with one name. The
limits are those of FoundationModelsExtras. Some calls inside the limits are
slow. See divergence.md §51.

The gate of the door gives each error of a document that does not parse or
validate, before any board loads (divergence.md §51). The error has no
`locations`. When the error names no wrong name, for example a required
`input` field that the document does not give, its `message` is "This request
can’t be run.", and its `extensions.correction` has the text of the GraphQL
engine. A refused document loads no board, so its response has no warning
about a board.

The mutation also made the board with its default columns. This query reads
them:

```swift
let columns = try await graph.execute(query: """
    { board { columns { items { name } nextCursor } } }
    """, variables: [:], operationName: nil)
```

The response:

```json
{"data":{"board":{"columns":{"items":[{"name":"To Do"},{"name":"Doing"},{"name":"Review"},{"name":"Done"}],"nextCursor":null}}}}
```

Each list takes one `filter` (see [Filters](#filters)). These queries read the
tasks that have the tag `bug` and the assignee `alice`, the five newest changes
that have a column update, and the changes of one node:

```swift
let bugsOfAlice = try await graph.execute(query: """
    { board { tasks(filter: "#bug && @alice") { items { id title } nextCursor } } }
    """, variables: [:], operationName: nil)

let columnChanges = try await graph.execute(query: """
    { board { history(filter: "type:column", first: 5) { items { txn ops updates { id kind } } nextCursor } } }
    """, variables: [:], operationName: nil)

let nodeChanges = try await graph.execute(query: """
    { board { history(filter: "^01jabcd") { items { txn actor { name } updates { fields { name before after } } } } } }
    """, variables: [:], operationName: nil)
```

- The first response has the task `Fix the login bug`. Its `id` is a URI, for
  example `kanban://local/c83fae4e58ce/task/<ULID>`.
- The second response has the first transaction in `items`. Its `ops` are `addActor` and
  `addTask`. Its updates are the four new columns, with the kind `CREATED`.
- `01jabcd` is a short id. Put the short id of a node of your board there. When
  no node has the short id, the history is empty.

### 3. Give the board to a model

A model reads and changes the board with the `graphql` tool of
[FoundationModelsMultitool](https://github.com/swissarmyhammer/FoundationModelsMultitool),
in the group `kanban`. Mount `KanbanOperationTool` with the one mount of
Multitool, and give the tools of the registry to the session:

```swift
import FoundationModelsMultitool

let registry = try MultiTool.Builder(mode: .open)
    .withOperationTool(noun: "kanban", tool: try KanbanOperationTool(graph: graph))
    .buildRegistry()
let session = LanguageModelSession(
    tools: try registry.makeSessionTools(selection: nil),
    instructions: "Use the graphql tool, group kanban, to read and change the task board."
)
```

The board is GraphQL only. Each operation of `KanbanOperationTool` states the
exposure `.graphQL`, so the model view of the tool is empty and
`operationTool.hasModelOperations` is `false`. Thus the mount gives a model no
`kanban` tool and no `tools.kanban` function. It takes only the group `kanban`
and the engine of the tool. The model sends one document of the group to the
`graphql` tool, for example
`{ kanban { list(filter: "#bug") { items { title } } } }`. The skill
[Documentation/kanban/SKILL.md](Documentation/kanban/SKILL.md) shows the
documents of the group.

The operations of `KanbanOperationTool` are the operations of a task: `list
tasks`, `show task`, `search tasks`, `add task`, `edit task`, `trash task`,
`restore task`, `tag task`, and `untag task`. A model does not see them.
`perform(_:)` runs each one, as the resolver of a group field does, and the
operation marks of the root fields name them. Each operation runs one GraphQL
document on the engine that you give the tool, so the operation and the
endpoint give the same answers. The tool does not close the engine.

The `graphql` tool runs each document in the task of the tool call. The
endpoint call (`execute(query:variables:operationName:viewer:)` of
`KanbanGraph`) reads the context of that tool call. So a call that changes a
task posts the agent plan of its board to the tool call (plan.md §7.3).

`KanbanOperationTool` is a `GraphQLEndpointTool` of FoundationModelsExtras. Its
`graphQLEndpoints` is a list of one: the engine of the tool, also for a copy of
the tool. `KanbanGraph` is that `GraphQLEndpoint`, with the name `kanban`, the
version `2`, and the scope `sessionFolder`. A host gives it to a client, with the
`GraphQLViewer` of the client in each `execute` and `subscribe` call. There is
one kind of connection: a client with a valid token has full access. A call with
a viewer and a call with no viewer reach each board. Each `execute` and
`subscribe` call runs the gate first, with `refusesUnknownCaller: true`: a
mutation of a call with no viewer and no bound `ToolContext` gets
`UNKNOWN_CALLER`, and nothing is applied.

`KanbanOperationTool` is also a `GraphQLCatalogGroupProviding` of
FoundationModelsExtras. Its `graphQLGroups` is a list of one:
`KanbanGraph.catalogGroup`, the group `kanban` of the one GraphQL endpoint that a
host composes (Extras `docs/SHARED-SURFACES.md`, "The unified namespace"). The
group has the form `catalog`, and its noun is `task`. Each field of the group
runs a root field of `KanbanGraph`, so the endpoint and its schema do not
change:

| Group field | Root field of the endpoint |
|---|---|
| `query { kanban { list } }` | `tasks` |
| `query { kanban { show } }` | `task` |
| `query { kanban { search } }` | `searchTasks` |
| `query { kanban { cursor } }` | `cursor` |
| `mutation { kanban { add } }` | `addTask` |
| `mutation { kanban { update } }` | `updateTask` |
| `mutation { kanban { trash } }` | `trashTask` |
| `mutation { kanban { restore } }` | `restoreTask` |
| `mutation { kanban { emptyTrash } }` | `emptyTrash` |
| `subscription { kanbanChanged }` | `changes` |

- Each other root field is a field of the group. The group declares its verb
  and its noun. A field of the noun `task` has its verb as its name: `move`,
  `complete`, `assign`, `unassign`, `tag`, `untag`, `copy`, and `reject`, for
  example `mutation { kanban { move(input: { id, column }) { id } } }`. Each
  other field keeps its name, for example `query { kanban { board { name } } }`
  and `mutation { kanban { addColumn(input: { name }) { id } } }`. `trashTasks`
  and `restoreTasks` take a list, so they are not the standard `trash` and
  `restore`, and `moveTasks` keeps its name, because `move` is `moveTask`.
- Each field keeps the optional `board` argument of its root field. No `board`
  reads the current board.
- The group has no `enable`, no `disable`, no `remove`, and no `diagnostics`.
- The group gives this engine for each session. The scope is `sessionFolder`,
  so the host makes the group of its one schema with its own map from a session
  to the engine of its folder (`GraphQLCatalogGroup.with(endpoint:)`).
- Each root field has an operation mark (`KanbanGraph.fieldMarks`, also in the
  group): the operations of the tool `kanban` whose work the field does, with
  their facts. The gate of a host gives each field to its rule checks with
  these facts. A read has `read`, for example `tasks` is `list tasks` and
  `board` is `show board`. An edit has `change`, for example `updateTask` is
  `edit task`, `tag task`, and `untag task`, and `moveTask` is `move task`. A
  move to the Trash or back has `change`. `emptyTrash` has `delete`, and
  `collectBoards` has `change` and `delete`. The feed `changes` is
  `watch changes`. No mark has `network`, `send`, or `delegate`: the board is
  local files. A field that `KanbanOperationTool` has no operation for has a
  declared GraphQL-only operation, which a model does not see. The engine
  builds the table one time, when it is made, from the declared operations;
  the table does not change after that. The gate denies a mutation with no
  mark (`UNMARKED_MUTATION`), so each mutation of the endpoint has one.
- A host that composes its schema one time at start, before a session exists,
  takes `KanbanGraph.schemaOnlyGroup()`: the same group (the schema text, the
  field marks, the fields, the feeds, and the name hints) with no board. It
  loads no board, starts no watch and no task, and reads no file. Its endpoint
  gives the schema that runs the documents (`executableSchema`) and refuses each
  call with `STORE_NOT_BOUND`, so the host binds the engine of a session at the call
  (`GraphQLCatalogGroup.with(endpoint:)`). `KanbanGraph.derivedFieldMarks()`
  and `KanbanGraph.group(marks:sdl:endpoint:)` are public too. See
  divergence.md §54.

### 4. Code mode

In code mode, the model writes one JavaScript script that calls more than one
tool. Give the `MultiTool` of the registry of example 3 to the session:

```swift
let session = LanguageModelSession(
    tools: [MultiTool(registry: registry)],
    instructions: "Use runCode to read and change the task board."
)
```

In a script, `tools.graphql(query, variables)` runs one document of the group
and gives the `data` of the response. A response with an error throws. The
`variables` can be a JavaScript object or a JSON string. This script adds a
task, reads the next task with the tag `docs`, and moves it to the `doing`
column:

```js
await tools.graphql(`mutation { kanban { add(input: { title: "Write the docs", tags: ["docs"] }) { title } } }`);
const r = await tools.graphql(`{ kanban { board { nextTask(filter: "#docs") { id title } } } }`);
const t = r.kanban.board.nextTask;
if (!t) return "no task is ready";
const moved = await tools.graphql(
  `mutation($id: ID!) { kanban { move(input: { id: $id, column: "doing" }) { title column { name } } } }`,
  JSON.stringify({ id: t.id })
);
return moved.kanban.move;
```

The result of the script:

```json
{"column":{"name":"Doing"},"title":"Write the docs"}
```

### 5. Watch changes

`subscribe(query:variables:operationName:)` runs a `subscription` document. It
gives an `AsyncThrowingStream` with one GraphQL response for each change. A
change comes from a call of this process, or from a change of a log file, for
example after `git pull`. This subscription gets the updates of the tasks that
have the tag `bug`, and the updates of each comment:

```swift
let changes = try await graph.subscribe(query: """
    subscription { changes(filter: "#bug || type:comment") { txn ops updates { id type kind } } }
    """, variables: [:], operationName: nil)
let watcher = Task {
    for try await change in changes {
        print(change)
    }
}
```

This mutation adds a second task with the tag `bug`. The stream then gives one
change. Its `ops` are `addTask`, and its one update is the new task, with the
kind `CREATED`:

```swift
_ = try await graph.execute(query: """
    mutation { addTask(input: { title: "Fix the logout bug", tags: ["bug"] }) { title } }
    """, variables: [:], operationName: nil, viewer: person)
```

Give the `cursor` of a read, or of a change, as `after` to resume after it:
`changes(after: "<cursor>")` gives each change after that cursor, one event for
each transaction, and then the new ones. The change log of a board keeps each
change since the load of the board, with no bound, so a cursor of the log always
resumes. The host replaces the log of a board with a new one when the board
changed and no session view logged the changes of that round
(`KanbanHost.publish`). A cursor that the log cannot resume (a cursor of a
different board, of an earlier run of the engine, or of a log that the host
replaced) ends the stream with one error with the code `RESYNC_REQUIRED`. Its message tells the
client to read the board again: "… The changes after the cursor are lost.
Forget the cursor and the state that you have. …", then the steps to read the
state and to subscribe again. See divergence.md §52.

`close()` ends each stream of the session. The board stays loaded. Its file
watchers stop when no other session holds it, so close each session that you
do not use any more. After `close()`, the loop of `watcher` ends:

```swift
await graph.close()
```

### 6. Read and watch a folder with no session

A host that has no session can read the board of a folder, keep a stamp of
it, and follow its changes. For example, an app can give the tasks of each
folder to Spotlight. These three calls open no session and load no engine.
They run no git, and they do not go up to a parent folder: `folder` is the
folder that holds `.kanban/`.

`readBoard(inFolder:)` reads the board one time. It gives `.noBoard` when the
folder has no `.kanban/` folder:

```swift
let folder = URL(filePath: "/path/to/my-project")
let read = try await host.readBoard(inFolder: folder)
switch read {
case .noBoard:
    print("The folder has no board")
case .board(let snapshot):
    for task in snapshot.tasks {
        print(task.shortID, task.title, task.column ?? "no column")
    }
}
```

- The read takes no lock and writes no file. Thus a git repo with no commit
  gets no first commit.
- The read is safe while a session writes the same board. A torn last line of
  a log file does not show. A transaction that is not complete in all its log
  files does not show.
- The `BoardSnapshot` has the columns and the tasks of the board. Each task
  has its comments, its assignees, and its dependencies. A dependency on a
  task of a different board gives the URI text of that task.

`boardStamp(ofFolder:)` gives a cheap stamp of the board. Compare it with the
stamp of the snapshot, and read the board again only after a change:

```swift
if case .board(let snapshot) = read,
   host.boardStamp(ofFolder: folder) == snapshot.stamp {
    print("The board did not change after the read")
}
```

- The stamp reads no log file. It calls `stat` on each log file. It takes no
  lock and writes no file. It is `nil` when the folder has no `.kanban/`
  folder.
- A new line in a log file, a new log file, and a removed log file each
  change the stamp. The lock file of a session does not change it.
- The limit: on a file system with times of one second or more (for example
  HFS+, FAT, or some network shares), the stamp does not see a rewrite of a
  log file in place with the same size in the same second. APFS times have
  nanoseconds, and a session only appends to a log file. Thus each write of a
  session changes the stamp.
- The stamp is the same in each process and after a restart, so you can keep
  it. After the volume mounts again, the stamp can change one time with no
  change of the board.

`boardChanges(inFolder:)` gives a stream of the changes of the board. Read the
board first: the stream gives no change for the board as it is at the start.
Each `BoardFolderChange` has the folder, the stamp of the board after the
change, and a kind:

```swift
let changes = try await host.boardChanges(inFolder: folder)
let follower = Task {
    for await change in changes {
        switch change.kind {
        case .tasksChanged(let ids):
            print("New or changed tasks:", ids)
        case .tasksRemoved(let ids):
            print("Removed tasks:", ids)
        case .boardChanged:
            print("A column, a tag, an actor, or the board changed")
        case .boardRemoved:
            print("The .kanban/ folder went away")
        }
    }
}
```

- The stream gets the changes from a file watcher on the folder. Thus it
  gives the changes of a session of this process, of a different process (for
  example the `sah` tools), and of each other writer of the log files.
- `tasksChanged` and `tasksRemoved` give the ULID text of each task, the same
  as `BoardSnapshot.Task.id`. A change of a comment gives the id of its task.
  Read the board again to get the new values.
- After `boardRemoved`, the stream continues. When a new `.kanban/` folder
  comes, the stream gives `boardChanged`, and `tasksChanged` with the id of
  each task.
- The stream writes only when it merges the iCloud conflict versions of a log
  file. A board in iCloud Drive gets these versions when two Macs write the
  same log. The stream writes the merged log under the board lock, the same
  as a session. A board with no conflict version gets no lock and no write.
- The stream ends only when you cancel the task that reads it, or when the
  host closes. The file watcher then stops. Thus you must cancel the task
  when you do not need the changes of the folder any more:

```swift
follower.cancel()
```

### 7. The layout of `.kanban/`

The first mutation makes the `.kanban/` directory in the folder of the board.
Each node has its own log file. Each line of a log file is one event of that
node:

```text
.kanban/
  board.jsonl               # the events of the board node
  columns/<slug>.jsonl      # one log for each column
  actors/<slug>.jsonl       # one log for each actor
  tags/<id>.jsonl           # one log for each tag
  tasks/<ULID>.jsonl        # one log for each task
  comments/<ULID>.jsonl     # one log for each comment
  .gitattributes            # *.jsonl merge=union
  .gitignore                # .lock
  .lock                     # the write lock
```

- The logs are the only data on disk. There is no cache.
- In a git repo, add the `.kanban/` directory to git. The `.gitattributes`
  file sets the built-in `union` merge driver for each log. Thus, when two
  branches change the same node, a merge keeps the lines of the two branches.
- The `.gitignore` file keeps the lock file out of git.
- A write only appends lines. The one exception is `emptyTrash`: it appends the
  `purged` record of the removed nodes to `board.jsonl`, and then removes their
  log files.

See plan.md §5.2 for the full design.

## Filters

Each list takes one `filter` (plan.md §6.3). The same filter selects the tasks
of a list and the updates of the change feed.

The tasks that have the tag `bug` and the assignee `alice`:

```graphql
{ board { tasks(filter: "#bug && @alice") { items { id title } nextCursor } } }
```

The five newest changes that have a column update:

```graphql
{ board { history(filter: "type:column", first: 5) { items { txn ops updates { id kind } } nextCursor } } }
```

The changes that have an update of one node:

```graphql
{ board { history(filter: "^01jabcd") { items { txn actor { name } updates { fields { name before after } } } } } }
```

A subscription to the updates of the tasks that have the tag `bug`, and to the
updates of each comment. `KanbanGraph.subscribe` runs a subscription. The
`graphql` tool does not run a subscription.

```graphql
subscription { changes(filter: "#bug || type:comment") { txn ops updates { id type kind } } }
```

A search takes the same syntax in `query`:

```graphql
{ board { searchTasks(query: "login #bug") { items { task { id title } } nextCursor unknownKeys } } }
```

The tasks that a plain word or a phrase of the query finds come first, the best
match first. The other tasks of the result follow, the newest `updated` first.
So a query with no plain word and no phrase, for example `#bug`, gives the
newest updated task first.

A search page also gives `rows`, one row of the unified search for each item in
the same order: the shared `SearchRow { id noun title snippet matchedKeys }`
of FoundationModelsExtras, with the noun `task`: the singular noun of the noun
table of the tool. The search of the board asks for no snippet, so `snippet` is
always null. A host shows these rows in the section `task` of its one search.

The `tasks` fields (of the board, a column, an actor, and a tag),
`searchTasks`, `history`, `Task.timeline`, the `columns`, `actors`, `tags`, and
`virtualTags` of the board, `boards`, and `checkLinks` give a page of 10 items:
`items`, `nextCursor`, `unknownKeys`, and `total`, the count of the items of the
whole list that match the filter, on each page. `searchTasks` is different: its
`total` counts the tasks that match the query and the filter on the first page
only, and it is null on a later page, because a later page cannot count them
with no second search. `unknownKeys` holds the filter keys that no item of the
list has, sorted; it is empty unless a filtered first page is empty. For
`searchTasks`, a filter key is a key of a `key:value` term of the query or of
the filter. Each list page is the shared
page type of FoundationModelsExtras (`GraphQLPage.objectType(of:itemType:)`),
and the `TaskSearchPage` of `searchTasks` is its shared search page type
(`GraphQLPage.searchObjectType(of:itemType:noun:)`), with the `rows` of the
unified search. The lists of a task, for example `comments`, `tags`,
`dependsOn`, and `blockedBy`, are plain lists.
Give `first` for another size; there is no maximum, so a caller that needs the
whole list gives a larger `first` in one call. Give the `nextCursor` of a page
as `after` to get the next page. `tasks` (also of a column, an actor, and a tag)
gives a `TaskPage`, `history` a `ChangePage`, `Task.timeline` a
`TimelineEntryPage`, `columns` a `ColumnPage`, `actors` an `ActorPage`, `tags` a
`TagPage`, `virtualTags` a `VirtualTagPage`, `boards` a `BoardPage`, and
`checkLinks` a `LinkCheckPage`. The columns come in board order (by `order`,
then by id), the actors and the tags in the order of their ids, the virtual
tags in a fixed order, the boards in the order of the board key and then of the
path, and the links in the order of the board, the task, the field, and the
target. A cursor that is not a cursor of the list, also a cursor
of another list or of another filter, gives `INVALID_CURSOR`, and a `first`
below 1 gives `INVALID_PAGE_SIZE`. A `searchTasks` cursor opens only the search
of the board, the query, and the filter that made it. A list of tasks reads
`first` and `after` before the filter.

`tasks`, `task`, and `searchTasks` are also root fields, with the names of the
catalog contract of the noun `task`. Each one takes `board` (a board key, a repo
directory name, a path, or a board URI) and gives the same result as the field
of that board. No `board` reads the current board:

```graphql
{ tasks(filter: "#bug") { items { id title } nextCursor } }
```

`trashTask(input: { id })` moves a task to the Trash, and
`trashTasks(input: { ids })` does the same for a list. `restoreTask` and
`restoreTasks` put the tasks back. A column,
a comment, a tag, and an actor have `trash<Noun>` and `restore<Noun>` too. Only
an empty column can go to the Trash. The `trashedAt` field of each node gives the
time when the node went to the Trash.

`emptyTrash(input: { ids, board })` removes the tasks and the comments in the
Trash of one board for good, and gives `EmptyTrashPayload { count ids }`. The
`input` is required, and each of its fields is optional. Its type is
`EmptyTrashTasksInput`, the name `EmptyTrash<Nouns>Input` of the unified
namespace, so a document with a variable writes
`mutation($input: EmptyTrashTasksInput!) { emptyTrash(input: $input) { count } }`. It cannot be undone:
`undoChange` never reverses it. With no `ids`, for example
`emptyTrash(input: {})`, it removes each task in the Trash with its comments,
and each comment in the Trash. With `ids`, it removes only
those tasks with their comments, and each one must be in the Trash, else it
gives `NOT_IN_TRASH` and writes nothing. `emptyTrash(input: { board })` empties
the Trash of that board. It never removes a column, a tag, or an actor: they
stay in the Trash, and `restoreColumn`, `restoreTag`, and `restoreActor` put
them back. An id of a column, a tag, or an actor in `ids` gives `NOT_PURGEABLE`,
and the call writes nothing. The `count` and the `ids` of the answer give only
the removed tasks and comments. The call is a transaction of its own: it
appends a `purged` record to `.kanban/board.jsonl`, and then removes the log
file of each removed node. For each node, the record holds its ref and the
transactions of its events. Each event of a removed node stays removed, also
when its log file comes back, for example by a merge or a sync from a second
Mac. `KanbanHost.purgedFiles(inFolder:)` gives such a log file. The `removed`
of its change lists the removed ids, and a feed with a filter keeps a removed
id when its id and its type match, for example `type:task`.

A dependency on a task in the Trash never blocks a task: `dependsOn` lists it,
with `trashedAt` set, and `blockedBy` does not. A dependency on a task that
`emptyTrash` removed is in `unresolvedDependsOn`, and it does not block either.

`FoundationModelsMetadataRegistry` reads each filter and each query. Its
[`QUERY.md`](https://github.com/swissarmyhammer/FoundationModelsMetadataRegistry/blob/main/QUERY.md)
is the one definition of the syntax. These are the facts of a board:

- The key `type` is the node type: `type:task`, `type:column`, `type:tag`,
  `type:actor`, `type:comment`, or `type:board`.
- The id of a node is its URI, its ULID, its short id, or its slug. The slug of
  a task title is also an id, for example `^fix-login-bug`. A title slug
  matches each task with that slug.
- `#tag` compares a tag by the one tag rule of `FoundationModelsExtras`
  (`TagKey`): letter case does not count, and a space, a `-` and a `_` are the
  same, so `#bug-fix` finds `Bug Fix`. Each other character stays, so `c++`,
  `c#` and `c` are three tags. A `#tag` marker in a body follows `TagMarker` of
  `FoundationModelsExtras`: it ends at the next space, and the characters
  `. , ; : ! ? ) ] } " '` at its end are not part of the tag.
- The id of a tag is the key of its name, with each character other than
  `a-z`, `0-9` and `-` percent-encoded: the tag `c++` has the id `c%2B%2B`, in
  its URI and in its file name. One key gives one id, so one key has one tag.
  `addTag` with an id whose key is not the key of its name gives
  `INVALID_SLUG`, and a name of a virtual tag gives `INVALID_TAG_NAME`. A name
  is not an id: `c%23` names the tag with the key `c%23`, and never the tag
  `C#` with the id `c%23`. An id names a tag only in the
  stored form `tag/<id>` or in the tag URI: the tag with that exact id, else
  the tag of the key of the decoded id. Thus `tag/c%23` names the tag `C#`
  by its id, and `tag/C%23` names it by the key of the decoded id.
- A task refers to its column, its assignees, its tags, its comments, and the
  tasks that it depends on. Thus `@alice` gives the tasks of `alice`, `@todo`
  or `column:todo` the tasks of a column, and `@fix-login-bug` the tasks that
  depend on that task.
- A task in the Trash shows only with `is:trashed`, for example
  `tasks(filter: "is:trashed")`, which lists the Trash in pages. The registry
  gives this default (`not:trashed`). Each list of tasks has one order: the
  tasks in the Trash that the filter keeps come first, the newest trash id
  first (`Trash.isNewer` of FoundationModelsExtras); then the live tasks come in
  board order. The cursor keeps this order across the pages. A filter that is
  empty or only white space is no filter, in each list, `nextTask`, `history`,
  `changes`, `Change.updates`, and the `filter` of `searchTasks`.
  The `trashID` of a node is the id of the event that moved it to the Trash. A
  task in the Trash has the virtual tag `TRASHED`. The change feed also shows
  the move to the Trash of each task that the filter selects.
- The Trash is a list, not a search. The search index has only the live tasks,
  and a `searchTasks` query or filter that names `trashed` gives
  `INVALID_QUERY` with the text "The Trash is a list: use list tasks with
  is:trashed."
- A query or a filter that does not parse gives `INVALID_QUERY`, with the code,
  the text, and the place (`start` and `end`) of the registry.
- A person can still be typing the end of a query. Thus, at the end only, the
  query ignores these:
  - an operator with no term after it: `#bug &&`, `#bug ||` and `#bug !` are
    `#bug`;
  - the word `and`, `or` or `not` after a term with a sigil or a key, or after a
    group: `#bug or` is `#bug`. After a plain word it is a plain word:
    `login or` has two words;
  - a key of the syntax with no value (`after:`, `before:`, `created:`,
    `updated:`, `is:`, `not:`): `#bug after:` is `#bug`;
  - a `(` with nothing after it: `#bug (` is `#bug`.

  Then each `(` that is still open at the end closes: `(#bug` is `(#bug)`. Each
  other problem at the end is still an error: a `)` with no `(` (`#bug )`), a
  wrong date (`#bug after:soon`), a range that ends before it starts, and a
  query of which nothing is left (`||`). In the middle of a query, an operator
  `&&`, `||` or `!` with no term after it, an empty group, and a key of the
  syntax with no value are errors: `(#bug &&)`, `() #bug`, `after: #bug`.
- The column, the assignees, and the tags of a task also give the keys
  `<noun>.id` (the full id) and `<noun>.name` (the name), for example
  `column.name:"In Progress"`, `actor.id:<id>`, and `tag.name:bug`.
- `tasks`, `nextTask`, `history`, and `changes` test each item, so the text of
  an item must have each plain word. `searchTasks` ranks, and a plain word of
  its `query` only ranks there. Thus they can give different tasks for a query
  with a plain word. The `filter` of `searchTasks` is a test, the same as the
  filter of `tasks`.
- A filter matches as you type (the rule of the registry): when the last term
  of a filter is a plain word, and no "not" holds it, that word also matches
  the start of a word. Thus `tes` finds `Write the tests`, but `tes #bug` does
  not, because `tes` is then not the last term. Each other word, a word in a
  phrase, and each term with a key or a sigil match only the whole word or
  value.
- `history` and `changes` take no `type`, `node`, `actor`, or `derived`
  argument. To get the author of a change, read `actor` of the `Change`.

## Run the tests

A package boundary separates the two test suites:

- `swift test` runs the unit suite. The unit tests need no model and no
  network.
- `swift test --package-path IntegrationTests` runs the integration suite in
  the nested [`IntegrationTests`](IntegrationTests) package. These tests use
  real external systems, for example a real git repo. The suite has no model
  test: a model reaches the board through the `graphql` tool of a host, and
  the host tests that tool.

The package structure selects the suite. No environment variable changes it.
The root `Package.swift` declares one test target, the unit suite, so a root
`swift test` cannot run an integration test. The integration target is only in
the nested package. CI runs the two suites through the shared `swift-ci`
workflow (see [`.github/workflows/ci.yml`](.github/workflows/ci.yml)).

The nested package commits its own `Package.resolved`, with the same pins as
the root `Package.resolved`. When you change the root pins, copy them to
`IntegrationTests/Package.resolved`.

## Known build warnings

A clean `swift build --build-tests` shows three kinds of warnings. These
warnings are known, and the build check accepts them:

1. The SwiftPM warning
   `warning: missing creator for mutated node: (.../mlx-swift_Cmlx.bundle/Contents/MacOS)`.
2. The `-Wc++17-extensions` warnings from the Metal sources in
   `.build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal/`.
3. The warnings of the headers of `swift-libgit2` 1.9.7 in
   `.build/checkouts/swift-libgit2/include/git2/`:
   `warning: import of C++ module 'libgit2' appears within extern "C" language linkage specification`
   (at `buffer.h:10`, `oid.h:10`, `oid.h:11`, `types.h:69`, and `types.h:70`),
   and the same warning for `'_DarwinFoundation2.sys_types'` (at `types.h:34`):
   six warnings in a fresh build on 2026-12-09.

The first two warnings come from a dependency chain:
`FoundationModelsMetadataRegistry` → `FoundationModelsExtras` → `mlx-swift`.
The `searchTasks` query uses `FoundationModelsMetadataRegistry`.

The third warning comes from the headers of `swift-libgit2`: each header puts
its `#include` lines inside `GIT_BEGIN_DECL` (`extern "C" {`). Clang gives the
warning when a Swift module that builds with C++ interoperability imports the
`libgit2` module: the test target of this package, and the targets of
`FoundationModelsMultitool` and `FoundationModelsCodeContext`, which build with
C++ interoperability because they reach the C++ modules of
`FoundationModelsRouter`. The library target of this package builds with no
C++ interoperability, so it gives no such warning.

The root package cannot fix these warnings. SwiftPM does not let a root
package set the build settings of the targets of a dependency. Also, the
registry has no product without the MLX dependency, and the test target must
build with C++ interoperability. The fix must come from the dependency chain,
from `swift-libgit2`, or from SwiftPM.

These three warnings are the only accepted warnings. A warning from the
sources of this package, or a different warning from a dependency, still
fails the build check.
