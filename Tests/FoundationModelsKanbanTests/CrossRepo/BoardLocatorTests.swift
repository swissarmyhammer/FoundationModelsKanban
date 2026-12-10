import Foundation
import Synchronization
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the board locator: the scan of the places for git repos, the index of the copies, and the board refs (plan.md
/// §6.6, §12 items 13 and 26). A board is at the top folder of a git repo, or in a folder outside git with its board
/// ID as its key (divergence.md §16, M9).
///
/// Each test makes real git repos or plain folders in a ``GitSandbox``. The sandbox directory is the parent directory
/// of the current repo, so the scan looks in it first.
@Suite("Cross-repo: board locator", .watcherBudget)
struct BoardLocatorTests {
    /// The `origin` of the current repo of the tests.
    static let appOrigin = "https://github.com/example/app.git"

    /// The `origin` of the related repo of the tests.
    static let libOrigin = "https://github.com/example/lib.git"

    /// The `origin` of a repo that a test makes after the first scan.
    static let newOrigin = "https://github.com/example/new-lib.git"

    /// The name of the current repo of a test with one copy of each repo.
    static let appName = "app"

    /// The name of the related repo of a test with one copy of each repo.
    static let libName = "lib"

    /// The name of the first copy of the current repo in scan order: a worktree of ``currentCopyName``.
    static let worktreeName = "a-app"

    /// The name of the current repo of a test with two copies of each repo.
    static let currentCopyName = "b-app"

    /// The name of the first copy of the related repo in scan order.
    static let firstCopyName = "c-lib"

    /// The name of the second copy of the related repo in scan order.
    static let secondCopyName = "d-lib"

    /// The number of key reads of the first scan of the rescan test: the current repo and the related repo.
    static let firstScanReads = 2

    /// The key of ``appOrigin`` with its host in mixed case.
    static let mixedCaseAppKey = "GitHub.com/example/app"

    /// The key of ``libOrigin`` with its host in mixed case.
    static let mixedCaseLibKey = "GitHub.com/example/lib"

    /// The name of the folder of a board outside the places of the scan.
    static let outsideName = "other"

    /// The path of ``outsideName`` from the sandbox root. The folder is two levels down, so the scan does not find it.
    static let outsidePath = "outside/\(outsideName)"

    /// The path ref of ``outsidePath`` from the root directory of a current repo in the sandbox root.
    static let outsideReferenceFromRoot = "../\(outsidePath)"

    /// The name of a folder that no test makes.
    static let missingName = "missing"

    /// The name of a file that a test makes in the sandbox root.
    static let fileName = "notes.txt"

    // MARK: - Fixture

    /// The repos of a sandbox with two copies of the current repo and two copies of the related repo.
    struct TwoCopies {
        /// The current repo, ``currentCopyName``.
        let current: URL

        /// The worktree of the current repo, ``worktreeName``. It comes first in scan order.
        let worktree: URL

        /// The first copy of the related repo, ``firstCopyName``.
        let firstCopy: URL

        /// The second copy of the related repo, ``secondCopyName``.
        let secondCopy: URL

        /// Runs git to make the repos in a sandbox.
        ///
        /// - Parameter sandbox: The sandbox of the test.
        /// - Returns: The repos.
        /// - Throws: An error when a git command fails.
        static func make(in sandbox: GitSandbox) async throws -> TwoCopies {
            let current = try await sandbox.makeRepo(named: currentCopyName, origin: appOrigin)
            return TwoCopies(
                current: current,
                worktree: try await sandbox.addWorktree(named: worktreeName, to: current),
                firstCopy: try await sandbox.makeRepo(named: firstCopyName, origin: libOrigin),
                secondCopy: try await sandbox.makeRepo(named: secondCopyName, origin: libOrigin)
            )
        }
    }

    /// Gives the key of a remote URL.
    ///
    /// - Parameter origin: The remote URL.
    /// - Returns: The key.
    /// - Throws: An error when the URL is not a valid remote.
    static func key(of origin: String) throws -> BoardKey {
        try BoardKey(remoteURL: origin)
    }

    /// Scans the places around a current repo. The default reads the keys from git.
    ///
    /// - Parameters:
    ///   - root: The root directory of the current repo.
    ///   - locator: The locator. The default looks only in the parent directory.
    ///   - earlier: The index of the earlier scan, or `nil` for the first scan.
    ///   - keyReader: Reads the key of a repo that the earlier scan did not find. The default reads the key from git.
    /// - Returns: The index.
    /// - Throws: ``BoardKeyError/cancelled`` when the test is cancelled during the scan.
    static func scan(
        around root: URL,
        with locator: BoardLocator = .default,
        reusing earlier: BoardIndex? = nil,
        readingKeysWith keyReader: @escaping BoardKeyReader = BoardKey.read(fromRepoAt:)
    ) async throws(BoardKeyError) -> BoardIndex {
        try await locator.scan(around: root, reusing: earlier, readingKeysWith: keyReader)
    }

    /// Gives a key reader that reads the key from git, and gives one fixed board ID key for a folder that is not in a
    /// git repo. The tests of boards outside git use it in place of the board ID record of a host.
    ///
    /// - Parameter bareKey: The key that the reader gives for each folder that is not in a git repo.
    /// - Returns: The key reader.
    static func bareFolderKeyReader(giving bareKey: BoardKey) -> BoardKeyReader {
        { root throws(BoardKeyError) in
            do throws(BoardKeyError) {
                return try await BoardKey.read(fromRepoAt: root)
            } catch .notARepo {
                return bareKey
            }
        }
    }

    /// Gives the names of the directories of the copies of an index, in scan order.
    ///
    /// - Parameter index: The index.
    /// - Returns: The names.
    static func names(in index: BoardIndex) -> [String] {
        index.copies.map(\.directory.lastPathComponent)
    }

    /// Gives the copy of an index in a directory.
    ///
    /// - Parameters:
    ///   - directory: The root directory of the copy.
    ///   - index: The index.
    /// - Returns: The copy.
    /// - Throws: An error when the index has no copy in the directory.
    static func copy(at directory: URL, in index: BoardIndex) throws -> BoardCopy {
        try #require(index.copies.first { copy in copy.directory.path == directory.path })
    }

    /// Resolves a board ref in the index of a sandbox with two copies of each repo.
    ///
    /// - Parameters:
    ///   - reference: The board ref.
    ///   - repos: The repos of the sandbox.
    ///   - index: The index of the scan around the current repo.
    /// - Returns: The resolution.
    /// - Throws: An error when the key of the current repo is not valid.
    static func resolve(_ reference: String, in repos: TwoCopies, index: BoardIndex) throws -> BoardResolution? {
        let names = BoardNames(key: try key(of: appOrigin))
        return index.resolution(of: reference, currentRoot: repos.current, currentNames: names)
    }

    /// Resolves a board ref in the index of a new sandbox with two copies of each repo, and gives the board of one copy
    /// for the comparison.
    ///
    /// - Parameters:
    ///   - reference: The board ref.
    ///   - name: The directory name of the copy that the ref must name.
    /// - Returns: The resolution of the ref, and the board of the copy with the name.
    /// - Throws: An error when a git command fails, or when the index has no copy with the name.
    static func resolveInTwoCopies(
        _ reference: String,
        expectingCopyNamed name: String
    ) async throws -> (actual: BoardResolution?, expected: BoardResolution) {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await scan(around: repos.current)
        let directory = sandbox.root.appending(path: name, directoryHint: .isDirectory)
        let expected = BoardResolution(of: try copy(at: directory, in: index), currentRoot: repos.current)
        return (try resolve(reference, in: repos, index: index), expected)
    }

    /// Resolves a path ref to the board of the worktree top of a folder, with the worktree tops and the keys from git.
    ///
    /// - Parameters:
    ///   - reference: The board ref.
    ///   - root: The root directory of the current repo.
    /// - Returns: The resolution, or `nil` when the ref is not a path to a folder.
    /// - Throws: ``BoardKeyError/cancelled`` when the test is cancelled during a git read.
    static func resolveFolder(_ reference: String, around root: URL) async throws(BoardKeyError) -> BoardResolution? {
        guard let folder = BoardLocator.folder(namedBy: reference, currentRoot: root) else {
            return nil
        }
        let board = try await BoardLocator.board(
            ofFolderAt: folder,
            readingKeysWith: BoardKey.read(fromRepoAt:),
            findingTopsWith: BoardKey.worktreeTop(of:)
        )
        return board.resolution(currentRoot: root)
    }

    /// Makes a git repo at ``outsidePath``, where the scan does not look, and checks that a path ref to the repo or to
    /// a folder in it resolves to a copy of the repo with the key of its `origin`.
    ///
    /// - Parameters:
    ///   - subpath: The path of the folder of the ref in the repo, or the empty text for the top folder of the repo.
    ///   - reference: Gives the path ref from the folder.
    /// - Throws: An error when the folder cannot be made, or when a git command fails.
    static func expectOutsideRepoResolves(
        fromFolderAt subpath: String,
        namedBy reference: (URL) -> String
    ) async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: appName, origin: appOrigin)
        let other = try await sandbox.makeRepo(named: outsidePath, origin: libOrigin)
        let folder = try GitSandbox.makeFolder(named: subpath, in: other)
        #expect(names(in: try await scan(around: app)) == [appName])
        let libKey = try key(of: libOrigin)
        let expected = BoardResolution.copy(
            BoardCopy(directory: other, key: libKey, isEnabled: false, names: BoardNames(key: libKey))
        )
        #expect(try await resolveFolder(reference(folder), around: app) == expected)
    }

    // MARK: - Scan

    @Test("A scan finds each git repo one level down in the parent directory, with the key of its origin")
    func scanFindsReposWithKeys() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try await sandbox.makeRepo(named: Self.libName, origin: Self.libOrigin)
        try FileManager.default.createDirectory(
            at: sandbox.root.appending(path: "notes", directoryHint: .isDirectory),
            withIntermediateDirectories: true
        )
        let index = try await Self.scan(around: app)
        #expect(Self.names(in: index) == [Self.appName, Self.libName])
        #expect(try index.copies.map(\.key) == [Self.key(of: Self.appOrigin), Self.key(of: Self.libOrigin)])
    }

    @Test("A copy is enabled only when it has .kanban/board.jsonl")
    func copyIsEnabledWithBoardLog() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let lib = try await sandbox.makeRepo(named: Self.libName, origin: Self.libOrigin)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: lib)
        #expect(try await Self.scan(around: app).copies.map(\.isEnabled) == [false, true])
    }

    @Test("A folder with .kanban/board.jsonl and no .git is a copy with its board ID key: a board outside git")
    func folderWithBoardAndNoGitIsCopy() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let lib = try GitSandbox.makeFolder(named: Self.libName, in: sandbox.root)
        _ = try KanbanGraphTests.writeFixture(inRepoAt: lib)
        let bareKey = BoardKey(boardID: ULID())
        let index = try await Self.scan(around: app, readingKeysWith: Self.bareFolderKeyReader(giving: bareKey))
        #expect(Self.names(in: index) == [Self.appName, Self.libName])
        #expect(try Self.copy(at: lib, in: index).key == bareKey)
    }

    @Test("A folder with no .git and no .kanban/board.jsonl is not a copy")
    func folderWithNoGitAndNoBoardIsNotCopy() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try GitSandbox.makeFolder(named: Self.libName, in: sandbox.root)
        #expect(Self.names(in: try await Self.scan(around: app)) == [Self.appName])
    }

    @Test("The scan order is the parent directory, then each search root in config order, with the names sorted")
    func scanOrderFollowsPlacesAndNames() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try await sandbox.makeRepo(named: "b-lib", origin: Self.libOrigin)
        _ = try await sandbox.makeRepo(named: "first-root/z-lib", origin: Self.libOrigin)
        _ = try await sandbox.makeRepo(named: "second-root/a-lib", origin: Self.libOrigin)
        let roots = ["first-root", "second-root"].map { name in
            sandbox.root.appending(path: name, directoryHint: .isDirectory)
        }
        let index = try await Self.scan(around: app, with: BoardLocator(searchRoots: roots))
        #expect(index.places.map(\.path) == [sandbox.root.path] + roots.map(\.path))
        #expect(Self.names(in: index) == [Self.appName, "b-lib", "z-lib", "a-lib"])
    }

    @Test("A search root that is the parent directory is a place one time, and its repos are copies one time")
    func parentAsSearchRootIsScannedOneTime() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let index = try await Self.scan(around: app, with: BoardLocator(searchRoots: [sandbox.root]))
        #expect(index.places.map(\.path) == [sandbox.root.path])
        #expect(Self.names(in: index) == [Self.appName])
    }

    @Test("A worktree is a copy with the key of its main clone")
    func worktreeIsCopyWithKeyOfMainClone() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        #expect(try Self.copy(at: repos.worktree, in: index).key == Self.key(of: Self.appOrigin))
    }

    @Test("A rescan reads the key only of a repo that the earlier scan did not find")
    func rescanReadsKeyOfNewRepoOnly() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try await sandbox.makeRepo(named: Self.libName, origin: Self.libOrigin)
        let reader = CountingKeyReader()
        let readKey: BoardKeyReader = reader.keyReader
        let first = try await Self.scan(around: app, readingKeysWith: readKey)
        #expect(reader.readCount == Self.firstScanReads)
        let newRepo = try await sandbox.makeRepo(named: "new-lib", origin: Self.newOrigin)
        let second = try await Self.scan(around: app, reusing: first, readingKeysWith: readKey)
        #expect(reader.readCount == Self.firstScanReads + 1)
        #expect(try Self.copy(at: newRepo, in: second).key == Self.key(of: Self.newOrigin))
    }

    @Test("A rescan does not read again the key of a repo whose key read failed in the earlier scan")
    func rescanSkipsUnreadableRepo() async throws {
        let place = try ScanPlace.make()
        let reader = ScanKeyReader()
        let first = try await Self.scan(around: place.app, readingKeysWith: reader.keyReader)
        let reads = reader.count
        let second = try await Self.scan(around: place.app, reusing: first, readingKeysWith: reader.keyReader)
        let broken = place.directory.url.appending(path: ScanCacheTests.brokenName, directoryHint: .isDirectory)
        #expect(reader.count == reads)
        #expect(first.unreadable == [broken.canonicalPath])
        #expect(second.unreadable == first.unreadable)
    }

    // MARK: - Board refs

    @Test("The current key resolves to the current directory, also when a different copy comes first")
    func currentKeyResolvesToCurrentDirectory() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        #expect(Self.names(in: index).first == Self.worktreeName)
        #expect(try Self.resolve(Self.key(of: Self.appOrigin).description, in: repos, index: index) == .current)
    }

    @Test("A related key resolves to the first copy in scan order")
    func relatedKeyResolvesToFirstCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        let resolution = try Self.resolve(Self.key(of: Self.libOrigin).description, in: repos, index: index)
        #expect(resolution == .copy(try Self.copy(at: repos.firstCopy, in: index)))
    }

    @Test(
        "A bare key whose host is in mixed case resolves to the board of the key with the host in lowercase",
        arguments: [(mixedCaseAppKey, currentCopyName), (mixedCaseLibKey, firstCopyName)]
    )
    func mixedCaseHostKeyResolves(reference: String, expectedCopyName: String) async throws {
        let resolved = try await Self.resolveInTwoCopies(reference, expectingCopyNamed: expectedCopyName)
        #expect(resolved.actual == resolved.expected)
    }

    @Test("A unique repo directory name resolves to its copy")
    func uniqueNameResolvesToCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        let resolution = try Self.resolve(Self.secondCopyName, in: repos, index: index)
        #expect(resolution == .copy(try Self.copy(at: repos.secondCopy, in: index)))
    }

    @Test("A repo directory name of two copies resolves to nothing")
    func sharedNameResolvesToNothing() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try await sandbox.makeRepo(named: Self.libName, origin: Self.libOrigin)
        let root = sandbox.root.appending(path: "src", directoryHint: .isDirectory)
        _ = try await sandbox.makeRepo(named: "src/\(Self.libName)", origin: Self.libOrigin)
        let index = try await Self.scan(around: app, with: BoardLocator(searchRoots: [root]))
        let names = BoardNames(key: try Self.key(of: Self.appOrigin))
        #expect(index.resolution(of: Self.libName, currentRoot: app, currentNames: names) == nil)
    }

    @Test("A path resolves to its copy, and the path of the current repo resolves to the current board")
    func pathResolvesToCopy() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        let resolution = try Self.resolve(repos.secondCopy.path, in: repos, index: index)
        #expect(resolution == .copy(try Self.copy(at: repos.secondCopy, in: index)))
        #expect(try Self.resolve(repos.current.path, in: repos, index: index) == .current)
    }

    @Test(
        "A path that starts with ./ or ../ resolves from the current root",
        arguments: [("../\(secondCopyName)", secondCopyName), ("./", currentCopyName)]
    )
    func relativePathResolvesFromRoot(reference: String, expectedCopyName: String) async throws {
        let resolved = try await Self.resolveInTwoCopies(reference, expectingCopyNamed: expectedCopyName)
        #expect(resolved.actual == resolved.expected)
    }

    @Test("A path to a repo that the scan does not find resolves to a copy with the key of the repo")
    func pathOutsidePlacesResolvesToRepo() async throws {
        try await Self.expectOutsideRepoResolves(fromFolderAt: "") { folder in folder.path }
    }

    @Test("A path from the current root to a repo that the scan does not find resolves to that repo")
    func relativePathOutsidePlacesResolvesToRepo() async throws {
        try await Self.expectOutsideRepoResolves(fromFolderAt: "") { _ in Self.outsideReferenceFromRoot }
    }

    @Test("A path to a subfolder of a repo resolves to the board at the worktree top of the repo")
    func subfolderPathResolvesToWorktreeTop() async throws {
        try await Self.expectOutsideRepoResolves(fromFolderAt: "Sources/Deep") { folder in folder.path }
    }

    @Test("A path to a folder that is not in a git repo resolves to the board in that folder, with its board ID key")
    func pathOutsideGitResolvesToBareBoard() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let other = try GitSandbox.makeFolder(named: Self.outsidePath, in: sandbox.root)
        let bareKey = BoardKey(boardID: ULID())
        let folder = try #require(BoardLocator.folder(namedBy: Self.outsideReferenceFromRoot, currentRoot: app))
        let board = try await BoardLocator.board(
            ofFolderAt: folder,
            readingKeysWith: Self.bareFolderKeyReader(giving: bareKey),
            findingTopsWith: BoardKey.worktreeTop(of:)
        )
        let resolution = board.resolution(currentRoot: app)
        #expect(resolution == .copy(BoardCopy.read(fromRepoAt: folder, key: bareKey)))
        #expect(folder.canonicalPath == other.canonicalPath)
    }

    @Test(
        "The path of the current repo or of a subfolder of it resolves to the current board",
        arguments: ["", "Sources"]
    )
    func folderPathOfCurrentRepoResolvesToCurrent(subpath: String) async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let folder = try GitSandbox.makeFolder(named: subpath, in: app)
        #expect(try await Self.resolveFolder(folder.path, around: app) == .current)
    }

    @Test("A path to a folder that does not exist resolves to nothing")
    func missingFolderPathResolvesToNothing() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let missing = sandbox.root.appending(path: Self.missingName, directoryHint: .isDirectory)
        #expect(try await Self.resolveFolder(missing.path, around: app) == nil)
    }

    @Test("A path to a file resolves to nothing")
    func filePathResolvesToNothing() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        let file = sandbox.root.appending(path: Self.fileName, directoryHint: .notDirectory)
        try Data().write(to: file)
        #expect(try await Self.resolveFolder(file.path, around: app) == nil)
    }

    @Test("A ref that is not a path does not resolve to a folder, also when a folder has the name")
    func nameIsNotFolderPath() async throws {
        let sandbox = try GitSandbox()
        let app = try await sandbox.makeRepo(named: Self.appName, origin: Self.appOrigin)
        _ = try GitSandbox.makeFolder(named: Self.libName, in: app)
        #expect(try await Self.resolveFolder(Self.libName, around: app) == nil)
    }

    @Test("A board URI resolves by its key")
    func boardURIResolvesByKey() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        let uri = NodeURI(boardKey: try Self.key(of: Self.libOrigin).description, ref: .board).description
        let resolution = try Self.resolve(uri, in: repos, index: index)
        #expect(resolution == .copy(try Self.copy(at: repos.firstCopy, in: index)))
    }

    @Test("A ref that names no copy resolves to nothing")
    func unknownRefResolvesToNothing() async throws {
        let sandbox = try GitSandbox()
        let repos = try await TwoCopies.make(in: sandbox)
        let index = try await Self.scan(around: repos.current)
        #expect(try Self.resolve("github.com/example/missing", in: repos, index: index) == nil)
    }
}

// MARK: - Counting key reader

/// A key reader that reads the key from git and counts its reads.
///
/// The reader can block the first read of one repo. The blocked read waits until the task of the read is cancelled, at
/// most the time limit of its gate (``TestGate/limit``), which records an issue that names the gate. The blocked read
/// then throws ``BoardKeyError/cancelled``, the same as a read in a cancelled task.
final class CountingKeyReader: Sendable {
    /// The number of reads of each repo, by the canonical path of the repo, behind a lock, because a scan can read
    /// from a different thread.
    private let reads = Mutex([String: Int]())

    /// The canonical path of the repo whose first read blocks, or `nil` for no blocked read.
    private let blockedPath: String?

    /// The gate that the blocked read waits at. The reader never releases it, so the cancel of the task ends the wait
    /// of the blocked read, or else the time limit of the gate.
    private let blockedRead = TestGate()

    /// Makes a reader.
    ///
    /// - Parameter blocked: The root directory of the repo whose first read blocks until the task is cancelled, or
    ///   `nil` for no blocked read.
    init(blockingFirstReadOf blocked: URL? = nil) {
        blockedPath = blocked?.canonicalPath
    }

    /// The reader as a ``BoardKeyReader`` for a scan or a graph: each call gives ``key(ofRepoAt:)``.
    var keyReader: BoardKeyReader {
        { root throws(BoardKeyError) in try await self.key(ofRepoAt: root) }
    }

    /// The number of reads so far.
    var readCount: Int {
        reads.withLock { counts in counts.values.reduce(0, +) }
    }

    /// Gives the number of reads of one repo so far.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: The number of reads.
    func readCount(ofRepoAt root: URL) -> Int {
        reads.withLock { counts in counts[root.canonicalPath, default: 0] }
    }

    /// Waits until the blocked read starts to wait for the cancel.
    func waitForBlockedRead() async {
        await blockedRead.waitForArrival()
    }

    /// Reads the key of a repo from git, and counts the read. The first read of the blocked repo waits for the cancel
    /// of the task first.
    ///
    /// - Parameter root: The root directory of the repo.
    /// - Returns: The key.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the blocked read. A
    ///   ``BoardKeyError`` when git fails.
    func key(ofRepoAt root: URL) async throws(BoardKeyError) -> BoardKey {
        let path = root.canonicalPath
        let isFirstRead = reads.withLock { counts in
            counts[path, default: 0] += 1
            return counts[path] == 1
        }
        if isFirstRead, path == blockedPath {
            try await waitForCancel()
        }
        return try await BoardKey.read(fromRepoAt: root)
    }

    /// Waits until the task is cancelled. The gate gets no release, so its wait ends with the `CancellationError` of
    /// the cancel, or at the time limit of the gate (``TestGate/limit``) with an issue that names the gate.
    ///
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled.
    private func waitForCancel() async throws(BoardKeyError) {
        blockedRead.recordArrival()
        try? await blockedRead.waitUntilReleased()
        throw .cancelled
    }
}
