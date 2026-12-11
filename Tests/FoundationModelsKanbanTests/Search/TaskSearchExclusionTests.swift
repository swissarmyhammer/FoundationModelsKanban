import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests that the steps of one ``TaskSearch`` run one at a time (divergence.md §59, card ^zn36fq4).
///
/// A search puts the tasks of its snapshot into the catalog of the searcher, and then searches the catalog. A commit
/// also puts the tasks of the board into the catalog. With no serial gate for a query, the two can come at the same
/// time, and a search could then find the catalog of a different state of the board. So the catalog update of a search
/// and its search are one step, and each other update of the catalog waits for it.
@Suite("Search: a search step and a catalog update of one board do not overlap", .watcherBudget)
struct TaskSearchExclusionTests {
    @Test("A search and a catalog update wait while a step of the search runs, and then they run")
    func searchAndUpdateWaitForARunningStep() async throws {
        let fixture = try QueryFixture()
        let search = await fixture.makeSearch()
        let step = TestGate(named: "a running step of the search")
        TestTeardown.atEnd { step.release() }
        _ = TestTeardown.track(
            Task {
                await search.exclusion.run(inSlot: {
                    step.recordArrival()
                    try? await step.waitUntilReleased()
                })
            })
        await step.waitForArrival()
        let searching = TestTeardown.track(
            Task {
                try await TaskSearchTests.hits(
                    searchingWith: TaskSearchTests.query(TaskSearchTests.titleWord), in: fixture, using: search)
            })
        let updating = TestTeardown.track(
            Task { await search.update(from: BoardView(of: fixture.graph, inBoard: DependencyMarkersTests.boardKey)) })

        try await EventLogTests.waitUntil(
            waitingFor: "the search and the update in the queue of the step", at: "the search"
        ) {
            await search.exclusion.waitingCount == 2
        }
        step.release()
        let hits = try await HostTasksTests.requireValue(of: searching, waitingFor: "the search, after the step")
        try await HostTasksTests.requireEnd(of: updating, waitingFor: "the update, after the step")
        #expect(hits.count == 1)
    }
}
