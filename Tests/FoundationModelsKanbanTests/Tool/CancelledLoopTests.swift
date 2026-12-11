import Foundation
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests that each loop of a call over a list of the call, over a board, or over a list of boards has a cancellation
/// point (divergence.md §58, card ^d6y9p5z).
///
/// As in ``CancelledDocumentTests``, no test reads a clock. A test of a loop counts the points of one call two times:
/// with a list or a board of one size, and with one more item. The difference is the number of the loops over the
/// items: a loop with no point adds nothing.
@Suite("KanbanGraph: each loop of a call has a cancellation point", .watcherBudget, .timeLimit(.minutes(1)))
struct CancelledLoopTests {
    /// The number of tasks that the test of the purge adds to the task of the board.
    static let addedTaskCount = 2

    /// The number of the items of the first count of a loop test. The second count has one item more.
    static let firstSize = 1

    /// The functions of the two loops of the listing of the boards: the loop that makes the board object of each view,
    /// and the loop that makes the read view of each board.
    static let listingFunctions = ["boards(context:arguments:)", "listedViews(enabled:)"]

    /// A mutation document that removes each task of the Trash for good.
    static let emptyEachTask = "mutation { emptyTrash(input: {}) { count } }"

    /// A query that counts the tasks of the board that are in the Trash.
    static let trashedTasks = #"{ tasks(filter: "is:trashed") { total } }"#

    // MARK: - Helpers

    /// Adds tasks to a board, one document for each task, and gives their ids.
    ///
    /// - Parameters:
    ///   - count: The number of tasks.
    ///   - graph: The engine.
    /// - Returns: The full URI of each new task.
    static func addTasks(_ count: Int, on graph: KanbanGraph) async throws -> [String] {
        var ids: [String] = []
        for index in 0..<count {
            ids.append(try await CrossRepoFixture.addTask(with: "", on: graph))
            try #require(ids.count == index + 1)
        }
        return ids
    }

    /// Runs one document, and expects a response with no error.
    ///
    /// - Parameters:
    ///   - document: The document.
    ///   - variables: The values of the variables of the document.
    ///   - graph: The engine.
    /// - Returns: The response JSON text.
    @discardableResult
    static func runWithNoErrors(
        _ document: String,
        variables: [String: Map] = [:],
        on graph: KanbanGraph
    ) async throws -> String {
        let response = try await graph.execute(
            query: document, variables: variables, operationName: nil, viewer: TestCaller.person)
        try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        return response
    }

    /// Counts the tasks of the board that are in the Trash.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The number of the tasks.
    static func trashedCount(on graph: KanbanGraph) async throws -> Int {
        let response = try await runWithNoErrors(trashedTasks, on: graph)
        let page = try KanbanGraphTests.object(named: "tasks", in: response)
        return try #require(page["total"] as? Int, "\(response)")
    }

    // MARK: - The purge

    @Test(
        "A cancel in the purge loop of emptyTrash purges nothing, also for the whole Trash",
        arguments: PurgeCall.allCases)
    func cancelInThePurgeLoopPurgesNothing(_ call: PurgeCall) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        _ = try await Self.addTasks(Self.addedTaskCount, on: graph)
        let ids = try await CancelledDocumentTests.taskIDs(on: graph, observedBy: probe)
        let variables = ["ids": CancelledDocumentTests.list(of: ids)]
        try await Self.runWithNoErrors(
            "mutation($ids: [ID!]!) { trashTasks(input: { ids: $ids }) { id } }", variables: variables, on: graph)
        // The point of the cancel is the point of the last task of the loop that makes the purge records.
        let stopAt = 1 + call.loops * ids.count
        let response = try await CancelledDocumentTests.run(
            call.document, variables: call == .named ? variables : [:], cancellingAtPoint: stopAt, on: graph,
            observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0], "\(response)")
        #expect(probe.pointCount == stopAt)
        #expect(try await Self.trashedCount(on: graph) == ids.count)
        await graph.close()
    }

    @Test(
        "A cancel after the last point of emptyTrash purges all, and the field after it gives CANCELLED",
        arguments: PurgeCall.allCases)
    func cancelAfterThePurgeLoopPurgesAll(_ call: PurgeCall) async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        _ = try await Self.addTasks(Self.addedTaskCount, on: graph)
        let ids = try await CancelledDocumentTests.taskIDs(on: graph, observedBy: probe)
        let variables = ["ids": CancelledDocumentTests.list(of: ids)]
        try await Self.runWithNoErrors(
            "mutation($ids: [ID!]!) { trashTasks(input: { ids: $ids }) { id } }", variables: variables, on: graph)
        let titles = try await DirectDoorGateTests.titles(on: graph)
        // The last point of the purge is the point of the last task of the loop that makes the purge records. The
        // point after it is the start of the field after the purge.
        let lastPurgePoint = 1 + call.loops * ids.count
        let response = try await CancelledDocumentTests.run(
            call.documentWithALaterField, variables: call == .named ? variables : [:],
            cancellingAtPoint: lastPurgePoint + 1, on: graph, observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [1], "\(response)")
        #expect(probe.pointCount == lastPurgePoint + 1)
        #expect(try await Self.trashedCount(on: graph) == 0)
        #expect(try await DirectDoorGateTests.titles(on: graph) == titles)
        await graph.close()
    }

    // MARK: - The loops over the items of one board

    @Test("Each loop over the items of a board has one cancellation point for each item", arguments: BoardLoop.allCases)
    func eachItemOfABoardLoopHasAPoint(_ loop: BoardLoop) async throws {
        let one = try await Self.pointCount(of: loop, size: Self.firstSize)
        let two = try await Self.pointCount(of: loop, size: Self.firstSize + 1)

        #expect(two - one == loop.loops, "points: \(one), \(two)")
    }

    /// Counts the cancellation points of one call on a new board with some number of items.
    ///
    /// - Parameters:
    ///   - loop: The call.
    ///   - size: The number of items.
    /// - Returns: The number of the points.
    static func pointCount(of loop: BoardLoop, size: Int) async throws -> Int {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let kept = try #require(try await CancelledDocumentTests.taskIDs(on: graph, observedBy: probe).first)
        let call = try await loop.prepare(size: size, keeping: kept, on: graph)
        let response = try await CancelledDocumentTests.run(
            call.document, variables: call.variables, cancellingAtPoint: .max, on: graph, observedBy: probe)
        let points = probe.pointCount
        try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        await graph.close()
        return points
    }

    // MARK: - The loops over the boards of a call

    @Test(
        "A second board of a list of boards adds one cancellation point for each loop over the boards and their items",
        arguments: SourcesCall.allCases)
    func eachBoardOfAListHasAPoint(_ call: SourcesCall) async throws {
        let fixture = try await CollectBoardsTests.makeFixture()
        let probe = CancelAtPointProbe()
        let graph = try CancelledRunTests.makeGraph(at: fixture.target, reportingTo: probe)
        var points: [Int] = []
        for count in [Self.firstSize, Self.firstSize + 1] {
            let response = try await CancelledDocumentTests.run(
                call.document,
                variables: ["boards": CancelledDocumentTests.list(of: Array(fixture.sourcePaths.prefix(count)))],
                cancellingAtPoint: .max,
                on: graph,
                observedBy: probe)
            try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
            points.append(probe.pointCount)
        }
        let secondLog = EventLog(repositoryAt: fixture.second.folder)
        let secondFiles = try secondLog.nodeFileSignatures().keys.filter { ref in ref != .board }.count

        #expect(points[1] - points[0] == call.loops(ofNodeFiles: secondFiles))
        await graph.close()
    }

    @Test("A cancel stops the search of the folders that calls reached by a path")
    func cancelStopsTheSearchOfTheKnownFolders() async throws {
        let fixture = try await CollectBoardsTests.makeFixture()
        let graph = try CancelledRunTests.makeGraph(at: fixture.target)
        // The ref by path makes the folder of the first board known to the host.
        try await Self.runWithNoErrors(
            "query($boards: [String!]!) { checkLinks(boards: $boards) { total } }",
            variables: ["boards": CancelledDocumentTests.list(of: [fixture.first.folder.path])], on: graph)
        // No board has this key, so only the loop over the known folders can see the cancel.
        let key = try CrossRepoFixture.keyText(of: "https://example.com/acme/none.git")

        await #expect(throws: BoardKeyError.cancelled) {
            try await CancelledCall.run {
                try await graph.host.pathCopy(namedBy: key)
            }
        }
        await graph.close()
    }

    @Test("A second related board adds one cancellation point for each loop over the boards of the listing")
    func eachBoardOfTheListingHasAPoint() async throws {
        let two = try await CrossRepoFixture.SideBySide.make()
        let three = try await CrossRepoFixture.ThreeRepos.make(
            toolsNamed: "tools", origin: "https://example.com/acme/tools.git")
        var points: [Int] = []
        var loops: [[Int]] = []
        for root in [two.app, three.app] {
            let probe = CancelAtPointProbe()
            let graph = try CancelledRunTests.makeGraph(at: root, reportingTo: probe)
            let response = try await CancelledDocumentTests.run(
                "{ boards { total } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
            try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
            points.append(probe.pointCount)
            loops.append(Self.listingFunctions.map { function in probe.pointCountInLastRun(of: function) })
            await graph.close()
        }

        // The loop that makes the read view of each board, and the loop that makes the board object of each view.
        #expect(points[1] - points[0] == 2)
        // Each of the two loops gets the point: an other loop with a point does not give the same numbers.
        #expect(zip(loops[1], loops[0]).map(-) == Array(repeating: 1, count: Self.listingFunctions.count))
    }
}

/// An `emptyTrash` call, and the number of its loops over the tasks of the Trash.
enum PurgeCall: CaseIterable, Sendable {
    /// `emptyTrash` with the id of each task.
    case named

    /// `emptyTrash` with no id: the whole Trash.
    case whole

    /// The document of the call.
    var document: String {
        switch self {
        case .named: "mutation($ids: [ID!]!) { emptyTrash(input: { ids: $ids }) { count } }"
        case .whole: CancelledLoopTests.emptyEachTask
        }
    }

    /// The document of the call with one more field after the purge: a cancel at the start of that field comes after
    /// the last point of the purge.
    var documentWithALaterField: String {
        let later = #"later: addTask(input: { title: "later" }) { title }"#
        return switch self {
        case .named: "mutation($ids: [ID!]!) { emptyTrash(input: { ids: $ids }) { count } \(later) }"
        case .whole: "mutation { emptyTrash(input: {}) { count } \(later) }"
        }
    }

    /// The number of loops over the tasks, the last of which is the loop that makes the purge records.
    var loops: Int {
        switch self {
        // The refs that name no task, the lookup of the tasks, the tasks that are live, the comments of each task, and
        // the purge records.
        case .named: 5
        // The comments of each task, and the purge records.
        case .whole: 2
        }
    }
}

/// A call whose loops go over the items of one board or of one list of the call, and the number of those loops.
enum BoardLoop: CaseIterable, Sendable {
    case tasks, nextTask, searchTasks, history, emptyHistoryPage, timeline, emptyTrash, bodyTags, untagBodyTags, removeDependencies,
        newDependencies, copyTags, undoTrash, moveColumn, purgedHistory, columnCounts, taskItems,
        taskComments

    /// The document that the test measures, and the values of its variables.
    struct Call {
        /// The document.
        let document: String

        /// The values of the variables.
        var variables: [String: Map] = [:]
    }

    /// The number of loops over the items in the call.
    var loops: Int {
        switch self {
        // The tasks of the board.
        case .tasks, .nextTask, .searchTasks: 1
        // For each added task: its transaction, its change that the filter tests, and the two node updates of that
        // change.
        case .history: 4
        // The loops of ``history``, and then, for the keys that the filter names, each change again and each of its
        // two node updates.
        case .emptyHistoryPage: 7
        // The comments of the task.
        case .timeline: 1
        // The comments of each task, and the purge records.
        case .emptyTrash: 2
        // The new tags of the body.
        case .bodyTags: 1
        // The names that the field removes, and the markers of the body.
        case .untagBodyTags: 2
        // The dependencies that go, the markers of each in the body, and the stored edges that the patch removes.
        case .removeDependencies: 3
        // The refs of the input, and the warnings of the dependencies.
        case .newDependencies: 2
        // The tags of the task that the field copies.
        case .copyTags: 1
        // The inverses (two times: the references of other boards, and the field), the bodies that the inverses
        // change, the later transactions, the inverse patches, and the cycle checks.
        case .undoTrash: 6
        // The columns, twice: the search for the columns that keep their orders (`keptIndices`), and the new order of
        // each column. The patches of the move are one for the moved column, whatever the size.
        case .moveColumn: 2
        // The purged id of the purge change that the filter tests (`ChangeFilter.applied`). The purge removed the
        // events of each task, so the history has no other change of them.
        case .purgedHistory: 1
        // The count of the tasks of each column, and the count of its ready tasks: each one reads each task of the
        // board.
        case .columnCounts: 2
        // The item of each task in the page.
        case .taskItems: 1
        // The same, and the start of `Task.comments` for each task: the search for the comments of a task reads each
        // node of the board.
        case .taskComments: 2
        }
    }

    /// Writes the items of the call to a board, and gives the call.
    ///
    /// - Parameters:
    ///   - size: The number of items.
    ///   - kept: The id of the task of the board.
    ///   - graph: The engine.
    /// - Returns: The call.
    func prepare(size: Int, keeping kept: String, on graph: KanbanGraph) async throws -> Call {
        let task: [String: Map] = ["task": .string(kept)]
        let names = (0..<size).map { index in "t\(index)" }
        let markers = names.map { name in "#\(name)" }.joined(separator: " ")
        switch self {
        case .tasks:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(document: "{ tasks { total } }")
        case .nextTask:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(document: "{ board { nextTask { title } } }")
        case .searchTasks:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(document: #"{ searchTasks(query: "kept") { total } }"#)
        case .history:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(document: "{ board { history { total } } }")
        case .emptyHistoryPage:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(document: ##"{ board { history(filter: "#none") { total } } }"##)
        case .timeline:
            for _ in 0..<size {
                try await CancelledLoopTests.runWithNoErrors(
                    "mutation { \(CommentTests.addComment(to: kept)) }", on: graph)
            }
            return Call(
                document: "query($task: ID!) { board { task(id: $task) { timeline { total } } } }", variables: task)
        case .emptyTrash:
            let ids = try await CancelledLoopTests.addTasks(size, on: graph)
            try await Self.trash(ids, on: graph)
            return Call(document: CancelledLoopTests.emptyEachTask)
        case .bodyTags:
            return Call(document: #"mutation { addTask(input: { title: "x", body: "\#(markers)" }) { title } }"#)
        case .untagBodyTags:
            try await CancelledLoopTests.runWithNoErrors(
                #"mutation($task: ID!) { updateTask(input: { id: $task, body: "\#(markers)" }) { title } }"#,
                variables: task, on: graph)
            return Call(
                document:
                    "mutation($task: ID!, $names: [String!]!) { untagTask(input: { id: $task, tags: $names }) { title } }",
                variables: ["task": .string(kept), "names": CancelledDocumentTests.list(of: names)])
        case .removeDependencies:
            let ids = try await CancelledLoopTests.addTasks(size, on: graph)
            try await CancelledLoopTests.runWithNoErrors(
                "mutation($task: ID!, $ids: [ID!]!) { updateTask(input: { id: $task, dependsOn: $ids }) { title } }",
                variables: ["task": .string(kept), "ids": CancelledDocumentTests.list(of: ids)], on: graph)
            return Call(
                document: "mutation($task: ID!) { updateTask(input: { id: $task, dependsOn: [] }) { title } }",
                variables: task)
        case .newDependencies:
            let ids = try await CancelledLoopTests.addTasks(size, on: graph)
            return Call(
                document: #"mutation($ids: [ID!]!) { addTask(input: { title: "x", dependsOn: $ids }) { title } }"#,
                variables: ["ids": CancelledDocumentTests.list(of: ids)])
        case .copyTags:
            try await CancelledLoopTests.runWithNoErrors(
                "mutation($task: ID!, $names: [String!]!) { updateTask(input: { id: $task, addTags: $names }) "
                    + "{ title } }",
                variables: ["task": .string(kept), "names": CancelledDocumentTests.list(of: names)], on: graph)
            return Call(document: "mutation($task: ID!) { copyTask(input: { id: $task }) { title } }", variables: task)
        case .undoTrash:
            let ids = try await CancelledLoopTests.addTasks(size, on: graph)
            try await Self.trash(ids, on: graph)
            return Call(document: "mutation { undoChange(input: {}) { txn } }")
        case .moveColumn:
            for name in names {
                try await CancelledLoopTests.runWithNoErrors(
                    #"mutation { addColumn(input: { name: "\#(name)" }) { id } }"#, on: graph)
            }
            let last = try #require(names.last)
            return Call(
                document: #"mutation { moveColumn(input: { id: "todo", after: "\#(last)" }) { id } }"#)
        case .taskItems, .taskComments:
            _ = try await CancelledLoopTests.addTasks(size, on: graph)
            let selection = self == .taskItems ? "id" : "comments { id }"
            return Call(document: "{ tasks { items { \(selection) } } }")
        case .columnCounts:
            for name in names {
                try await CancelledLoopTests.runWithNoErrors(
                    #"mutation { addColumn(input: { name: "\#(name)" }) { id } }"#, on: graph)
            }
            return Call(document: "{ board { columns { items { taskCount readyCount } } } }")
        case .purgedHistory:
            let ids = try await CancelledLoopTests.addTasks(size, on: graph)
            try await Self.trash(ids, on: graph)
            try await CancelledLoopTests.runWithNoErrors(CancelledLoopTests.emptyEachTask, on: graph)
            return Call(document: "{ board { history { total } } }")
        }
    }

    /// Moves tasks to the Trash with one `trashTasks` field.
    ///
    /// - Parameters:
    ///   - ids: The ids of the tasks.
    ///   - graph: The engine.
    private static func trash(_ ids: [String], on graph: KanbanGraph) async throws {
        try await CancelledLoopTests.runWithNoErrors(
            "mutation($ids: [ID!]!) { trashTasks(input: { ids: $ids }) { id } }",
            variables: ["ids": CancelledDocumentTests.list(of: ids)], on: graph)
    }
}

/// A call with a list of boards, and the number of the loops that a second board of the list adds.
enum SourcesCall: CaseIterable, Sendable {
    case checkLinks, repairLinks, collectBoards

    /// The document of the call.
    var document: String {
        switch self {
        case .checkLinks: "query($boards: [String!]!) { checkLinks(boards: $boards) { total } }"
        case .repairLinks:
            "mutation($boards: [String!]!) { repairLinks(input: { boards: $boards, dryRun: true }) { field } }"
        case .collectBoards:
            "mutation($boards: [String!]!) { collectBoards(input: { sources: $boards, dryRun: true }) { dryRun } }"
        }
    }

    /// Gives the number of the points that the second board of the list adds. The first run of each call asks for the
    /// boards and is discarded, so a loop of that run counts too.
    ///
    /// - Parameter files: The number of node log files of the second board.
    /// - Returns: The number of the points.
    func loops(ofNodeFiles files: Int) -> Int {
        switch self {
        // The ref in each of the two runs, the board, its one task, and the one link of that task.
        case .checkLinks, .repairLinks: 5
        // In each of the two runs: the ref, the read of the board, and each node file that it reads. In the run that
        // ends: each node that the merge adds, the source that the target records, the source in the report, the task
        // and its link of the collected board, and each node that the two sources share. The second board is then no
        // other reachable board, which takes away one board and one task.
        case .collectBoards: 3 * files + 6
        }
    }
}
