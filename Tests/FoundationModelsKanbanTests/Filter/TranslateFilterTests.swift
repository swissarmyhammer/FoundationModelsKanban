import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the engine part of the filter agent (divergence.md §17): the query `translateFilter` and the filter model of
/// the engine.
///
/// A text that is a filter of the board comes back with `attempts: 0`, and the filter model gets no call. A text that
/// is not a filter of the board goes to the loop of the filter model (``FilterAgentLoopTests`` tests the loop). With no
/// model, the query gives `FILTER_MODEL_MISSING`. The query writes nothing: no event, so also no undo entry, because
/// the undo log reads only the events. Each test uses the fixture logs of ``KanbanGraphTests``: the board, the column
/// `todo`, and one task in `todo`. No test needs a real model: ``SpyLanguageModel`` gives the scripted answers and
/// records each call.
@Suite("translateFilter: the engine part of the filter agent", .watcherBudget)
struct TranslateFilterTests {
    /// A filter of the fixture board: the tasks in `todo` that are not done.
    private static let fixtureFilter = "column:todo !#DONE"

    /// English text, which is not a filter.
    private static let englishText = "bugs that alice has not finished"

    /// The first word of ``englishText``: the first plain word.
    private static let englishFirstWord = "bugs"

    /// A column atom with a name one letter from the column `todo` of the fixture board.
    private static let misspelledColumn = "column:todoo"

    /// The span of the name error of ``misspelledColumn``: the full atom, in characters, with the end exclusive.
    private static let misspelledColumnSpan = 0..<12

    // MARK: - Helpers

    /// Makes a query document with one `translateFilter` field that reads each field of the result.
    ///
    /// - Parameter text: The text to translate.
    /// - Returns: The document.
    private static func translation(of text: String) -> String {
        #"{ translateFilter(text: "\#(text)") { attempts filter message } }"#
    }

    /// Gives the `INVALID_FILTER` error of ``misspelledColumn``: the column `todoo` names nothing, and the nearest
    /// column is `todo`.
    ///
    /// - Returns: The name error.
    /// - Throws: An error when the filter does not hold the atom.
    private static func misspelledColumnError() throws -> KanbanError {
        try FilterNameCheckTests.unknownName(
            in: misspelledColumn,
            at: misspelledColumn,
            detail: "no column named `todoo`; the nearest column is `todo`",
            example: "column:todo"
        )
    }

    // MARK: - A text that is a filter

    @Test("A text that is a filter of the board comes back with attempts 0, writes nothing, and calls no model")
    func filterComesBackWithNoModelCall() async throws {
        let directory = try TemporaryDirectory()
        let model = SpyLanguageModel()
        let response = try await ColumnActorTests.respondWritingNothing(
            to: Self.translation(of: Self.fixtureFilter),
            filteringWith: model,
            in: directory
        )
        let translation = #"{"attempts":0,"filter":"\#(Self.fixtureFilter)","message":null}"#
        #expect(response == #"{"data":{"translateFilter":\#(translation)}}"#)
        #expect(model.calls.count == 0)
    }

    @Test("A phrase in quotes is a filter with no model, and the result works in tasks(filter:)")
    func phraseNeedsNoModel() async throws {
        let directory = try TemporaryDirectory()
        _ = try KanbanGraphTests.writeFixture(inRepoAt: directory.url)
        let graph = try KanbanGraphTests.makeGraph(at: directory.url)
        let phrase = #"\"\#(KanbanGraphTests.taskTitle)\" column:todo"#
        let response = try await KanbanGraphTests.execute(Self.translation(of: phrase), on: graph)
        let translation = #"{"attempts":0,"filter":"\#(phrase)","message":null}"#
        #expect(response == #"{"data":{"translateFilter":\#(translation)}}"#)
        let tasks = try await KanbanGraphTests.execute(TitleSlugRefTests.countQuery(filter: phrase), on: graph)
        #expect(tasks == SharedShortIDTests.totalCountResponse(TitleSlugRefTests.oneTask))
        await graph.close()
    }

    // MARK: - A text that is not a filter

    @Test("English text with no filter model gives FILTER_MODEL_MISSING with the first plain word, and writes nothing")
    func englishWithNoModelGivesModelMissing() async throws {
        let directory = try TemporaryDirectory()
        let wordError = try FilterNameCheckTests.plainWord(Self.englishFirstWord, in: Self.englishText)
        let error = try await ColumnActorTests.failure(of: Self.translation(of: Self.englishText), in: directory)
        #expect(error == .filterModelMissing(filterError: wordError))
    }

    @Test("A name that names nothing, with no filter model, gives FILTER_MODEL_MISSING with the name error")
    func unknownNameWithNoModelGivesModelMissing() async throws {
        let directory = try TemporaryDirectory()
        let nameError = try Self.misspelledColumnError()
        let error = try await ColumnActorTests.failure(of: Self.translation(of: Self.misspelledColumn), in: directory)
        #expect(error == .filterModelMissing(filterError: nameError))
    }

    @Test("FILTER_MODEL_MISSING gives the span of its name error in characters in extensions.start and end")
    func modelMissingGivesTheSpanOfItsFilterError() async throws {
        let directory = try TemporaryDirectory()
        let document = Self.translation(of: Self.misspelledColumn)
        let response = try await ColumnActorTests.respondWritingNothing(to: document, in: directory)
        let span = ErrorCoverageTests.spanJSON(of: Self.misspelledColumnSpan)
        let error = try ErrorCoverageTests.errorJSON(
            of: .filterModelMissing(filterError: try Self.misspelledColumnError()),
            extensions: #"{"code":"FILTER_MODEL_MISSING",\#(span)}"#,
            at: "translateFilter",
            in: document,
            path: #"["translateFilter"]"#
        )
        #expect(response == #"{"errors":[\#(error)]}"#)
    }

    @Test("With a filter model, English text gives the statement of the model with attempts 1, and writes nothing")
    func englishWithModelGivesStatementOfModel() async throws {
        let directory = try TemporaryDirectory()
        let model = SpyLanguageModel(answers: [.text(Self.fixtureFilter)])
        let response = try await ColumnActorTests.respondWritingNothing(
            to: Self.translation(of: Self.englishText),
            filteringWith: model,
            in: directory
        )
        let translation = #"{"attempts":1,"filter":"\#(Self.fixtureFilter)","message":null}"#
        #expect(response == #"{"data":{"translateFilter":\#(translation)}}"#)
        #expect(model.calls.recorded.map(\.prompts) == [[Self.englishText]])
    }
}
