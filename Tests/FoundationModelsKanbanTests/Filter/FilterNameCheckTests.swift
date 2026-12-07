import Foundation
import Testing

@testable import FoundationModelsKanban

/// Tests the name check of the filter agent (divergence.md §17, "The loop"): a filter passes only when it parses,
/// has no plain word, and each name in it names a node of the board.
///
/// The board is the sample board of ``BoardQueryTests``: the tags `bug`, `feature`, `docs`, `done`, `defect`,
/// and `old` (renamed to `defect`), the actors `alice` (`Alice Smith`) and `will`, and the columns `todo`, `doing`
/// (`In Progress`), `review`, and `done`.
@Suite("Filter name check")
struct FilterNameCheckTests {
    /// The slug of an actor of a different board that a task of the board has as its assignee.
    static let remoteActor = "bob"

    /// The slug of a caller actor that is not an actor of the sample board: the caller did not write to the board yet.
    static let newcomerSlug = "newcomer"

    /// A caller actor that is not an actor of the sample board.
    static let newcomer = SessionActor(ref: .actor(slug: newcomerSlug), name: "Newcomer")

    /// Checks the names of a filter against a board.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - board: The board.
    ///   - caller: The caller actor, or `nil` for no caller actor.
    /// - Throws: ``KanbanError/invalidFilter(filter:position:detail:example:)`` when the filter does not parse or a
    ///   name names nothing.
    static func check(
        _ filter: String,
        in board: ReadinessFixture,
        for caller: SessionActor? = nil
    ) throws(KanbanError) {
        let view = BoardView(of: board.graph, inBoard: BoardQueryTests.boardKey)
        try FilterNameCheck(over: view, for: caller).check(filter)
    }

    /// Checks the names of a filter against the sample board.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - caller: The caller actor, or `nil` for no caller actor.
    /// - Throws: The error of the check, or an error when a test ULID is not valid.
    static func sampleCheck(_ filter: String, for caller: SessionActor? = nil) throws {
        try check(filter, in: try BoardQueryTests.sampleBoard(), for: caller)
    }

    /// Gives the error of a name that names nothing.
    ///
    /// - Parameters:
    ///   - filter: The text of the filter.
    ///   - atom: The text of the atom with the name. The position of the error is the first occurrence of it.
    ///   - detail: The detail of the error.
    ///   - example: The corrected filter.
    /// - Returns: The `INVALID_FILTER` error.
    /// - Throws: An error of `#require` when the filter does not hold the atom.
    static func unknownName(
        in filter: String,
        at atom: String,
        detail: String,
        example: String
    ) throws -> KanbanError {
        .invalidFilter(
            filter: filter,
            position: try position(of: atom, in: filter),
            detail: detail,
            example: example
        )
    }

    /// Finds the place of a text in a filter, in characters.
    ///
    /// - Parameters:
    ///   - text: The text.
    ///   - filter: The filter.
    /// - Returns: The range of the first occurrence.
    /// - Throws: An error of `#require` when the filter does not hold the text.
    static func position(of text: String, in filter: String) throws -> Range<Int> {
        let range = try #require(filter.range(of: text))
        let start = filter.distance(from: filter.startIndex, to: range.lowerBound)
        return start..<(start + text.count)
    }

    /// Gives the error of a plain word.
    ///
    /// - Parameters:
    ///   - word: The word. The position of the error is the first occurrence of it.
    ///   - filter: The text of the filter.
    /// - Returns: The `INVALID_FILTER` error.
    /// - Throws: An error of `#require` when the filter does not hold the word.
    static func plainWord(_ word: String, in filter: String) throws -> KanbanError {
        try unknownName(
            in: filter,
            at: word,
            detail: "`\(word)` is a plain word; to search for words, write a phrase in quotes",
            example: BoardQuery.example
        )
    }

    // MARK: - Known names

    /// Each form of a known name: a slug in a different case, the slug of a name, a renamed tag, a URL of the board, a
    /// URL of a different board, and a task. The last forms have no name of a node.
    static let knownForms = [
        "#bug @alice !column:doing",
        "#BUG",
        "#old",
        "@alice-smith",
        "@WILL",
        "assignee:will",
        "column:in-progress",
        "@review",
        "tag:" + BoardQueryTests.url(ofType: .tag, withID: "feature"),
        "@" + BoardQueryTests.url(ofType: .column, withID: "x", inBoard: BoardQueryTests.otherBoardKey),
        "^\(BoardQueryTests.first)",
        "dependsOn:\(BoardQueryTests.first)",
        "type:comment",
        #""login page""#,
        "is:deleted created:2026-01-01..",
    ]

    @Test("Each form of a known name passes, and so does a term with no name", arguments: knownForms)
    func knownFormPasses(_ filter: String) throws {
        #expect(throws: Never.self) { try Self.sampleCheck(filter) }
    }

    @Test("Each virtual tag passes, also in lowercase", arguments: VirtualTag.allCases)
    func virtualTagPasses(_ tag: VirtualTag) throws {
        let filter = "#\(tag.rawValue) || #\(tag.rawValue.lowercased())"
        #expect(throws: Never.self) { try Self.sampleCheck(filter) }
    }

    @Test("An actor of a different board that a task has as its assignee passes")
    func remoteAssigneePasses() throws {
        var board = try BoardQueryTests.sampleBoard()
        let actorURL = BoardQueryTests.url(
            ofType: .actor,
            withID: Self.remoteActor,
            inBoard: BoardQueryTests.otherBoardKey
        )
        try board.addTask(withULID: BoardQueryTests.ghost, assignedToRemote: [try NodeURI(parsing: actorURL)])
        #expect(throws: Never.self) { try Self.check("@\(Self.remoteActor)", in: board) }
    }

    /// Each form of the slug of the caller actor ``newcomer``: the slug, the slug in a different case, and the actor
    /// URL of the board.
    static let callerForms = [
        "@\(newcomerSlug)",
        "@\(newcomerSlug.uppercased())",
        "@" + BoardQueryTests.url(ofType: .actor, withID: newcomerSlug),
    ]

    @Test("Each form of the slug of the caller actor passes, also when the caller is not an actor of the board",
        arguments: callerForms)
    func callerSlugPasses(_ filter: String) throws {
        #expect(throws: Never.self) { try Self.sampleCheck(filter, for: Self.newcomer) }
    }

    // MARK: - Unknown names

    @Test("An unknown tag gives INVALID_FILTER at the tag, with the nearest tag in the message")
    func unknownTagGivesNearestTag() throws {
        let filter = "#bug && #featur"
        let expected = try Self.unknownName(
            in: filter,
            at: "#featur",
            detail: "no tag named `featur`; the nearest tag is `feature`",
            example: "#bug && #feature"
        )
        #expect(throws: expected) {
            try Self.sampleCheck(filter)
        }
    }

    @Test("A tag name near a virtual tag gives the virtual tag as the nearest tag")
    func nearVirtualTagGivesVirtualTag() throws {
        let filter = "#REDY"
        let expected = try Self.unknownName(
            in: filter,
            at: filter,
            detail: "no tag named `REDY`; the nearest tag is `READY`",
            example: "#READY"
        )
        #expect(throws: expected) {
            try Self.sampleCheck(filter)
        }
    }

    @Test("An unknown column gives INVALID_FILTER at the column, with the nearest column in the message")
    func unknownColumnGivesNearestColumn() throws {
        let filter = "@will (column:doign || #bug)"
        let expected = try Self.unknownName(
            in: filter,
            at: "column:doign",
            detail: "no column named `doign`; the nearest column is `doing`",
            example: "@will (column:doing || #bug)"
        )
        #expect(throws: expected) {
            try Self.sampleCheck(filter)
        }
    }

    /// The filter of the unknown actor tests: an actor name that is not near an actor of the sample board.
    static let unknownActorFilter = "!@zebulon"

    /// The `INVALID_FILTER` error of ``unknownActorFilter`` on the sample board.
    ///
    /// - Returns: The error.
    /// - Throws: An error when the filter does not hold the atom.
    static func unknownActorError() throws -> KanbanError {
        try unknownName(in: unknownActorFilter, at: "@zebulon", detail: "no node named `zebulon`", example: BoardQuery.example)
    }

    @Test("An unknown actor with no near actor gives no nearest name, and the general example")
    func unknownActorWithNoNearActor() throws {
        #expect(throws: try Self.unknownActorError()) {
            try Self.sampleCheck(Self.unknownActorFilter)
        }
    }

    @Test("An unknown actor that is not the caller actor gives the same INVALID_FILTER as with no caller actor")
    func unknownActorWithCallerGivesSameError() throws {
        #expect(throws: try Self.unknownActorError()) {
            try Self.sampleCheck(Self.unknownActorFilter, for: Self.newcomer)
        }
    }

    @Test("An unknown name after @ gives the nearest tag, actor, or column")
    func unknownReferenceGivesNearestName() throws {
        let expected = try Self.unknownName(
            in: "@alcie",
            at: "@alcie",
            detail: "no node named `alcie`; the nearest node is `alice`",
            example: "@alice"
        )
        #expect(throws: expected) { try Self.sampleCheck("@alcie") }
    }

    @Test("A task that the board does not have, or a deleted actor, gives INVALID_FILTER")
    func missingNodeGivesError() throws {
        let filter = "^\(BoardQueryTests.ghost)"
        let detail = "no node named `\(BoardQueryTests.ghost)`"
        let expected = try Self.unknownName(in: filter, at: filter, detail: detail, example: BoardQuery.example)
        #expect(throws: expected) { try Self.sampleCheck(filter) }
        var board = ReadinessFixture()
        board.addActor(withSlug: "bob", isDeleted: true)
        #expect(throws: KanbanError.self) { try Self.check("@bob", in: board) }
    }

    @Test("A plain word gives INVALID_FILTER at the word, also after a term that holds the same text")
    func plainWordGivesError() throws {
        let filter = "#bug bug"
        #expect(
            throws: KanbanError.invalidFilter(
                filter: filter,
                position: 5..<8,
                detail: "`bug` is a plain word; to search for words, write a phrase in quotes",
                example: BoardQuery.example
            )
        ) {
            try Self.sampleCheck(filter)
        }
    }

    @Test("A tag URL of the board with an unknown slug gives INVALID_FILTER at the full URL")
    func unknownTagURL() throws {
        let url = BoardQueryTests.url(ofType: .tag, withID: "featur")
        let filter = "tag:\(url)"
        let expected = try Self.unknownName(
            in: filter,
            at: filter,
            detail: "no tag named `\(url)`",
            example: BoardQuery.example
        )
        #expect(throws: expected) {
            try Self.sampleCheck(filter)
        }
    }

    @Test("The first unknown name in the filter gives the error")
    func firstUnknownNameGivesError() throws {
        let filter = "column:nowhere @zed"
        let expected = try Self.unknownName(
            in: filter,
            at: "column:nowhere",
            detail: "no column named `nowhere`",
            example: BoardQuery.example
        )
        #expect(throws: expected) {
            try Self.sampleCheck(filter)
        }
    }
}
