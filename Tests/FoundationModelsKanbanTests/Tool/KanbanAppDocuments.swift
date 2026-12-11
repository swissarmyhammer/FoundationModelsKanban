import Foundation
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// The query documents and the subscription of the app of the board (KanbanViewKit 94441cad, `BoardDocuments`), as that
/// package sends them to the endpoint `kanban`. A copy: the app does not change when this package does. Each one is a
/// legitimate document that the ceilings of Extras must not refuse (divergence.md §49).
enum AppDocuments {
    /// The name of the root field of the board query.
    static let boardField = "board"

    /// The name of the root field of the change subscription.
    static let changesField = "changes"

    /// The name of the root field that gives the caller of a call.
    static let viewerField = "viewer"

    /// The selection of the viewer actor in ``board`` and ``boardCursor``.
    static let viewerSelection = "\(viewerField) { actor { id name } }"

        /// The name of the variable that holds a cursor.
    static let afterVariable = "after"

    /// The `board` query: the board with the first page of each of its lists.
    static let board =
      """
      query Board {
        \(viewerSelection)
        \(boardField) {
          id
          key
          name
          cursor
          virtualTags { items { \(virtualTagSelection) } nextCursor }
          actors { items { ...ActorFields } nextCursor }
          tags { items { ...TagFields } nextCursor }
          columns { items { \(columnWithTasksSelection) } nextCursor }
        }
      }

      """ + fragments + taskPageFragment

    /// The fields of a virtual tag.
    static let virtualTagSelection = "name color description"

    /// The fields of a column with the first page of its tasks.
    static let columnWithTasksSelection = "...ColumnFields tasks { ...TaskPageFields }"

    /// The query of the next page of the columns.
    static let boardColumns =
      listPageQuery(named: "BoardColumns", list: "columns", items: columnWithTasksSelection) + columnFragment
      + taskFragment + commentFragment + taskPageFragment

    /// The query of the next page of the actors.
    static let boardActors =
      listPageQuery(named: "BoardActors", list: "actors", items: "...ActorFields") + actorFragment

    /// The query of the next page of the tags.
    static let boardTags = listPageQuery(named: "BoardTags", list: "tags", items: "...TagFields") + tagFragment

    /// The query of the next page of the virtual tags.
    static let boardVirtualTags =
      listPageQuery(named: "BoardVirtualTags", list: "virtualTags", items: virtualTagSelection)

    /// Makes the query of the next page of one list of the board.
    ///
    /// - Parameters:
    ///   - operation: The name of the operation.
    ///   - list: The field of the list on the board.
    ///   - items: The selection of an item.
    /// - Returns: The document, with no fragment.
    static func listPageQuery(named operation: String, list: String, items: String) -> String {
      """
      query \(operation)($\(afterVariable): String) {
        \(boardField) {
          \(list)(after: $\(afterVariable)) { items { \(items) } nextCursor }
        }
      }

      """
    }

    /// The name of the variable of ``columnTasks`` that holds the id of the column.
    static let columnVariable = "column"

    /// The query of the page of the tasks of one column.
    static let columnTasks =
      """
      query ColumnTasks($\(columnVariable): ID!, $\(afterVariable): String) {
        \(boardField) {
          column(id: $\(columnVariable)) {
            tasks(after: $\(afterVariable)) { ...TaskPageFields }
          }
        }
      }

      """ + taskFragment + commentFragment + taskPageFragment

    /// The query of the change cursor of the board.
    static let boardCursor =
      """
      query BoardCursor {
        \(viewerSelection)
        \(boardField) { cursor }
      }
      """

    /// The name of the variable of ``taskTimeline`` that holds the id of the task.
    static let taskVariable = "task"

    /// The query of one page of the history of a task.
    static let taskTimeline =
      """
      query TaskTimeline($\(taskVariable): ID!, $\(afterVariable): String) {
        \(boardField) {
          task(id: $\(taskVariable)) {
            timeline(after: $\(afterVariable)) {
              items {
                cursor
                txn
                at
                actor { id }
                undone
                kind
                from { name }
                to { name }
                field { name }
                comment { body }
                commentUpdate
              }
              nextCursor
            }
          }
        }
      }
      """

    /// The name of the variable of ``taskIDs`` that holds the filter statement.
    static let filterVariable = "filter"

    /// The query of one page of the ids of the tasks that a filter matches.
    static let taskIDs =
      """
      query TaskIDs($\(filterVariable): String!, $\(afterVariable): String) {
        \(boardField) {
          tasks(filter: $\(filterVariable), after: $\(afterVariable)) {
            items { id }
            nextCursor
          }
        }
      }
      """

    /// The filter statement that selects the tasks in the Trash.
    static let trashFilter = "is:trashed"

    /// The query of one page of the tasks in the Trash.
    static let trashedTasks =
      """
      query TrashedTasks($\(afterVariable): String) {
        \(boardField) {
          tasks(filter: "\(trashFilter)", after: $\(afterVariable)) {
            items { ...TaskFields }
            nextCursor
          }
        }
      }

      """ + taskFragment

    /// The `changes` subscription.
    static let changes =
      """
      subscription Changes($\(afterVariable): String) {
        \(changesField)(after: $\(afterVariable)) {
          cursor
          txn
          at
          actor { id }
          updates {
            id
            type
            kind
            fields { name }
            node {
              ... on Board { id key name }
              ... on Column { ...ColumnFields }
              ... on Task { ...TaskFields }
              ... on Tag { ...TagFields }
              ... on Actor { ...ActorFields }
              ... on Comment { ...CommentFields }
            }
          }
          removed
        }
      }

      """ + fragments

    /// The fragments of the node types.
    static let fragments = columnFragment + taskFragment + actorFragment + tagFragment + commentFragment

    /// The fragment of the fields of a column.
    static let columnFragment =
      """
      fragment ColumnFields on Column {
        id
        name
        order
      }

      """

    /// The fragment of the fields of a task.
    static let taskFragment =
      """
      fragment TaskFields on Task {
        id
        shortId
        title
        body
        version
        column { id }
        ordinal
        assignees { id }
        tags { id }
        dependsOn { id trashedAt }
        blockedBy { id }
        ready
        virtualTags
        progress { total completed }
        comments { id }
        created
        updated
        started
        completed
        trashedAt
      }

      """

    /// The fragment of the fields of an actor.
    static let actorFragment =
      """
      fragment ActorFields on Actor {
        id
        name
        color
        avatar
      }

      """

    /// The fragment of the fields of a tag.
    static let tagFragment =
      """
      fragment TagFields on Tag {
        id
        name
        color
      }

      """

    /// The fragment of the fields of a comment.
    static let commentFragment =
      """
      fragment CommentFields on Comment {
        id
        shortId
        body
        task { id }
        author { id }
        created
        updated
      }

      """

    /// The fragment of a page of the tasks of a column, with the full comments of each task.
    static let taskPageFragment =
      """
      fragment TaskPageFields on TaskPage {
        items {
          ...TaskFields
          comments { ...CommentFields }
        }
        nextCursor
      }

      """
}

/// One call of the app of the board.
struct AppCall: Sendable, CustomTestStringConvertible {
    /// The name of the call.
    let testDescription: String

    /// The document.
    let document: String

    /// The values of the variables.
    var variables: [String: Map] = [:]
}

/// Tests that the documents of the app of the board run on the endpoint `kanban` with the ceilings of Extras
/// (divergence.md §49): none of them is refused as too large, not valid, or not executable. A call may have an error of
/// its own, for example a task that the board does not have.
@Suite("The documents of the app of the board are not refused", .watcherBudget)
struct KanbanAppDocumentTests {
    /// The codes of the refusal of a document.
    static let refusalCodes: Set = ["DOCUMENT_TOO_LARGE", "GRAPHQL_PARSE_FAILED", "GRAPHQL_VALIDATION_FAILED"]

    /// The queries of the app, with a value for each variable that it needs.
    static let queries = [
        AppCall(testDescription: "board", document: AppDocuments.board),
        AppCall(testDescription: "boardColumns", document: AppDocuments.boardColumns),
        AppCall(testDescription: "boardActors", document: AppDocuments.boardActors),
        AppCall(testDescription: "boardTags", document: AppDocuments.boardTags),
        AppCall(testDescription: "boardVirtualTags", document: AppDocuments.boardVirtualTags),
        AppCall(
            testDescription: "columnTasks", document: AppDocuments.columnTasks,
            variables: [AppDocuments.columnVariable: .string("todo")]),
        AppCall(testDescription: "boardCursor", document: AppDocuments.boardCursor),
        AppCall(
            testDescription: "taskTimeline", document: AppDocuments.taskTimeline,
            variables: [AppDocuments.taskVariable: .string("^aaaaaaa")]),
        AppCall(
            testDescription: "taskIDs", document: AppDocuments.taskIDs,
            variables: [AppDocuments.filterVariable: .string("")]),
        AppCall(testDescription: "trashedTasks", document: AppDocuments.trashedTasks),
    ]

    @Test("A query of the app runs with no refusal of its document", arguments: queries)
    func queryIsNotRefused(call: AppCall) async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let response = try await KanbanGraphTests.execute(call.document, variables: call.variables, on: graph)
        await graph.close()
        let codes = try CancelBoard.codes(of: response)
        #expect(Set(codes).isDisjoint(with: Self.refusalCodes), "\(response.prefix(500))")
    }

    @Test("The change subscription of the app starts with no refusal of its document")
    func changesStartsWithNoRefusal() async throws {
        let directory = try TemporaryDirectory()
        let graph = try ColumnActorTests.makeFixtureGraph(in: directory).graph
        let stream = try await graph.subscribe(
            query: AppDocuments.changes, variables: [:], operationName: nil)
        // A subscription that started has no response until a change, so the close ends the stream.
        await graph.close()
        var codes: [String] = []
        for try await response in stream {
            codes += try CancelBoard.codes(of: response)
        }
        #expect(Set(codes).isDisjoint(with: Self.refusalCodes), "\(codes)")
    }
}
