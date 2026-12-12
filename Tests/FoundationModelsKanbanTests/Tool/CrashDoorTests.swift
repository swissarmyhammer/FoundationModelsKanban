import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsKanban

/// Tests the crash door of the direct calls: a document that ends the process in the GraphQL engine
/// (``GraphQLDocumentDoor``) comes back from ``KanbanGraph/execute(query:variables:operationName:)`` and from
/// ``KanbanGraph/subscribe(query:variables:operationName:)`` as a refusal with a code, and the process goes on.
@Suite("KanbanGraph: the crash door of a direct call", .watcherBudget, .timeLimit(.minutes(1)))
struct CrashDoorTests {
    /// A document that ends the process in the engine, and the refusal that the door gives it.
    struct Crash: Sendable, CustomTestStringConvertible {
        /// What is wrong with the document.
        let name: String

        /// The text of the document.
        let document: String

        /// The refusal.
        let refusal: GraphQLDocumentRefusal

        var testDescription: String { name }
    }

    /// The number of operations with no name in the document of the first crash input.
    static let anonymousOperationCount = 10

    /// Each document of the crash inputs.
    static let crashes: [Crash] = [
        Crash(
            name: "ten operations with no name",
            document: String(repeating: "{a}", count: anonymousOperationCount),
            refusal: .anonymousOperationNotAlone),
        Crash(
            name: "a string that ends inside a \\u escape", document: #"{ board { name(x: "\u1"#,
            refusal: .unfinishedEscape),
        Crash(name: "a definition of a schema", document: "schema{query:A}", refusal: .notExecutable),
    ]

    @Test("A direct execute refuses each crash input with the code of the refusal", arguments: crashes)
    func executeRefusesCrashInput(crash: Crash) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await BoardFixture.makeBoard(in: directory)
        let response = try await graph.execute(query: crash.document, variables: [:], operationName: nil)
        await graph.close()
        #expect(try BoardFixture.codes(of: response) == [crash.refusal.code], "\(response)")
    }

    @Test("A direct subscribe refuses each crash input with the code of the refusal", arguments: crashes)
    func subscribeRefusesCrashInput(crash: Crash) async throws {
        let directory = try TemporaryDirectory()
        let graph = try await BoardFixture.makeBoard(in: directory)
        let stream = try await graph.subscribe(query: crash.document, variables: [:], operationName: nil)
        var responses: [String] = []
        for try await response in stream {
            responses.append(response)
        }
        await graph.close()
        let response = try #require(responses.first, "no response")
        #expect(responses.count == 1)
        #expect(try BoardFixture.codes(of: response) == [crash.refusal.code], "\(response)")
    }

    @Test("A direct execute of a valid document still runs it")
    func executeRunsValidDocument() async throws {
        let directory = try TemporaryDirectory()
        let graph = try await BoardFixture.makeBoard(in: directory)
        let titles = try await BoardFixture.titles(on: graph)
        await graph.close()
        #expect(titles == [BoardFixture.keptTitle])
    }
}
