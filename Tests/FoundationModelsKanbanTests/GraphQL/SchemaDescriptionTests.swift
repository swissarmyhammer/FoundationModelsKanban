import FoundationModelsExtras
import GraphQL
import FoundationModelsMetadataRegistry
import Testing

@testable import FoundationModelsKanban

/// Tests the descriptions of the public schema (divergence.md R17): introspection is the way the agent learns the
/// schema (plan.md §12 item 10), so the fields that are not clear from their names must tell what they do.
@Suite("Descriptions of the public schema", .watcherBudget)
struct SchemaDescriptionTests {
    /// The start of the full URI of a node. A dependency on a task of a different board must use this form.
    static let uriScheme = "kanban://"

    /// The name of the title slug ref form in the descriptions (divergence.md Q25, C3).
    static let titleSlugName = "title slug"

    /// The `Task` fields that must have a description.
    static let describedTaskFields = ["dependsOn", "blockedBy", "unresolvedDependsOn", "ready", "virtualTags"]

    /// The name of the removed virtual tag of the reverse dependency (divergence.md Q1). No description can name it.
    static let removedVirtualTag = "BLOCKING"

    /// The field of a page type that holds the items. Each object type with this field is a page type.
    static let pageItemsField = GraphQLPage.itemsField

    /// The field of a page type that holds the cursor of the next page.
    static let pageNextCursorField = GraphQLPage.nextCursorField

    /// The fields of the shared page type of the toolkit (`GraphQLPage.objectType(of:itemType:)`), each with its
    /// text, in the order of the SDL.
    static let sharedPageFields = [
        (GraphQLPage.itemsField, GraphQLPage.itemsText),
        (GraphQLPage.nextCursorField, GraphQLPage.nextCursorText),
        (GraphQLPage.unknownKeysField, GraphQLPage.unknownKeysText),
        (GraphQLPage.totalField, GraphQLPage.totalText),
    ]

    /// The fields of the shared search page type of the toolkit (`GraphQLPage.searchObjectType(of:itemType:noun:)`):
    /// the fields of a list page, then `rows`.
    static let sharedSearchPageFields = sharedPageFields + [(GraphQLPage.rowsField, GraphQLPage.rowsText)]

    /// The search page of the tasks. It is the one page type that is a shared search page type.
    static let taskSearchPageType = "TaskSearchPage"

    /// The field of the old connection type that held the edges. No type of the schema has it now.
    static let connectionEdgesField = "edges"

    /// The introspection query that reads the descriptions of the fields of `Task` and of `AddTaskInput`.
    static let introspectionQuery = """
        { task: __type(name: "Task") { fields { name description } } \
        input: __type(name: "AddTaskInput") { inputFields { name description } } }
        """

    // MARK: - Helpers

    /// Runs the introspection query on a fixture board, and reads the description of each field.
    ///
    /// - Returns: The description of each `Task` field and of each `AddTaskInput` field, by the field name. A field
    ///   with no description is not in its map.
    /// - Throws: An error when the response is not the expected JSON.
    static func introspectedDescriptions() async throws -> (task: [String: String], input: [String: String]) {
        let response = try await PublicSchema().respond(
            to: introspectionQuery,
            nameHints: [:],
            context: GraphQLEngineTests.makeContext()
        )
        let task = try KanbanGraphTests.object(named: "task", in: response)
        let input = try KanbanGraphTests.object(named: "input", in: response)
        return (
            try descriptions(of: try #require(task["fields"] as? [[String: Any]])),
            try descriptions(of: try #require(input["inputFields"] as? [[String: Any]]))
        )
    }

    /// Reads the description of each field of an introspection result.
    ///
    /// - Parameter fields: The `fields` or `inputFields` list of a `__type` result.
    /// - Returns: The description of each field, by the field name. A field with no description is not in the map.
    /// - Throws: An error when a field has no name.
    static func descriptions(of fields: [[String: Any]]) throws -> [String: String] {
        var described: [String: String] = [:]
        for field in fields {
            let name = try #require(field["name"] as? String)
            described[name] = field["description"] as? String
        }
        return described
    }

    /// Gives each named type of the public schema.
    ///
    /// - Returns: The types, without the introspection types.
    /// - Throws: An error from Graphiti when the schema cannot be made.
    static func schemaTypes() throws -> [any GraphQLNamedType] {
        try PublicSchema().schema.schema.typeMap.values.filter { type in !type.name.hasPrefix("__") }
    }

    /// Gives each argument and each `input` field of the public schema with a name, with its place.
    ///
    /// - Parameter name: The name of the argument or of the `input` field, for example `filter`.
    /// - Returns: The place (`Type.field(name:)` or `Input.name`) and the description of each one.
    /// - Throws: An error when the schema cannot be made, or a type gives no fields.
    static func inputValues(named name: String) throws -> [(place: String, description: String?)] {
        try schemaTypes().flatMap { type throws -> [(place: String, description: String?)] in
            switch type {
            case let object as GraphQLObjectType:
                try object.fields().compactMap { fieldName, field in
                    field.args[name].map { argument in
                        ("\(object.name).\(fieldName)(\(name):)", argument.description)
                    }
                }
            case let input as GraphQLInputObjectType:
                try input.fields()[name].map { field in [("\(input.name).\(name)", field.description)] } ?? []
            default:
                []
            }
        }
    }

    /// Gives the place of each argument and `input` field with a name whose description does not contain each text.
    /// Expects that the schema has more than one argument or `input` field with the name.
    ///
    /// - Parameters:
    ///   - name: The name of the argument or of the `input` field, for example `filter`.
    ///   - texts: The texts that each description must contain.
    /// - Returns: The place (`Type.field(name:)` or `Input.name`) of each description that does not contain a text.
    /// - Throws: An error when the schema cannot be made, or a type gives no fields.
    static func places(ofInputsNamed name: String, notNaming texts: [String]) throws -> [String] {
        let inputs = try inputValues(named: name)
        #expect(inputs.count > 1)
        return inputs.filter { input in
            let description = input.description ?? ""
            return !texts.allSatisfy { text in description.contains(text) }
        }
        .map(\.place)
    }

    /// Gives each description of the object types and the `input` types of the public schema: of the types, the
    /// fields, the arguments, and the `input` fields.
    ///
    /// - Returns: The descriptions.
    /// - Throws: An error when the schema cannot be made, or a type gives no fields.
    static func allDescriptions() throws -> [String] {
        try schemaTypes().flatMap { type throws -> [String?] in
            switch type {
            case let object as GraphQLObjectType:
                try [object.description]
                    + object.fields().values.flatMap { field in
                        [field.description] + field.args.values.map(\.description)
                    }
            case let input as GraphQLInputObjectType:
                try [input.description] + input.fields().values.map(\.description)
            default:
                []
            }
        }
        .compactMap { description in description }
    }

    /// Gives the named type of a field type, and tells if the field type is a list.
    ///
    /// - Parameter type: The type of a field.
    /// - Returns: The name of the named type, and `true` when the type is a list or a non-null list.
    static func shape(of type: any GraphQLType) -> (name: String?, isList: Bool) {
        let isList = type is GraphQLList || (type as? GraphQLNonNull)?.ofType is GraphQLList
        return (getNamedType(type: type)?.name, isList)
    }

    /// Gives each object type of the public schema that has a field of a name.
    ///
    /// - Parameter field: The name of the field.
    /// - Returns: The object types.
    /// - Throws: An error when the schema cannot be made, or a type gives no fields.
    static func objectTypes(withField field: String) throws -> [GraphQLObjectType] {
        try schemaTypes().compactMap { type in type as? GraphQLObjectType }.filter { type in
            try type.fields()[field] != nil
        }
    }

    /// Gives one line for a field of a page type: its name and its text.
    ///
    /// - Parameters:
    ///   - name: The name of the field.
    ///   - text: The description of the field.
    /// - Returns: The line.
    static func fieldLine(name: String, text: String) -> String {
        "\(name): \(text)"
    }

    // MARK: - Tests

    @Test("Each page type has a described items list and a described nextCursor, and no type has edges")
    func pageTypesHaveDescribedItems() throws {
        let pages = try Self.objectTypes(withField: Self.pageItemsField)
        #expect(Set(pages.map(\.name)).isSuperset(of: ["TaskPage", "ChangePage", "TimelineEntryPage"]))
        for page in pages {
            let fields = try page.fields()
            let items = try #require(fields[Self.pageItemsField])
            let nextCursor = try #require(fields[Self.pageNextCursorField], "\(page.name) has no nextCursor field")
            #expect(Self.shape(of: items.type).isList)
            #expect(!(items.description ?? "").isEmpty)
            #expect(!(nextCursor.description ?? "").isEmpty)
        }
        #expect(try Self.objectTypes(withField: Self.connectionEdgesField).isEmpty)
    }

    @Test("Each page type, also TaskSearchPage, is a shared page type of the toolkit, with its fields and their texts")
    func listPageTypesAreTheSharedPageType() throws {
        let pages = try Self.objectTypes(withField: Self.pageItemsField)
        #expect(pages.map(\.name).contains(Self.taskSearchPageType))
        let misfits = try pages.filter { page in
            let shared = page.name == Self.taskSearchPageType ? Self.sharedSearchPageFields : Self.sharedPageFields
            let fields = try page.fields().map { name, field in
                Self.fieldLine(name: name, text: field.description ?? "")
            }
            return fields != shared.map(Self.fieldLine)
        }
        #expect(misfits.map(\.name) == [])
    }

    @Test("Introspection of Task.dependsOn names the full kanban:// URI of a task on a different board")
    func taskDependsOnNamesTheURI() async throws {
        let description = try #require(try await Self.introspectedDescriptions().task["dependsOn"])
        #expect(description.contains(Self.uriScheme))
    }

    @Test("Introspection of AddTaskInput.dependsOn names the full kanban:// URI of a task on a different board")
    func addTaskDependsOnNamesTheURI() async throws {
        let description = try #require(try await Self.introspectedDescriptions().input["dependsOn"])
        #expect(description.contains(Self.uriScheme))
    }

    @Test("UpdateTaskInput.dependsOn names the full kanban:// URI of a task on a different board")
    func updateTaskDependsOnNamesTheURI() throws {
        let schema = try PublicSchema().schema.schema
        let type = try #require(schema.getType(name: "UpdateTaskInput") as? GraphQLInputObjectType)
        let description = try #require(try type.fields()["dependsOn"]?.description)
        #expect(description.contains(Self.uriScheme))
    }

    @Test("Each derived dependency field of Task has a description")
    func derivedTaskFieldsHaveDescriptions() async throws {
        let described = try await Self.introspectedDescriptions().task
        let missing = Self.describedTaskFields.filter { name in described[name]?.isEmpty ?? true }
        #expect(missing == [])
    }

    @Test("Board.nextTask has a description that names the READY virtual tag")
    func nextTaskHasDescription() throws {
        let schema = try PublicSchema().schema.schema
        let board = try #require(schema.getType(name: GraphQLTypeName.board) as? GraphQLObjectType)
        let description = try #require(try board.fields()["nextTask"]?.description)
        #expect(description.contains(VirtualTag.ready.rawValue))
    }

    @Test("Each filter argument has the syntax text of the registry")
    func filterArgumentsHaveRegistrySyntax() throws {
        #expect(try Self.places(ofInputsNamed: "filter", notNaming: [SearchQuery.syntaxSummary]) == [])
    }

    @Test("Each dependsOn input field has a description that names the title slug of a task")
    func dependsOnInputsNameTheTitleSlug() throws {
        #expect(try Self.places(ofInputsNamed: "dependsOn", notNaming: [Self.titleSlugName]) == [])
    }

    @Test("Each board argument and each board input field has a description that names the board URI")
    func boardArgumentsHaveDescriptions() throws {
        #expect(try Self.places(ofInputsNamed: "board", notNaming: [Self.uriScheme]) == [])
    }

    @Test("The id argument of Query.board has a description that names the board URI")
    func boardQueryIDHasDescription() throws {
        let query = try #require(PublicSchema().schema.schema.queryType)
        let board = try #require(try query.fields()["board"])
        let argument = try #require(board.args["id"])
        #expect((argument.description ?? "").contains(Self.uriScheme))
    }

    @Test("No description names the removed BLOCKING virtual tag")
    func noDescriptionNamesTheRemovedVirtualTag() throws {
        let descriptions = try Self.allDescriptions()
        #expect(!descriptions.isEmpty)
        #expect(descriptions.filter { description in description.contains(Self.removedVirtualTag) } == [])
    }

    @Test("The schema SDL shows the description of Task.dependsOn")
    func sdlShowsTheDescriptions() async throws {
        let description = try #require(try await Self.introspectedDescriptions().task["dependsOn"])
        #expect(KanbanGraph.schemaSDL.contains(description))
    }
}
