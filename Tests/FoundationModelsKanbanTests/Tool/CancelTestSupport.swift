import FolderWatch
import FolderWatchTestSupport
import Foundation
import FoundationModelsExtras
import Synchronization
import Testing

@testable import FoundationModelsKanban

/// The board and the calls that the tests of a cancelled call (divergence.md §50) share.
enum CancelBoard {
    /// The title of the task that a person adds before the test.
    static let keptTitle = "Kept task"

    /// The query that reads the title of each task of the board.
    static let titlesQuery = "{ board { tasks { items { title } } } }"

    /// The id of the client of ``person``.
    static let personClientID = "test-client"

    /// A client of a person: a viewer with a person. A call with this viewer writes as the person.
    static let person = GraphQLViewer(
        clientId: personClientID, actor: GraphQLActor(id: "local/tester", name: "Tester"))

    /// Gives the mutation that adds a task.
    ///
    /// - Parameter title: The title of the task.
    /// - Returns: The mutation document.
    static func addTask(titled title: String) -> String {
        #"mutation { addTask(input: { title: "\#(title)" }) { title } }"#
    }

    /// Makes an engine on a new empty repo with a board that has one task, which a person added.
    ///
    /// - Parameters:
    ///   - directory: The temporary directory.
    ///   - observer: Gets a call when each call starts and ends, or `nil` for no calls.
    /// - Returns: The engine.
    static func makeBoard(
        in directory: TemporaryDirectory,
        reportingTo observer: (any KanbanCallObserver)? = nil
    ) async throws -> KanbanGraph {
        let root = try KanbanGraphTests.makeEmptyRepo(in: directory)
        let graph = try KanbanGraphTests.makeGraph(at: root, reportingTo: observer)
        let kept = try await graph.execute(
            query: addTask(titled: keptTitle), variables: [:], operationName: nil, viewer: person)
        try #require(try codes(of: kept).isEmpty, "\(kept)")
        return graph
    }

    /// Gives the `extensions.code` of each error of a response, or an empty list for a response with no `errors`.
    ///
    /// - Parameter response: The response JSON text.
    /// - Returns: The codes.
    static func codes(of response: String) throws -> [String] {
        guard try KanbanGraphTests.object(of: response)["errors"] != nil else {
            return []
        }
        return try NameRewriteTests.errorCodes(of: response)
    }

    /// Gives the title of each task of the board.
    ///
    /// - Parameter graph: The engine.
    /// - Returns: The titles, in the order of the board.
    static func titles(on graph: KanbanGraph) async throws -> [String] {
        let response = try await graph.execute(query: titlesQuery, variables: [:], operationName: nil)
        let board = try KanbanGraphTests.object(named: "board", in: response)
        let page = try #require(board["tasks"] as? [String: Any], "\(response)")
        let items = try #require(page["items"] as? [[String: Any]], "\(response)")
        return items.compactMap { item in item["title"] as? String }
    }
}

/// Runs a call in a task that is cancelled before the call starts.
enum CancelledCall {
    /// Runs an operation in a new task, which cancels itself first, and waits for it.
    ///
    /// - Parameter operation: The call.
    /// - Returns: The value of the call.
    /// - Throws: The error of the call.
    static func run<Value: Sendable>(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let call = Task {
            withUnsafeCurrentTask { task in task?.cancel() }
            return try await operation()
        }
        return try await call.value
    }
}

/// Holds each call of a view at its start until the test releases ``start``.
final class HeldCallProbe: KanbanCallObserver {
    /// The gate of each call start. The release is permanent.
    let start = TestGate()

    /// Records the arrival of a call at ``start``, and waits until the test releases it.
    func callDidStart() async {
        start.recordArrival()
        // A cancel of the task of the call ends the hold.
        try? await start.waitUntilReleased()
    }

    /// Does nothing: no test of the held call reads the end of a call.
    func callDidFinish() {}
}

/// A fake FSEvents service whose streams give no events, as ``QuietFolderEvents``, and which refuses each stream that
/// watches one folder, after the test asks for it.
final class RefusingFolderEvents: FolderEventService {
    /// The service that gives the streams.
    private let quiet = QuietFolderEvents()

    /// The event path of the folder whose streams the service refuses, or `nil` while it refuses none.
    private let refused = Mutex<String?>(nil)

    /// Makes each later start of a stream that watches a folder fail.
    ///
    /// - Parameter folder: The folder.
    func refuseStreams(watching folder: URL) {
        let path = Self.comparable(FolderWatcher.eventPath(of: folder))
        refused.withLock { refused in refused = path }
    }

    /// Gives the next event id of the quiet service.
    ///
    /// - Returns: The event id.
    func currentEventID() -> FSEventStreamEventId {
        quiet.currentEventID()
    }

    /// Starts a stream of the quiet service, unless the stream watches the refused folder.
    ///
    /// - Parameters:
    ///   - paths: The paths of the folders of the stream.
    ///   - groupingLatency: The grouping latency of the stream.
    ///   - queue: The queue of the events.
    ///   - deliver: Gets each group of events.
    /// - Returns: The stream, or `nil` for a stream of the refused folder.
    func startStream(
        watching paths: [String],
        groupingLatency: Duration,
        on queue: DispatchQueue,
        delivering deliver: @escaping @Sendable ([FolderEvent]) -> Void
    ) -> (any FolderEventStream)? {
        let refusedPath = refused.withLock { refused in refused }
        guard !paths.contains(where: { path in Self.comparable(path) == refusedPath }) else {
            return nil
        }
        return quiet.startStream(watching: paths, groupingLatency: groupingLatency, on: queue, delivering: deliver)
    }

    /// Writes nothing: the streams give no event of a marker.
    ///
    /// - Parameters:
    ///   - path: The folder of the marker.
    ///   - access: The access that the marker keeps.
    func writeMarker(atFolder path: String, keeping access: FolderAccess) {
        quiet.writeMarker(atFolder: path, keeping: access)
    }

    /// Gives a path with no slash at its end, so that two spellings of one folder are equal.
    ///
    /// - Parameter path: The path.
    /// - Returns: The path with no slash at its end.
    private static func comparable(_ path: String) -> String {
        URL(filePath: path).path(percentEncoded: false).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}
