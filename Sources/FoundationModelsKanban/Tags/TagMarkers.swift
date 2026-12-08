import Foundation
import FoundationModelsExtras
import OrderedCollections

/// One `#tag` marker in one line of a task body.
private struct BodyMarker {
    /// The range of the marker in the line: the `#` and the tag, with no trailing punctuation.
    let range: Range<String.Index>

    /// The key of the tag of the marker (``TagName/key``). `#Bug` and `#bug` give the same key.
    let key: String
}

/// Finds and removes the `#tag` markers of a task body (plan.md §6.1, §12 item 7).
///
/// The marker rule is `TagMarker.markers(in:)` of FoundationModelsExtras, the one rule of a `#tag` marker for each
/// noun and for the search query (a decision of the coordinator, 2026-12-07): `#` starts a marker at the start of the
/// text, or after white space, an opening bracket, or a quote. The marker ends at the next white space, and the
/// characters `. , ; : ! ? ) ] } " '` at its end are not part of it. So `#bug,`, `(#bug)`, and `#bug.` name the tag
/// `bug`, and `#c++` names the tag `c++`. A tag whose name ends in one of those characters cannot be a marker. Two
/// markers name the same tag when they have the same key (`TagKey.normalized(_:)`): `#needs_review` and
/// `#Needs-Review` are one tag.
///
/// A marker in a fence line, in a fenced code block, in a heading line, or in inline code is not a tag
/// (``MarkdownCode``). The start and the end of a part of a line that is not inline code are a start and an end of
/// the text of the marker rule.
enum TagMarkers {
    /// The space that a remove takes away together with the marker, so that the text keeps no double space.
    static let adjacentSpace: Unicode.Scalar = " "

    /// Finds the key of each marker in a body.
    ///
    /// - Parameter body: The Markdown body of a task.
    /// - Returns: The keys, in text order. Each key is in the result one time. A marker whose tag has no key, for
    ///   example `#-`, is not in the result.
    static func keys(in body: String) -> [String] {
        let found = MarkdownCode.markerBearingLines(of: body).flatMap { text in
            markers(inLine: text).map(\.key)
        }
        return Array(OrderedSet(found))
    }

    /// Removes each marker of one tag from a body.
    ///
    /// The `untagTask` mutation uses it when the body also holds the marker of the tag. A marker whose key is the key
    /// of the tag goes away, in each case and with each separator of its text. The remove also takes one adjacent
    /// space: the space after the marker, else the space before it. A line with no marker of the tag stays the same,
    /// byte for byte. The ``BodyLines`` rules apply to each line that loses a marker.
    ///
    /// - Parameters:
    ///   - key: The key of the tag whose markers to remove.
    ///   - body: The Markdown body of a task.
    /// - Returns: The body without the markers of the tag.
    static func removing(markersWithKey key: String, from body: String) -> String {
        MarkdownCode.editingMarkerBearingLines(of: body) { line in
            editedLine(from: line, removingMarkersWithKey: key)
        }
    }
}

// MARK: - Find

extension TagMarkers {
    /// Finds each marker in the text of one line that counts as a tag.
    ///
    /// - Parameter text: The text of the line, without its line break.
    /// - Returns: The markers, in text order. A marker in inline code, and a marker whose tag has no key, are not in
    ///   the result.
    private static func markers(inLine text: Substring) -> [BodyMarker] {
        MarkdownCode.proseRanges(inLine: text).flatMap { range in
            markers(inProse: range, of: text)
        }
    }

    /// Finds each marker in one part of a line that is not in inline code, with the marker rule of
    /// FoundationModelsExtras (`TagMarker.markers(in:)`).
    ///
    /// - Parameters:
    ///   - range: The range of the part in the line.
    ///   - text: The text of the line.
    /// - Returns: The markers, in text order, with their ranges in the line.
    private static func markers(inProse range: Range<String.Index>, of text: Substring) -> [BodyMarker] {
        let part = String(text[range])
        return TagMarker.markers(in: part).compactMap { marker in
            guard let key = marker.key else {
                return nil
            }
            let lower = index(of: marker.range.lowerBound, in: part, from: range.lowerBound, of: text)
            let upper = index(of: marker.range.upperBound, in: part, from: range.lowerBound, of: text)
            return BodyMarker(range: lower..<upper, key: key)
        }
    }

    /// Gives the index in a line of an index in a copy of a part of the line.
    ///
    /// - Parameters:
    ///   - partIndex: The index in the copy of the part.
    ///   - part: The copy of the part.
    ///   - start: The index of the start of the part in the line.
    ///   - text: The text of the line.
    /// - Returns: The index in the line.
    private static func index(
        of partIndex: String.Index,
        in part: String,
        from start: String.Index,
        of text: Substring
    ) -> String.Index {
        text.utf8.index(start, offsetBy: part.utf8.distance(from: part.startIndex, to: partIndex))
    }
}

// MARK: - Remove

extension TagMarkers {
    /// Removes the markers of one tag from one line.
    ///
    /// - Parameters:
    ///   - line: The line, with its line break.
    ///   - key: The key of the tag whose markers to remove.
    /// - Returns: The changed line with its line break, or `nil` when the line has no marker of the tag.
    private static func editedLine(from line: Substring, removingMarkersWithKey key: String) -> String? {
        let text = BodyLines.content(of: line)
        let removed = markers(inLine: text).filter { marker in marker.key == key }
        guard !removed.isEmpty else {
            return nil
        }
        let kept = String(keptText(of: text.unicodeScalars, without: removed))
        return BodyLines.editedLine(withText: kept, replacing: line)
    }

    /// Gives the text of a line without some of its markers. Each removed marker also takes one adjacent space: the
    /// space after it, else the space before it.
    ///
    /// - Parameters:
    ///   - scalars: The scalars of the line.
    ///   - removed: The markers to remove, in text order.
    /// - Returns: The text that stays.
    private static func keptText(
        of scalars: Substring.UnicodeScalarView,
        without removed: [BodyMarker]
    ) -> String.UnicodeScalarView {
        var kept = String.UnicodeScalarView()
        var index = scalars.startIndex
        for marker in removed {
            kept.append(contentsOf: scalars[index..<marker.range.lowerBound])
            index = marker.range.upperBound
            if index < scalars.endIndex, scalars[index] == adjacentSpace {
                index = scalars.index(after: index)
            } else if kept.last == adjacentSpace {
                kept.removeLast()
            }
        }
        kept.append(contentsOf: scalars[index...])
        return kept
    }
}

// MARK: - Resolve

extension Graph {
    /// Gives the tags of a task at read time: `resolve(tags edges) ∪ resolve(#markers in the body)` (plan.md §6.1).
    ///
    /// The result is sorted by the id of each tag, as the Rust kanban sorts the tags by slug (divergence.md F9). A
    /// marker names the tag with its key (``tagSlot(forKey:)``). The resolve of each edge and each marker follows the
    /// rename redirect (``renameTarget(ofTagAt:)``), and the sort uses the id of the tag at the end of the redirect. A
    /// resolve that ends at a tombstone drops the tag. An edge or a marker to a tag that the graph does not have gives
    /// no tag. A tag is in the result one time.
    ///
    /// - Parameter task: The task, as this graph stores it, so that its edges hold slots.
    /// - Returns: The slots of the live tags of the task, in id order.
    func tagSlots(of task: TaskNode) -> [Int] {
        let edgeSlots = task.tags.compactMap { edge -> Int? in
            guard case .slot(let slot) = edge else {
                return nil
            }
            return slot
        }
        let markerSlots = TagMarkers.keys(in: task.fields.body).compactMap(tagSlot(forKey:))
        let liveSlots = OrderedSet((edgeSlots + markerSlots).compactMap(liveTagSlot(redirectedFrom:)))
        let liveTags = liveSlots.compactMap { slot in
            node(at: slot, as: TagNode.self).map { tag in (slot: slot, slug: tag.slug) }
        }
        return liveTags.sorted { left, right in left.slug < right.slug }.map(\.slot)
    }

    /// Gives the tags that `Board.tags` lists (plan.md §6.2): each live tag with no rename, and each live tag where a
    /// rename cycle from a merge stops.
    ///
    /// These are the tags whose rename target is the tag itself. A tag with no rename is its own target, and the walk
    /// from a tag in a cycle stops at that tag.
    var boardTagSlots: [Int] {
        allSlots.filter { slot in
            liveTagSlot(redirectedFrom: slot) == slot
        }
    }

    /// Follows the `renamedTo` edges from a tag to the tag at the end of the chain (plan.md §6.2, §5.3 step 5).
    ///
    /// A tag with no `renamedTo` is the end. In a cycle from a merge, the walk stops at the first slug that repeats,
    /// and uses that tag. The walk also follows a tombstone, so that the caller can find a deleted target.
    ///
    /// - Parameter start: The slot of the first tag.
    /// - Returns: The slot of the tag at the end, or `nil` when a slot on the walk holds no tag, or a `renamedTo`
    ///   edge has no target in the graph.
    func renameTarget(ofTagAt start: Int) -> Int? {
        var visited: Set<Int> = []
        var current = start
        while visited.insert(current).inserted {
            guard let currentTag = node(at: current, as: TagNode.self) else {
                return nil
            }
            switch currentTag.renamedTo {
            case nil:
                return current
            case .slot(let next)?:
                current = next
            case .unresolved?:
                return nil
            }
        }
        return current
    }

    /// Follows the rename redirect from the local ref of a tag (plan.md §6.2).
    ///
    /// - Parameter ref: The local ref of the first tag.
    /// - Returns: The local ref of the tag at the end of the rename chain, live or tombstoned, or `ref` when the graph
    ///   does not have the tag or the walk ends with no tag.
    func tagRef(redirectedFrom ref: LocalRef) -> LocalRef {
        slot(for: ref).flatMap(renameTarget(ofTagAt:)).flatMap(node(at:))?.ref ?? ref
    }

    /// Follows the rename redirect from a tag, and keeps the result only when it is a live tag.
    ///
    /// - Parameter slot: The slot of the first tag.
    /// - Returns: The slot of the live tag at the end of the walk, or `nil` when the walk ends at a tombstone or
    ///   ends with no tag.
    private func liveTagSlot(redirectedFrom slot: Int) -> Int? {
        guard let target = renameTarget(ofTagAt: slot),
            isLive(TagNode.self, at: target)
        else {
            return nil
        }
        return target
    }
}
