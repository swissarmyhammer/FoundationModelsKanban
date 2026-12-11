import Foundation
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the write phase of `repairLinks` and `collectBoards` with `dryRun` off, the loops over the boards that the
/// scan reaches, and the boards that `undoChange` searches (divergence.md §58, card ^d6y9p5z).
///
/// As in ``CancelledLoopTests``, no test reads a clock: the probe counts the cancellation points. A write is the points
/// that a real call has more than the same call with `dryRun` on. A cancel at the last point of a write comes after
/// the earlier patches of the call, so the board must stay as it was before the call (`runAtomically`).
@Suite("KanbanGraph: the write phase of a call has cancellation points", .watcherBudget, .timeLimit(.minutes(2)))
struct CancelledWriteTests {
    /// The number of boards that a `repairLinks` write changes in the tests: the board of the call.
    static let repairedBoardCount = 1

    /// The number of runs of a call that writes a link to a board that the first run did not load. The engine reads
    /// the graph after the write, finds the key of that board, loads the board, and runs the call again
    /// (`CommitSession.runReading`). Each run has the points of a dry run, and the points of the write.
    static let runsOfAWrite = 2

    /// The number of the sources of the `collectBoards` fixture.
    static let sourceCount = 2

    /// The number of points that the other board of the fixture adds to a dry run with `reach`: the board in the
    /// scan, the board in the filter of the other boards, the board in the loop that reads its links, and its task.
    static let otherBoardPoints = 4

    /// The functions of the loops that the other board of the fixture adds one point to, in the order of the comment
    /// of ``otherBoardPoints``: the scan, the filter of the other boards, the loop over the links of a board, and the
    /// call that has `reach`.
    static let reachFunctions = [
        "reachableTargets()", "otherTargets(besides:)", "storedLinks(inBoard:)", "collectBoards(_:at:)",
    ]

    // MARK: - The loops of a write

    /// The points of the loops of a write phase in the last run of a call, one number for each function that has a
    /// loop of a write. A test compares the numbers, and not only their sum: a point that moved from one loop to
    /// another, or a loop that lost its point while an other loop got one, gives the same sum.
    struct WriteLoops: Equatable {
        /// The points of the merge of events into the working copy of the target (`merge(_:)`).
        let merged: Int

        /// The points of the loop over the sources that records them on the board (`addCollected(_:at:)`).
        let sources: Int

        /// The points of the loop over the boards of the write (`write(_:as:at:)`).
        let boards: Int

        /// The points of the loop over the tasks with a link (`rewrite(_:inBoard:at:)`).
        let tasks: Int

        /// The points of the loop over the links of a task (`rewrite(_:ofTask:inBoard:at:)`).
        let links: Int

        /// Reads the points of each loop in the last run of the probe.
        ///
        /// - Parameter probe: The observer of the engine, after a call.
        init(readingFrom probe: CancelAtPointProbe) {
            merged = probe.pointCountInLastRun(of: "merge(_:)")
            sources = probe.pointCountInLastRun(of: "addCollected(_:at:)")
            boards = probe.pointCountInLastRun(of: "write(_:as:at:)")
            tasks = probe.pointCountInLastRun(of: "rewrite(_:inBoard:at:)")
            links = probe.pointCountInLastRun(of: "rewrite(_:ofTask:inBoard:at:)")
        }

        /// Gives the points that this run has more than an other run of the same call.
        ///
        /// - Parameters:
        ///   - run: The points of the run of a real call.
        ///   - other: The points of the run of the same call with `dryRun` on, which also merges and records the
        ///     sources to make its report.
        /// - Returns: The difference of each loop.
        static func - (run: WriteLoops, other: WriteLoops) -> WriteLoops {
            WriteLoops(
                merged: run.merged - other.merged, sources: run.sources - other.sources,
                boards: run.boards - other.boards, tasks: run.tasks - other.tasks, links: run.links - other.links)
        }

        /// Makes the points that a call must have.
        init(merged: Int, sources: Int, boards: Int, tasks: Int, links: Int) {
            self.merged = merged
            self.sources = sources
            self.boards = boards
            self.tasks = tasks
            self.links = links
        }
    }

    // MARK: - repairLinks

    /// The result of one `repairLinks` call on a new board that has one link with an old board name.
    struct RepairRun {
        /// The number of cancellation points of the call.
        let points: Int

        /// The response JSON text.
        let response: String

        /// The number of links that a dry run after the call still rewrites.
        let remaining: Int

        /// The points of each loop of the write, in the last run of the call.
        let loops: WriteLoops
    }

    /// Gives the document of a `repairLinks` call on the current board.
    ///
    /// - Parameter dryRun: `true` for a call that writes nothing.
    /// - Returns: The document.
    static func repairDocument(dryRun: Bool) -> String {
        "mutation { repairLinks(input: { dryRun: \(dryRun) }) \(RepairLinksTests.repairSelection) }"
    }

    /// Runs `repairLinks` on a new board whose moved line has an old board name.
    ///
    /// - Parameters:
    ///   - dryRun: `true` for a call that writes nothing.
    ///   - point: The number of the cancellation point that cancels the call.
    /// - Returns: The result.
    static func repairRun(dryRun: Bool, cancellingAtPoint point: Int = .max) async throws -> RepairRun {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let first = try GitGraphFixture.makeGraph(at: repos.app)
        _ = try await CheckLinksTests.moveNewTaskToLib(on: first)
        await first.close()
        try await BoardIDTests.setNewRemote(ofRepoAt: repos.lib)
        let probe = CancelAtPointProbe()
        let graph = try CancelledRunTests.makeGraph(at: repos.app, reportingTo: probe)
        // A dry run first loads the related board. A call that must load a board runs again after the load, and the
        // points of the second run would count the write two times.
        _ = try await CancelledDocumentTests.run(
            Self.repairDocument(dryRun: true), cancellingAtPoint: .max, on: graph, observedBy: probe)
        let response = try await CancelledDocumentTests.run(
            Self.repairDocument(dryRun: dryRun), cancellingAtPoint: point, on: graph, observedBy: probe)
        let points = probe.pointCount
        let loops = WriteLoops(readingFrom: probe)
        let remaining = try await RepairLinksTests.repairs(with: "dryRun: true", on: graph).repairs
            .filter { repair in repair.newTarget != nil }.count
        await graph.close()
        withExtendedLifetime(repos.sandbox) {}
        return RepairRun(points: points, response: response, remaining: remaining, loops: loops)
    }

    /// Gives the links that a `repairLinks` or `collectBoards` response rewrites.
    ///
    /// - Parameters:
    ///   - key: The name of the field in the `data` object.
    ///   - response: The response JSON text.
    /// - Returns: The `node` of each link with a new target.
    static func rewrittenNodes(of key: String, in response: String) throws -> [String] {
        let data = try KanbanGraphTests.data(of: response)
        let list: [[String: Any]]
        if let direct = data[key] as? [[String: Any]] {
            list = direct
        } else {
            let object = try #require(data[key] as? [String: Any], "\(response)")
            list = try #require(object["repairs"] as? [[String: Any]], "\(response)")
        }
        return list.compactMap { link in link["newTarget"] is String ? link["node"] as? String : nil }
    }

    @Test("The write of repairLinks has one point for each board, each task with a link, and each rewritten link")
    func repairLinksWriteHasPoints() async throws {
        let dry = try await Self.repairRun(dryRun: true)
        let real = try await Self.repairRun(dryRun: false)
        let nodes = try Self.rewrittenNodes(of: MutationName.repairLinks, in: real.response)

        #expect(!nodes.isEmpty, "\(real.response)")
        let write = Self.repairedBoardCount + Set(nodes).count + nodes.count
        #expect(real.points == Self.runsOfAWrite * (dry.points + write), "points: \(dry.points), \(real.points)")
        // The points are in the loops of the write: a loop of an other function that has the same number of points
        // does not count.
        #expect(
            real.loops - dry.loops
                == WriteLoops(
                    merged: .zero, sources: .zero, boards: Self.repairedBoardCount, tasks: Set(nodes).count,
                    links: nodes.count))
        #expect(dry.remaining == nodes.count)
        #expect(real.remaining == 0)
    }

    @Test("A cancel at the last point of the write of repairLinks leaves the links as they were")
    func cancelAtTheLastPointOfTheRepairWriteWritesNothing() async throws {
        let dry = try await Self.repairRun(dryRun: true)
        let real = try await Self.repairRun(dryRun: false)
        let cut = try await Self.repairRun(dryRun: false, cancellingAtPoint: real.points)

        #expect(try CancelledDocumentTests.ranCounts(of: cut.response) == [0], "\(cut.response)")
        #expect(cut.points == real.points)
        #expect(cut.remaining == dry.remaining)
    }

    // MARK: - collectBoards

    /// The result of one `collectBoards` call on a new fixture.
    struct CollectRun {
        /// The number of cancellation points of the call.
        let points: Int

        /// The response JSON text.
        let response: String

        /// The number of nodes of the source boards, and the number of board events that the call merges.
        let nodeCount: Int

        /// `true` when the call merges events of the board logs of the sources.
        let hasBoardEvents: Bool

        /// `true` when the target has its `.kanban/` folder after the call.
        let targetHasBoard: Bool

        /// `true` when each source has its `.kanban/` folder after the call.
        let sourcesKeepBoards: Bool

        /// The number of `dependsOn` patches of the task of the other board, or `nil` for no other board.
        let otherLinkPatches: Int?

        /// The points of each loop of the write, in the last run of the call.
        let loops: WriteLoops
    }

    /// Runs `collectBoards` on a new fixture.
    ///
    /// - Parameters:
    ///   - dryRun: `true` for a call that writes nothing.
    ///   - other: `true` for a fixture with a board that is no source and no target, whose link names a source. The
    ///     call then has `reach`.
    ///   - point: The number of the cancellation point that cancels the call.
    /// - Returns: The result.
    static func collectRun(
        dryRun: Bool,
        withOtherBoard other: Bool = false,
        cancellingAtPoint point: Int = .max
    ) async throws -> CollectRun {
        let fixture = try await CollectBoardsTests.makeFixture()
        let otherBoard = other ? try await CollectBoardsTests.makeOtherBoard(in: fixture) : nil
        let sources = try fixture.sourcePaths.map { path in
            try CollectedSource.read(fromBoardAt: URL(fileURLWithPath: path), currentKey: nil)
        }
        let probe = CancelAtPointProbe()
        let graph = try CancelledRunTests.makeGraph(at: fixture.target, reportingTo: probe)
        let options = "dryRun: \(dryRun)" + (other ? " reach: true" : "")
        // A dry run first loads the boards. A call that must load a board runs again after the load, and the points of
        // the second run would count the write two times.
        let warmUp = CollectBoardsTests.collectField(
            of: fixture.sourcePaths, with: "dryRun: true" + (other ? " reach: true" : ""))
        _ = try await CancelledDocumentTests.run(
            "mutation { \(warmUp) }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        let field = CollectBoardsTests.collectField(of: fixture.sourcePaths, with: options)
        let response = try await CancelledDocumentTests.run(
            "mutation { \(field) }", cancellingAtPoint: point, on: graph, observedBy: probe)
        let points = probe.pointCount
        let loops = WriteLoops(readingFrom: probe)
        await graph.close()
        let manager = FileManager.default
        let hasBoard = { (folder: URL) in
            manager.fileExists(atPath: folder.appending(path: EventLog.directoryName).path)
        }
        let patches = try otherBoard.map { board in
            try CrossRepoWriteTests.events(ofTask: board.task, inRepoAt: board.folder)
                .compactMap { event in event.patch.add[PropertyName.dependsOn] }.count
        }
        withExtendedLifetime(fixture.sandbox) {}
        return CollectRun(
            points: points,
            response: response,
            nodeCount: Set(sources.flatMap(\.events).map(\.patch.node)).count,
            hasBoardEvents: !sources.flatMap(\.boardEvents).isEmpty,
            targetHasBoard: hasBoard(fixture.target),
            sourcesKeepBoards: [fixture.first.folder, fixture.second.folder].allSatisfy(hasBoard),
            otherLinkPatches: patches,
            loops: loops
        )
    }

    @Test("The write of collectBoards has one point for each merged node, source, task with a link, and repaired link")
    func collectBoardsWriteHasPoints() async throws {
        let dry = try await Self.collectRun(dryRun: true)
        let real = try await Self.collectRun(dryRun: false)
        let nodes = try Self.rewrittenNodes(of: MutationName.collectBoards, in: real.response)

        #expect(!nodes.isEmpty, "\(real.response)")
        // The write merges the nodes of the sources again, and the board lines (one node: the board), writes one
        // record for each source, and rewrites the repaired links of the target.
        let merged = real.nodeCount + (real.hasBoardEvents ? 1 : 0)
        let write = merged + Self.sourceCount + Set(nodes).count + nodes.count
        #expect(real.points == Self.runsOfAWrite * (dry.points + write), "points: \(dry.points), \(real.points)")
        // The dry run also merges and records the sources in a working copy, to make its report: the write is the
        // difference.
        #expect(
            real.loops - dry.loops
                == WriteLoops(
                    merged: merged, sources: Self.sourceCount, boards: .zero, tasks: Set(nodes).count,
                    links: nodes.count))
        #expect(dry.targetHasBoard == false && dry.sourcesKeepBoards)
        #expect(real.targetHasBoard && !real.sourcesKeepBoards)
    }

    @Test("A cancel at the last point of the write of collectBoards, after the writes of the target, leaves each board")
    func cancelAtTheLastPointOfTheCollectWriteWritesNothing() async throws {
        let real = try await Self.collectRun(dryRun: false, withOtherBoard: true)
        let cut = try await Self.collectRun(dryRun: false, withOtherBoard: true, cancellingAtPoint: real.points)

        // The last point of the call is in the write of the other board, after the patches of the target.
        #expect(try CancelledDocumentTests.ranCounts(of: cut.response) == [0], "\(cut.response)")
        #expect(cut.points == real.points)
        #expect(!cut.targetHasBoard && cut.sourcesKeepBoards)
        #expect(real.targetHasBoard && !real.sourcesKeepBoards)
        // The link of the other board is as it was: one patch when the call is cut, and one more when it is not.
        #expect(try #require(real.otherLinkPatches) == #require(cut.otherLinkPatches) + 1)
    }

    // MARK: - The boards that the scan reaches

    @Test("A board that the scan reaches adds one point for each loop over the reached boards, and for its tasks")
    func eachReachedBoardHasAPoint() async throws {
        let one = try await Self.collectReachRun(withOtherBoard: false)
        let two = try await Self.collectReachRun(withOtherBoard: true)

        #expect(two.points - one.points == Self.otherBoardPoints, "points: \(one.points), \(two.points)")
        // Each loop gets its own point: an other loop with a point does not give the same numbers.
        let added = zip(two.functionPoints, one.functionPoints).map { more, fewer in more - fewer }
        #expect(added == Array(repeating: 1, count: Self.reachFunctions.count))
    }

    /// The points of a run of `collectBoards` with `reach`.
    struct ReachRun {
        /// The number of points of the call.
        let points: Int

        /// The points of each function of ``CancelledWriteTests/reachFunctions`` in the last run of the call.
        let functionPoints: [Int]
    }

    /// Counts the points of a dry run of `collectBoards` with `reach`.
    ///
    /// - Parameter other: `true` for a fixture with a board that is no source and no target.
    /// - Returns: The points of the run.
    static func collectReachRun(withOtherBoard other: Bool) async throws -> ReachRun {
        let fixture = try await CollectBoardsTests.makeFixture()
        if other {
            _ = try await CollectBoardsTests.makeOtherBoard(in: fixture)
        }
        let probe = CancelAtPointProbe()
        let graph = try CancelledRunTests.makeGraph(at: fixture.target, reportingTo: probe)
        let field = CollectBoardsTests.collectField(of: fixture.sourcePaths, with: "dryRun: true reach: true")
        let response = try await CancelledDocumentTests.run(
            "mutation { \(field) }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        let run = ReachRun(
            points: probe.pointCount,
            functionPoints: Self.reachFunctions.map { function in probe.pointCountInLastRun(of: function) })
        await graph.close()
        withExtendedLifetime(fixture.sandbox) {}
        return run
    }

    // MARK: - The boards that undoChange searches

    /// The functions of the loops over the boards that a reverse call searches, and the number of points that each
    /// one has in one run, in the order of the fields of ``ReverseLoops``.
    struct ReverseLoops: Equatable {
        /// The points of the loop over the keys of the transaction: the board of the transaction, and each board that
        /// its events name.
        let keys: Int

        /// The points of the loops over the boards that hold the transaction, and over the loaded boards.
        let laterReferences: Int

        /// The points of the loops over the candidate copies of each key.
        let copies: Int

        /// The points of the loops over the loaded related boards (`BoardStore.loadedTargets`): one for each board in
        /// each of the two searches.
        let loaded: Int

        /// The points of the loops over the loaded copies of each key (`BoardStore.loadedTargets(withKey:)`).
        let loadedWithKey: Int
    }

    /// Runs a document as the model run that wrote the earlier calls of the board, and counts its points.
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - graph: The engine.
    ///   - probe: The observer of the engine. It starts the count again.
    /// - Returns: The response JSON text.
    static func runAsModel(
        _ document: String,
        on graph: KanbanGraph,
        observedBy probe: CancelAtPointProbe
    ) async throws -> String {
        probe.arm(atPoint: .max) {}
        return try await KanbanGraphTests.execute(document, on: graph)
    }

    /// Runs `undoChange` or `redoChange` on a board with one call that changed two tasks, and counts the points of the
    /// loops over the boards for the last run of the call. A call that must load a board runs more than one time, and
    /// each run but the last stops at its request for the board.
    ///
    /// - Parameters:
    ///   - acrossBoards: `true` when the call changes a task of a related board and a task of the board, else two
    ///     tasks of the board.
    ///   - redo: `true` for `redoChange` of the call that `undoChange` reversed, else `undoChange` of the call.
    /// - Returns: The points of the loops in the last run.
    static func reverseLoops(acrossBoards: Bool, redo: Bool) async throws -> ReverseLoops {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let probe = CancelAtPointProbe()
        let graph = try CancelledRunTests.makeGraph(at: repos.app, reportingTo: probe)
        // An older call that changed both boards: the host loads the related board.
        _ = try await CrossRepoUndoTests.addTaskToEachBoard(on: graph)
        if acrossBoards {
            _ = try await CrossRepoUndoTests.addTaskToEachBoard(on: graph)
        } else {
            let both = """
                mutation { a: addTask(input: { title: "a" }) { id } b: addTask(input: { title: "b" }) { id } }
                """
            let added = try await KanbanGraphTests.execute(both, on: graph)
            try #require(try DirectDoorGateTests.codes(of: added).isEmpty, "\(added)")
        }
        var response = try await Self.runAsModel(
            "mutation { undoChange(input: {}) { txn } }", on: graph, observedBy: probe)
        if redo {
            response = try await Self.runAsModel(
                "mutation { redoChange(input: {}) { txn } }", on: graph, observedBy: probe)
        }
        try #require(try DirectDoorGateTests.codes(of: response).isEmpty, "\(response)")
        let loops = [
            "boards(of:foundIn:among:)", "laterReferences(to:tombstonedIn:)", "copies(ofKey:holding:among:)",
            "loadedTargets", "loadedTargets(withKey:)",
        ]
        .map { function in probe.pointCountInLastRun(of: function) }
        await graph.close()
        withExtendedLifetime(repos.sandbox) {}
        return ReverseLoops(
            keys: loops[0], laterReferences: loops[1], copies: loops[2], loaded: loops[3], loadedWithKey: loops[4])
    }

    @Test(
        "undoChange and redoChange have one point for each key of the transaction, board that holds it, and copy",
        arguments: [false, true])
    func eachBoardOfATransactionHasAPoint(redo: Bool) async throws {
        let single = try await Self.reverseLoops(acrossBoards: false, redo: redo)
        let across = try await Self.reverseLoops(acrossBoards: true, redo: redo)

        // One key: the board. The loops over the boards that hold the transaction (one board) and over the loaded
        // boards (the board and the related board). One candidate copy and one loaded copy for the key. One loaded
        // related board in each of the two searches.
        #expect(
            single == ReverseLoops(keys: 1, laterReferences: 1 + 2, copies: 1, loaded: 1 + 1, loadedWithKey: 1))
        // A second key: the related board. The transaction has two boards, and the same two boards are loaded. One
        // candidate copy and one loaded copy for each key.
        #expect(
            across == ReverseLoops(keys: 2, laterReferences: 2 + 2, copies: 2, loaded: 1 + 1, loadedWithKey: 2))
    }
}
