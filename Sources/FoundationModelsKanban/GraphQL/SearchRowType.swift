import FoundationModelsExtras
import Graphiti

/// The shared `SearchRow` type of the unified search (FoundationModelsExtras, `GraphQLUnifiedSearch`) in the schema of
/// the board.
///
/// `SchemaBuilder.addUnifiedSearchTypes()` of Extras maps the `id` of a row as a `ToolkitID` with its own scalar named
/// `ID`. The board has its own scalar named `ID` (``NodeID``), and a schema cannot have two types with one name. So
/// the board maps `SearchRow` itself, with the `id` as a ``NodeID``. The names and the texts are those of
/// `GraphQLUnifiedSearch.typeDefinitions()`, so the composer of a host merges the two equal definitions.
/// `SearchRowTypeTests` compares them.
enum SearchRowType {
    /// The name of the type.
    static let name = "SearchRow"

    /// The field of `TaskSearchPage` that gives the rows.
    static let rowsField = "rows"

    /// The text of the type.
    static let text = "One row of the unified search: one item of a noun that matches the query."

    /// The name and the text of each field, in the order of the shared SDL.
    enum Field {
        /// The `id` field.
        static let id = (name: "id", text: "The id of the item.")

        /// The `noun` field.
        static let noun = (name: "noun", text: "The noun, for example skill.")

        /// The `title` field.
        static let title = (name: "title", text: "The title of the item.")

        /// The `snippet` field.
        static let snippet = (name: "snippet", text: "A short text of the item that shows the match. Null when none.")

        /// The `matchedKeys` field.
        static let matchedKeys = (name: "matchedKeys", text: "The keys of the item that the query matches.")
    }
}

extension SearchRow {
    /// The id of the item as the `ID` scalar of the board: the full URI of the task.
    var nodeID: NodeID {
        NodeID(text: id.text)
    }
}

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Gives the shared `SearchRow` type (``SearchRowType``).
    ///
    /// - Returns: The type.
    static func searchRowType() -> Graphiti.`Type`<KanbanResolver, KanbanContext, SearchRow> {
        typealias Row = SearchRowType.Field
        return Graphiti.`Type`(SearchRow.self, as: SearchRowType.name) {
            Graphiti.Field(Row.id.name, at: \.nodeID).description(Row.id.text)
            Graphiti.Field(Row.noun.name, at: \.noun).description(Row.noun.text)
            Graphiti.Field(Row.title.name, at: \.title).description(Row.title.text)
            Graphiti.Field(Row.snippet.name, at: \.snippet).description(Row.snippet.text)
            Graphiti.Field(Row.matchedKeys.name, at: \.matchedKeys).description(Row.matchedKeys.text)
        }
        .description(SearchRowType.text)
    }
}
