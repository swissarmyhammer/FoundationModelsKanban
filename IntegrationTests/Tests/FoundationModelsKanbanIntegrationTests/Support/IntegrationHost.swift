import FolderWatch
import Foundation
import FoundationModelsKanban

/// The one host of the integration test process, with the one ``FolderWatcher`` of the process, as the host package
/// of a process makes them.
///
/// The host has its default configuration: the default locator, and a search with no embedder.
enum IntegrationHost {
    /// The one host of the process. It watches with a `FolderWatcher` of the FSEvents service of the system.
    static let host = KanbanHost(watchingWith: FolderWatcher())

    /// Makes a session of ``host``.
    ///
    /// - Parameters:
    ///   - workingDirectory: The working directory of the session.
    ///   - actor: The name of the session actor.
    /// - Returns: The session view.
    /// - Throws: The errors of `KanbanHost.session(workingDirectory:actor:)`.
    static func session(workingDirectory: URL, actor: String) async throws -> KanbanGraph {
        try await host.session(workingDirectory: workingDirectory, actor: actor)
    }
}
