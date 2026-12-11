/// Reads the text of a caller's document before the parser does: it counts the bytes, the tokens, and the selection
/// sets and values that are open, and refuses a text past a ``DocumentCeiling``, or one that ends inside an escape of
/// a string.
///
/// The parser calls itself for each level of a bracket, so a text can end the process before any check of the parse.
/// This reader does not call itself, reads each byte one time, and does not count a bracket in a string or in a
/// comment. It splits the text into tokens as the lexer of GraphQL 4.4.0 does. A quoted string goes to its closing
/// quote, also over a line break, because the name rewrite reads such a line break as `\n` before the parse.
///
/// It moves to Extras' definition at the pin of gate-defaults-app (`GraphQLDocumentText`).
struct DocumentTextScan {
    /// The bytes of one `\u` escape: the backslash, the `u`, and four hexadecimal characters. Source: the GraphQL
    /// specification, "String Value", `EscapedUnicode`, as GraphQL 4.4.0 reads it.
    private static let unicodeEscapeLength = 6

    /// The bytes of one other escape: the backslash and one character. Source: the GraphQL specification, "String
    /// Value", `EscapedCharacter`.
    private static let escapeLength = 2

    /// The quotes that open and close a block string.
    private static let blockQuote: [UInt8] = Array(#"""""#.utf8)

    /// The three quotes of a block string that are a part of its text.
    private static let escapedBlockQuote: [UInt8] = Array(#"\""""#.utf8)

    /// The spread of a fragment.
    private static let spread: [UInt8] = Array("...".utf8)

    /// The first byte that is not a control character. Source: ASCII, in which this byte is the space.
    private static let firstPrintable: UInt8 = 0x20

    /// A bracket that is open.
    private enum Bracket {
        /// The `{` of a selection set.
        case selections

        /// The `(` of the arguments of a field or a directive, or of the variables of an operation.
        case arguments

        /// The `[` or `{` of a list or an object value, or the `[` of a list type.
        case value
    }

    /// The bytes of the text.
    private let bytes: [UInt8]

    /// The index of the next byte.
    private var position = 0

    /// The brackets that are open, the innermost last.
    private var brackets: [Bracket] = []

    /// The number of selection sets that are open.
    private var selectionDepth = 0

    /// The number of values that are open.
    private var valueDepth = 0

    /// The number of argument lists that are open.
    private var argumentDepth = 0

    /// The number of tokens.
    private var tokenCount = 0

    /// Reads a text, and refuses one past a ceiling.
    ///
    /// - Parameter text: The text of a document.
    /// - Throws: ``KanbanError/documentTooLarge(_:)`` for a text with too many bytes or tokens, or one that nests too
    ///   deep, or ``KanbanError/unfinishedEscape``.
    static func check(_ text: String) throws {
        guard text.utf8.count <= DocumentCeiling.bytes.limit else {
            throw KanbanError.documentTooLarge(.bytes)
        }
        var scan = DocumentTextScan(bytes: Array(text.utf8))
        while scan.position < scan.bytes.count {
            try scan.step()
        }
    }

    /// Reads the next token, or one byte that is no part of a token.
    private mutating func step() throws {
        let byte = bytes[position]
        switch byte {
        case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: ","), UInt8(ascii: "\n"), UInt8(ascii: "\r"):
            position += 1
            return
        case UInt8(ascii: "("):
            try open(.arguments)
        case UInt8(ascii: "["):
            try open(.value)
        case UInt8(ascii: "{"):
            // A brace in arguments or in a value opens an object. Each other one opens a selection set.
            try open(argumentDepth > 0 || valueDepth > 0 ? .value : .selections)
        case UInt8(ascii: "}"), UInt8(ascii: ")"), UInt8(ascii: "]"):
            close()
        case UInt8(ascii: "#"):
            skipComment()
        case UInt8(ascii: "\""):
            if matches(Self.blockQuote) {
                try skipBlockString()
            } else {
                try skipString()
            }
        default:
            skipWord(startingWith: byte)
        }
        try addToken()
    }

    /// Reads an opening bracket.
    private mutating func open(_ bracket: Bracket) throws {
        brackets.append(bracket)
        count(bracket, by: 1)
        guard selectionDepth <= DocumentCeiling.selectionDepth.limit else {
            throw KanbanError.documentTooLarge(.selectionDepth)
        }
        guard valueDepth <= DocumentCeiling.valueDepth.limit else {
            throw KanbanError.documentTooLarge(.valueDepth)
        }
        position += 1
    }

    /// Reads a closing bracket. For a bracket that does not match, the parser gives its error.
    private mutating func close() {
        if let bracket = brackets.popLast() {
            count(bracket, by: -1)
        }
        position += 1
    }

    /// Changes the number of open brackets of one kind by 1 or -1.
    private mutating func count(_ bracket: Bracket, by change: Int) {
        switch bracket {
        case .selections: selectionDepth += change
        case .arguments: argumentDepth += change
        case .value: valueDepth += change
        }
    }

    /// Counts one token. It is the cancellation point of the scan: one for each token and for each line of a block
    /// string. The loops over the bytes of one token read one text, which the byte ceiling bounds.
    private mutating func addToken() throws {
        try CallCancellation.checkPoint()
        tokenCount += 1
        guard tokenCount <= DocumentCeiling.tokens.limit else {
            throw KanbanError.documentTooLarge(.tokens)
        }
    }

    /// `true` when the text at the position starts with some bytes.
    private func matches(_ prefix: [UInt8]) -> Bool {
        bytes[position...].starts(with: prefix)
    }

    /// Skips a comment: each byte up to a control character that is not a tab.
    private mutating func skipComment() {
        repeat {
            position += 1
        } while position < bytes.count
            && (bytes[position] >= Self.firstPrintable || bytes[position] == UInt8(ascii: "\t"))
    }

    /// Skips a quoted string, up to its closing quote.
    ///
    /// - Throws: ``KanbanError/unfinishedEscape`` for an escape that the text ends in: the lexer of GraphQL 4.4.0
    ///   reads past the end of the text there, and the process ends.
    private mutating func skipString() throws {
        position += 1
        while position < bytes.count, bytes[position] != UInt8(ascii: "\"") {
            if bytes[position] == UInt8(ascii: "\\") {
                try skipEscape()
            } else {
                position += 1
            }
        }
        position += 1
    }

    /// Skips one escape of a string.
    ///
    /// - Throws: ``KanbanError/unfinishedEscape``.
    private mutating func skipEscape() throws {
        let isUnicode = position + 1 < bytes.count && bytes[position + 1] == UInt8(ascii: "u")
        let length = isUnicode ? Self.unicodeEscapeLength : Self.escapeLength
        guard position + length <= bytes.count else {
            throw KanbanError.unfinishedEscape
        }
        position += length
    }

    /// Skips a block string, and counts each of its lines as a token.
    private mutating func skipBlockString() throws {
        position += Self.blockQuote.count
        while position < bytes.count {
            if matches(Self.blockQuote) {
                position += Self.blockQuote.count
                return
            }
            if matches(Self.escapedBlockQuote) {
                position += Self.escapedBlockQuote.count
                continue
            }
            if bytes[position] == UInt8(ascii: "\n") || bytes[position] == UInt8(ascii: "\r") {
                try addToken()
            }
            position += 1
        }
    }

    /// Skips a name, a number, a spread, or one other character.
    private mutating func skipWord(startingWith byte: UInt8) {
        if Self.isNameStart(byte) {
            skip { next in Self.isNameStart(next) || Self.isDigit(next) }
        } else if byte == UInt8(ascii: "-") || Self.isDigit(byte) {
            skipNumber()
        } else {
            position += matches(Self.spread) ? Self.spread.count : 1
        }
    }

    /// Skips a number: its sign and digits, then a fraction and an exponent when it has them.
    private mutating func skipNumber() {
        position += 1
        skip(while: Self.isDigit)
        if position < bytes.count, bytes[position] == UInt8(ascii: ".") {
            position += 1
            skip(while: Self.isDigit)
        }
        if position < bytes.count, bytes[position] == UInt8(ascii: "e") || bytes[position] == UInt8(ascii: "E") {
            position += 1
            if position < bytes.count, bytes[position] == UInt8(ascii: "+") || bytes[position] == UInt8(ascii: "-") {
                position += 1
            }
            skip(while: Self.isDigit)
        }
    }

    /// Skips each byte that a test accepts.
    private mutating func skip(while accepts: (UInt8) -> Bool) {
        while position < bytes.count, accepts(bytes[position]) {
            position += 1
        }
    }

    /// `true` for a letter of ASCII or `_`, which start a name.
    private static func isNameStart(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || byte == UInt8(ascii: "_")
    }

    /// `true` for a digit of ASCII.
    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }
}
