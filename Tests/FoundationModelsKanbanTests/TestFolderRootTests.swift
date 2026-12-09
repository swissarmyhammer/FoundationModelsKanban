import FolderWatch
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests that the folders of the tests are in the run folder of ``TestFolderRoot``, that the run folder is in
/// `/private/tmp`, and that its name holds the user ID of the account that runs the tests. A fixed shared folder such
/// as `/tmp/fmk-tests` can belong to a different account, and then each write in it fails (`NSCocoaErrorDomain` code
/// 513).
@Suite("Test folder root: the folders of the tests are in a run folder of this account in /private/tmp")
struct TestFolderRootTests {
    /// The folder that holds `/tmp`, with a slash at the end. FSEvents gives the paths of `/tmp` in this folder.
    static let privateTemporaryPrefix = "/private/tmp/"

    /// The separator of the parts of the name of the run folder.
    static let nameSeparator: Character = "-"

    /// Gives the path of the run folder with a slash at the end.
    ///
    /// - Returns: The path.
    /// - Throws: An error when the run folder cannot be made.
    static func runFolderPrefix() throws -> String {
        try TestFolderRoot.runFolder().path + "/"
    }

    @Test("Two calls in one process give the same run folder")
    func runFolderIsSameInOneProcess() throws {
        #expect(try TestFolderRoot.runFolder() == TestFolderRoot.runFolder())
    }

    @Test("FSEvents gives the run folder in /private/tmp")
    func runFolderEventPathIsInPrivateTemporaryFolder() throws {
        let eventPath = FolderWatcher.eventPath(of: try TestFolderRoot.runFolder())
        #expect(eventPath.hasPrefix(Self.privateTemporaryPrefix))
    }

    @Test("The name of the run folder holds the user ID of this account")
    func runFolderNameHoldsUserID() throws {
        let nameParts = try TestFolderRoot.runFolder().lastPathComponent.split(separator: Self.nameSeparator)
        #expect(nameParts.contains(Substring(String(getuid()))))
    }

    @Test("The path of the run folder is its canonical path, the form of each path that the package gives")
    func runFolderPathIsCanonicalPath() throws {
        let folder = try TestFolderRoot.runFolder()
        #expect(folder.canonicalPath == folder.path)
    }

    @Test("A temporary directory is in the run folder")
    func temporaryDirectoryIsInRunFolder() throws {
        let directory = try TemporaryDirectory()
        #expect(directory.url.path.hasPrefix(try Self.runFolderPrefix()))
    }

    @Test("A git sandbox is in the run folder")
    func gitSandboxIsInRunFolder() throws {
        let sandbox = try GitSandbox()
        #expect(sandbox.root.path.hasPrefix(try Self.runFolderPrefix()))
    }
}
