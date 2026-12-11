import Foundation
import FoundationModelsExtras
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the reads across boards (plan.md §6.6, §12 items 13 and 26): the board refs of `Query.board(id:)`, the list
/// of `Query.boards(enabled:)`, `node(id:)` with a URI of a related board, and the readiness of a cross-board
/// `dependsOn` edge.
///
/// Each test makes real git repos or plain folders in a ``GitSandbox`` and engines that read the worktree tops and the
/// board keys from git.
/// A test that waits for a change of a related board waits for a batch that the engine applies, with no fixed sleep.
@Suite("Cross-repo: read related boards", .watcherBudget)
struct CrossRepoReadTests {
    /// The key of a board that no scan finds.
    static let missingKey = "github.com/example/missing"

    /// The name of a repo that a test moves into the scan place after the first scan.
    static let newRepoName = "e-new-lib"

    /// The selection of the `ready` field of a task.
    static let readySelection = "{ ready }"

    /// The number of key reads of the first copy of the related repo in the cancel test: the read that the cancel
    /// stops, and the read of the next call.
    static let cancelledCopyReads = 2

    // MARK: - Helpers

    /// Makes the query of one task of the current board.
    ///
    /// - Parameters:
    ///   - task: The full URI of the task.
    ///   - selection: The selection of the task field.
    /// - Returns: The query document.
    /// - Throws: An error when the URI holds no ULID.
    static func query(of task: String, selecting selection: String) throws -> String {
        CommentTests.taskQuery(of: try AddUpdateTaskTests.firstTask(in: task), selecting: selection)
    }

    /// Gives the response to the query of the `ready` field of a task.
    ///
    /// - Parameter isReady: The expected value of `ready`.
    /// - Returns: The response JSON text.
    static func readyResponse(_ isReady: Bool) -> String {
        #"{"data":{"board":{"task":{"ready":\#(isReady)}}}}"#
    }

    /// Waits until the query of the `ready` field of a task gives `true`. The query runs again after each batch that
    /// the engine applies. The wait has the time limit of ``FolderEventWait``.
    ///
    /// - Parameters:
    ///   - query: The query of the `ready` field of the task.
    ///   - graph: The engine.
    ///   - recorder: The batch recorder of the engine.
    ///   - path: The file or folder that the test changed. The failure message at the time limit names it.
    /// - Returns: `true` when the task is ready, or `false` when the stream of batches ends first.
    /// - Throws: ``FolderEventTimeout`` when the task is not ready before the time limit, or an error when the query
    ///   cannot run.
    static func becomesReady(
        _ query: String,
        on graph: KanbanGraph,
        recordedBy recorder: BatchRecorder,
        afterChangeAt path: URL
    ) async throws -> Bool {
        try await BoardWatcherTests.query(
            query,
            reaches: readyResponse(true),
            on: graph,
            recordedBy: recorder,
            afterChangeAt: path
        )
    }

    /// Reads one field of the board that a board ref names.
    ///
    /// - Parameters:
    ///   - field: The name of the field, for example `path`.
    ///   - reference: The board ref.
    ///   - graph: The engine.
    /// - Returns: The text of the field.
    /// - Throws: An error when the response has no board.
    static func board(_ field: String, of reference: String, on graph: KanbanGraph) async throws -> String? {
        let response = try await KanbanGraphTests.execute(#"{ board(id: "\#(reference)") { \#(field) } }"#, on: graph)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        return board[field] as? String
    }

    /// Reads the path of each board of the first page of `Query.boards`.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the field, for example `(enabled: true)`, or the empty text.
    ///   - graph: The engine.
    /// - Returns: The paths, in the order of the list.
    /// - Throws: An error when the response has no list.
    static func boardPaths(with arguments: String = "", on graph: KanbanGraph) async throws -> [String] {
        let response = try await KanbanGraphTests.execute("{ boards\(arguments) { items { path } } }", on: graph)
        let page = try #require(KanbanGraphTests.data(of: response)["boards"] as? [String: Any], "\(response)")
        let boards = try #require(page[GraphQLPage.itemsField] as? [[String: Any]], "\(response)")
        return boards.compactMap { board in board["path"] as? String }
    }

    // MARK: - Dependencies across boards

    @Test("A task that depends on a task of a related board becomes ready after a second engine completes that task")
    func readyAfterCompleteInSameProcess() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let recorder = BatchRecorder()
        let app = try GitGraphFixture.makeGraph(at: repos.app, recordedBy: recorder)
        let lib = try GitGraphFixture.makeGraph(at: repos.lib)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        let task = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        let query = try Self.query(of: task, selecting: Self.readySelection)
        #expect(try await KanbanGraphTests.execute(query, on: app) == Self.readyResponse(false))
        _ = try await CommentTests.run(CommentTests.nodeField(MutationName.completeTask, naming: target), on: lib)
        let board = EventLog(repositoryAt: repos.lib).directory
        #expect(try await Self.becomesReady(query, on: app, recordedBy: recorder, afterChangeAt: board))
        await app.close()
        await lib.close()
    }

    @Test("A task that depends on a task of a related board becomes ready after a different process completes it")
    func readyAfterWriteOfDifferentProcess() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let recorder = BatchRecorder()
        let app = try GitGraphFixture.makeGraph(at: repos.app, recordedBy: recorder)
        let lib = try GitGraphFixture.makeGraph(at: repos.lib)
        let target = try await CrossRepoFixture.addTask(with: "", on: lib)
        await lib.close()
        let task = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        let query = try Self.query(of: task, selecting: Self.readySelection)
        #expect(try await KanbanGraphTests.execute(query, on: app) == Self.readyResponse(false))
        let done = try #require(DefaultColumn.all.last).slug
        let patch = try PatchInput(
            node: .task(AddUpdateTaskTests.firstTask(in: target)),
            set: [PropertyName.column: .ref(.local(.column(slug: done)))]
        )
        var ids = FixedULIDSource(at: ReplayTests.date(atStep: CommitTests.callStep))
        let log = EventLog(repositoryAt: repos.lib)
        try KanbanGraphTests.append(patch, mintingFrom: &ids, to: log)
        #expect(try await Self.becomesReady(query, on: app, recordedBy: recorder, afterChangeAt: log.directory))
        await app.close()
    }

    @Test("dependsOn and blockedBy of a task list the task of the related board that it depends on")
    func dependsOnListsTaskOfRelatedBoard() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let app = try GitGraphFixture.makeGraph(at: repos.app)
        let target = try await CrossRepoFixture.addTask(with: "", on: GitGraphFixture.makeGraph(at: repos.lib))
        let task = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        let response = try await KanbanGraphTests.execute(
            Self.query(of: task, selecting: "{ dependsOn { id } blockedBy { id } }"),
            on: app
        )
        let edge = #"[{"id":"\#(target)"}]"#
        #expect(response == #"{"data":{"board":{"task":{"blockedBy":\#(edge),"dependsOn":\#(edge)}}}}"#)
    }

    @Test("node(id:) with the URI of a node of a related board gives that node")
    func nodeReadsRelatedBoard() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let target = try await CrossRepoFixture.addTask(with: "", on: GitGraphFixture.makeGraph(at: repos.lib))
        let query = #"{ node(id: "\#(target)") { id ... on Task { title } } }"#
        let response = try await KanbanGraphTests.execute(query, on: GitGraphFixture.makeGraph(at: repos.app))
        #expect(response == #"{"data":{"node":{"id":"\#(target)","title":"\#(AddUpdateTaskTests.title)"}}}"#)
    }

    @Test("A sibling folder with a board and no .git is a related board outside git: the scan finds it")
    func plainFolderBoardIsFound() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: BoardLocatorTests.appName, origin: BoardLocatorTests.appOrigin)
        let lib = try GitSandbox.makeFolder(named: BoardLocatorTests.libName, in: sandbox.root)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: lib)
        // The boards come in the order of their keys: the key of the folder is its board ID, a ULID, which sorts
        // before the git key of the repo.
        #expect(try await Self.boardPaths(on: GitGraphFixture.makeGraph(at: app)) == [lib.path, app.path])
    }

    @Test("A dependency on a task of a board that the scan cannot find counts as not done, with no error")
    func missingBoardDependencyIsNotDone() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let app = try GitGraphFixture.makeGraph(at: repos.app)
        let target = NodeURI(boardKey: Self.missingKey, ref: .task(ULID())).description
        let task = try await CrossRepoFixture.addTask(dependingOn: target, on: app)
        let response = try await KanbanGraphTests.execute(Self.query(of: task, selecting: Self.readySelection), on: app)
        #expect(response == Self.readyResponse(false))
    }

    // MARK: - Board refs

    @Test("board(id:) with the current key gives the current directory, also when a different copy comes first")
    func currentKeyGivesCurrentDirectory() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        let key = try CrossRepoFixture.keyText(of: BoardLocatorTests.appOrigin)
        #expect(try await Self.board("path", of: key, on: graph) == repos.current.path)
    }

    @Test("board(id:) with a related key gives the first copy in scan order on each call")
    func relatedKeyGivesFirstCopyOnEachCall() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        let key = try CrossRepoFixture.keyText(of: BoardLocatorTests.libOrigin)
        #expect(try await Self.board("path", of: key, on: graph) == repos.firstCopy.path)
        #expect(try await Self.board("path", of: key, on: graph) == repos.firstCopy.path)
    }

    @Test("board(id:) with a path selects that copy")
    func pathSelectsCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        #expect(try await Self.board("path", of: repos.secondCopy.path, on: graph) == repos.secondCopy.path)
    }

    @Test("board(id:) with the path of a repo that the scan does not find reads the board in that repo")
    func pathOutsidePlacesReadsRepo() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let other = try await repos.sandbox.makeRepo(named: BoardLocatorTests.outsidePath)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: other)
        let graph = try GitGraphFixture.makeGraph(at: repos.app)
        #expect(try await Self.board("name", of: other.path, on: graph) == KanbanGraphTests.boardName)
        #expect(try await Self.board("path", of: other.path, on: graph) == other.path)
    }

    @Test("board(id:) with a unique repo directory name selects that copy")
    func directoryNameSelectsCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        let path = try await Self.board("path", of: BoardLocatorTests.secondCopyName, on: graph)
        #expect(path == repos.secondCopy.path)
    }

    @Test("A board that is not enabled shows the repo directory name as its name")
    func boardThatIsNotEnabledShowsDirectoryName() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        let key = try CrossRepoFixture.keyText(of: BoardLocatorTests.libOrigin)
        #expect(try await Self.board("name", of: key, on: graph) == BoardLocatorTests.firstCopyName)
    }

    @Test("A key that the first scan did not find is found after the file watcher of the place sees its new repo")
    func unknownKeyScansAgain() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let recorder = ScanRecorder()
        let host = HostFixture.makeHost(
            readingKeyWith: BoardKey.read(fromRepoAt:),
            findingTopWith: BoardKey.worktreeTop(of:),
            observingScansWith: recorder
        )
        let graph = try await host.session(workingDirectory: repos.current, actor: KanbanHostTests.firstActor)
        let key = try CrossRepoFixture.keyText(of: BoardLocatorTests.libOrigin)
        #expect(try await Self.board("path", of: key, on: graph) == repos.firstCopy.path)
        let staging = try GitSandbox()
        let built = try await staging.makeRepo(named: Self.newRepoName, origin: BoardLocatorTests.newOrigin)
        let moved = sandbox.root.appending(path: Self.newRepoName, directoryHint: .isDirectory)
        try FileManager.default.moveItem(at: built, to: moved)
        let newKey = try CrossRepoFixture.keyText(of: BoardLocatorTests.newOrigin)
        try await recorder.waitForChange(waitingFor: "a scan change after which the new repo is found", at: moved) {
            try await ScanCacheTests.hasBoard(of: newKey, on: graph)
        }
        #expect(try await Self.board("path", of: newKey, on: graph) == moved.path)
        await host.close()
    }

    @Test("A cancelled scan stores no index: the call gives CANCELLED, and the next call reads the key again")
    func cancelledScanStoresNoIndex() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let reader = CountingKeyReader(blockingFirstReadOf: repos.firstCopy)
        let graph = try KanbanGraphTests.makeGraph(at: repos.current, readingKeyWith: reader.keyReader)
        let key = try CrossRepoFixture.keyText(of: BoardLocatorTests.libOrigin)
        let cancelled = Task { try await KanbanGraphTests.execute(#"{ board(id: "\#(key)") { path } }"#, on: graph) }
        defer {
            cancelled.cancel()
            withExtendedLifetime(sandbox) {}
        }
        await reader.waitForBlockedRead()
        cancelled.cancel()
        let response = try await HostTasksTests.requireValue(
            of: cancelled, waitingFor: "the call of the cancelled scan")
        #expect(try DirectDoorGateTests.codes(of: response) == [CancelledDocumentTests.cancelledCode])
        #expect(try await Self.board("path", of: key, on: graph) == repos.firstCopy.path)
        #expect(reader.readCount(ofRepoAt: repos.firstCopy) == Self.cancelledCopyReads)
    }

    @Test("A board that the scan cannot find gives NOT_FOUND with the search roots in the message")
    func missingBoardGivesNotFoundWithSearchRoots() async throws {
        let repos = try await CrossRepoFixture.SideBySide.make()
        let root = repos.sandbox.root.appending(path: "src", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let graph = try GitGraphFixture.makeGraph(at: repos.app, locatedBy: BoardLocator(searchRoots: [root]))
        let query = #"{ board(id: "\#(Self.missingKey)") { name } }"#
        let response = try await KanbanGraphTests.execute(query, on: graph)
        let roots = [repos.sandbox.root.path, root.path]
        let expected = KanbanError.boardNotFound(reference: Self.missingKey, searchRoots: roots)
        try ErrorCoverageTests.expectFailure(of: "board", in: response, giving: expected, coded: "NOT_FOUND")
    }

    // MARK: - Board list

    @Test("boards lists each copy of each repo with its path, in the order of the key, then of the path")
    func boardsListsEachCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        let expected = [repos.worktree, repos.current, repos.firstCopy, repos.secondCopy].map(\.path).sorted()
        #expect(try await Self.boardPaths(on: graph) == expected)
    }

    @Test("boards(enabled:) lists only the copies with the enabled state")
    func boardsFiltersByEnabledState() async throws {
        let sandbox = try GitSandbox()
        let repos = try await BoardLocatorTests.TwoCopies.make(in: sandbox)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: repos.secondCopy)
        let graph = try GitGraphFixture.makeGraph(at: repos.current)
        #expect(try await Self.boardPaths(with: "(enabled: true)", on: graph) == [repos.secondCopy.path])
        let notEnabled = [repos.worktree, repos.current, repos.firstCopy].map(\.path).sorted()
        #expect(try await Self.boardPaths(with: "(enabled: false)", on: graph) == notEnabled)
    }
}
