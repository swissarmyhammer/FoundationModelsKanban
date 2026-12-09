import Foundation
import FoundationModelsExtras
import FoundationModelsMultitool
import Testing

@testable import FoundationModelsKanban

/// Tests that a session view of a host that stays open goes away when its last holder releases it. The host of the
/// process stays open for the life of the process, so its engines and their file watchers stay. They must not keep a
/// view alive.
@Suite("A session view of an open host goes away at its release", .watcherBudget)
struct SessionReleaseTests {
    /// Expects that a view that no one holds any more goes away while its host stays open.
    @Test("The release of a view of an open host releases the view")
    func viewOfOpenHostGoesAway() async throws {
        try await Self.expectRelease { _ in }
    }

    /// Expects that the catalog group of a view, which the tool of the view gives, does not keep the view alive.
    @Test("The release of the catalog group of a view releases the view")
    func groupOfViewGoesAway() async throws {
        try await Self.expectRelease { graph in _ = try KanbanOperationTool(graph: graph).graphQLGroups }
    }

    /// Expects that a composed schema of the catalog group of a view does not keep the view alive.
    @Test("The release of a composed schema of the catalog group of a view releases the view")
    func composedGroupOfViewGoesAway() async throws {
        try await Self.expectRelease { graph in _ = try ComposedGraphQLSchema(groups: [graph.catalogGroup]) }
    }

    /// Makes a view of an open host, gives it to `body`, and expects that the view goes away after the release.
    ///
    /// - Parameter body: Uses the view.
    /// - Throws: An error when the fixture cannot be written, the view cannot open, or `body` throws.
    private static func expectRelease(after body: (KanbanGraph) throws -> Void) async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let host = HostFixture.makeHost()
        weak let released: KanbanGraph?
        do {
            let graph = try await host.session(workingDirectory: directory.url, actor: KanbanHostTests.firstActor)
            released = graph
            try body(graph)
        }
        let isReleased = released == nil
        await host.close()
        #expect(isReleased)
    }
}
