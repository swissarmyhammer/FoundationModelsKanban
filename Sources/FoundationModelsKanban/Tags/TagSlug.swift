import Foundation
import FoundationModelsExtras

/// The slug of a column or an actor: the identifier of the node (plan.md §3.2). A tag has its own rule (``TagName``).
///
/// A slug has only lowercase ASCII letters, ASCII digits, and `-`. It does not start or end with `-`, and it is not
/// empty. Two names that differ only in case give the same slug, so `Doing` and `doing` are one node, and one file
/// on a disk that ignores case.
///
/// The initializers of this type check the rule. Thus, each `Slug` value obeys it.
struct Slug: Hashable, Sendable, CustomStringConvertible {
    /// The character that replaces each run of characters that a slug does not keep.
    static let separator: Character = "-"

    /// The local id that no column, actor, or tag can have: `board`, the last segment of the board URI
    /// `kanban://<board-key>/board` (plan.md §3.2). The parse reads each URI whose last segment is `board` as the
    /// board URI, so the URI `kanban://<board-key>/column/board` is the board of the key `<board-key>/column`.
    static let reservedForBoard = PatchNodeType.board.pathSegment

    /// The slug text, for example `claude-code`.
    let value: String

    /// The slug as text.
    var description: String {
        value
    }

    /// Makes the slug of a name, when the slug is not empty.
    ///
    /// - Parameter name: The name, for example `Claude Code`.
    private init?(nonEmptySlugOf name: String) {
        let text = Self.normalizedText(of: name)
        guard !text.isEmpty else {
            return nil
        }
        value = text
    }

    /// Makes the slug of the name of a column or an actor.
    ///
    /// - Parameter name: The name as the caller wrote it, for example `Claude Code`.
    /// - Throws: ``KanbanError/invalidSlug(name:)`` when the name gives an empty slug.
    init(columnOrActorName name: String) throws(KanbanError) {
        guard let slug = Slug(nonEmptySlugOf: name) else {
            throw .invalidSlug(name: name)
        }
        self = slug
    }

    /// Gives the slug text of a name.
    ///
    /// Each ASCII letter and ASCII digit stays, in lowercase. Each run of other Unicode scalars (spaces,
    /// punctuation, `_`, `#`, NUL, and all scalars that are not ASCII) becomes one ``separator``. The text does not
    /// start or end with a ``separator``. A name with no ASCII letter or digit gives the empty text.
    ///
    /// This is a port of `normalize_slug` in the Rust file `swissarmyhammer-kanban/src/tag_parser.rs`. The Rust
    /// function keeps case. This function changes the text to lowercase (plan.md §3.2). The function examines each
    /// Unicode scalar, as the Rust function examines each `char`. Thus, `e` followed by a combining accent keeps
    /// the `e`. The lowercase change comes after the ASCII check, so the Kelvin sign (U+212A) does not become `k`.
    ///
    /// - Parameter name: The name, for example `Claude Code`.
    /// - Returns: The slug text, for example `claude-code`, or the empty text.
    static func normalizedText(of name: String) -> String {
        var text = ""
        // A separator before the first kept scalar is not written, so the start counts as a separator.
        var lastWasSeparator = true
        for scalar in name.unicodeScalars {
            if scalar.isASCIIAlphanumeric {
                text.append(Character(scalar).lowercased())
                lastWasSeparator = false
            } else if !lastWasSeparator {
                text.append(separator)
                lastWasSeparator = true
            }
        }
        if text.last == separator {
            text.removeLast()
        }
        return text
    }
}

extension LocalRef {
    /// Checks that a mutation can make a node with this ref: a column, an actor, or a tag must not have the local id
    /// ``Slug/reservedForBoard`` (plan.md §3.2), and the id of a tag must not be the name of a virtual tag by the tag
    /// rule (plan.md §6, ``VirtualTag/init(named:)``). Replay does not use this check.
    ///
    /// - Throws: ``KanbanError/virtualTagName(tag:)`` for a tag whose id is the name of a virtual tag.
    ///   ``KanbanError/reservedTagName`` for a tag, and ``KanbanError/reservedSlug(type:)`` for a column or an actor,
    ///   when the local id is ``Slug/reservedForBoard``.
    func checkSlugIsNotReserved() throws(KanbanError) {
        if nodeType == .tag, let id = localID {
            try TagName.checkIsNotVirtual(id)
        }
        guard localID == Slug.reservedForBoard else {
            return
        }
        throw nodeType == .tag ? .reservedTagName : .reservedSlug(type: nodeType)
    }
}

extension Unicode.Scalar {
    /// `true` when the scalar is an ASCII letter or an ASCII digit: a scalar that a slug keeps. This is the same
    /// test as `char::is_ascii_alphanumeric` in Rust.
    var isASCIIAlphanumeric: Bool {
        isASCII && (properties.isAlphabetic || properties.numericType != nil)
    }
}

/// The name of a tag, and its key (plan.md §6).
///
/// The name keeps the case of the caller. The key is the compare key of the one tag rule of FoundationModelsExtras
/// (`TagKey.normalized(_:)`, "letters stay, separators are equal"): two names with the same key name the same tag.
/// The id of the tag is the key, encoded (``LocalRef/tag(forKey:)``).
struct TagName: Hashable, Sendable {
    /// The character that replaces each run of white space in a tag name.
    static let spaceReplacement: Character = "_"

    /// The NUL scalar, which a tag name does not keep.
    static let nul: Unicode.Scalar = "\u{0}"

    /// The tag name, for example `Bug_Fix`.
    let name: String

    /// The key of the tag name, for example `bug-fix`.
    let key: String

    /// Makes a tag name with the tag name rule.
    ///
    /// The rule removes each NUL, removes the white space at the two ends, and changes each run of white space to
    /// one ``spaceReplacement``. The key is the key of the result. NUL is removed first, so that a NUL between two
    /// spaces does not stop one run of spaces.
    ///
    /// - Parameter raw: The tag name as the caller wrote it, for example `  Bug  Fix `.
    /// - Throws: ``KanbanError/invalidTagName(name:)`` when the name has no key: it is empty, or it has only
    ///   separators.
    init(normalizing raw: String) throws(KanbanError) {
        let name = Self.cleanedName(from: raw)
        guard let key = TagKey.normalized(name) else {
            throw .invalidTagName(name: raw)
        }
        self.name = name
        self.key = key
    }

    /// Makes the tag name of a `#tag` marker: the key of the marker is the name and the key, so the tag of a marker
    /// has the same name in each case and with each separator of the marker text.
    ///
    /// - Parameter key: The key of the marker (``TagMarkers/keys(in:)``), for example `bug-fix` for `#Bug_Fix`.
    init(key: String) {
        name = key
        self.key = key
    }

    /// Applies the tag name rule to a name: no NUL, no white space at the two ends, and one ``spaceReplacement`` for
    /// each run of white space.
    ///
    /// - Parameter raw: The tag name as the caller wrote it.
    /// - Returns: The tag name.
    private static func cleanedName(from raw: String) -> String {
        String(String.UnicodeScalarView(raw.unicodeScalars.filter { $0 != nul }))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: String(spaceReplacement))
    }

    /// Checks that a text is not the name of a virtual tag by the tag rule (plan.md §6, ``VirtualTag/init(named:)``):
    /// the filter `#<name>` matches only the virtual tag, so a real tag cannot have the name or the id. It is the one
    /// check of the virtual tag names: of a tag name, and of a tag id (``LocalRef/checkSlugIsNotReserved()``).
    ///
    /// - Parameter text: The tag name or the tag id.
    /// - Throws: ``KanbanError/virtualTagName(tag:)`` with the virtual tag of the text.
    static func checkIsNotVirtual(_ text: String) throws(KanbanError) {
        if let tag = VirtualTag(named: text) {
            throw .virtualTagName(tag: tag)
        }
    }
}
