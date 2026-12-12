---
assignees:
- claude-code
comments:
- actor: claude-code
  id: 01m98cbcsgv9jp5y8kvvc3kye1
  text: |-
    Copy of the Kanban rows of the third audit of the coordinator (redundant operations, 2026-12-07, read at 582baa8). Rule (contract, TestudoApp f4ce1e0e): each change of one field of an item is an edit with that field and has no operation of its own; a unique operation stays.

    | # | Operation or field | Core operation that covers it | Audit recommendation | Check by this session |
    |---|---|---|---|---|
    | K1 | `renameTag` | `updateTag` with `name` | REMOVE | Verified: `updateTag` with a new slug calls the same `renameTag` function of the working copy (`TagMutations.swift`), also for a merge. Only the input names differ (`from`, `to` against `id`, `name`). |
    | K2 | `completeTask` | `moveTask` or `updateTask` with the terminal column | NOT SURE | The caller must know the terminal column. |
    | K3 | `Board.nextTask(filter:)` | `tasks(filter:)` with `#READY` and `first: 1` | NOT SURE | `#READY` is a tag in a filter (SKILL.md, Filters). The result is the same task. |
    | K4 | `assignTask`, `unassignTask` | `updateTask` with `assignees` | KEEP | A change of one value with no read of the list. |
    | K5 | `tagTask`, `untagTask` | `updateTask` with `tags` | KEEP | The same; `untagTask` also removes the `#markers` of the body. |
    | K6 | the field `column` of `UpdateTaskInput` | `moveTask` with no place | NOT SURE | |
    | K7 | `deleteTasks` (now `removeTasks`), `undeleteTasks`, `moveTasks` | none | KEEP | One transaction for a list. |
    | K8 | `Board.summary` | `tasks(filter:) { totalCount }` | NOT SURE | `totalCount` goes away with `TaskPage` (card 2). |
    | K9 | `initBoard` on a board that exists | `updateBoard` | NOT SURE | The text: "On a board that exists, it changes only the given fields that differ, and adds no column." |
    | K10 | `moveColumn` | none | KEEP | |
    | K11 | `addChecklistItem`, `updateChecklistItem`, `deleteChecklistItem` | `updateTask` with the body | KEEP | |

    Unique in the endpoint (audit): `rejectTask`, `copyTask`, `undoChange`, `redoChange`, `checkLinks`, `repairLinks`, `collectBoards`, `translateFilter` (`translateFilter` goes away by a later decision of the user).
  timestamp: 2026-12-07T13:51:03.472182+00:00
- actor: claude-code
  id: 01m9ncvekvtt5nr1nvfkcctxjm
  text: |-
    ### closed (2026-12-12)
    This card only records facts of two audits; it asks for no code. The part about the verbs of the tool (the op strings, the marks, the operation facts per operation) existed to feed rule checks per operation: it is OBSOLETE, because Extras removed operation facts and appParameters (Extras fb7a866) and Kanban removed its field marks and facts (main 9f30ee7a, card ^rvt0rq1). The part about the pages of 10 stays as a record only: `Board.tasks` default 10, `Board.history` and `Task.timeline` default 20 (two defaultPageSize constants, 10 and 20), no maximum anywhere; it is the input of card ^b1bzgpy (the tool surface), not work of its own. Decision on facts relayed by the coordinator (swissarmyhammer-4e).
  timestamp: 2026-12-12T15:09:57.243284+00:00
position_column: done
position_ordinal: ffff9e80
title: Audit facts for the task operations of the catalog contract and the pages of 10
---
This card keeps the facts of two audits of the coordinator (2026-12-07), because the source files are in a temporary folder. The design of the task operations and of the pages of 10 uses these facts. Contract: TestudoApp `features/catalog-contract.md` (98b9e0e7 line 5, 83eb5bfb the search section).

## Audit of the verbs and GraphQL (Kanban at 508ac54)

How the tool gives its verbs:

- The model tool is `KanbanTool`, a `GraphQLEndpointTool` with the name `kanban` (`Sources/FoundationModelsKanban/Tool/KanbanTool.swift:16`). Its arguments are one GraphQL document, its variables and the operation name (`Tool/KanbanArguments.swift:17-28`). `call` sends the document to `graph.execute(...)` (`KanbanTool.swift:147-158`); `graph` is the `KanbanGraph` actor, which is the `kanban` endpoint (`Tool/KanbanGraph.swift:31`).
- The package has no `@Operation`, no `OperationDescribing` and no op string.
- The op string `run kanban` is in FoundationModelsACPAgent: `KanbanOperationTool` wraps `KanbanTool` and declares one `OperationDescriptor` (`Sources/FoundationModelsACPAgentKanban/KanbanOperationTool.swift:18`, `:73-80`).
- The catalog operations `list tasks`, `show task`, `search tasks`, `add task`, `edit task` and `remove task` are not on `origin/main` of FoundationModelsKanban or of FoundationModelsACPAgent. The contract (decision of 2026-12-07) requires them.

| Op string | Read or write | GraphQL field | Parameters | Result | Mark | Path:line |
|---|---|---|---|---|---|---|
| `run kanban` | no mark (so write) | Each root query and mutation of the `kanban` endpoint: the tool runs the document on the endpoint itself. | Tool `query` (required), `variables`, the operation name; no aliases. | The same `{data, errors}` JSON. Two differences: the tool sends `viewer: nil`, so it reaches each board (`KanbanTool.swift:142`, `:155`); a subscription gives `SUBSCRIPTION_NOT_IN_TOOL` (`KanbanTool.swift:11-12`). | OK by construction | FoundationModelsACPAgent `Sources/FoundationModelsACPAgentKanban/KanbanOperationTool.swift:18` |
| `list tasks` | not in the tool | `Board.tasks(filter:first:after:)` (`GraphQL/Schema.swift:1090`); a field of `Board`, not a root field. | - | A connection (`edges`, `nodes`, `pageInfo`, `totalCount`; `Schema.swift:1203-1206`), not `items` and `nextCursor`. | absent from the tool | `Schema.swift:1090` |
| `show task` | not in the tool | `Board.task` (`Schema.swift:1086`), `Query.node` (`Schema.swift:1030`) | - | - | absent from the tool | `Schema.swift:1086` |
| `search tasks` | not in the tool | `Board.searchTasks(query:filter:first:after:)` (`Schema.swift:1101-1105`) | The field has an extra argument `filter`. | Page with `items`, `nextCursor`, `unknownKeys` (`Schema.swift:1226-1228`). | absent from the tool | `Schema.swift:1101` |
| `add task` | not in the tool | `Mutation.addTask(input:)` (`GraphQL/TaskMutations.swift:11`) | - | - | absent from the tool | `TaskMutations.swift:11` |
| `edit task` | not in the tool | `Mutation.updateTask(input:)` (`TaskMutations.swift:15`) | - | - | absent from the tool | `TaskMutations.swift:15` |
| `remove task` | not in the tool | `Mutation.deleteTask(input:)` (`GraphQL/TaskOperationMutations.swift:30`) | - | - | absent from the tool. DIFFERENT name: the canonical field is `deleteTask`; the contract has `remove<Noun>` as the field and `delete<Noun>` as the alias. | `TaskOperationMutations.swift:30` |

The root fields of the `kanban` endpoint (none has a tool operation of its own; all but the subscription are available through `run kanban`):

- Query (`Schema.swift:1025-1055`): `board`, `node`, `nodes`, `boards`, `checkLinks`, `cursor`, `translateFilter`, `viewer`.
- Fields of `Board` (`Schema.swift:1086-1118`): `task`, `column`, `actor`, `tag`, `tasks`, `nextTask`, `searchTasks`, `summary`, `virtualTags`, `path`, `history`, `cursor`. The name rules move a root call into `board { ... }` (`GraphQL/KanbanNameRules.swift:12`).
- Mutation (42 names): `initBoard`, `updateBoard`, `addColumn`, `updateColumn`, `deleteColumn`, `undeleteColumn`, `moveColumn`, `addActor`, `updateActor`, `deleteActor`, `undeleteActor`, `addTask`, `updateTask`, `moveTask`, `copyTask`, `completeTask`, `assignTask`, `unassignTask`, `tagTask`, `untagTask`, `deleteTask`, `undeleteTask`, `moveTasks`, `deleteTasks`, `undeleteTasks`, `rejectTask`, `addChecklistItem`, `updateChecklistItem`, `deleteChecklistItem`, `addComment`, `updateComment`, `deleteComment`, `undeleteComment`, `addTag`, `updateTag`, `deleteTag`, `undeleteTag`, `renameTag`, `undoChange`, `redoChange`, `repairLinks`, `collectBoards`.
- Subscription: `changes(after:board:filter:)` (`Observe/ChangeSubscription.swift:78-84`). The tool refuses it.

Conformance: `Tests/` has no call of `GraphQLCatalogConformance` and no `NounAliasTable` for `task`. It has one call of `GraphQLEndpointConformance.problems` (`Tests/FoundationModelsKanbanTests/GraphQL/EndpointConventionTests.swift:123`).

Not read by the audit: each `addMutation` block; the input types field by field; the full `FieldAliases.swift`, `QueryResolvers.swift` and `SchemaDescription*.swift`. Not sure if each contract alias of `task` resolves (`showTask`, `getTask`, `listTasks`, `allTasks`, `createTask`, `editTask`, `removeTask`). Two `defaultPageSize` constants, 10 and 20 (`Schema.swift:697`, `:731`).

## Audit of the pages (Kanban at 508ac54)

| Field | Default count | Maximum | Size and cursor parameters (aliases) | Result form | Cursor kind | List changes between two pages | Bad cursor / bad count | Path:line |
|---|---|---|---|---|---|---|---|---|
| `Board.tasks(filter:first:after:)` | 10 (`TasksArguments.defaultPageSize`) | None | `first` (`topK`, `limit`, `pageSize`, `count`, `size`); `after` (`cursor`) | Relay connection `TaskConnection`: `edges{node cursor}`, `nodes`, `pageInfo{hasNextPage endCursor}`, `totalCount`. No `items`, no `nextCursor`. | Id of the last task (a short id also works). No order value. | Starts after the cursor task in the present list. A cursor task that left the list gives an error. | Cursor: `NOT_FOUND`, or `AMBIGUOUS_ID`. Not `INVALID_CURSOR`. Count: no error; 0 or less gives no task. | `GraphQL/Schema.swift:697,1090-1096,1202-1220`; `GraphQL/QueryResolvers.swift:482-503`; `GraphQL/FieldAliases.swift:51,285` |
| `Board.searchTasks(query:filter:first:after:)` | Required. | None | `first` (the same five aliases); `after` (`cursor`); `query` (`text`, `q`) | `TaskSearchPage` with `items` (`TaskHit{task}`), `nextCursor`, `unknownKeys` | Opaque registry cursor | See the registry. A hit whose task is not in the view is dropped. | `INVALID_CURSOR` / `INVALID_TASK` | `GraphQL/Schema.swift:713-725,1101-1107,1225-1230`; `GraphQL/QueryResolvers.swift:453-465`; `Search/TaskSearch.swift:61-83` |
| `Board.history(filter:since:first:)` | 20 (`HistoryArguments.defaultPageSize`) | None | `first` (the same five aliases). No cursor. `since` is a transaction id. | Plain list `[Change]`, newest first | None | Always the newest `first` changes after `since`. A caller cannot get the older changes that the count cut. | Bad `since`: no error. Count: no error. | `GraphQL/Schema.swift:729-742,1111-1117`; `Undo/History.swift:44-56,120-127` |
| `Task.timeline(first:after:)` | 20 | None | `first` (the same five aliases); `after` (`cursor`) | Plain list `[TimelineEntry]`. Each entry has `cursor`. No `nextCursor`. | Keyset: `<txn>:<place in the txn>` | Newest first; a new entry moves nothing in an older page. | Cursor: never an error. Count: no error. | `Undo/TaskTimeline.swift:40-85,321-346`; `GraphQL/Schema.swift:1183-1188` |
| `Column.tasks(filter:)`, `Actor.tasks`, `Tag.tasks` | Each item | None | None | Plain list `[Task]` | None | - | - | `GraphQL/Schema.swift:1127,1309-1314`; `GraphQL/QueryResolvers.swift:533` |
| `Board.columns`, `Board.actors`, `Board.tags`, `Board.virtualTags` | Each item | None | None | Plain list | None | - | - | `GraphQL/Schema.swift:1083-1085,1109` |
| `Query.boards(enabled:)` | Each item | None | None | Plain list `[Board]` | None | - | - | `GraphQL/Schema.swift:805,1038` |
| `Query.checkLinks(boards:)` | Each item | None | None | Plain list | None | - | - | `GraphQL/CheckLinksField.swift:20` |

Other Kanban facts of the page audit:
- Kanban adds the aliases `topK`, `pageSize`, `count` and `size` for `first`. No other package has them. The session operations and Kanban write their own aliases of `first` and `after`; Skills, Agents and Rules use the shared table of Extras.
- Fields of ONE item (not a list by the rule): `Task.comments`, `Task.assignees`, `Task.tags`, `Task.dependsOn`, `Task.blockedBy`, `Task.unresolvedDependsOn`, `Task.virtualTags`, `Board.names`, `Actor.aliases`, `Change.updates`.
- A read by key: `Query.nodes(ids:)`. One value: `Board.nextTask`.
- Open questions of the audit: are `Column.tasks`, `Actor.tasks` and `Tag.tasks` lists of the noun `task` or fields of ONE item; are the result lists of the mutations lists by the rule. Not read: the result lists of the mutations, `translateFilter`, the `Observe/` change feed.

#design #contract