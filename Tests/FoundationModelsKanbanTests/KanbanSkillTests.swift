import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import GraphQL
import Testing

@testable import FoundationModelsKanban

/// Tests the `kanban` skill for the Swift kanban (^xa1whj1).
///
/// The skill is in the `../skills` repo, at `skills/kanban/SKILL.md`. That repo is not always next to this repo (for
/// example on CI). Thus this repo keeps a copy of the skill at ``skillPath``, and the tests read the copy.
///
/// A model reads and changes the board with the model tool `graphql` of its host, in the group `kanban`. Each
/// ```` ```graphql ```` block of the skill is one document of the group. The next block is a ```` ```json ```` block
/// with a part of the response. The tests run each document in skill order with the tool `graphql`, on one board in a
/// temporary git repo with no remote, and check that the response holds each part of its block.
@Suite("Kanban skill: the documents run with the graphql tool, group kanban", .watcherBudget)
struct KanbanSkillTests {
    /// The copy of the skill in this repo, relative to the repository root.
    static let skillPath = "Documentation/kanban/SKILL.md"

    /// The keys of the frontmatter of a skill, in order, as `skills/commit/SKILL.md` of the `../skills` repo has
    /// them. The kanban skill has no `agent` key, because no agent runs it.
    private static let frontmatterKeys = ["name", "description", "license", "compatibility", "metadata"]

    /// The keys of the `metadata` object of the frontmatter, in order.
    private static let metadataKeys = ["author", "version"]

    /// The `name` line of the frontmatter.
    private static let nameLine = "name: kanban"

    /// The line that opens and closes the frontmatter.
    private static let frontmatterFence = "---"

    /// The indent of a key of the `metadata` object of the frontmatter.
    private static let metadataIndent = "  "

    /// The heading of the section that lists the virtual tags, in the skill and in the system prompt of the filter
    /// agent.
    private static let virtualTagHeading = "## Virtual tags"

    /// The start of each level-two heading of a Markdown text.
    private static let sectionStart = "\n## "

    /// The name that is not a virtual tag in the Swift kanban (divergence.md Q1, C1).
    private static let blockingName = "BLOCKING"

    /// The words that each line that names ``blockingName`` must have: BLOCKING is an ordinary tag.
    private static let ordinaryTagWords = "ordinary tag"

    /// The texts that start a Stencil tag. The `../skills` repo renders each skill as a Stencil template, so a code
    /// block must not have one of them.
    private static let stencilTagStarts = ["{{", "{%", "{#"]

    /// The language of a document block of the skill.
    private static let documentLanguage = CodeLanguage.graphql.rawValue

    /// The language of a response block of the skill.
    private static let responseLanguage = CodeLanguage.json.rawValue

    /// The name of the session actor of the board of the examples. The skill names it in its documents.
    static let actorName = "agent"

    // MARK: - Helpers

    /// One document of the skill and the part of its response that the skill shows.
    struct Example {
        /// The GraphQL document of the ```` ```graphql ```` block.
        let document: String

        /// The JSON text of the ```` ```json ```` block after the document, or `nil` when the next block is not a
        /// ```` ```json ```` block.
        let response: String?
    }

    /// Reads the text of the copy of the skill.
    ///
    /// - Returns: The full text.
    /// - Throws: An error when the file cannot be read.
    private static func skillText() throws -> String {
        try RepositoryFile.text(at: skillPath)
    }

    /// Reads each document of the skill, with the response block after it.
    ///
    /// - Returns: The examples, in skill order.
    /// - Throws: An error when the file cannot be read.
    static func examples() throws -> [Example] {
        let blocks = try RepositoryFile.fencedBlocks(at: skillPath)
        return blocks.indices.filter { index in blocks[index].language == documentLanguage }.map { index in
            let next = blocks.indices.contains(index + 1) ? blocks[index + 1] : nil
            return Example(
                document: blocks[index].body, response: next?.language == responseLanguage ? next?.body : nil)
        }
    }

    /// Tells if a JSON value holds each part of a shown JSON value: each key of a shown object, with a value that
    /// holds the shown value, and, for a shown list, a list of the same length whose items hold the shown items. A
    /// shown scalar must be equal.
    ///
    /// - Parameters:
    ///   - shown: The JSON value that the skill shows.
    ///   - value: The JSON value of the response.
    /// - Returns: `true` when `value` holds `shown`.
    static func holds(_ shown: Any, in value: Any) -> Bool {
        switch (shown, value) {
        case let (shown as [String: Any], value as [String: Any]):
            return shown.allSatisfy { key, part in value[key].map { item in holds(part, in: item) } ?? false }
        case let (shown as [Any], value as [Any]):
            return shown.count == value.count && zip(shown, value).allSatisfy { part, item in holds(part, in: item) }
        default:
            return (shown as AnyObject).isEqual(value)
        }
    }

    /// Gives the names of the root selections of each operation of a document.
    ///
    /// - Parameter document: The GraphQL document.
    /// - Returns: The names, in document order.
    /// - Throws: An error when the document does not parse.
    static func rootSelectionNames(of document: String) throws -> [String] {
        try parse(source: document).definitions
            .compactMap { definition in definition as? OperationDefinition }
            .flatMap { operation in operation.selectionSet.selections }
            .map { selection in (selection as? Field)?.name.value ?? "" }
    }

    /// Reads the lines of the frontmatter of the skill: the lines between the first two ``frontmatterFence`` lines.
    ///
    /// - Returns: The lines, or no line when the skill does not start with a frontmatter.
    /// - Throws: An error when the file cannot be read.
    private static func frontmatterLines() throws -> [Substring] {
        let lines = try RepositoryFile.lines(at: skillPath)
        guard lines.first == Substring(frontmatterFence) else {
            return []
        }
        return Array(lines.dropFirst().prefix { line in line != frontmatterFence })
    }

    /// Gives the key of a frontmatter line: the text before the first `:`, without the indent.
    ///
    /// - Parameter line: The frontmatter line.
    /// - Returns: The key.
    private static func key(of line: Substring) -> String {
        String(line.prefix { character in character != ":" }).trimmingCharacters(in: .whitespaces)
    }

    /// Reads the tag of each row of the table in the ``virtualTagHeading`` section of a Markdown text. The first cell of
    /// a row is the tag in code.
    ///
    /// - Parameter text: The Markdown text.
    /// - Returns: The tags, in table order.
    /// - Throws: An error of `#require` when the text has no ``virtualTagHeading`` section.
    static func virtualTagNames(inTableOf text: String) throws -> [String] {
        let heading = virtualTagHeading
        let section = try #require(text.range(of: heading), "the text must have \(heading)")
        let rest = text[section.upperBound...]
        let body = rest.range(of: sectionStart).map { end in rest[..<end.lowerBound] } ?? rest
        return body.matches(of: #/(?m)^\| `(?<tag>[A-Z]+)` \|/#).map { row in String(row.tag) }
    }

    /// Expects that the table in the ``virtualTagHeading`` section of a Markdown text names each virtual tag, in the
    /// order of ``VirtualTag/allCases``.
    ///
    /// - Parameters:
    ///   - text: The Markdown text.
    ///   - sourceLocation: The location that a failure shows. The default is the location of the call.
    /// - Throws: An error of `#require` when the text has no ``virtualTagHeading`` section.
    static func expectVirtualTagTable(
        in text: String,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let names = try virtualTagNames(inTableOf: text)
        #expect(names == VirtualTag.allCases.map(\.rawValue), sourceLocation: sourceLocation)
    }

    /// Runs each document of the skill, in skill order, with the tool `graphql` of a host whose one mount is the tool
    /// `kanban` over one new board. The session actor of the board is ``actorName``.
    ///
    /// - Returns: The response of each document, in skill order.
    /// - Throws: An error when the skill cannot be read, when the board cannot be made, or the fault of the tool.
    private static func runExamples() async throws -> [String] {
        let board = try await ReadmeExamplesTests.ExampleBoard(actor: actorName)
        let tool = try CodeModeTests.graphQLTool(on: board.graph)
        var responses: [String] = []
        for example in try examples() {
            responses.append(try await CodeModeTests.graphQL(example.document, with: tool))
        }
        await board.graph.close()
        return responses
    }

    // MARK: - The file

    @Test("The skill has the frontmatter keys of the commit skill, and the name kanban")
    func frontmatterHasCommitSkillKeys() throws {
        let lines = try Self.frontmatterLines()
        let topKeys = lines.filter { line in !line.hasPrefix(Self.metadataIndent) }.map(Self.key(of:))
        let metadata = lines.filter { line in line.hasPrefix(Self.metadataIndent) }.map(Self.key(of:))
        #expect(topKeys == Self.frontmatterKeys)
        #expect(metadata == Self.metadataKeys)
        #expect(lines.first == Substring(Self.nameLine))
    }

    @Test("The skill has no op-style JSON call")
    func hasNoOpStyleCall() throws {
        let calls = try Self.skillText().matches(of: #/\{\s*"op"\s*:/#).map { call in String(call.output) }
        #expect(calls == [])
    }

    @Test("Each document of the skill selects only the group kanban")
    func eachDocumentSelectsTheGroup() throws {
        let examples = try Self.examples()
        let names = try examples.flatMap { example in try Self.rootSelectionNames(of: example.document) }
        #expect(!examples.isEmpty)
        #expect(names.filter { name in name != KanbanOperationTool.toolName } == [])
    }

    @Test("The skill has no code-mode script: a model sends each document to the graphql tool")
    func hasNoScript() throws {
        #expect(try RepositoryFile.codeBlocks(of: .js, at: Self.skillPath) == [])
    }

    @Test("The virtual tag table of the skill names each virtual tag of the Swift kanban")
    func virtualTagTableNamesEachVirtualTag() throws {
        try Self.expectVirtualTagTable(in: Self.skillText())
    }

    @Test("Each line of the skill that names BLOCKING says that it is an ordinary tag")
    func blockingIsOnlyAnOrdinaryTag() throws {
        let lines = try RepositoryFile.lines(at: Self.skillPath).filter { line in line.contains(Self.blockingName) }
        #expect(!lines.isEmpty, "the skill must say that \(Self.blockingName) is an ordinary tag")
        #expect(lines.allSatisfy { line in line.contains(Self.ordinaryTagWords) }, "\(lines)")
    }

    @Test("The skill has the syntax guide of the registry as it is")
    func hasSyntaxGuide() throws {
        #expect(try Self.skillText().contains(SearchQuery.syntaxGuide))
    }

    /// The marketplace renders a skill with the template engine of FoundationModelsExtras before a model reads it, and
    /// it ships no partial that the skill includes (the marketplace deleted `_partials/sah-findings-are-requirements`
    /// on purpose, its a554ad3). An include of a missing partial throws, and then the skill does not render.
    @Test("The skill renders with the template engine of Extras and no partials, as a skill of an untrusted layer")
    func skillRendersWithNoPartials() throws {
        let engine = TemplateEngine(partials: nil)
        #expect(throws: Never.self) {
            try engine.render(try Self.skillText(), context: TemplateContext(), trust: .untrusted)
        }
    }

    @Test("No code block of the skill has the start of a Stencil tag")
    func codeBlocksHaveNoStencilTag() throws {
        let blocks = try RepositoryFile.fencedBlocks(at: Self.skillPath).map(\.body)
        let tagged = blocks.filter { block in Self.stencilTagStarts.contains { start in block.contains(start) } }
        #expect(tagged == [])
    }

    @Test("Each graphql block of the skill has a json block with a part of its response after it")
    func eachDocumentHasResponseBlock() throws {
        let examples = try Self.examples()
        #expect(!examples.isEmpty)
        #expect(examples.filter { example in example.response == nil }.map(\.document) == [])
    }

    // MARK: - The examples

    @Test("Each document gives a response that holds the part that the skill shows, on a board in a git repo")
    func eachExampleGivesItsResponse() async throws {
        let examples = try Self.examples()
        let responses = try await Self.runExamples()
        for (example, response) in zip(examples, responses) {
            let shown = try JSONSerialization.jsonObject(with: Data((example.response ?? "").utf8))
            let value = try JSONSerialization.jsonObject(with: Data(response.utf8))
            #expect(Self.holds(shown, in: value), "the document\n\(example.document)\ngives\n\(response)")
        }
        #expect(responses.count == examples.count)
    }

    @Test("Each document of the examples uses the canonical names: no response has extensions.rewrites")
    func examplesUseCanonicalNames() async throws {
        let responses = try await Self.runExamples()
        let rewritten = try responses.filter { response in
            (try KanbanGraphTests.object(of: response)["extensions"] as? [String: Any])?["rewrites"] != nil
        }
        #expect(!responses.isEmpty)
        #expect(rewritten == [])
    }
}
