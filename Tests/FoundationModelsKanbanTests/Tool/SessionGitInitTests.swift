import Foundation
import Testing
import ULID

@testable import FoundationModelsKanban

/// Tests the key of the current board of a session after a `git init` in its bare folder (divergence.md M9): the
/// board takes the git key with no restart, and the next write records the board ID key as a board ID of the board.
///
/// Each test makes the working directory of the session in a ``TemporaryDirectory``, and runs `git init` in it after
/// the session loaded its board. A ``ScanKeyReader`` gives the worktree top and the key, so git runs only to make the
/// repo. No test uses the `.kanban/` directory of this repo.
@Suite("Session: the current board takes the git key after git init in its bare folder", .watcherBudget)
struct SessionGitInitTests {
    @Test("After git init in the bare folder of the working directory, the current board gives the git key")
    func gitInitGivesGitKey() async throws {
        let folder = try await SessionBareFolder.make()
        #expect(try await SessionBareFolder.currentKey(on: folder.session) == folder.gitKey)
        await folder.host.close()
    }

    @Test("After git init in the bare folder of the working directory, the next write records the board ID key")
    func gitInitWriteRecordsBoardID() async throws {
        let folder = try await SessionBareFolder.make()
        let bareID = try #require(ULID(boardKeyText: folder.bareKey))
        let write = #"updateBoard(input: { body: "Plan" }) { name }"#
        try await CrossRepoUndoTests.runWithNoErrors(write, on: folder.session)
        let board = try BoardIDTests.boardNode(inRepoAt: folder.folder)
        #expect(board.ids == [bareID])
        #expect(board.gitKey == folder.gitKey)
        await folder.host.close()
    }

    /// The open of the current board runs in the task of a call, and a cancel of that task ends a wait of a watch
    /// (``FolderWatchError/cancelled``). The view keeps the board, so the watch for a `git init` must start.
    @Test("A cancel of the call that opens the current board does not stop the watch for a git init")
    func cancelledOpenKeepsGitInitWatch() async throws {
        let opened = try await GitInitedFolder.make(
            openingBoardWith: { host, folder in
                try await CancelledCall.run { try await host.engine(ofSessionBoardAt: folder) }
            },
            readingKeyWith: { held in await held.engine.key.description }
        )
        await opened.host.release(opened.board.hold)
        await opened.host.close()
    }
}

// MARK: - Bare folder of a session after git init

/// The working directory of a session, a folder outside git, after a `git init` in it. The session loaded its board
/// before the `git init`, with a board ID as its key.
struct SessionBareFolder {
    /// The temporary directory that holds the working directory.
    let directory: TemporaryDirectory

    /// The working directory of the session. It is a git repo after ``make()``.
    let folder: URL

    /// The host of the session view.
    let host: KanbanHost

    /// The session view of the working directory.
    let session: KanbanGraph

    /// The key of the current board before the `git init`: a board ID.
    let bareKey: String

    /// The key of the current board that git gives after the `git init`.
    let gitKey: String

    /// Makes the working directory, the host, and the session view, and reads the board ID key of the current board.
    /// Then the method runs `git init` in the working directory, and waits until the current board gives the git key
    /// (``GitInitedFolder/make(openingBoardWith:readingKeyWith:)``).
    ///
    /// The session starts the watch of the parent folder of the working directory before it returns, so the event of
    /// the `git init` reaches that watch: the shared fake event service gives a new stream each event after the last
    /// event of the old stream, as FSEvents does.
    ///
    /// - Returns: The working directory after the `git init`.
    /// - Throws: An error when a folder, the host, or the view cannot be made, when `git init` fails, or
    ///   ``FolderEventTimeout`` when the current board does not give the git key before the time limit.
    static func make() async throws -> SessionBareFolder {
        let opened = try await GitInitedFolder.make(
            openingBoardWith: { host, folder -> (session: KanbanGraph, bareKey: String) in
                let session = try await host.session(workingDirectory: folder, actor: KanbanHostTests.firstActor)
                let bareKey = try #require(try await currentKey(on: session))
                #expect(
                    ULID(boardKeyText: bareKey) != nil,
                    "The key \(bareKey) of a folder outside git is not a board ID"
                )
                return (session, bareKey)
            },
            readingKeyWith: { opened in try await currentKey(on: opened.session) }
        )
        return SessionBareFolder(
            directory: opened.directory,
            folder: opened.folder,
            host: opened.host,
            session: opened.board.session,
            bareKey: opened.board.bareKey,
            gitKey: opened.gitKey
        )
    }

    /// Reads the key of the current board of a session.
    ///
    /// - Parameter session: The session view.
    /// - Returns: The key, or `nil` when the response has no key.
    /// - Throws: An error when the response has no board.
    static func currentKey(on session: KanbanGraph) async throws -> String? {
        let response = try await KanbanGraphTests.execute("{ board { key } }", on: session)
        return try KanbanGraphTests.object(named: "board", in: response)["key"] as? String
    }
}

// MARK: - Opened folder after git init

/// A folder outside git whose board a host opened, after a `git init` in the folder. The host read the board before the
/// `git init`, and the board has the git key now.
struct GitInitedFolder<Board: Sendable> {
    /// The temporary directory that holds the folder.
    let directory: TemporaryDirectory

    /// The folder of the board.
    let folder: URL

    /// The host that opened the board.
    let host: KanbanHost

    /// What the open of the board gave.
    let board: Board

    /// The key that git gives for the folder after the `git init`.
    let gitKey: String

    /// Makes the folder and the host, and opens the board of the folder. Then the method runs `git init` in the folder,
    /// and waits until the board gives the git key (``ScanRecorder/waitForChange(waitingFor:at:until:)``).
    ///
    /// - Parameters:
    ///   - open: Opens the board of the folder with the host.
    ///   - readKey: Reads the key of the opened board.
    /// - Returns: The folder after the `git init`.
    /// - Throws: An error when a folder cannot be made, when `open` or `readKey` throws, when `git init` fails, or
    ///   ``FolderEventTimeout`` when the board does not give the git key before the time limit.
    static func make(
        openingBoardWith open: @Sendable (KanbanHost, URL) async throws -> Board,
        readingKeyWith readKey: @escaping @Sendable (Board) async throws -> String?
    ) async throws -> GitInitedFolder {
        let directory = try TemporaryDirectory()
        let folder = try GitSandbox.makeFolder(named: ScanCacheTests.newName, in: directory.url)
        let recorder = ScanRecorder()
        let host = ScanCacheTests.makeHost(reading: ScanKeyReader(), recordedBy: recorder)
        let board = try await open(host, folder)
        let gitKey = try CrossRepoFixture.keyText(of: ScanCacheTests.newOrigin)
        try await GitSandbox.initializeRepo(at: folder, withIdentity: false)
        let change = "a change after which the current board has the git key"
        try await recorder.waitForChange(waitingFor: change, at: folder) {
            try await readKey(board) == gitKey
        }
        return GitInitedFolder(directory: directory, folder: folder, host: host, board: board, gitKey: gitKey)
    }
}
