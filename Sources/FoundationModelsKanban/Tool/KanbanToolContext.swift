import Foundation
import FoundationModelsExtras
import GraphQL

/// The shared state of the operations of ``KanbanOperationTool``: the engine, and the one way to run a document.
public struct KanbanToolContext: Sendable {
    /// The engine of the board.
    let graph: KanbanGraph

    /// The key of the warnings of the response in an answer of the tool, as `extensions.warnings` of the endpoint.
    static let warningsKey = "warnings"

    /// The key of the text of a cut task in a page answer.
    static let cutKey = "cut"

    /// The size of the smallest page: one task.
    private static let smallestPage = 1

    /// The size of the second smallest page, the first size that the binary search tries after one task.
    private static let secondPage = 2

    /// Runs one document on the engine, as the `graphql` tool of a host runs it: with no viewer, so each board is in
    /// reach, and with the ``ToolContext`` of the call, so that the engine posts the agent plan of each board that the
    /// call changed (plan.md §7.3).
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The `data` object of the response, and the `extensions.warnings` of the response.
    /// - Throws: ``KanbanToolError`` with the code, the message, and the correction of the first error of the
    ///   response, or for a response that is not a JSON object.
    func response(of document: String, variables: [String: KanbanToolValue] = [:]) async throws
        -> (data: [String: Any], warnings: [Any])
    {
        let text = try await graph.execute(
            query: document, variables: variables.mapValues(\.map), operationName: nil, viewer: nil,
            postingPlansTo: ToolContext.current)
        guard let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw KanbanToolError(code: KanbanToolError.unknownCode, message: "The endpoint gave no JSON object: \(text)")
        }
        let warnings = (object["extensions"] as? [String: Any])?[Self.warningsKey] as? [Any] ?? []
        if let error = (object["errors"] as? [[String: Any]])?.first {
            let extensions = error["extensions"] as? [String: Any]
            let code = extensions?["code"] as? String ?? KanbanToolError.unknownCode
            // A warning of the same call often tells the cause of the error, for example BOARD_UNREADABLE.
            throw KanbanToolError(
                code: code, message: error["message"] as? String ?? "",
                correction: extensions?[KanbanToolError.correctionKey] as? String, warnings: warnings)
        }
        return (object["data"] as? [String: Any] ?? [:], warnings)
    }

    /// Runs one document and gives one field of its `data` as the answer.
    ///
    /// - Parameters:
    ///   - field: The response key of the field.
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The value of the field, with the warnings of the response in `warnings` when it has some.
    /// - Throws: ``KanbanToolError`` for an error of the response, and `NOT_FOUND` when the field is null.
    func answer(_ field: String, of document: String, variables: [String: KanbanToolValue] = [:]) async throws
        -> KanbanToolAnswer
    {
        KanbanToolAnswer(try await value(field, of: document, variables: variables))
    }

    /// Runs one document and gives one field of its `data`. A warning of the call is not lost: an object value gets
    /// the `extensions.warnings` of the response in `warnings`, so the model sees, for example, `SHARED_TITLE_SLUG`.
    ///
    /// - Parameters:
    ///   - field: The response key of the field.
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The value of the field.
    /// - Throws: ``KanbanToolError`` for an error of the response, and `NOT_FOUND` when the field is null.
    func value(_ field: String, of document: String, variables: [String: KanbanToolValue] = [:]) async throws -> Any {
        let response = try await response(of: document, variables: variables)
        guard let value = response.data[field], !(value is NSNull) else {
            throw KanbanToolError.notFound(field: field, variables: variables)
        }
        guard !response.warnings.isEmpty, var object = value as? [String: Any] else {
            return value
        }
        object[Self.warningsKey] = response.warnings
        return object
    }

    /// Gives one page of a list or a search as the answer, made to fit the room of one tool result.
    ///
    /// A page of the asked size that has no room is read again with fewer items: a binary search over the size, with
    /// the same cursor. The cursor is a keyset, so the `nextCursor` of the smaller page names its last item, and the
    /// next call gives the items that the cut left out (catalog contract: "the cursor is for the first item that was
    /// cut"). The fit counts the text that the model reads: the JSON of ``KanbanToolJSON/text(_:)``, the form of the
    /// encoder of the operation tool.
    ///
    /// When one item has no room, the answer keeps `nextCursor` and `unknownKeys`, has empty `items`, and has the text
    /// of the item in `cut`, cut with the mark of ``ModelText/fitted(_:from:beside:in:readingRest:)``. The mark tells
    /// the model to read the whole item with `show task`. When the room is smaller than this answer with no part of the
    /// item, the answer has the mark alone in `cut`, and it is larger than the room: as ``ModelText`` does, a cut is
    /// never silent.
    ///
    /// - Parameters:
    ///   - size: The size that the caller asked for, or `nil` for ``ListPaging/defaultSize``. A size below 1 goes to
    ///     the endpoint, which gives `INVALID_PAGE_SIZE`.
    ///   - read: Reads the page with one size: the page object, with `items` and `nextCursor`.
    ///   - id: Gives the id of an item of the page, for the sentence of a cut item.
    /// - Returns: The page, or the page with its one item cut.
    /// - Throws: ``KanbanToolError`` for an error of the response, and the error of the token counter of the host.
    func page(
        size: Int?,
        read: (Int) async throws -> [String: Any],
        id: ([String: Any]) -> String?
    ) async throws -> KanbanToolAnswer {
        let requested = size ?? ListPaging.defaultSize
        let whole = try await read(requested)
        let items = whole[KanbanToolJSON.itemsKey] as? [[String: Any]] ?? []
        guard let budget = ToolContext.current?.modelTextBudget, let room = await budget.tokensForOneResult(),
            try await budget.countTokens(try KanbanToolJSON.text(whole)) > room, !items.isEmpty
        else {
            return KanbanToolAnswer(whole)
        }
        var best = items.count == Self.smallestPage ? whole : try await read(Self.smallestPage)
        var low = Self.secondPage
        var high = items.count - 1
        while low <= high {
            let middle = low + (high - low) / 2
            let candidate = try await read(middle)
            if try await budget.countTokens(try KanbanToolJSON.text(candidate)) <= room {
                best = candidate
                low = middle + 1
            } else {
                high = middle - 1
            }
        }
        if try await budget.countTokens(try KanbanToolJSON.text(best)) <= room {
            return KanbanToolAnswer(best)
        }
        return try await cut(best, in: budget, room: room, id: id)
    }

    /// Gives the answer of a page of one item that has no room: the page with empty `items`, and the text of the item
    /// in `cut`, cut with the mark of the toolkit. The page keeps `nextCursor`, so the model can read the next items.
    ///
    /// The cut counts the whole answer for each candidate part of the item: the encoded answer with that part in
    /// `cut`, with the escapes of a JSON string. Thus the answer that fits is the text that the model reads.
    ///
    /// - Parameters:
    ///   - page: The page object of one item.
    ///   - budget: The budget of the call.
    ///   - room: The room of one result.
    ///   - id: Gives the id of the item.
    /// - Returns: The answer.
    /// - Throws: The error of the token counter of the host, or of the encoder.
    private func cut(
        _ page: [String: Any],
        in budget: ModelTextBudget,
        room: Int,
        id: ([String: Any]) -> String?
    ) async throws -> KanbanToolAnswer {
        let item = (page[KanbanToolJSON.itemsKey] as? [[String: Any]])?.first ?? [:]
        var rest = page
        rest[KanbanToolJSON.itemsKey] = [Any]()
        // The count of the whole answer with a part of the item in `cut`.
        let fields: [String: KanbanToolAnswer] = rest.mapValues(KanbanToolAnswer.init)
        let answerBudget = ModelTextBudget(
            tokensLeft: { room },
            countTokens: { part in
                var answer = fields
                answer[Self.cutKey] = .string(part)
                return try await budget.countTokens(try KanbanToolJSON.text(encoding: .object(answer)))
            }
        )
        let reading = id(item).map { itemID in "Call show task with the id \(itemID) for the whole task." }
            ?? "Call show task with the id of the task for the whole task."
        let fitted = try await ModelText.fitted(try KanbanToolJSON.text(item), in: answerBudget) { _ in reading }
        rest[Self.cutKey] = fitted.text
        return KanbanToolAnswer(rest)
    }
}

/// An error of an operation of ``KanbanOperationTool``: the code, the message, and the correction of the endpoint.
public struct KanbanToolError: CodedError, CustomStringConvertible, Equatable {
    /// The code of an error of the response that has no code.
    static let unknownCode = "INTERNAL"

    /// The key of the correction in the `extensions` of an error of the endpoint.
    static let correctionKey = "correction"

    /// The code of the error, for example `NOT_FOUND`.
    public let code: String

    /// The message of the endpoint: the text for a person when ``correction`` is not `nil`, else what is wrong and
    /// how to correct the call.
    public let message: String

    /// The text for a model (`extensions.correction` of the endpoint), or `nil` when the error has one text.
    public let correction: String?

    /// The texts of the warnings of the same call, each as `CODE: message`. A warning often tells the cause of the
    /// error, for example `BOARD_UNREADABLE`.
    public let warnings: [String]

    /// Makes an error.
    ///
    /// - Parameters:
    ///   - code: The code.
    ///   - message: The message.
    ///   - correction: The correction, or `nil` for an error with one text.
    ///   - warnings: The `extensions.warnings` of the response, as JSON objects with `code` and `message`.
    init(code: String, message: String, correction: String? = nil, warnings: [Any] = []) {
        self.code = code
        self.message = message
        self.correction = correction
        self.warnings = warnings.compactMap { warning in
            guard let warning = warning as? [String: Any], let code = warning["code"] as? String else {
                return nil
            }
            return "\(code): \(warning["message"] as? String ?? "")"
        }
    }

    /// The text of the error for the model: the one tool render of Extras (`CodedError.toolAnswer`, a JSON object with
    /// `code`, `message` and, when there is one, `correction`), then each warning of the call on its own line.
    public var description: String {
        ([toolAnswer] + warnings.map { warning in "Warning \(warning)" }).joined(separator: "\n")
    }

    /// The error of a read of one item whose field is null: no item has the id.
    ///
    /// - Parameters:
    ///   - field: The field of the read.
    ///   - variables: The variables of the read, for the id.
    /// - Returns: The error, with the code `NOT_FOUND`.
    static func notFound(field: String, variables: [String: KanbanToolValue]) -> KanbanToolError {
        var id = ""
        if case .text(let text)? = variables[KanbanToolJSON.idKey] {
            id = text
        }
        return KanbanToolError(
            code: "NOT_FOUND",
            message: "No task has the id \"\(id)\". Call list tasks or search tasks to find the id."
        )
    }
}

/// The JSON form of the answers of ``KanbanOperationTool``.
enum KanbanToolJSON {
    /// The key of the items of a page.
    static let itemsKey = GraphQLPage.itemsField

    /// The key of the id of a task.
    static let idKey = "id"

    /// Gives the JSON text of a value, with sorted keys, exactly as the tool gives it to the model: the encoder of the
    /// operation tool (`JSONEncoder` with `.sortedKeys`) over ``KanbanToolAnswer``.
    ///
    /// - Parameter value: A value of `JSONSerialization`, or a text.
    /// - Returns: The text.
    /// - Throws: The error of the encoder.
    static func text(_ value: Any) throws -> String {
        try text(encoding: KanbanToolAnswer(value))
    }

    /// Gives the JSON text of an answer, exactly as the tool gives it to the model.
    ///
    /// - Parameter answer: The answer.
    /// - Returns: The text.
    /// - Throws: The error of the encoder.
    static func text(encoding answer: KanbanToolAnswer) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(answer), as: UTF8.self)
    }
}

/// One value of a variable of a document of ``KanbanOperationTool``. The operations name no GraphQL type, because the
/// `GraphQL` module has its own `OperationDefinition`, the name of the protocol of `@Operation`.
indirect enum KanbanToolValue: Sendable {
    /// A text.
    case text(String)

    /// A list of texts.
    case texts([String])

    /// A count.
    case count(Int)

    /// An object, for the `input` of a mutation.
    case object([String: KanbanToolValue])

    /// The GraphQL value.
    var map: Map {
        switch self {
        case .text(let text): .string(text)
        case .texts(let texts): .array(texts.map(Map.string))
        case .count(let count): .number(Number(count))
        case .object(let fields):
            .dictionary(.init(uniqueKeysWithValues: fields.sorted { $0.key < $1.key }.map { ($0.key, $0.value.map) }))
        }
    }

    /// Gives the values of the given parameters, with no value for a parameter that the call leaves out.
    ///
    /// - Parameter values: The parameters, by name.
    /// - Returns: The values.
    static func values(_ values: [String: KanbanToolValue?]) -> [String: KanbanToolValue] {
        values.compactMapValues { value in value }
    }
}

/// The answer of an operation of ``KanbanOperationTool``: a JSON value. The operation tool encodes it, so the model
/// reads the JSON of the endpoint, not a text that holds JSON.
indirect enum KanbanToolAnswer: Encodable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case integer(Int)
    case string(String)
    case array([KanbanToolAnswer])
    case object([String: KanbanToolAnswer])

    /// Makes the answer of a value of `JSONSerialization`.
    ///
    /// - Parameter value: The value.
    init(_ value: Any) {
        switch value {
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID(): self = .bool(number.boolValue)
        case let number as NSNumber where number.doubleValue == Double(number.intValue): self = .integer(number.intValue)
        case let number as NSNumber: self = .number(number.doubleValue)
        case let text as String: self = .string(text)
        case let list as [Any]: self = .array(list.map(KanbanToolAnswer.init))
        case let object as [String: Any]: self = .object(object.mapValues(KanbanToolAnswer.init))
        default: self = .null
        }
    }

    /// Encodes the value as JSON.
    ///
    /// - Parameter encoder: The encoder.
    /// - Throws: The error of the encoder.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}
