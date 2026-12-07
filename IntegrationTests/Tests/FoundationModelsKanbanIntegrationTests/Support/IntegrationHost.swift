import Foundation
import FoundationModelsExtras
import FoundationModelsKanban
import Metal
import Testing

/// The host of the sessions of the integration tests, `KanbanHost.shared`, and the real model of the model tests.
///
/// The host has its default configuration: the default locator, and a search with no embedder.
///
/// The model is `mlx-community/Qwen3.8-27B-mxfp4`, the standard model of the sibling packages. `PooledModel` of
/// FoundationModelsExtras gives it as a FoundationModels `LanguageModel`. The first generation call loads it with
/// `MLXModelLoader` from the Hugging Face cache, and downloads it (about 14 GB) when the cache does not hold it. All
/// the model tests use the one ``model`` of the shared `ModelPool`, so the process loads the model one time.
enum IntegrationHost {
    /// The reference of the real model: Qwen 3.8 27B in the `mxfp4` quantization, the same reference as the Qwen 3.8
    /// tests of FoundationModelsRouter and FoundationModelsMultitool.
    private static let modelReference: ModelRef = "mlx-community/Qwen3.8-27B-mxfp4"

    /// The real model, from the shared pool of the process.
    static let model = PooledModel(ref: modelReference)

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

    /// Requires a Metal device, which MLX needs to run the model.
    ///
    /// As in the sibling packages, a model test does not skip: a machine with no Metal device fails it. A skip gives a
    /// green run that measured nothing.
    ///
    /// - Throws: An `ExpectationFailedError` when the machine has no Metal device.
    static func requireMetalDevice() throws {
        try #require(MTLCreateSystemDefaultDevice() != nil, "This machine has no Metal device, thus MLX cannot run.")
    }
}
