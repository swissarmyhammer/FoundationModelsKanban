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
    /// The characters that an id keeps as they are: the lowercase ASCII letters, the ASCII digits, and `-`.
    static let keptCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")

    /// The character between an id and its suffix, for example `~` in `c~2`.
    static let suffixSeparator: Character = "~"

    /// The first suffix that a new tag gets when another tag has its id.
    static let firstSuffix = 2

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

    /// Gives an id with a suffix.
    ///
    /// - Parameters:
    ///   - id: The id, for example `c`.
    ///   - suffix: The suffix, for example `2`.
    /// - Returns: The id with the suffix, for example `c~2`.
    static func id(_ id: String, withSuffix suffix: Int) -> String {
        "\(id)\(suffixSeparator)\(suffix)"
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

    /// Gives the slot of the tag that a ref text names: the tag with that exact id first, so an old id (`c` of `C#`)
    /// and a suffix id (`c~2`) name their own tag. Else the tag of the key of the text as a name (``tagSlot(forKey:)``),
    /// and last the tag of the key of the text as an id with its percent-encoding decoded (``TagID/name(ofID:)``), so
    /// `c%2B%2B` names the tag `c++` also when its id is not that text.
    ///
    /// - Parameter text: The ref text: an id, or a tag name, for example `c~2`, `Bug Fix` or `c%2B%2B`.
    /// - Returns: The slot, or `nil` when no tag has the id or either key.
    func tagSlot(forReference text: String) -> Int? {
        let ref = LocalRef.tag(slug: text)
        guard hasNode(ref) else {
            return [text, TagID.name(ofID: text)].lazy.compactMap(TagKey.normalized).compactMap(tagSlot(forKey:)).first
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
    /// The input can also give a name. A name whose key a tag of the graph has, when no tag has the id, would make a
    /// second tag with that key. Thus it gives ``KanbanError/duplicateID(type:id:)`` with the id of that tag, the same
    /// as a column or an actor whose slug a node has.
    ///
    /// - Parameters:
    ///   - id: The id as the input gives it, for example `Bug Fix` or `c%2B%2B`.
    ///   - name: The tag name that the input gives, or `nil` when it gives none.
    /// - Returns: The id of the tag.
    /// - Throws: ``KanbanError/duplicateID(type:id:)`` when no tag has the id and a tag, live or in the Trash, has the
    ///   key of the name. ``KanbanError/invalidTagName(name:)`` when no tag has the id, and the text of the id has no
    ///   key.
    func tagID(forID id: String, named name: TagName?) throws(KanbanError) -> String {
        guard !hasNode(.tag(slug: id)) else {
            return id
        }
        let owner = name.flatMap { name in tagSlot(forKey: name.key) }.flatMap { slot in node(at: slot, as: TagNode.self) }
        if let owner {
            throw .duplicateID(type: .tag, id: owner.slug)
        }
        return tagID(forKey: try TagName(normalizing: TagID.name(ofID: id)).key)
    }
}
