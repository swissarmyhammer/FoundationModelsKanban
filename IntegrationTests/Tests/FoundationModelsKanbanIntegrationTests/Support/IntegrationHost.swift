import Foundation
import FoundationModelsKanban

/// The host of the sessions of the integration tests, `KanbanHost.shared`.
///
/// The host has its default configuration: the default locator, and a search with no embedder.
enum IntegrationHost {
    /// Makes a session of `KanbanHost.shared`.
    ///
    /// - Parameters:
    ///   - workingDirectory: The working directory of the session.
    ///   - actor: The name of the session actor.
    /// - Returns: The session view.
    /// - Throws: The errors of `KanbanHost.session(workingDirectory:actor:)`.
    static func session(workingDirectory: URL, actor: String) async throws -> KanbanGraph {
        try await KanbanHost.shared.session(workingDirectory: workingDirectory, actor: actor)
    }
}
