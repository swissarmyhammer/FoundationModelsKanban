import Foundation
import FoundationModels
import FoundationModelsExtras
import Synchronization
import Testing
import ULID

/// The caller that a test states for a call of the direct door of ``KanbanGraph``.
///
/// The door runs the gate of Extras with `refusesUnknownCaller: true` (divergence.md §51). A call is known when it
/// has a ``GraphQLViewer`` (a person or a client) or runs in a bound ``ToolContext`` (a model run). A mutation of a
/// call with neither gets `UNKNOWN_CALLER`, and the door applies nothing. So each test that changes a board states
/// its caller here: a person, a root model run, or a child run.
enum TestCaller {
    /// The tool name and the op of the context of a test model run.
    static let toolName = "kanban"

    /// The id of the client of ``person``.
    static let personClientID = "test-client"

    /// The person of ``person``.
    static let personActor = GraphQLActor(id: "local/tester", name: "Tester")

    /// A client of a person: a viewer with a person. A call with this viewer writes as the person.
    static let person = GraphQLViewer(clientId: personClientID, actor: personActor)

    /// A sink that drops each event.
    private struct DroppingSink: OperationEventSink {
        func post(event: OperationEvent) async {}
    }

    /// Makes the context of a root model run: a tool call in a session that has no parent session.
    ///
    /// - Parameter sink: The sink of the events of the run. The default drops each event.
    /// - Returns: The context.
    static func rootRun(postingTo sink: any OperationEventSink = DroppingSink()) -> ToolContext {
        ToolContext(
            sessionID: ULID(),
            runPlane: FormerDefaults.runPlane(),
            sink: sink,
            tool: toolName,
            op: toolName,
            completionToken: ToolContext.makeCompletionToken(),
            isCancelled: { false },
            inlineSettleGrace: FormerDefaults.inlineSettleGrace,
            correctiveRetryCap: FormerDefaults.correctiveRetryCap,
            personNoticeSink: DroppingPersonNoticeSink(),
            workingDirectory: FormerDefaults.workingDirectory
        )
    }

    /// Runs `body` as a tool call of a root model run: ``rootRun(postingTo:)`` is the bound ``ToolContext``.
    ///
    /// - Parameter body: The work of the call.
    /// - Returns: The value of `body`.
    /// - Throws: The error of `body`.
    static func asModelRun<Value>(_ body: () async throws -> Value) async rethrows -> Value {
        try await ToolContext.$current.withValue(rootRun()) {
            try await body()
        }
    }

    /// Makes the context of a child run: a tool call in a session that a call of a root run started, for example a
    /// subagent. The context comes from a real call that the child site mounts, as a host makes it.
    ///
    /// - Returns: The context. Its `parentSessionID` is the session of the root run.
    /// - Throws: An error when the mounted call reads no context.
    static func childRun() async throws -> ToolContext {
        let childID = ULID()
        let site = rootRun().childSite(
            sessionID: childID, runPlane: FormerDefaults.runPlane(), sink: DroppingSink(),
            workingDirectory: FormerDefaults.workingDirectory
        )
        let box = ContextBox()
        let mounted = try #require(
            ToolMounting.makeWrapped(tool: ContextReadingTool(box: box), site: site, configuration: .synchronous)
                as? any Tool<ContextReadingArguments, String>)
        _ = try await mounted.call(arguments: ContextReadingArguments(note: "child"))
        return try #require(box.context, "The call in the child session read no context.")
    }
}

/// The arguments of ``ContextReadingTool``.
@Generable
struct ContextReadingArguments {
    /// Not read. A `@Generable` type needs one field.
    var note: String
}

/// Keeps the context that ``ContextReadingTool`` read. The mount copies the tool, so the box is a class.
final class ContextBox: Sendable {
    /// The context that the call read, or `nil` before the call, behind a lock, because the call can run on a
    /// different thread.
    private let stored = Mutex<ToolContext?>(nil)

    /// The context that the call read, or `nil` before the call.
    var context: ToolContext? {
        stored.withLock { context in context }
    }

    /// Keeps the context of one call.
    ///
    /// - Parameter context: The context that the call read.
    func keep(_ context: ToolContext?) {
        stored.withLock { stored in stored = context }
    }
}

/// A tool that reads the bound ``ToolContext`` of its call and keeps it in a box.
struct ContextReadingTool: Tool {
    /// The name of the tool.
    let name = "readContext"

    /// The description of the tool.
    let description = "Reads the bound tool context."

    /// The box that gets the context.
    let box: ContextBox

    /// Reads the bound context into the box.
    ///
    /// - Parameter arguments: Not read.
    /// - Returns: A fixed text.
    func call(arguments: ContextReadingArguments) async throws -> String {
        box.keep(ToolContext.current)
        return name
    }
}
