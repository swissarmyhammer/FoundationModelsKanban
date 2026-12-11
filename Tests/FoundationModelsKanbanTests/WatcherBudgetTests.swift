import Testing

@testable import FoundationModelsKanban

/// Tests the ``SerialGate`` with more than one slot, as the ``WatcherBudget`` uses it to limit the number of tests
/// that hold a file watcher.
@Suite("Watcher budget", .teardown)
struct WatcherBudgetTests {
    /// Counts the operations that run at the same time, and the most that ran at the same time.
    private actor Meter {
        /// The number of operations that run now.
        private var running = 0

        /// The most operations that ran at the same time.
        private(set) var peak = 0

        /// Records the start of an operation.
        func begin() {
            running += 1
            peak = max(peak, running)
        }

        /// Records the end of an operation.
        func end() {
            running -= 1
        }
    }

    /// An error that an operation throws.
    private struct OperationFailure: Error {}

    /// The number of slots of the gate in the limit test.
    static let limitSlots = 2

    /// The number of operations in the limit test. This is much more than ``limitSlots``.
    static let limitOperations = 12

    /// The number of times that each operation of the limit test yields, so that the operations overlap.
    static let yieldsPerOperation = 20

    /// The value that the operation after a thrown error gives.
    static let valueAfterError = 7

    @Test("No more operations than the slots run at the same time, and each operation runs")
    func slotsLimitTheOperations() async throws {
        let budget = SerialGate(slots: Self.limitSlots)
        let meter = Meter()
        // Each operation runs in a task of its own. A lost slot leaves an operation at the gate, where a cancel cannot
        // end it, so the test bounds each operation with a wait that does not wait for the operation after the limit.
        let operations = (0..<Self.limitOperations).map { index in
            TestTeardown.track(
                Task {
                    await budget.run {
                        await meter.begin()
                        for _ in 0..<Self.yieldsPerOperation {
                            await Task.yield()
                        }
                        await meter.end()
                        return index
                    }
                })
        }
        var finished = Set<Int>()
        for (index, operation) in operations.enumerated() {
            finished.insert(
                try await HostTasksTests.requireValue(
                    of: operation, waitingFor: "the end of operation \(index) of the budget"))
        }
        #expect(finished == Set(0..<Self.limitOperations))
        #expect(await meter.peak <= Self.limitSlots)
    }

    @Test("A slot is free again after an operation throws")
    func throwFreesTheSlot() async {
        let budget = SerialGate(slots: 1)
        await #expect(throws: OperationFailure.self) {
            try await budget.run { () async throws -> Int in throw OperationFailure() }
        }
        let value = await budget.run { Self.valueAfterError }
        #expect(value == Self.valueAfterError)
    }
}
