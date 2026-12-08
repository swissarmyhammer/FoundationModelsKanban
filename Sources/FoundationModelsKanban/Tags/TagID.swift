import Foundation
import FoundationModelsExtras

/// The id of a tag: the local id of its ref `tag/<id>`, its URI segment, and its file name `tags/<id>.jsonl` (a design
/// that the coordinator accepted, 2026-12-07).
///
/// The id is always the key of the tag name (``TagName/key``), encoded: each character of the key other than `a` to
/// `z`, `0` to `9`, and `-` is percent-encoded in UTF-8, so `c++` gives `c%2B%2B`. Thus an id is safe in a URI and in
/// a file name, and one key gives one id (``LocalRef/tag(forKey:)``). An input that gives a tag an id of a different
/// key gives ``KanbanError/tagIDNotNameKey(expectedID:)`` (decision of the coordinator, 2026-12-08).
enum TagID {
    /// The characters that an id keeps as they are: the lowercase ASCII letters, the ASCII digits, and `-`.
    static let keptCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")

    /// Gives the id of a new tag from its key, with the percent-encoding of Foundation
    /// (`addingPercentEncoding(withAllowedCharacters:)`): each UTF-8 byte of a character other than
    /// ``keptCharacters`` becomes `%` and two uppercase hex digits.
    ///
    /// - Parameter key: The key of the tag, for example `c++`.
    /// - Returns: The id, for example `c%2B%2B`. A key that Foundation cannot encode stays as it is.
    static func id(forKey key: String) -> String {
        key.addingPercentEncoding(withAllowedCharacters: keptCharacters) ?? key
    }

    /// Gives the text that an id names: the id with its percent-encoding decoded, the inverse of ``id(forKey:)``. An
    /// id with no valid percent-encoding, for example `50%` in a stored form that a person wrote, names itself.
    ///
    /// - Parameter id: The id, for example `c%2B%2B`.
    /// - Returns: The text, for example `c++`.
    static func name(ofID id: String) -> String {
        id.removingPercentEncoding ?? id
    }
}

extension LocalRef {
    /// Gives the local ref of the tag of a key: the tag whose id is the encoded key (``TagID/id(forKey:)``).
    ///
    /// - Parameter key: The tag key, for example `c++`.
    /// - Returns: The local ref, for example `tag/c%2B%2B`. The graph can have no tag with it.
    static func tag(forKey key: String) -> LocalRef {
        .tag(slug: TagID.id(forKey: key))
    }
}

extension Graph {
    /// Gives the slot of the tag of a key, live or tombstoned: the tag whose id is the encoded key
    /// (``LocalRef/tag(forKey:)``). One key gives one id, so one key has one tag.
    ///
    /// - Parameter key: The tag key, for example `bug-fix`.
    /// - Returns: The slot, or `nil` when no tag has the key.
    func tagSlot(forKey key: String) -> Int? {
        let ref = LocalRef.tag(forKey: key)
        return hasNode(ref) ? slot(for: ref) : nil
    }

    /// Gives the slot of the tag that a name names: the tag of the key of the name (``tagSlot(forKey:)``). A name is
    /// not an id, so the text `c%23` does not name the tag `C#`, whose id is `c%23`.
    ///
    /// - Parameter text: The tag name, for example `Bug Fix`.
    /// - Returns: The slot, or `nil` when the name has no key or no tag has the key.
    func tagSlot(forName text: String) -> Int? {
        TagKey.normalized(text).flatMap(tagSlot(forKey:))
    }

    /// Gives the slot of the tag that an id names: the `<id>` part of the stored form `tag/<id>`, or the local id of a
    /// tag URI. The tag with that exact id comes first. Else the id is decoded (``TagID/name(ofID:)``), and the tag of
    /// the key of the decoded text is the tag, so `C%23` names the tag `C#` with the id `c%23`.
    ///
    /// - Parameter id: The id, for example `c%2B%2B`.
    /// - Returns: The slot, or `nil` when no tag has the id or the key of the decoded text.
    func tagSlot(forID id: String) -> Int? {
        let ref = LocalRef.tag(slug: id)
        return hasNode(ref) ? slot(for: ref) : tagSlot(forName: TagID.name(ofID: id))
    }

    /// Gives the id of the tag that an id ref of a mutation names: the `<id>` part of the stored form `tag/<id>`, or
    /// the local id of a tag URI. It is the id itself when the graph has a tag with it, else the id of the key of the
    /// decoded text of the id (``TagID/id(forKey:)``).
    ///
    /// - Parameter id: The id of the ref, for example `c%2B%2B` or `C%23`.
    /// - Returns: The id of the tag.
    /// - Throws: ``KanbanError/invalidTagName(name:)`` when no tag has the id, and the decoded text of the id has no
    ///   key.
    func tagID(forID id: String) throws(KanbanError) -> String {
        guard !hasNode(.tag(slug: id)) else {
            return id
        }
        return TagID.id(forKey: try TagName(normalizing: TagID.name(ofID: id)).key)
    }
}
