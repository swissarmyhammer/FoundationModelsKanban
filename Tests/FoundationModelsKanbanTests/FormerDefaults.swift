import FoundationModelsExtras
import Foundation

/// The former defaults of hosting that a test states for a session, so that it keeps the behaviour that it had before
/// the host had to state them (Extras numbers-required, b87da43). A test is a host, so it states each value, and this
/// type names the source of each one.
enum FormerDefaults {
    /// The settle period of a background call of a session: 6 s. The source is the former Extras default
    /// `ToolMount.defaultInlineSettleGrace`, which Extras removed in numbers-required.
    static let inlineSettleGrace: TimeInterval = 6

    /// The corrective retry cap of an `OperationTool` of a session: 2. The source is the former default of the
    /// `retryCap:` parameter of the Extras `OperationTool` init, which Extras removed in numbers-required.
    static let correctiveRetryCap = 2

    /// The presence of a user in a session: interactive. The source is the former default of the `userPresence:`
    /// parameter of the Extras `RunPlane` init, which Extras removed in numbers-required.
    static let userPresence = UserPresence.interactive

    /// Makes the run plane of a test session with ``userPresence``.
    ///
    /// - Returns: The run plane.
    static func runPlane() -> RunPlane {
        RunPlane(userPresence: userPresence)
    }
}
