import FolderWatch
import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests that the folders of the tests are in the run folder of ``TestFolderRoot``. The run folder must be in
/// `/private/tmp`. Its name must hold the user ID of the account that runs the tests, and a UUID. A fixed shared
/// folder such as `/tmp/fmk-tests` can belong to a different account. Then each write in it fails
/// (`NSCocoaErrorDomain` code 513).
@Suite("Test folder root: the folders of the tests are in a run folder of this account in /private/tmp")
struct TestFolderRootTests {
    /// The folder that holds `/tmp`, with a slash at the end. FSEvents gives the paths of `/tmp` in this folder.
    static let privateTemporaryPrefix = "/private/tmp/"

    /// The prefix of the name of the run folder. The user ID, a separator, and the UUID follow it.
    static let runFolderNamePrefix = "fmk-tests-"

    /// The separator between the user ID and the UUID in the name of the run folder.
    static let nameSeparator = "-"

    /// The start of the name of the run folder: the prefix, the user ID of this account, and the separator.
    static var runFolderNameStart: String {
        runFolderNamePrefix + String(getuid()) + nameSeparator
    }

    /// Gives the UUID at the end of the name of the run folder.
    ///
    /// - Returns: The UUID, or `nil` when the name does not start with ``runFolderNameStart`` or its end is not a UUID.
    /// - Throws: An error when the run folder cannot be made.
    static func runFolderNameUUID() throws -> UUID? {
        let name = try TestFolderRoot.runFolder().lastPathComponent
        guard name.hasPrefix(runFolderNameStart) else {
            return nil
        }
        return UUID(uuidString: String(name.dropFirst(runFolderNameStart.count)))
    }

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

    @Test("The name of the run folder is the prefix, the user ID of this account, a separator, and a UUID")
    func runFolderNameHoldsUserIDAndUUID() throws {
        #expect(try Self.runFolderNameUUID() != nil)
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
