import FoundationModelsExtras
import Synchronization

/// The embedder of the search of one board engine (card ^tz2k7k4): it gives each call to the embedder of the host,
/// and runs each call in the tasks of the host (``HostTasks/runUnlessRefused(_:_:)``).
///
/// Thus the close of the host waits for each embed that runs, also of an engine that no one keeps any more, and
/// refuses each later embed. A retired engine refuses each new embed too (``refuseNewWork()``): a search of a retired
/// board gives its result with no new embedding, ranked by the keyword signals, the same as when the embedder fails.
/// No embed of the host thus runs after its close returns.
final class BoardEmbedder: PooledEmbedding {
    /// The embedder of the host.
    private let embedder: any PooledEmbedding

    /// The tasks of the host.
    private let tasks: HostTasks

    /// `true` after ``refuseNewWork()``.
    private let refusesWork = Mutex(false)

    /// Makes the embedder of one engine.
    ///
    /// - Parameters:
    ///   - embedder: The embedder of the host.
    ///   - tasks: The tasks of the host, where each call runs.
    init(embeddingWith embedder: any PooledEmbedding, keepingTasksIn tasks: HostTasks) {
        self.embedder = embedder
        self.tasks = tasks
    }

    /// Makes each later call throw ``BoardEmbedRefusal/retiredBoard``. The engine calls it when it retires. A call
    /// that runs already goes on.
    func refuseNewWork() {
        refusesWork.withLock { refuses in refuses = true }
    }

    /// The identity of the embedder of the host, so that the search compares the vectors of this embedder as the
    /// vectors of that embedder.
    var embeddingIdentity: EmbeddingIdentity? {
        embedder.embeddingIdentity
    }

    /// Embeds texts with the embedder of the host.
    ///
    /// - Parameter texts: The texts.
    /// - Returns: One vector for each text.
    /// - Throws: A ``BoardEmbedRefusal`` when the engine retired or the host closed, or the error of the embedder.
    func embed(texts: [String]) async throws -> [[Float]] {
        try await run { [embedder] in try await embedder.embed(texts: texts) }
    }

    /// Gives the token limit of the embedder of the host.
    ///
    /// - Returns: The limit, or `nil` when the embedder has no limit.
    /// - Throws: A ``BoardEmbedRefusal`` when the engine retired or the host closed, or the error of the embedder.
    func tokenLimit() async throws -> Int? {
        try await run { [embedder] in try await embedder.tokenLimit() }
    }

    /// Counts the tokens of texts with the embedder of the host.
    ///
    /// - Parameter texts: The texts.
    /// - Returns: The count of each text.
    /// - Throws: A ``BoardEmbedRefusal`` when the engine retired or the host closed, or the error of the embedder.
    func tokenCounts(of texts: [String]) async throws -> [Int] {
        try await run { [embedder] in try await embedder.tokenCounts(of: texts) }
    }

    /// Runs one call of the embedder of the host in the tasks of the host, unless the engine retired or the host
    /// closed.
    ///
    /// - Parameter operation: The call.
    /// - Returns: The value of the call.
    /// - Throws: A ``BoardEmbedRefusal`` when the call does not run, or the error of the call.
    private func run<Value: Sendable>(_ operation: @escaping @Sendable () async throws -> Value) async throws -> Value {
        guard !refusesWork.withLock({ refuses in refuses }) else {
            throw BoardEmbedRefusal.retiredBoard
        }
        guard let value = try await tasks.runUnlessRefused(.embed, operation) else {
            throw BoardEmbedRefusal.closedHost
        }
        return value
    }
}

/// Why the embedder of a board engine did not run a call (``BoardEmbedder``). The search then ranks by the keyword
/// signals, the same as when the embedder fails.
enum BoardEmbedRefusal: Error, Equatable {
    /// The engine retired: its folder moved away from its root path.
    case retiredBoard

    /// The close of the host started.
    case closedHost
}
