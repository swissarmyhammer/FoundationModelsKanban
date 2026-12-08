import Foundation
import FoundationModelsExtras

/// The id of a new tag: the local id of its ref `tag/<id>`, its URI segment, and its file name `tags/<id>.jsonl`
/// (a design that the coordinator accepted, 2026-12-07).
///
/// The id comes from the key of the tag (``TagName/key``). Each character of the key other than `a` to `z`, `0` to
/// `9`, and `-` is percent-encoded in UTF-8, so `c++` gives `c%2B%2B`. Thus an id is safe in a URI and in a file
/// name. There is no migration: an old tag keeps the id that the old slug rule gave it, and a lookup finds a tag by
/// the key of its name (``Graph/tagRef(forKey:)``). A new tag whose id an old tag with a different key has gets the
/// first free suffix: `c~2`, then `c~3`.
enum TagID {
    /// The UTF-8 bytes that an id keeps as they are: the lowercase ASCII letters, the ASCII digits, and `-`.
    static let keptBytes = Set("abcdefghijklmnopqrstuvwxyz0123456789-".utf8)

    /// The character before each byte that the id percent-encodes.
    static let percentSign = "%"

    /// The radix of a percent-encoded byte.
    static let hexRadix = 16

    /// The number of hex digits of a percent-encoded byte.
    static let hexDigitCount = 2

    /// The character between an id and its suffix, for example `~` in `c~2`.
    static let suffixSeparator: Character = "~"

    /// The first suffix that a new tag gets when another tag has its id.
    static let firstSuffix = 2

    /// Gives the id of a new tag from its key.
    ///
    /// - Parameter key: The key of the tag, for example `c++`.
    /// - Returns: The id, for example `c%2B%2B`.
    static func id(forKey key: String) -> String {
        key.utf8.map { byte in
            keptBytes.contains(byte) ? String(Unicode.Scalar(byte)) : percentEncoded(byte)
        }
        .joined()
    }

    /// Gives the text that an id names: the id with its percent-encoding decoded, the inverse of ``id(forKey:)``. An
    /// id with no valid percent-encoding, for example `50%` in a stored form that a person wrote, names itself.
    ///
    /// - Parameter id: The id, for example `c%2B%2B`.
    /// - Returns: The text, for example `c++`.
    static func name(ofID id: String) -> String {
        id.removingPercentEncoding ?? id
    }

    /// Gives an id with a suffix.
    ///
    /// - Parameters:
    ///   - id: The id, for example `c`.
    ///   - suffix: The suffix, for example `2`.
    /// - Returns: The id with the suffix, for example `c~2`.
    static func id(_ id: String, withSuffix suffix: Int) -> String {
        "\(id)\(suffixSeparator)\(suffix)"
    }

    /// Gives the percent-encoded form of one byte: `%` and two uppercase hex digits.
    ///
    /// - Parameter byte: The byte.
    /// - Returns: The encoded byte, for example `%2B` for `+`.
    private static func percentEncoded(_ byte: UInt8) -> String {
        let hex = String(byte, radix: hexRadix, uppercase: true)
        return percentSign + String(repeating: "0", count: hexDigitCount - hex.count) + hex
    }
}

extension Graph {
    /// Gives the slot of the tag that has a key: the first tag with the key, in slot order, live or tombstoned.
    ///
    /// - Parameter key: The tag key, for example `bug-fix`.
    /// - Returns: The slot, or `nil` when no tag has the key.
    func tagSlot(forKey key: String) -> Int? {
        tagSlots(withKey: key).first
    }

    /// Gives the slot of the tag that an id names: the tag with the id, else the tag with the key of the text of the
    /// id (``TagID/name(ofID:)``). Thus an id names its own tag, also an old tag whose id is not the id of its key.
    ///
    /// - Parameter id: The id, for example `c%2B%2B`.
    /// - Returns: The slot, or `nil` when no tag has the id or the key.
    func tagSlot(forID id: String) -> Int? {
        let ref = LocalRef.tag(slug: id)
        guard hasNode(ref) else {
            return TagKey.normalized(TagID.name(ofID: id)).flatMap(tagSlot(forKey:))
        }
        return slot(for: ref)
    }

    /// Gives the local ref of the tag of a key: the tag that has the key (``tagSlot(forKey:)``), else the ref of a new
    /// tag with the key (``tagID(forKey:)``). The ref does not follow the rename redirect.
    ///
    /// - Parameter key: The tag key, for example `c++`.
    /// - Returns: The local ref.
    func tagRef(forKey key: String) -> LocalRef {
        .tag(slug: tagID(forKey: key))
    }

    /// Gives the id of the tag of a key: the id of the tag that has the key, else the id of a new tag with the key
    /// (``TagID/id(forKey:)``), with the first free suffix when a node has that id.
    ///
    /// - Parameter key: The tag key, for example `c++`.
    /// - Returns: The id, for example `c%2B%2B`.
    func tagID(forKey key: String) -> String {
        if let existing = tagSlot(forKey: key).flatMap({ slot in node(at: slot, as: TagNode.self) }) {
            return existing.slug
        }
        let id = TagID.id(forKey: key)
        var candidate = id
        var suffix = TagID.firstSuffix
        while hasNode(.tag(slug: candidate)) {
            candidate = TagID.id(id, withSuffix: suffix)
            suffix += 1
        }
        return candidate
    }

    /// Gives the id of the tag that an id input of a mutation names: the id itself when the graph has a tag with it,
    /// else the id of the tag of the key of the text of the id (``tagID(forKey:)``).
    ///
    /// - Parameter id: The id as the input gives it, for example `Bug Fix` or `c%2B%2B`.
    /// - Returns: The id of the tag.
    /// - Throws: ``KanbanError/invalidTagName(name:)`` when the graph has no tag with the id, and the text of the id
    ///   has no key.
    func tagID(forID id: String) throws(KanbanError) -> String {
        guard !hasNode(.tag(slug: id)) else {
            return id
        }
        return tagID(forKey: try TagName(normalizing: TagID.name(ofID: id)).key)
    }
}
