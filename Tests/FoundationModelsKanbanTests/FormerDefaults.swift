import FoundationModelsExtras
import ULID
import Foundation

/// The former defaults of hosting that a test states for a session, so that it keeps the behaviour that it had before
/// the host had to state them. A test is a host, so it states each value, and this type names the source of each one:
/// a line of Extras f5e364f (the pin before 2ba803a) and the commit of Extras that removed it, or the commit of Extras
/// that added a parameter with no default and the behaviour before it.
enum FormerDefaults {
    /// The settle period of a background call of a session: 6 s. The source is the former Extras default
    /// `ToolMount.defaultInlineSettleGrace` (Extras f5e364f, `Sources/FoundationModelsExtras/Hosting/ToolMount.swift`),
    /// which Extras b87da43 (numbers-required) removed.
    static let inlineSettleGrace: TimeInterval = 6

    /// The corrective retry cap of an `OperationTool` of a session: 2. The source is the former default of the
    /// `retryCap:` parameter of the Extras `OperationTool` init (Extras f5e364f,
    /// `Sources/Operations/OperationTool.swift`), which Extras b87da43 (numbers-required) removed.
    static let correctiveRetryCap = 2

    /// The presence of a user in a session: interactive. The source is the former default of the `userPresence:`
    /// parameter of the Extras `RunPlane` init (Extras f5e364f,
    /// `Sources/FoundationModelsExtras/Hosting/RunPlaneActor.swift`), which Extras b49e1b8 (safety-required) removed.
    static let userPresence = UserPresence.interactive

    /// The working directory of a test session: none (`nil`, a session with no folder). The source is Extras b94e3c5
    /// (working-directory), which added the `workingDirectory:` parameter of the `ToolContext` init and of
    /// `childSite`, with no default. Before it, a session had no working directory.
    static let workingDirectory: URL? = nil

    /// Makes the run plane of a test session with ``userPresence``.
    ///
    /// - Returns: The run plane.
    static func runPlane() -> RunPlane {
        RunPlane(userPresence: userPresence)
    }

    /// Makes the context of one tool call of a new test session, with the former defaults of this type and a sink of
    /// the person notices that drops each notice.
    ///
    /// - Parameters:
    ///   - tool: The name of the tool of the call. The op string of the call is the same name.
    ///   - sink: The sink that gets each event of the call.
    ///   - completionToken: The completion token of the call. The default is a new token.
    ///   - modelTextBudget: The budget of the model text of the call, or `nil` for none. The default is `nil`.
    /// - Returns: The context, with a new session.
    static func toolContext(
        of tool: String,
        postingTo sink: any OperationEventSink,
        completionToken: String = ToolContext.makeCompletionToken(),
        modelTextBudget: ModelTextBudget? = nil
    ) -> ToolContext {
        ToolContext(
            sessionID: ULID(), runPlane: runPlane(), sink: sink, tool: tool, op: tool,
            completionToken: completionToken, isCancelled: { false },
            inlineSettleGrace: inlineSettleGrace, correctiveRetryCap: correctiveRetryCap,
            personNoticeSink: DroppingPersonNoticeSink(), workingDirectory: workingDirectory,
            modelTextBudget: modelTextBudget)
    }
}
