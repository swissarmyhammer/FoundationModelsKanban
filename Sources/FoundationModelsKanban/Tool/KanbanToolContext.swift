import Foundation
import FoundationModelsExtras
import GraphQL

/// The shared state of the operations of ``KanbanOperationTool``: the engine, and the one way to run a document.
public struct KanbanToolContext: Sendable {
    /// The engine of the board.
    let graph: KanbanGraph

    /// Runs one document on the engine, as the tool: with no viewer, so each board is in reach (``KanbanTool``).
    ///
    /// - Parameters:
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The `data` object of the response.
    /// - Throws: ``KanbanToolError`` with the code and the message of the first error of the response.
    func data(of document: String, variables: [String: KanbanToolValue] = [:]) async throws -> [String: Any] {
        let response = try await graph.execute(
            query: document, variables: variables.mapValues(\.map), operationName: nil)
        let object = try JSONSerialization.jsonObject(with: Data(response.utf8)) as? [String: Any] ?? [:]
        if let error = (object["errors"] as? [[String: Any]])?.first {
            let code = (error["extensions"] as? [String: Any])?["code"] as? String ?? KanbanToolError.unknownCode
            throw KanbanToolError(code: code, message: error["message"] as? String ?? "")
        }
        return object["data"] as? [String: Any] ?? [:]
    }

    /// Runs one document and gives one field of its `data` as the answer.
    ///
    /// - Parameters:
    ///   - field: The response key of the field.
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The value of the field.
    /// - Throws: ``KanbanToolError`` for an error of the response, and `NOT_FOUND` when the field is null.
    func answer(_ field: String, of document: String, variables: [String: KanbanToolValue] = [:]) async throws
        -> KanbanToolAnswer
    {
        KanbanToolAnswer(try await value(field, of: document, variables: variables))
    }

    /// Runs one document and gives one field of its `data`.
    ///
    /// - Parameters:
    ///   - field: The response key of the field.
    ///   - document: The GraphQL document.
    ///   - variables: The values of its variables.
    /// - Returns: The value of the field.
    /// - Throws: ``KanbanToolError`` for an error of the response, and `NOT_FOUND` when the field is null.
    func value(_ field: String, of document: String, variables: [String: KanbanToolValue] = [:]) async throws -> Any {
        let data = try await data(of: document, variables: variables)
        guard let value = data[field], !(value is NSNull) else {
            throw KanbanToolError.notFound(field: field, variables: variables)
        }
        return value
    }

    /// Gives one page of a list or a search as the answer, made to fit the room of one tool result.
    ///
    /// A page of the asked size that has no room is read again with fewer items: a binary search over the size, with
    /// the same cursor. The cursor is a keyset, so the `nextCursor` of the smaller page names its last item, and the
    /// next call gives the items that the cut left out (catalog contract: "the cursor is for the first item that was
    /// cut"). When one item has no room, the answer is the text of that page cut with the mark of
    /// ``ModelText/fitted(_:from:beside:in:readingRest:)``, which tells the model to read the item with `show task`.
    ///
    /// - Parameters:
    ///   - size: The size that the caller asked for, or `nil` for ``ListPaging/defaultSize``. A size below 1 goes to
    ///     the endpoint, which gives `INVALID_PAGE_SIZE`.
    ///   - read: Reads the page with one size: the page object, with `items` and `nextCursor`.
    ///   - id: Gives the id of an item of the page, for the sentence of a cut item.
    /// - Returns: The page, or the text of a page of one item that is cut.
    /// - Throws: ``KanbanToolError`` for an error of the response, and the error of the token counter of the host.
    func page(
        size: Int?,
        read: (Int) async throws -> [String: Any],
        id: ([String: Any]) -> String?
    ) async throws -> KanbanToolAnswer {
        let requested = size ?? ListPaging.defaultSize
        let whole = try await read(requested)
        let wholeText = try KanbanToolJSON.text(whole)
        let items = whole[KanbanToolJSON.itemsKey] as? [[String: Any]] ?? []
        guard requested >= 1, items.count > 1, let budget = ToolContext.current?.modelTextBudget,
            let room = await budget.tokensForOneResult(), try await budget.countTokens(wholeText) > room
        else {
            return try await fittedItem(whole, id: id)
        }
        var best = try await read(1)
        var low = 2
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
        return try await fittedItem(best, id: id)
    }

    /// Gives a page, or its text cut with the mark of the toolkit when the page has one item and no room for it.
    ///
    /// - Parameters:
    ///   - page: The page object.
    ///   - id: Gives the id of an item.
    /// - Returns: The page, or the cut text.
    /// - Throws: The error of the token counter of the host.
    private func fittedItem(_ page: [String: Any], id: ([String: Any]) -> String?) async throws -> KanbanToolAnswer {
        guard let items = page[KanbanToolJSON.itemsKey] as? [[String: Any]], items.count == 1, let first = items.first
        else {
            return KanbanToolAnswer(page)
        }
        let itemID = id(first) ?? ""
        let fitted = try await ModelText.fitted(try KanbanToolJSON.text(page), in: ToolContext.current?.modelTextBudget) {
            _ in "Call show task with the id \(itemID) for the whole task."
        }
        return fitted.isCut ? .string(fitted.text) : KanbanToolAnswer(page)
    }
}

/// An error of an operation of ``KanbanOperationTool``: the code and the message of the endpoint.
public struct KanbanToolError: CodedError, CustomStringConvertible, Equatable {
    /// The code of an error of the response that has no code.
    static let unknownCode = "INTERNAL"

    /// The code of the error, for example `NOT_FOUND`.
    public let code: String

    /// What is wrong, and how to correct the call.
    public let message: String

    /// The text of the error for the model: the code, then the message, as each tool of the family gives it.
    public var description: String { "\(code): \(message)" }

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

    /// Gives the JSON text of a value, with sorted keys, as the tool gives it to the model.
    ///
    /// - Parameter value: A value of `JSONSerialization`.
    /// - Returns: The text.
    /// - Throws: The error of `JSONSerialization`.
    static func text(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(
            withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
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
