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

/// The order of one tag among the tags of one key (``Graph/tagSlot(forKey:)``): a live tag first; then the tag whose
/// id is the encoded key; then the lowest id in byte order (UTF-8).
private struct TagOrder: Comparable {
    /// `true` when the tag is in the Trash.
    let isTrashed: Bool

    /// `true` when the id of the tag is not the encoded key (``TagID/id(forKey:)``).
    let isNotEncodedKey: Bool

    /// The id of the tag.
    let id: String

    /// Compares two orders: the liveness first, then the encoded key, then the bytes of the id.
    ///
    /// - Parameters:
    ///   - lhs: The first order.
    ///   - rhs: The second order.
    /// - Returns: `true` when the tag of `lhs` comes first.
    static func < (lhs: TagOrder, rhs: TagOrder) -> Bool {
        if lhs.isTrashed != rhs.isTrashed {
            return rhs.isTrashed
        }
        if lhs.isNotEncodedKey != rhs.isNotEncodedKey {
            return rhs.isNotEncodedKey
        }
        return lhs.id.utf8.lexicographicallyPrecedes(rhs.id.utf8)
    }
}

extension Graph {
    /// Gives the slot of the tag that has a key, live or tombstoned. When two tags have the key, the order is fixed:
    /// a live tag first; then the tag whose id is the encoded key (``TagID/id(forKey:)``); then the lowest id in byte
    /// order. Thus the result does not come from the load order of the log.
    ///
    /// - Parameter key: The tag key, for example `bug-fix`.
    /// - Returns: The slot, or `nil` when no tag has the key.
    func tagSlot(forKey key: String) -> Int? {
        let encodedKey = TagID.id(forKey: key)
        return tagSlots(withKey: key).min { first, second in
            tagOrder(ofSlot: first, encodedKey: encodedKey) < tagOrder(ofSlot: second, encodedKey: encodedKey)
        }
    }

    /// Gives the order of the tag in a slot among the tags of one key (``tagSlot(forKey:)``).
    ///
    /// - Parameters:
    ///   - slot: The slot of a tag.
    ///   - encodedKey: The id of a new tag with the key (``TagID/id(forKey:)``).
    /// - Returns: The order: a lower order comes first.
    private func tagOrder(ofSlot slot: Int, encodedKey: String) -> TagOrder {
        let id = node(at: slot, as: TagNode.self)?.slug ?? ""
        return TagOrder(isTrashed: !isLive(TagNode.self, at: slot), isNotEncodedKey: id != encodedKey, id: id)
    }

    /// Gives the slot of the tag that a name names: the tag of the key of the name (``tagSlot(forKey:)``). The id of
    /// a tag is not a compare key, so the text `c` does not name the tag `C#` with the id `c`.
    ///
    /// - Parameter text: The tag name, for example `Bug Fix`.
    /// - Returns: The slot, or `nil` when the name has no key or no tag has the key.
    func tagSlot(forName text: String) -> Int? {
        TagKey.normalized(text).flatMap(tagSlot(forKey:))
    }

    /// Gives the slot of the tag that an id names: the `<id>` part of the stored form `tag/<id>`, or the local id of a
    /// tag URI. The tag with that exact id comes first, also a suffix id (`c~2`). Else the id is decoded
    /// (``TagID/name(ofID:)``), and the tag of the key of the decoded text is the tag, so `C%23` names the tag `C#`
    /// with the id `c%23`.
    ///
    /// - Parameter id: The id, for example `c~2` or `c%2B%2B`.
    /// - Returns: The slot, or `nil` when no tag has the id or the key of the decoded text.
    func tagSlot(forID id: String) -> Int? {
        let ref = LocalRef.tag(slug: id)
        return hasNode(ref) ? slot(for: ref) : tagSlot(forName: TagID.name(ofID: id))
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

    /// Gives the id of the tag that an id ref of a mutation names: the `<id>` part of the stored form `tag/<id>`, or
    /// the local id of a tag URI. It is the id itself when the graph has a tag with it, else the id of the tag of the
    /// key of the decoded text of the id (``tagID(forKey:)``).
    ///
    /// The input can also give a name. A name whose key a tag of the graph has, when no tag has the id, would make a
    /// second tag with that key. Thus it gives ``KanbanError/duplicateID(type:id:)`` with the id of that tag, the same
    /// as a column or an actor whose slug a node has.
    ///
    /// - Parameters:
    ///   - id: The id of the ref, for example `c~2` or `c%2B%2B`.
    ///   - name: The tag name that the input gives, or `nil` when it gives none.
    /// - Returns: The id of the tag.
    /// - Throws: ``KanbanError/duplicateID(type:id:)`` when no tag has the id and a tag, live or in the Trash, has the
    ///   key of the name. ``KanbanError/invalidTagName(name:)`` when no tag has the id, and the decoded text of the id
    ///   has no key.
    func tagID(forID id: String, named name: TagName?) throws(KanbanError) -> String {
        guard !hasNode(.tag(slug: id)) else {
            return id
        }
        try checkNoTag(hasKeyOf: name)
        return tagID(forKey: try TagName(normalizing: TagID.name(ofID: id)).key)
    }

    /// Gives the id of the tag that a name text of a mutation names: the id of the tag of the key of the text, else
    /// the id of a new tag with the key (``tagID(forKey:)``). The id of a tag is not a compare key, so the text `c`
    /// does not name the tag `C#` with the id `c`.
    ///
    /// The input can also give a name. When no tag has the key of the text, a name whose key a tag has gives
    /// ``KanbanError/duplicateID(type:id:)`` with the id of that tag, the same as ``tagID(forID:named:)``.
    ///
    /// - Parameters:
    ///   - key: The key of the name text, for example `c`.
    ///   - name: The tag name that the input gives, or `nil` when it gives none.
    /// - Returns: The id of the tag.
    /// - Throws: ``KanbanError/duplicateID(type:id:)`` when no tag has the key and a tag, live or in the Trash, has the
    ///   key of the name.
    func tagID(forNameKey key: String, named name: TagName?) throws(KanbanError) -> String {
        if tagSlot(forKey: key) == nil {
            try checkNoTag(hasKeyOf: name)
        }
        return tagID(forKey: key)
    }

    /// Checks that no tag has the key of a name, so that a new tag with that name makes no second tag of the key.
    ///
    /// - Parameter name: The tag name, or `nil` for no check.
    /// - Throws: ``KanbanError/duplicateID(type:id:)`` with the id of the tag, live or in the Trash, that has the key
    ///   of the name (``tagSlot(forKey:)``).
    private func checkNoTag(hasKeyOf name: TagName?) throws(KanbanError) {
        let owner = name.flatMap { name in tagSlot(forKey: name.key) }.flatMap { slot in node(at: slot, as: TagNode.self) }
        if let owner {
            throw .duplicateID(type: .tag, id: owner.slug)
        }
    }
}
