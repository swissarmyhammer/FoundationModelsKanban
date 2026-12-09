import Foundation
import FoundationModels
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the `FoundationModels` tool: each test calls the tool with `GeneratedContent` arguments and compares the
/// JSON output (plan.md §7.1, §7.2, §11 "Tool test").
///
/// Each test uses the fixture repo of ``KanbanGraphTests``: one board, one terminal column, and one task.
@Suite("KanbanTool: calls with GeneratedContent arguments", .watcherBudget)
struct KanbanToolTests {
    /// The selection of a page of the tasks whose size is the variable `first`.
    static let pageSelection = """
        { board { tasks(first: $first) { items { title } } } }
        """

    /// A page of the tasks whose size is the required variable `first`.
    static let requiredPageQuery = "query($first: Int!) \(pageSelection)"

    /// The same page, whose variable `first` has the default value 0.
    static let defaultPageQuery = "query($first: Int = 0) \(pageSelection)"

    /// The `variables` of ``requiredPageQuery`` as a JSON object: a page of zero tasks. A page size of 0 is not valid,
    /// so the error shows that the variable reached the document.
    static let pageVariables = #"{"first": 0}"#

    /// The error codes of the response to a page of zero tasks on the fixture board.
    static let zeroPageCodes = ["INVALID_PAGE_SIZE"]

    /// The `variables` JSON values that hold ``pageVariables``: an object, a JSON string, and JSON in a code fence.
    static let variablesForms = [
        pageVariables,
        #""{\"first\": 0}""#,
        #""```json\n{\"first\": 0}\n```""#,
    ]

    /// The selection set of each subscription of the tests.
    static let subscriptionSelection = "{ changes { txn } }"

    /// A subscription document. The tool does not run it.
    static let subscription = "subscription \(subscriptionSelection)"

    /// The name of the subscription of ``querySubscriptionDocument``.
    static let subscriptionName = "Changes"

    /// A document with two named operations: the board-name query and a subscription.
    static let querySubscriptionDocument = """
        query \(KanbanArgumentsTests.operationName) \(KanbanGraphTests.nameQuery) \
        subscription \(subscriptionName) \(subscriptionSelection)
        """

    /// The message of the GraphQL engine for a document with two or more operations and no operation name.
    static let operationNameRequired = "Must provide operation name if query contains multiple operations."

    /// The query that the hint of SUBSCRIPTION_NOT_IN_TOOL names, to read the changes again (EXTRAS-9 rule 10).
    static let historyQuery = "board { history(since: <txn>) }"

    /// Each document and `operationName` that selects a subscription. `nil` leaves out the key. No name and a blank
    /// name select the one operation of the document.
    static let subscriptionCalls: [(document: String, operationName: String?)] =
        [(subscription, nil), (querySubscriptionDocument, subscriptionName)]
        + KanbanArgumentsTests.blankOperationNames.map { blank in (subscription, blank) }

    /// Each document and `operationName` that selects the board-name query: the one operation with each blank name,
    /// and the query of ``querySubscriptionDocument`` by its name.
    static let nameQueryCalls: [(document: String, operationName: String)] =
        KanbanArgumentsTests.blankOperationNames.map { blank in (KanbanGraphTests.nameQuery, blank) }
        + [(querySubscriptionDocument, KanbanArgumentsTests.operationName)]

    // MARK: - Helpers

    /// Makes a tool over a test engine for a repo.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: The tool.
    static func makeTool(inRepoAt root: URL) throws -> KanbanTool {
        KanbanTool(graph: try KanbanGraphTests.makeGraph(at: root))
    }

    /// Calls the tool on the fixture repo with arguments as JSON text.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - variables: The JSON value of `variables`, or `nil` to leave out the key.
    ///   - operationName: The text of `operationName`, or `nil` to leave out the key.
    /// - Returns: The output of the tool: the GraphQL response JSON.
    static func call(
        query document: String,
        variables: String?,
        operationName: String? = nil
    ) async throws -> String {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        return try await call(
            try makeTool(inRepoAt: directory.url),
            query: document,
            variables: variables,
            operationName: operationName
        )
    }

    /// Calls a tool with arguments as JSON text.
    ///
    /// - Parameters:
    ///   - tool: The tool.
    ///   - document: The GraphQL document.
    ///   - variables: The JSON value of `variables`, or `nil` to leave out the key.
    ///   - operationName: The text of `operationName`, or `nil` to leave out the key.
    /// - Returns: The output of the tool: the GraphQL response JSON.
    static func call(
        _ tool: KanbanTool,
        query document: String,
        variables: String?,
        operationName: String? = nil
    ) async throws -> String {
        let json = try KanbanArgumentsTests.argumentsJSON(
            query: document,
            variables: variables,
            operationName: operationName
        )
        return try await tool.call(arguments: KanbanArguments(GeneratedContent(json: json)))
    }

    /// Reads the one error of a response that holds only errors.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The code, the message, and the correction (`extensions.correction`) of the error.
    static func onlyError(of response: String) throws -> (code: String?, message: String?, correction: String?) {
        let object = try KanbanGraphTests.object(of: response)
        #expect(object["data"] == nil)
        let errors = try #require(object["errors"] as? [[String: Any]])
        let error = try #require(errors.first)
        #expect(errors.count == 1)
        let extensions = error["extensions"] as? [String: Any]
        return (extensions?["code"] as? String, error["message"] as? String, extensions?["correction"] as? String)
    }

    // MARK: - Tests

    /// The depth of the groups of ``deepFilters``: far more groups than a recursive parser can read on the stack.
    static let deepGroupCount = 10_000

    /// A filter with ``deepGroupCount`` groups in groups around one tag, and the same filter with no `)`.
    static let deepFilters = [
        String(repeating: "(", count: deepGroupCount) + "#bug" + String(repeating: ")", count: deepGroupCount),
        String(repeating: "(", count: deepGroupCount) + "#bug",
    ]

    @Test(
        "A filter with 10,000 groups in groups gives data or INVALID_QUERY through the tool, and the process stays",
        arguments: deepFilters
    )
    func deepFilterGivesResultOrError(filter: String) async throws {
        let document = """
            { board { tasks(filter: "\(filter)") { items { id } } \
            searchTasks(query: "task", filter: "\(filter)", first: 5) { items { task { id } } } } }
            """
        let response = try await Self.call(query: document, variables: nil)
        let object = try KanbanGraphTests.object(of: response)
        let board = (object["data"] as? [String: Any])?["board"] as? [String: Any]
        let errors = object["errors"] as? [[String: Any]] ?? []
        let codes = errors.compactMap { error in (error["extensions"] as? [String: Any])?["code"] as? String }
        if errors.isEmpty {
            #expect(board?["tasks"] is [String: Any], "\(response.prefix(500))")
            #expect(board?["searchTasks"] is [String: Any], "\(response.prefix(500))")
        } else {
            #expect(codes == ["INVALID_QUERY", "INVALID_QUERY"], "\(response.prefix(500))")
        }
    }

    @Test("The tool has the name kanban")
    func name() throws {
        #expect(try Self.makeTool(inRepoAt: TemporaryDirectory().url).name == "kanban")
    }

    @Test(
        "variables as an object, a JSON string, and JSON in a code fence reach the document",
        arguments: variablesForms
    )
    func variablesReachDocument(variables: String) async throws {
        let response = try await Self.call(query: Self.requiredPageQuery, variables: variables)
        #expect(try NameRewriteTests.errorCodes(of: response) == Self.zeroPageCodes, "\(response)")
    }

    @Test(
        "variables as null, as an empty string, and as no key give the same result",
        arguments: KanbanArgumentsTests.noVariableForms
    )
    func noVariables(variables: String?) async throws {
        let response = try await Self.call(query: Self.defaultPageQuery, variables: variables)
        #expect(try NameRewriteTests.errorCodes(of: response) == Self.zeroPageCodes, "\(response)")
    }

    @Test("A string that is not a JSON object gives INVALID_VARIABLES with the two correct forms")
    func invalidVariables() async throws {
        let response = try await Self.call(query: Self.requiredPageQuery, variables: #""[0]""#)
        let error = try Self.onlyError(of: response)
        #expect(error.code == "INVALID_VARIABLES")
        #expect(error.message == GraphQLToolkitError.invalidVariables(received: "text that holds a list").message)
    }

    @Test(
        "A selected subscription gives SUBSCRIPTION_NOT_IN_TOOL with a correction that names the history query",
        arguments: subscriptionCalls
    )
    func subscriptionNotInTool(document: String, operationName: String?) async throws {
        let response = try await Self.call(query: document, variables: nil, operationName: operationName)
        let error = try Self.onlyError(of: response)
        #expect(error.code == "SUBSCRIPTION_NOT_IN_TOOL")
        #expect(error.message == GraphQLToolkitError.subscriptionNotInTool(hint: KanbanTool.subscriptionHint).message)
        #expect(error.correction?.contains(Self.historyQuery) == true)
    }

    @Test(
        "A blank operation name runs the one operation, and a name selects the query of a mixed document",
        arguments: nameQueryCalls
    )
    func operationNameSelectsQuery(document: String, operationName: String) async throws {
        let response = try await Self.call(query: document, variables: nil, operationName: operationName)
        #expect(response == KanbanGraphTests.nameResponse)
    }

    @Test("A query and a subscription with no operation name give the operation-name error with its code")
    func mixedDocumentNeedsOperationName() async throws {
        let response = try await Self.call(query: Self.querySubscriptionDocument, variables: nil)
        let error = try Self.onlyError(of: response)
        #expect(error.code == "GRAPHQL_VALIDATION_FAILED")
        let expected = GraphQLToolkitError.graphQLValidationFailed(detail: Self.operationNameRequired)
        #expect(error.message == expected.message)
    }

    @Test("The example query of the description runs and returns data")
    func exampleQueryRuns() async throws {
        #expect(try Self.makeTool(inRepoAt: TemporaryDirectory().url).description.contains(KanbanTool.exampleQuery))
        let response = try await Self.call(query: KanbanTool.exampleQuery, variables: nil)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        #expect(board["name"] as? String == KanbanGraphTests.boardName)
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil)
    }

    @Test("The description tells that dependsOn takes the full kanban:// URI of a task on a different board")
    func descriptionNamesTheCrossBoardURI() throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains("dependsOn"))
        #expect(description.contains(SchemaDescriptionTests.uriScheme))
    }

    @Test("The description tells that a call that writes gives its txn in extensions.txn for undoChange (§19)")
    func descriptionNamesTheResponseTransaction() throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains("extensions.txn"))
    }

    @Test("The description tells that a ref can be the stored local form type/id (divergence.md R18)")
    func descriptionNamesTheStoredLocalForm() throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains(KanbanTool.storedLocalRefExample))
    }

    @Test("The description tells that a task ref can be a title slug (Q25, C3)")
    func descriptionNamesTheTitleSlug() throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains(KanbanTool.titleSlugRefExample))
        #expect(description.contains(SchemaDescriptionTests.titleSlugName))
    }

    @Test("The column trigger example of the description runs, and writes the trigger and next of the column (§22)")
    func columnTriggerExampleRuns() async throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains(KanbanTool.columnTriggerExample))
        let response = try await Self.call(query: KanbanTool.columnTriggerExample, variables: nil)
        let column = #"{"next":false,"trigger":"\#(KanbanTool.columnTriggerSkill)"}"#
        #expect(KanbanGraphTests.withoutTransaction(response) == #"{"data":{"updateColumn":\#(column)}}"#)
    }

    @Test("The timeline example of the description runs, and gives the move and the title of the add of the task")
    func timelineExampleRuns() async throws {
        let description = try Self.makeTool(inRepoAt: TemporaryDirectory().url).description
        #expect(description.contains(KanbanTool.timelineExample))
        let response = try await Self.call(query: KanbanTool.timelineExample, variables: nil)
        let at = KanbanGraphTests.time.rfc3339
        let todo = #"{"name":"\#(KanbanGraphTests.todoName)"}"#
        let move = #"{"at":"\#(at)","field":null,"from":null,"kind":"MOVE","to":\#(todo)}"#
        let title = #"{"after":"\#(KanbanGraphTests.taskTitle)","before":null,"name":"title"}"#
        let field = #"{"at":"\#(at)","field":\#(title),"from":null,"kind":"FIELD","to":null}"#
        let timeline = #"{"items":[\#(move),\#(field)],"nextCursor":null}"#
        #expect(response == #"{"data":{"board":{"tasks":{"items":[{"timeline":\#(timeline)}]}}}}"#)
    }

    @Test("The history example of the description runs, and its filter keeps only the task updates")
    func historyExampleRuns() async throws {
        #expect(try Self.makeTool(inRepoAt: TemporaryDirectory().url).description.contains(KanbanTool.historyExample))
        let response = try await Self.call(query: KanbanTool.historyExample, variables: nil)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["history"] as? [String: Any], "\(response)")
        let history = try #require(page["items"] as? [[String: Any]], "\(response)")
        let updates = history.flatMap { change in change["updates"] as? [[String: Any]] ?? [] }
        #expect(!updates.isEmpty)
        #expect(updates.allSatisfy { update in update["type"] as? String == NodeType.task.rawValue })
        #expect(try KanbanGraphTests.object(of: response)["errors"] == nil)
    }
}
