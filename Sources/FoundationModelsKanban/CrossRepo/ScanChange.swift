import FolderWatch
import Foundation
import OrderedCollections

/// A change in a scan place that the file watcher of the place sees, and that can make the index of the scan out of
/// date (divergence.md §16, Gap 1).
///
/// The host keeps the index of a scan, also when a board ref names no board of the index, so that a read runs no scan
/// and no `git` (plan.md §6.6, index life). Only a change of a scan place makes the host scan again.
enum ScanChange: Hashable, Sendable {
    /// A repo folder, its `.git` entry, or its git config changed: a new or removed folder, a new or removed repo,
    /// or a changed remote. The key of the repo must be read again. The text is the canonical path of the repo
    /// folder.
    case repo(String)

    /// The `.kanban/` directory or the board log of a repo changed: the names and the enabled state of its copy can
    /// change. The index reads the copy again with no scan (``BoardIndex/forgetting(expiredBy:)``). The text is the
    /// canonical path of the repo folder.
    case board(inRepo: String)

    /// The refs of a repo changed, for example after its first commit. A repo whose key read failed can have a key
    /// now. The text is the canonical path of the repo folder.
    case commits(inRepo: String)

    /// The scan place itself changed, or the file watcher lost events: each repo of the place must be compared with
    /// the files that the scan or the record saw (``BoardIndex/resolving(_:)``, ``PathRefRecord/isExpired(by:)``).
    /// The text is the canonical path of the place.
    case place(String)
}

// MARK: - Watched place

/// A scan place, or the parent folder of the repo folder of a path ref (``FolderBoard/watchedRepo(ofFolderAt:)``), that
/// a file watcher watches: the canonical path that keys the place in the host, and the path that FSEvents gives in its
/// events (for example `/private/var/…` for `/var/…`).
struct WatchedPlace: Hashable, Sendable {
    /// The canonical path of the place: ``Foundation/URL/canonicalPath`` of its folder.
    let path: String

    /// The path of the place as FSEvents gives it (``FolderWatcher/eventPath(of:)``): each symbolic link resolved, with
    /// the letter case of the disk.
    let eventPath: String

    /// The path components of ``path`` and of ``eventPath``. A changed path is in the place when it starts with one of
    /// them.
    private let bases: [[String]]

    /// Makes a watched place from its two paths.
    ///
    /// - Parameters:
    ///   - path: The canonical path of the place.
    ///   - eventPath: The path of the place as FSEvents gives it.
    init(path: String, eventPath: String) {
        self.path = path
        self.eventPath = eventPath
        bases = [eventPath, path].map(Self.components(of:))
    }

    /// Makes the watched place of a folder.
    ///
    /// - Parameter folder: The folder of the place.
    init(watching folder: URL) {
        self.init(path: folder.canonicalPath, eventPath: FolderWatcher.eventPath(of: folder))
    }

    /// Gives the change of one changed path of the place.
    ///
    /// - Parameter changedPath: The changed path, as FSEvents gives it.
    /// - Returns: The change, or `nil` when the path is not in the place, or when it changes no repo, no key, and no
    ///   board log.
    func change(at changedPath: String) -> ScanChange? {
        let components = Self.components(of: changedPath)
        guard let base = bases.first(where: components.starts(with:)) else {
            return nil
        }
        let relative = components.dropFirst(base.count)
        guard let name = relative.first else {
            return .place(path)
        }
        let repo = URL(filePath: path, directoryHint: .isDirectory).appending(path: name).path
        return ScanChangeRule.change(ofRepoAt: repo, inside: Array(relative.dropFirst()))
    }

    /// Gives the change of each changed path of one batch of the file watcher, with no change twice.
    ///
    /// - Parameter batch: The changed paths of the batch.
    /// - Returns: The changes, in the order of their first path.
    func changes(in batch: [URL]) -> [ScanChange] {
        Array(OrderedSet(batch.compactMap { url in change(at: url.path) }))
    }

    /// Gives the path components of a path as its text has them. The split reads no file: a standardized URL drops
    /// `/private` only when the path exists, so a removed folder and its place would not agree.
    ///
    /// - Parameter path: The path.
    /// - Returns: The components, for example `["/", "work", "src"]`.
    private static func components(of path: String) -> [String] {
        URL(filePath: path).pathComponents
    }
}

// MARK: - Rules

/// One rule of the changes of a repo folder: a path inside the repo and the change that it gives.
private struct ScanChangeRule: Sendable {
    /// The rules, in order. The first rule that matches gives the change.
    private static let rules: [ScanChangeRule] = [
        ScanChangeRule(exactly: [], make: ScanChange.repo),
        ScanChangeRule(exactly: [BoardKey.gitDirectoryName], make: ScanChange.repo),
        ScanChangeRule(exactly: [BoardKey.gitDirectoryName, GitEntryName.config], make: ScanChange.repo),
        ScanChangeRule(exactly: [EventLog.directoryName], make: ScanChange.board(inRepo:)),
        ScanChangeRule(exactly: [EventLog.directoryName, EventLog.boardFileName], make: ScanChange.board(inRepo:)),
        ScanChangeRule(under: [BoardKey.gitDirectoryName, GitEntryName.refs], make: ScanChange.commits(inRepo:)),
        ScanChangeRule(
            exactly: [BoardKey.gitDirectoryName, GitEntryName.packedRefs],
            make: ScanChange.commits(inRepo:)
        ),
    ]

    /// The path components inside the repo folder.
    let components: [String]

    /// `true` when a path in the directory of ``components`` matches too.
    let includesDeeperPaths: Bool

    /// Makes the change from the canonical path of the repo folder.
    let make: @Sendable (String) -> ScanChange

    /// Makes a rule for one path inside the repo folder.
    ///
    /// - Parameters:
    ///   - components: The path components inside the repo folder.
    ///   - make: Makes the change from the canonical path of the repo folder.
    private init(exactly components: [String], make: @escaping @Sendable (String) -> ScanChange) {
        self.components = components
        includesDeeperPaths = false
        self.make = make
    }

    /// Makes a rule for one directory inside the repo folder and each path in it.
    ///
    /// - Parameters:
    ///   - components: The path components of the directory inside the repo folder.
    ///   - make: Makes the change from the canonical path of the repo folder.
    private init(under components: [String], make: @escaping @Sendable (String) -> ScanChange) {
        self.components = components
        includesDeeperPaths = true
        self.make = make
    }

    /// Gives the change of a changed path in a repo folder.
    ///
    /// - Parameters:
    ///   - repo: The canonical path of the repo folder.
    ///   - inside: The path components of the changed path inside the repo folder.
    /// - Returns: The change, or `nil` when no rule matches.
    static func change(ofRepoAt repo: String, inside: [String]) -> ScanChange? {
        rules.first { rule in rule.matches(inside) }.map { rule in rule.make(repo) }
    }

    /// Tells if the rule matches the path components of a changed path inside a repo folder.
    ///
    /// - Parameter inside: The path components inside the repo folder.
    /// - Returns: `true` when the rule matches.
    private func matches(_ inside: [String]) -> Bool {
        includesDeeperPaths ? inside.starts(with: components) : inside == components
    }
}

// MARK: - Index

extension BoardIndex {
    /// Tells if a change makes the index out of date. A change whose files are the same as the scan saw them
    /// (``marks``) does not: FSEvents can give a change after the scan that occurred before the scan. A change that
    /// makes the index out of date forgets keys, so that the next call that needs the index scans again. The one
    /// exception is a change of a board log whose copies the index reads again (``forgetting(expiredBy:)``).
    ///
    /// - Parameter change: The change of a scan place of the index.
    /// - Returns: `true` when the files of the change are not the same as the scan saw them, and the change is a change
    ///   of a repo, of a board log, or of the place, or new commits of a repo whose key read failed.
    func isExpired(by change: ScanChange) -> Bool {
        guard marks?.isChanged(by: change) ?? true else {
            return false
        }
        return switch change {
        case .repo, .board, .place: true
        case .commits(let repo): unreadable.contains(repo)
        }
    }

    /// Gives the changes that one change stands for in the index. A change of a place itself, or a batch of lost events
    /// of a place, stands for the change of each repo of the place whose files are not the same as the scan saw them
    /// (``ScanMarks/changes(inPlaceAt:)``): a compare of each file gives the same changes as the events of the files.
    /// A change of a repo stands for the files of the repo that are not the same as the scan saw them
    /// (``ScanMarks/changes(ofRepoAt:)``). FSEvents can give the event of the make of a repo folder after a write to the
    /// board log of the repo: then only the board log is different, and the index needs no new scan. A change of a place
    /// that the scan did not read, and each change of an index with no marks, stands for itself.
    ///
    /// - Parameter change: The change of a scan place of the index.
    /// - Returns: The changes.
    func resolving(_ change: ScanChange) -> [ScanChange] {
        guard let marks else {
            return [change]
        }
        return switch change {
        case .repo(let repo), .board(inRepo: let repo), .commits(inRepo: let repo): marks.changes(ofRepoAt: repo)
        case .place(let place): marks.changes(inPlaceAt: place) ?? [change]
        }
    }

    /// Gives the index without the keys that a list of changes makes unknown. Each change is resolved
    /// (``resolving(_:)``), and only the resolved changes that make the index out of date (``isExpired(by:)``) are
    /// kept. A kept change of a board log whose copies the index can read again (``readingBoardLog(of:)``) gives the
    /// new names and the new enabled state of those copies, and needs no scan. The index forgets the repos of each
    /// other kept change (``forgetting(_:)``), and the next call that needs the index scans again. This is the one
    /// place of the expiry rule of a change for the scan cache.
    ///
    /// - Parameter changes: The changes of the scan places of the index, in order.
    /// - Returns: The index without the forgotten repos and with the copies read again, and `true` when a change
    ///   expired the index, so that only a new scan can make it current.
    func forgetting(expiredBy changes: [ScanChange]) -> (index: BoardIndex, isExpired: Bool) {
        let expiring = changes.flatMap(resolving).filter(isExpired(by:))
        return expiring.reduce((index: self, isExpired: false)) { result, change in
            guard let read = result.index.readingBoardLog(of: change) else {
                return (result.index.forgetting(change), true)
            }
            return (read, result.isExpired)
        }
    }

    /// Gives the index with the copies of one repo read again from the disk, for a change of its board log
    /// (divergence.md M9). A write to a board log can change only the names and the enabled state of a copy
    /// (``BoardCopy/read(fromRepoAt:key:)``), for example a new board ID, or the old names of a `collected` patch.
    /// That read takes the key that the index knows, and runs no `git` and no scan, so the index stays current. A
    /// write that keeps the names and the enabled state gives the same copies.
    ///
    /// - Parameter change: The change.
    /// - Returns: The index with the copies read again, or `nil` when the change is not a change of a board log, when
    ///   no copy of the index is at the repo, or when the folder is no repo now. Then only a new scan can find the
    ///   board, for example a new board outside git, or the board of a repo whose key read failed.
    private func readingBoardLog(of change: ScanChange) -> BoardIndex? {
        guard case .board(let repo) = change,
            copies.contains(where: { copy in copy.directory.canonicalPath == repo }),
            RepoMark(ofRepoAt: URL(filePath: repo, directoryHint: .isDirectory)) != nil
        else {
            return nil
        }
        let read = copies.map { copy in
            copy.directory.canonicalPath == repo ? BoardCopy.read(fromRepoAt: copy.directory, key: copy.key) : copy
        }
        return BoardIndex(places: places, copies: read, unreadable: unreadable, marks: marks)
    }

    /// Gives the index without the keys that a change makes unknown, so that the next scan reads them again.
    ///
    /// - A changed repo forgets the repo and each copy with the same key, for example a worktree, whose key comes
    ///   from the same git config.
    /// - New commits forget a failed key read of the repo.
    /// - A change of the place forgets each repo of the place.
    /// - A changed board log forgets no key: each scan reads the names and the enabled state again. This applies
    ///   only to a board log that the index cannot read again (``forgetting(expiredBy:)``).
    ///
    /// - Parameter change: The change.
    /// - Returns: The index without the forgotten repos.
    func forgetting(_ change: ScanChange) -> BoardIndex {
        switch change {
        case .repo(let repo):
            let keys = Set(copies.filter { copy in copy.directory.canonicalPath == repo }.map(\.key))
            return keeping(
                copies: { copy in copy.directory.canonicalPath != repo && !keys.contains(copy.key) },
                unreadable: { path in path != repo }
            )
        case .commits(let repo):
            return keeping(copies: { _ in true }, unreadable: { path in path != repo })
        case .place(let place):
            return keeping(
                copies: { copy in !Self.isRepo(copy.directory.canonicalPath, inPlace: place) },
                unreadable: { path in !Self.isRepo(path, inPlace: place) }
            )
        case .board:
            return self
        }
    }

    /// Gives the index with only the copies and the failed key reads that two filters keep.
    ///
    /// - Parameters:
    ///   - isKeptCopy: Tells if a copy stays.
    ///   - isKeptPath: Tells if the canonical path of a repo whose key read failed stays.
    /// - Returns: The index.
    private func keeping(
        copies isKeptCopy: (BoardCopy) -> Bool,
        unreadable isKeptPath: (String) -> Bool
    ) -> BoardIndex {
        BoardIndex(
            places: places,
            copies: copies.filter(isKeptCopy),
            unreadable: unreadable.filter(isKeptPath),
            marks: marks
        )
    }

    /// Tells if a repo folder is one level down in a place.
    ///
    /// - Parameters:
    ///   - repo: The canonical path of the repo folder.
    ///   - place: The canonical path of the place.
    /// - Returns: `true` when the parent directory of the repo is the place.
    private static func isRepo(_ repo: String, inPlace place: String) -> Bool {
        URL(filePath: repo).deletingLastPathComponent().path == URL(filePath: place).path
    }
}

// MARK: - Observer

/// Gets a call when the host scans the places for repos, when a call waits for a running scan, when the file watcher
/// of a scan place sees a change, when the file watcher of a folder that a path ref named sees a change that makes
/// the result of the path ref out of date, and when a current board outside git gets its git key.
///
/// A test uses it to count the scans and the waits for a running scan, and to wait until the host saw a change of a
/// scan place, of a folder that a path ref named, or of the folder of a current board outside git.
protocol BoardScanObserver: Sendable {
    /// Tells that a scan of the places starts.
    ///
    /// - Parameter places: The places of the scan, in scan order.
    func scanDidStart(inPlaces places: [URL])

    /// Tells that a call waits for the index of a scan of the places that runs now, and does not start a second scan.
    ///
    /// - Parameter places: The places of the scan, in scan order.
    func scanWaitDidStart(inPlaces places: [URL])

    /// Tells that the host saw a change of a scan place, after the host applied it to its scan indexes.
    ///
    /// - Parameter change: The change.
    func scanPlaceDidChange(_ change: ScanChange)

    /// Tells that the host saw a change that can change the result of a path ref, after the host forgot what git told
    /// about the folder of the path ref (divergence.md §16, Gap 1; divergence.md X4).
    ///
    /// - Parameter change: The change (``PathRefRecord/isExpired(by:)``): ``ScanChange/repo(_:)`` of the
    ///   watched repo folder, ``ScanChange/commits(inRepo:)`` of a repo whose key read failed, or
    ///   ``ScanChange/place(_:)`` of the parent folder of the watched repo folder.
    func pathRefDidChange(_ change: ScanChange)

    /// Tells that the host saw a change of the folder of the current board of a session outside git, and gave the
    /// board the git key that git gives now, for example after a `git init` in the folder (divergence.md M9).
    ///
    /// - Parameter change: The change: ``ScanChange/repo(_:)`` of the root directory of the board, or
    ///   ``ScanChange/place(_:)`` of its parent folder.
    func bareBoardDidChange(_ change: ScanChange)

    /// Tells that a use or a scan of some scan places waits for an earlier step of the file watches of one of the
    /// places, for example a start that runs now (card ^xgnsy06).
    ///
    /// A test uses it to know that the call is queued after a step that the test holds.
    ///
    /// - Parameter paths: The canonical path of each place of the new step.
    func placeStepWillWait(inPlaces paths: [String])

    /// Tells that a start of the watch of a scan place ended after the last session view let go of the place, so the
    /// host ends the new watch (card ^xgnsy06). The end waits until this method returns.
    ///
    /// A test uses it to hold the end, so that a new session view uses the place during the end.
    ///
    /// - Parameter path: The canonical path of the place.
    func latePlaceWatchWillEnd(atPlace path: String) async

    /// Tells that a release of the uses of a session view stops a watch that has no user any more: the watch of a
    /// folder that a path ref named, or of a board that could not load (card ^xgnsy06). The stop waits until this
    /// method returns.
    ///
    /// A test uses it to hold the stop, so that a new call uses a different folder of the same release during the stop.
    ///
    /// - Parameter directory: The watched directory of the watch.
    func unusedWatchWillStop(watching directory: URL) async
}

extension BoardScanObserver {
    /// Does nothing. An observer that records only the scans does not wait for a queued step.
    ///
    /// - Parameter paths: The canonical path of each place of the new step.
    func placeStepWillWait(inPlaces paths: [String]) {}

    /// Does nothing. An observer that records only the scans does not hold the end of a watch.
    ///
    /// - Parameter path: The canonical path of the place.
    func latePlaceWatchWillEnd(atPlace path: String) async {}

    /// Does nothing. An observer that records only the scans does not hold the stop of a watch.
    ///
    /// - Parameter directory: The watched directory of the watch.
    func unusedWatchWillStop(watching directory: URL) async {}
}
