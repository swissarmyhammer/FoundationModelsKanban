import FolderWatch
import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// Tests a cancel of a call that reads the boards of other repos, or whose run the engine discards (divergence.md §58,
/// card ^d6y9p5z).
///
/// The suite reads the keys and the top folders from git, because a read of git in a cancelled task gives
/// ``BoardKeyError/cancelled``. As in ``CancelledDocumentTests``, the cancel is the number of a cancellation point.
@Suite("KanbanGraph: a cancel of a call that reads boards or runs again", .watcherBudget, .timeLimit(.minutes(1)))
struct CancelledRunTests {
    /// The name of a folder that a test adds to the scan place: a repo that no scan read.
    static let newRepoName = "new-repo"

    /// A mutation document whose last field has a cancellation point in its selection, after the last mutation field.
    static let addTasksWithTimeline = "mutation { "
        + (0..<CancelledDocumentTests.fieldCount - 1)
        .map { index in "a\(index): addTask(input: { title: \"t\(index)\" }) { title }" }
        .joined(separator: " ")
        + " last: addTask(input: { title: \"last\" }) { timeline { total } } }"

    /// The number of the point in the selection of the last field of ``addTasksWithTimeline``.
    static let afterLastField = CancelledDocumentTests.fieldCount + 1

    // MARK: - Helpers

    /// Makes an engine that reads the keys and the top folders from git.
    ///
    /// - Parameters:
    ///   - root: The working directory.
    ///   - probe: The observer of the engine, or `nil`.
    ///   - folderWatcher: The folder watcher of the engine.
    /// - Returns: The engine.
    static func makeGraph(
        at root: URL,
        reportingTo probe: CancelAtPointProbe? = nil,
        watchingWith folderWatcher: FolderWatcher = .testHosts
    ) throws -> KanbanGraph {
        try KanbanGraphTests.makeGraph(
            at: root,
            readingKeyWith: BoardKey.read(fromRepoAt:),
            findingTopWith: BoardKey.worktreeTop(of:),
            mintingFrom: GitGraphFixture.secondEngineIDs,
            reportingTo: probe,
            watchingWith: folderWatcher
        )
    }

    /// Makes two repos side by side, with a task in each, and the task of the current repo depends on the task of the
    /// related repo.
    ///
    /// - Returns: The repos.
    static func makeDependency() async throws -> CrossRepoFixture.SideBySide {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let lib = try GitGraphFixture.makeGraph(at: repos.lib)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        let app = try GitGraphFixture.makeGraph(at: repos.app)
        _ = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        await app.close()
        await lib.close()
        return repos
    }

    // MARK: - Boards that the call reads

    @Test("A cancelled call of a view with no board gives CANCELLED, and does not throw")
    func cancelledCallWithNoBoardGivesCancelled() async throws {
        let directory = try TemporaryDirectory()
        let graph = try Self.makeGraph(at: try KanbanGraphTests.makeEmptyRepo(in: directory))
        let response = try await CancelledCall.run {
            try await graph.execute(
                query: CancelledDocumentTests.addTasks, variables: [:], operationName: nil,
                viewer: TestCaller.person)
        }

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0])
        await graph.close()
    }

    @Test("A cancelled subscription start of a view with no board gives a stream with one CANCELLED response")
    func cancelledSubscriptionStartWithNoBoardGivesOneResponse() async throws {
        let directory = try TemporaryDirectory()
        let graph = try Self.makeGraph(at: try KanbanGraphTests.makeEmptyRepo(in: directory))
        let stream = try await CancelledCall.run {
            try await graph.subscribe(
                query: "subscription { changes { txn } }", variables: [:], operationName: nil,
                viewer: TestCaller.person)
        }

        let codes = try await stream
            .map { response in try DirectDoorGateTests.codes(of: response) }
            .reduce(into: [[String]]()) { all, codes in all.append(codes) }
        #expect(codes == [[CancelledDocumentTests.cancelledCode]])
        await graph.close()
    }

    @Test("A cancel during the load of a related board gives CANCELLED, and the call does not throw")
    func cancelDuringTheLoadOfARelatedBoardGivesCancelled() async throws {
        let repos = try await Self.makeDependency()
        let probe = CancelAtPointProbe()
        let graph = try Self.makeGraph(at: repos.app, reportingTo: probe)
        let response = try await CancelledDocumentTests.run(
            CancelledDocumentTests.addTasks, cancellingAtPoint: CancelAtPointProbe.callStart, on: graph,
            observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0])
        await graph.close()
    }

    // MARK: - The change round

    @Test("A subscriber gets the changes of the fields that ran when the change round must scan for boards")
    func changeRoundScansAfterACancel() async throws {
        let repos = try await Self.makeDependency()
        // The related repo goes away, so the dependency names a board that no scan finds. The scan place has no
        // watcher, so each read of that ref scans again, and the scan reads the key of a repo that is new.
        try FileManager.default.removeItem(at: repos.lib)
        let events = RefusingFolderEvents()
        events.refuseStreams(watching: repos.sandbox.root)
        let probe = CancelAtPointProbe()
        let graph = try Self.makeGraph(
            at: repos.app, reportingTo: probe, watchingWith: FolderWatcher(events: events))
        let stream = try await graph.subscribe(
            query: "subscription { changes { added } }", variables: [:], operationName: nil,
            viewer: TestCaller.person)
        let newRepo = repos.sandbox.root.appending(path: Self.newRepoName, directoryHint: .isDirectory)
        _ = try await CancelledDocumentTests.run(
            CancelledDocumentTests.addTasks,
            cancellingAtPoint: CancelledDocumentTests.ranCount + 1,
            on: graph,
            observedBy: probe,
            atCancel: {
                #expect(throws: Never.self) {
                    try FileManager.default.createDirectory(
                        at: newRepo.appending(path: BoardKey.gitDirectoryName), withIntermediateDirectories: true)
                }
            }
        )

        var feed = stream.makeAsyncIterator()
        let event = try #require(try await feed.next())
        let change = try KanbanGraphTests.object(named: "changes", in: event)
        let added = try #require(change["added"] as? [String], "\(event)")
        #expect(added.filter { id in id.contains("/task/") }.count == CancelledDocumentTests.ranCount, "\(event)")
        await graph.close()
    }

    // MARK: - After the last mutation field

    @Test("A cancel after the last mutation field keeps the changes of every field")
    func cancelAfterTheLastFieldKeepsEveryField() async throws {
        let directory = try TemporaryDirectory()
        let probe = CancelAtPointProbe()
        let graph = try await DirectDoorGateTests.makeBoard(in: directory, reportingTo: probe)
        let response = try await CancelledDocumentTests.run(
            Self.addTasksWithTimeline, cancellingAtPoint: Self.afterLastField, on: graph, observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [CancelledDocumentTests.fieldCount])
        #expect(
            try await DirectDoorGateTests.titles(on: graph).count == CancelledDocumentTests.fieldCount + 1)
        await graph.close()
    }

    @Test("A run that the engine discards for a changed log after the cancel commits nothing")
    func retryForAChangedLogAfterTheCancelCommitsNothing() async throws {
        let directory = try TemporaryDirectory()
        let (task, ids) = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let log = EventLog(repositoryAt: directory.url)
        let writer = Mutex(ids)
        let probe = CancelAtPointProbe()
        let graph = try KanbanGraphTests.makeGraph(at: directory.url, reportingTo: probe)
        let titles = try await DirectDoorGateTests.titles(on: graph)
        let response = try await CancelledDocumentTests.run(
            Self.addTasksWithTimeline,
            cancellingAtPoint: Self.afterLastField,
            on: graph,
            observedBy: probe,
            // A different process writes a log of the board, so the commit finds a changed log and the call runs again.
            atCancel: {
                #expect(throws: Never.self) {
                    try writer.withLock { ids in
                        _ = try BoardWatcherTests.writeLaterTitle(to: task, mintingFrom: &ids, in: log)
                    }
                }
            }
        )

        #expect(
            try CancelledDocumentTests.ranCounts(of: response)
                == Array(repeating: 0, count: CancelledDocumentTests.fieldCount))
        #expect(try await DirectDoorGateTests.titles(on: graph).count == titles.count)
        await graph.close()
    }

    @Test("A run that the engine discards for a related board after the cancel commits nothing")
    func rerunForARelatedBoardAfterTheCancelCommitsNothing() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let lib = try GitGraphFixture.makeGraph(at: repos.lib)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        let probe = CancelAtPointProbe()
        let graph = try Self.makeGraph(at: repos.app, reportingTo: probe)
        // The view scans and loads the related board first, so the load for the new dependency reads no git.
        _ = try await CancelledDocumentTests.run(
            "{ boards { items { key } } }", cancellingAtPoint: .max, on: graph, observedBy: probe)
        let document = "mutation { first: addTask(input: { title: \"first\" }) { title } "
            + "last: addTask(input: { title: \"last\", \(CrossRepoFixture.dependsOnInput(target)) }) "
            + "{ timeline { total } } }"
        // The points: the first field, the last field, its one dependency, the warning of that dependency, and then
        // the timeline.
        let response = try await CancelledDocumentTests.run(
            document, cancellingAtPoint: 5, on: graph, observedBy: probe)

        #expect(try CancelledDocumentTests.ranCounts(of: response) == [0, 0])
        #expect(try await DirectDoorGateTests.titles(on: graph).isEmpty)
        await graph.close()
        await lib.close()
    }
}
