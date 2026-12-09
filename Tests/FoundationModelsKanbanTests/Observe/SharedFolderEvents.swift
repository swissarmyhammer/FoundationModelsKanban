import FolderWatch
import FolderWatchTestSupport
@testable import FoundationModelsKanban

extension GivenFolderEvents {
    /// The fake FSEvents service of each host of the test run that has no service of its own.
    ///
    /// A test that waits for an event of fseventsd tests macOS under load: on a busy machine, the event comes late or
    /// does not come. Thus each such host watches with ``FolderWatcher/testHosts``, whose service is this one, and a
    /// wait of ``FolderEventWait`` gives the event of the path that the test changed. The watcher and the engine are
    /// the real ones.
    ///
    /// Each test changes its own temporary folder, and the watcher gives an event only to the watches of the folder of
    /// the event, so a test gets no event of a different test.
    static let shared = GivenFolderEvents()
}

extension FolderWatcher {
    /// The one folder watcher of each host of the test run that has no service of its own, over
    /// ``GivenFolderEvents/shared``, with the default grouping latency of FolderWatch. The hosts share it, the same as
    /// the hosts and the packages of one process share one watcher. A test that gives events of its own makes its own
    /// `FolderWatcher(events:)`, so that no host of a different test changes the stream or the proofs of its folders.
    static let testHosts = FolderWatcher(events: GivenFolderEvents.shared)
}

extension KanbanHost {
    /// The host of the test run that has the default configuration of a host of an app: the git readers, the system
    /// clock, and the files. It watches with ``FolderWatcher/testHosts``, the one watcher of the tests. A test that
    /// reads a folder with no session, or that opens a session the same way as an app, uses it.
    ///
    /// The host gets no `warningTo:` logger, so it is not in ``KanbanHost/liveAppHostCount``: only the tests of
    /// `AppHostCountTests` make a host that is in the count.
    static let testProcess = KanbanHost(configuration: HostConfiguration(), watchingWith: .testHosts)
}
