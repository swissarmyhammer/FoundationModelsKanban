import Foundation
import Testing

/// Tests the run of the `git` program of the tests (``GitProcess``). The tests make their repos with it, and many
/// tests run at the same time.
@Suite("Git process of the tests")
struct GitProcessTests {

    /// The number of bytes that the flood command writes to the standard error. This is more than the buffer of a
    /// pipe, so a writer that nobody reads stops until a reader empties the pipe.
    static let floodSize = 200_000

    /// The word that the flood command writes to the standard output, on one line, after it writes the standard
    /// error.
    static let floodWord = "done"

    /// The arguments of a git alias that writes ``floodSize`` bytes to the standard error, and then ``floodWord`` to
    /// the standard output.
    static let floodArguments = ["-c", "alias.flood=!head -c \(floodSize) /dev/zero >&2; echo \(floodWord)", "flood"]

    /// The time that the slow command runs. This is much longer than ``shortGitLimit``.
    static let slowCommandDuration = Duration.seconds(slowCommandSeconds)

    /// The number of seconds in ``slowCommandDuration``.
    private static let slowCommandSeconds = 5

    /// The arguments of a git alias that runs for ``slowCommandDuration``.
    static let slowArguments = ["-c", "alias.slow=!sleep \(slowCommandDuration.components.seconds)", "slow"]

    /// The time limit of the slow command.
    static let shortGitLimit = Duration.milliseconds(shortGitLimitMilliseconds)

    /// The number of milliseconds in ``shortGitLimit``.
    private static let shortGitLimitMilliseconds = 300

    /// The name of the file where the slow command writes the process id of git.
    static let pidFileName = "git.pid"

    /// The time that the command of the cancel test runs when no cancel stops it. It is much longer than
    /// ``slowCommandDuration``. The test measures from before the start of git, and a start of git on a loaded CI
    /// runner can take some seconds. A cancel that does not stop git still fails the test.
    static let cancelledCommandDuration = Duration.seconds(cancelledCommandSeconds)

    /// The number of seconds in ``cancelledCommandDuration``.
    private static let cancelledCommandSeconds = 60

    /// Gives the arguments of a git alias that writes the process id of git to a file, and then runs for
    /// ``cancelledCommandDuration``.
    ///
    /// The alias runs in a shell whose parent process is git, so `$PPID` in the shell is the process id of git.
    ///
    /// - Parameter file: The file that gets the process id.
    /// - Returns: The arguments after `git`.
    static func slowArguments(recordingPIDIn file: URL) -> [String] {
        let seconds = cancelledCommandDuration.components.seconds
        return ["-c", "alias.slowchild=!echo $PPID > '\(file.path)'; sleep \(seconds)", "slowchild"]
    }

    /// Reads the process id that the slow command wrote.
    ///
    /// - Parameter file: The file of the process id.
    /// - Returns: The process id, or `nil` when the file does not hold a process id yet.
    static func recordedPID(in file: URL) -> pid_t? {
        FileManager.default.contents(atPath: file.path).flatMap { bytes in
            pid_t(String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// Tells if a process ended and its parent collected its exit status, so no process has the id.
    ///
    /// - Parameter pid: The process id.
    /// - Returns: `true` when no process has the id.
    static func isGone(_ pid: pid_t) -> Bool {
        kill(pid, 0) == -1 && errno == ESRCH
    }

    @Test("A large standard error of git does not block the read of the standard output")
    func largeErrorOutputDoesNotBlock() async throws {
        let sandbox = try GitSandbox()
        let result = try await GitProcess.run(withArguments: Self.floodArguments, inDirectory: sandbox.root)
        #expect(result.status == GitProcess.successStatus)
        #expect(result.output == "\(Self.floodWord)\n")
        #expect(result.errorOutput.utf8.count == Self.floodSize)
    }

    @Test("A git command that runs longer than its time limit stops with a time-out error")
    func slowCommandTimesOut() async throws {
        let sandbox = try GitSandbox()
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: GitProcessError.timedOut(arguments: Self.slowArguments)) {
            try await GitProcess.run(
                withArguments: Self.slowArguments,
                inDirectory: sandbox.root,
                timeLimit: Self.shortGitLimit
            )
        }
        #expect(start.duration(to: clock.now) < Self.slowCommandDuration)
    }

    @Test("A cancelled git command ends at once, and its git process is gone")
    func cancelledCommandStopsGit() async throws {
        let sandbox = try GitSandbox()
        let directory = sandbox.root
        let pidFile = directory.appending(path: Self.pidFileName)
        let arguments = Self.slowArguments(recordingPIDIn: pidFile)
        let clock = ContinuousClock()
        let start = clock.now
        let git = Task<Result<GitProcess.Output, GitProcessError>, Never> {
            do throws(GitProcessError) {
                return .success(try await GitProcess.run(withArguments: arguments, inDirectory: directory))
            } catch {
                return .failure(error)
            }
        }
        defer {
            git.cancel()
            withExtendedLifetime(sandbox) {}
        }
        try await EventLogTests.waitUntil(waitingFor: "the pid of the git process", at: pidFile.path) {
            Self.recordedPID(in: pidFile) != nil
        }
        git.cancel()
        let outcome = try await HostTasksTests.requireValue(
            of: git, waitingFor: "the end of the git process, after the cancel")
        #expect(start.duration(to: clock.now) < Self.cancelledCommandDuration)
        #expect(throws: GitProcessError.cancelled(arguments: arguments)) { try outcome.get() }
        let pid = try #require(Self.recordedPID(in: pidFile))
        try await EventLogTests.waitUntil(waitingFor: "the end of the git process", at: pidFile.path) {
            Self.isGone(pid)
        }
    }
}
