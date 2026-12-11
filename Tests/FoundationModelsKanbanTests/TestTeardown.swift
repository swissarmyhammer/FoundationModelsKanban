import Foundation
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// What a test must end when it ends, on each exit: a return, a thrown error, and a `TaskEndTimeout`.
///
/// A test that starts an unstructured `Task`, or that hands a host or a graph to a helper, registers each of them in
/// the teardown of the test. The test does not end them itself, and it has no `defer` for them. The trait
/// ``TeardownTrait`` runs ``finish()`` after the test body, so no path of the test can skip it.
///
/// ``finish()`` does the steps in this order, each in the reverse order of its registration:
/// 1. It runs each release (``atEnd(_:)``), for example the release of a gate that holds a task.
/// 2. It cancels each task (``track(_:)``).
/// 3. It closes each host and graph (``closeAtEnd(_:)``).
/// 4. It waits, at most ``FolderEventWait/timeLimit`` for each task, until the task ends.
/// 5. It lets go of each kept resource (``keep(_:)``), for example a temporary directory, so the directory is removed
///    after the last task and the last host.
///
/// A cancel does not end a task at a non-cancellable gate of the engine. The close of its host ends that task, and
/// the wait of step 4 shows that it ended, so no task outlives the test and uses a directory that is gone.
final class TestTeardown: @unchecked Sendable {
    /// What the teardown holds until ``finish()``.
    private struct Registry {
        /// The releases, in the order of their registration.
        var releases: [@Sendable () -> Void] = []

        /// The cancels of the tasks, in the order of their registration.
        var cancels: [@Sendable () -> Void] = []

        /// The closes of the hosts and graphs, in the order of their registration.
        var closes: [@Sendable () async -> Void] = []

        /// The waits for the end of the tasks, in the order of their registration. Each gives `true` when its task
        /// ended before the time limit.
        var ends: [@Sendable () async -> Bool] = []

        /// The resources that stay alive until the end.
        var resources: [Kept] = []
    }

    /// A kept resource. The value is only held, never read, so it needs no safe sharing.
    private struct Kept: @unchecked Sendable {
        /// The resource.
        let value: Any
    }

    /// The teardown of the test that runs now. The scope of the trait sets it.
    @TaskLocal private static var scoped: TestTeardown?

    /// The registry, behind a lock, because a task of the test can register too.
    private let registry = Mutex(Registry())

    /// Runs a test body with a new teardown, and then ends everything that the body registered. The end runs on each
    /// exit of the body.
    ///
    /// - Parameter body: The test.
    /// - Throws: The error of the body.
    static func scope(_ body: @Sendable () async throws -> Void) async throws {
        let teardown = TestTeardown()
        do {
            try await $scoped.withValue(teardown) {
                try await body()
            }
        } catch {
            await teardown.finish()
            throw error
        }
        await teardown.finish()
    }

    /// Closes a host when the test ends, also when the test throws. Each factory of a host of the tests calls it, so a
    /// test closes no host that it made with a factory. A host that a suite without the trait ``TeardownTrait`` made
    /// is not closed: the suites with a task or a host have the trait.
    ///
    /// - Parameter host: The host.
    /// - Returns: The same host, so a factory can write `return TestTeardown.closeAtEnd(KanbanHost(...))`.
    @discardableResult
    static func closeAtEnd(_ host: KanbanHost) -> KanbanHost {
        scoped?.register { registry in
            registry.closes.append { _ = await HostTasksTests.ends(Task { await host.close() }) }
        }
        return host
    }

    /// Closes a session graph when the test ends, also when the test throws. The close of a graph that owns its host
    /// closes the host.
    ///
    /// - Parameter graph: The graph.
    /// - Returns: The same graph.
    @discardableResult
    static func closeAtEnd(_ graph: KanbanGraph) -> KanbanGraph {
        scoped?.register { registry in
            registry.closes.append { _ = await HostTasksTests.ends(Task { await graph.close() }) }
        }
        return graph
    }

    /// Keeps a resource alive until the end of the test, after each task and each close, so that the resource is not
    /// gone while a task uses it. A ``TemporaryDirectory`` keeps itself, so a test keeps only the other fixtures that
    /// hold a folder. Outside a scope of the trait it does nothing.
    ///
    /// - Parameter resource: The resource, for example a ``TemporaryDirectory``, or a fixture that holds one.
    /// - Returns: The same resource.
    @discardableResult
    static func keep<Resource>(_ resource: Resource) -> Resource {
        scoped?.register { registry in registry.resources.append(Kept(value: resource)) }
        return resource
    }

    /// Cancels a task when the test ends, and waits at most ``FolderEventWait/timeLimit`` until it ends, also when the
    /// test throws.
    ///
    /// - Parameter task: The task.
    /// - Returns: The same task.
    @discardableResult
    static func track<Value: Sendable, Failure: Error>(_ task: Task<Value, Failure>) -> Task<Value, Failure> {
        current.register { registry in
            registry.cancels.append { task.cancel() }
            registry.ends.append { await HostTasksTests.ends(task) }
        }
        return task
    }

    /// Runs a step when the test ends, before the cancel of the tasks and the close of the hosts. Use it for the
    /// release of a gate that holds a task: a task that waits at a gate does not end at a cancel.
    ///
    /// - Parameter release: The step.
    static func atEnd(_ release: @escaping @Sendable () -> Void) {
        current.register { registry in registry.releases.append(release) }
    }

    /// The teardown of the running test. A test outside a scope of ``TeardownTrait`` gets a teardown that nothing
    /// finishes, and the test records an issue, so a suite without the trait does not skip its ends in silence.
    private static var current: TestTeardown {
        guard let scoped else {
            Issue.record("The suite of this test has no `.teardown` trait, so nothing ends what the test registered.")
            return TestTeardown()
        }
        return scoped
    }

    /// Changes the registry.
    ///
    /// - Parameter change: The change.
    private func register(_ change: (inout Registry) -> Void) {
        registry.withLock { registry in change(&registry) }
    }

    /// Does the steps of the type description, one time.
    private func finish() async {
        let held = registry.withLock { registry in
            defer { registry = Registry() }
            return registry
        }
        for release in held.releases.reversed() {
            release()
        }
        for cancel in held.cancels.reversed() {
            cancel()
        }
        for close in held.closes.reversed() {
            await close()
        }
        for end in held.ends.reversed() {
            _ = await end()
        }
        withExtendedLifetime(held.resources) {}
    }
}

/// The trait that ends what a test registered in its ``TestTeardown``, on each exit of the test.
struct TeardownTrait: SuiteTrait, TestTrait, TestScoping {
    /// The trait applies to each test of the suite, and of each suite in it. A recursive trait must be a `TestTrait`
    /// too, or the test runner stops when it makes the plan of the run.
    var isRecursive: Bool { true }

    /// Runs a test case with a teardown. The scope of a suite has none.
    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        guard testCase != nil else {
            return try await function()
        }
        try await TestTeardown.scope(function)
    }
}

extension Trait where Self == TeardownTrait {
    /// Ends what each test of the suite registered in its ``TestTeardown``. A suite with `.watcherBudget` has it
    /// already.
    static var teardown: Self {
        TeardownTrait()
    }
}
