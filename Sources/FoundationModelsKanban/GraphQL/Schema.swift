import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL
import ULID

/// The working copy of the current board for one run of a call, which the resolvers read and change (plan.md §5.4).
///
/// The actor makes each change to the working copy one at a time, so that resolvers that run concurrently do not race.
/// A query reads one ``BoardView`` of the graph, so that all the fields of the query see the same state. A mutation
/// field changes the working copy only through ``runField(as:_:)``.
actor BoardStore {
    /// The working copy of the run.
    private(set) var work: WorkingCopy

    /// The current key of the board, for example `github.com/swissarmyhammer/FoundationModelsKanban`. Each `id` in
    /// the output starts with `kanban://` and this key (plan.md §3.2).
    private var boardKey: String

    /// The session actor of the call. A mutation field that writes to the board makes sure that this actor exists
    /// there (plan.md §6).
    let sessionActor: SessionActor

    /// The directory, the search, and the events of the current board, or `nil` for a board in memory only.
    private var source: BoardSource?

    /// The related boards that the run reads (plan.md §6.6).
    private var related: RelatedBoards

    /// The reads of related boards that the run asked for and that ``related`` does not answer yet. After the run,
    /// the engine loads them, and the call runs again (``CommitSession/run(readingRelatedBoardsWith:_:)``).
    private(set) var requests: Set<BoardRequest> = []

    /// The working copy of each related board that a mutation field of the run changed, by the canonical path of its
    /// repo directory (plan.md §6.6). The commit writes them together with the working copy of the current board.
    private(set) var relatedWork: [String: RelatedWork] = [:]

    /// Makes a store that holds the working copy of a board.
    ///
    /// - Parameters:
    ///   - work: The working copy at the start of the run.
    ///   - boardKey: The current key of the board.
    ///   - sessionActor: The session actor of the call.
    ///   - source: The directory, the search, and the events of the board. The default is `nil`: a board in memory
    ///     only.
    ///   - related: The related boards that the run reads. The default reads no related board.
    init(
        working work: WorkingCopy,
        boardKey: String,
        actingAs sessionActor: SessionActor,
        from source: BoardSource? = nil,
        reading related: RelatedBoards = .unavailable
    ) {
        self.work = work
        self.boardKey = boardKey
        self.sessionActor = sessionActor
        self.source = source
        self.related = related
    }

    /// The transaction of the run when the run writes, else `nil` (divergence.md §19). A run that keeps no patch and
    /// merges no event has no transaction: a query, a field that the call refused, a `dryRun`, and a patch that
    /// changes nothing. Each mutation field of the run writes in this one transaction, except `emptyTrash`, which is a
    /// transaction of its own (divergence.md §39): a run that wrote only in that transaction gives it.
    var writtenTransaction: ULID? {
        work.writtenTransaction(along: relatedWork.values)
    }

    /// The read view of the working graph now. Its cross-board dependencies read the related boards of the run.
    var view: BoardView {
        snapshot.view(reading: reading)
    }

    /// Replaces the board that the store reads with the board of one event of a subscription (plan.md §6.7, serial
    /// gate).
    ///
    /// GraphQLSwift runs each event of a subscription with the context of the `subscribe` call. Thus, before an event
    /// runs, the store of that context gets the board as the engine read it through the serial gate.
    ///
    /// - Parameter board: The board of the event.
    func replace(with board: EventBoard) {
        work = board.work
        boardKey = board.key
        source = board.source
        related = board.related
        requests = []
        relatedWork = [:]
    }

    /// Gives the read view of the current board, or of the board that a board ref names (plan.md §6.6).
    ///
    /// - Parameter reference: The board ref: a board key, a repo directory name, a path, or the URI of a board. `nil`
    ///   gives the current board.
    /// - Returns: The read view, or `nil` when the engine did not load the board yet. The store then records the
    ///   request, and the call runs again after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref.
    func view(ofBoard reference: String?) throws(KanbanError) -> BoardView? {
        guard let reference else {
            return view
        }
        return try view(ofBoardNamed: reference)
    }

    /// Gives the read view of the current board, or of the board that a board ref names, for a field that must not
    /// give `null` with no error: the root `cursor`.
    ///
    /// - Parameter reference: The board ref: a board key, a repo directory name, a path, or the URI of a board. `nil`
    ///   gives the current board.
    /// - Returns: The read view.
    /// - Throws: The errors of ``view(ofBoard:)``. ``KanbanError/notFound(type:reference:)`` for the board when the
    ///   engine did not load the board yet: the store then records the request, and the call runs again after the
    ///   load, and the response of that run replaces this error.
    func loadedView(ofBoard reference: String?) throws(KanbanError) -> BoardView {
        guard let view = try view(ofBoard: reference) else {
            throw .notFound(type: .board, reference: reference ?? boardKey)
        }
        return view
    }

    /// The working graph now, as a read of a related board sees the current board.
    private var snapshot: KeyedBoard {
        snapshot(of: .current)
    }

    /// The related boards as the reads of the run see them now: each board that the run changed shows its working
    /// graph, and the current board shows the working graph of the current board.
    private var reading: RelatedBoards {
        related.with(working: relatedWork.values).with(current: snapshot)
    }

    /// Gives the read view of the board that a board ref names: `Query.board(id:)` (plan.md §6.6).
    ///
    /// - Parameter reference: The board ref: a board key, a repo directory name, a path, or the URI of a board.
    /// - Returns: The read view, or `nil` when the engine did not load the board yet. The store then records the
    ///   request, and the call runs again after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref.
    func view(ofBoardNamed reference: String) throws(KanbanError) -> BoardView? {
        try resolution(ofBoardNamed: reference).flatMap(view(of:))
    }

    /// Finds the board that a board ref names, as the run sees it (plan.md §6.6, board refs).
    ///
    /// - Parameter reference: The board ref: a board key, a repo directory name, a path, or the URI of a board.
    /// - Returns: The current board, a copy of a related repo, or a copy whose board cannot be read (never
    ///   ``BoardResolution/notFound``), or `nil` when the engine did not resolve the ref yet. The store then records
    ///   the request, and the call runs again after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref.
    private func resolution(ofBoardNamed reference: String) throws(KanbanError) -> BoardResolution? {
        let resolver = RefResolver(graph: work.graph, boardKey: boardKey)
        if (try? resolver.storedRef(for: reference, ofType: .board)) != nil {
            return .current
        }
        guard let resolution = related.resolution(ofBoard: reference) else {
            requests.insert(.board(reference))
            return nil
        }
        switch resolution {
        case .current, .copy, .unreadable:
            return resolution
        case .notFound:
            throw .boardNotFound(reference: reference, searchRoots: related.searchRoots.map(\.path))
        }
    }

    /// Finds the nodes of any type that some forgiving refs name, live or tombstoned: `Query.node` and
    /// `Query.nodes` (plan.md §3.3 rule 3, §6.6). A short form names a node of the current board, and a full URI
    /// names a node of the board of its key.
    ///
    /// - Parameter references: The refs as the caller wrote them: full URIs or short forms.
    /// - Returns: The nodes of the refs that name a node, in the order of the refs. A node of a related board that
    ///   the engine did not load yet is not in the list; the store then records the request, and the call runs
    ///   again after the load. A URI of a board that the scan cannot find names no node.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when a ref is a prefix of more than one ULID.
    func nodes(for references: [String]) throws(KanbanError) -> [any NodeObject] {
        let current = view
        return try references.map { reference throws(KanbanError) in
            try CallCancellation.checkPoint()
            return try node(for: reference, readingFirst: current)
        }
        .compactMap(\.self)
    }

    /// Finds the node of any type that one forgiving ref names: first in the current board, and then in the board
    /// of the key of a full URI.
    ///
    /// - Parameters:
    ///   - reference: The ref as the caller wrote it.
    ///   - current: The read view of the current board.
    /// - Returns: The node, or `nil` when no node has the ref, when the scan finds no board for the key of a URI, or
    ///   when the engine did not load the board of the URI yet.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when the ref is a prefix of more than one ULID. Each
    ///   error of ``view(ofBoardNamed:)`` other than ``KanbanError/boardNotFound(reference:searchRoots:)``, unchanged.
    private func node(
        for reference: String,
        readingFirst current: BoardView
    ) throws(KanbanError) -> (any NodeObject)? {
        if let node = try current.node(for: reference) {
            return node
        }
        let text = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        // A text that is not a URI names no node of a different board: each parse error means "not a URI".
        guard let uri = try? NodeURI(parsing: text), uri.boardKey != boardKey else {
            return nil
        }
        let board: BoardView?
        do throws(KanbanError) {
            board = try view(ofBoardNamed: uri.boardKey)
        } catch .boardNotFound {
            // A URI of a board that the scan cannot find names no node: the same as an id that names no node.
            return nil
        }
        return try board?.node(for: text)
    }

    /// The name of the root query field that lists the boards of the scan: `Query.boards`.
    static let boardsField = "boards"

    /// Gives the read views of the copies of `Query.boards` (plan.md §6.6).
    ///
    /// - Parameter enabled: `true` for the enabled copies only, `false` for the copies that are not enabled only, or
    ///   `nil` for all copies.
    /// - Returns: The read views in scan order, or `nil` when the engine did not scan for the list yet. The store
    ///   then records the request, and the call runs again after the scan.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func listedViews(enabled: Bool?) throws(KanbanError) -> [BoardView]? {
        guard let copies = related.copies else {
            requests.insert(.allCopies)
            return nil
        }
        var views: [BoardView] = []
        for copy in copies where enabled.map({ enabled in copy.isEnabled == enabled }) ?? true {
            try CallCancellation.checkPoint()
            if let view = view(of: copy.board) {
                views.append(view)
            }
        }
        return views
    }

    /// Gives the read view of a resolved board.
    ///
    /// - Parameter resolution: The board: the current board or a loaded copy.
    /// - Returns: The read view, or `nil` when the board is not found or not loaded.
    private func view(of resolution: BoardResolution) -> BoardView? {
        guard resolution != .current else {
            return view
        }
        let reading = reading
        return reading.board(resolvedAs: resolution)?.view(reading: reading)
    }

    /// Runs one mutation field on the working copy. A field that throws keeps none of its patches.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field, or `nil` for the internal `patch` mutation.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules.
    /// - Returns: The value of the body.
    /// - Throws: The error of the body. Then the working copy does not change.
    func runField<Value: Sendable, Failure: Error>(
        as operation: String?,
        _ body: (inout WorkingCopy) throws(Failure) -> Value
    ) throws(Failure) -> Value {
        try work.runField(as: operation, reading: reading, body)
    }

    // MARK: - Boards of the mutation fields

    /// Finds the board that a mutation field writes to (plan.md §6.6).
    ///
    /// - Parameter board: The board of the field.
    /// - Returns: The board, or `nil` when the engine did not load the board yet. The store then records the request,
    ///   and the call runs again after the load.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the ref.
    ///   ``KanbanError/notFound(type:reference:)`` for the board when its board cannot be read (divergence.md Q7): the
    ///   field writes nothing, and the warning of the response names the board.
    func target(of board: MutationBoard) throws(KanbanError) -> MutationTarget? {
        guard let reference = board.reference else {
            return .current
        }
        guard let resolution = try resolution(ofBoardNamed: reference) else {
            return nil
        }
        switch resolution {
        case .copy(let copy):
            return relatedTarget(of: copy, namedBy: reference)
        case .unreadable:
            throw .notFound(type: .board, reference: reference)
        case .current, .notFound:
            return .current
        }
    }

    /// Finds the board that a mutation field writes to, the same as ``target(of:)``, for a field that must not give
    /// `null` with no error. When the engine did not load the board yet, the store records the request and this
    /// function throws. The call then runs again after the load, and the response of that run replaces this error.
    ///
    /// - Parameters:
    ///   - board: The board of the field.
    ///   - type: The type of the node that a `holding` board names, for the error of a board that is not loaded.
    /// - Returns: The board.
    /// - Throws: The errors of ``target(of:)``. When the engine did not load the board:
    ///   ``KanbanError/notFound(type:reference:)`` with `type` and the node ref for a `holding` board, and
    ///   ``KanbanError/boardNotFound(reference:searchRoots:)`` for a `named` board.
    func loadedTarget(of board: MutationBoard, holding type: PatchNodeType) throws(KanbanError) -> MutationTarget {
        if let target = try target(of: board) {
            return target
        }
        switch board {
        case .holding(let id, _):
            throw .notFound(type: type, reference: id.text)
        case .named(let reference):
            throw .boardNotFound(reference: reference ?? boardKey, searchRoots: related.searchRoots.map(\.path))
        }
    }

    /// Each related board that the run reached and that cannot be read (divergence.md Q7). The response of the run
    /// has one warning for each of them.
    var unreadableBoards: [UnreadableBoard] {
        related.unreadableBoards
    }

    /// The board IDs that more than one board outside git has in the scan index that the run read (divergence.md
    /// M9). The response of the run has one warning for each of them.
    var sharedBoardIDs: [SharedBoardID] {
        related.sharedBoardIDs
    }

    /// Each board ref of the run that names a loaded board by an old name (divergence.md M9). The response of the run
    /// has one warning for each of them.
    var oldBoardNames: [OldBoardName] {
        reading.oldBoardNames
    }

    /// Finds the board that the board key of a stored link names, as the run sees it (divergence.md M9). A key that
    /// no board has is not an error here: the link is dangling.
    ///
    /// - Parameter key: The board key of the link, as the URI holds it.
    /// - Returns: The board, or `nil` when the engine did not resolve or load the board yet. The store then records
    ///   the request, and the call runs again after the load.
    func linkedBoard(named key: String) -> LinkedBoard? {
        let resolution = related.resolution(ofBoard: key)
        let linked = resolution.flatMap { resolution in LinkedBoard(resolution, reading: reading) }
        if linked == nil {
            requests.insert(.board(key))
        }
        return linked
    }

    /// Tells if a board ref names a related board that cannot be read (divergence.md Q7).
    ///
    /// - Parameter reference: The board ref.
    /// - Returns: `true` when the engine resolved the ref to a board that cannot be read.
    func isUnreadable(board reference: String) -> Bool {
        related.resolution(ofBoard: reference)?.unreadableBoard != nil
    }

    /// Gives the working copy of a copy of a related repo for a mutation field: the working copy of the run when an
    /// earlier field changed the board, else a new working copy of its session.
    ///
    /// - Parameters:
    ///   - copy: The copy.
    ///   - reference: The board ref that names the copy.
    /// - Returns: The board, or `nil` when the engine did not load the copy yet. The store then records the request.
    private func relatedTarget(of copy: BoardCopy, namedBy reference: String) -> MutationTarget? {
        guard let session = related.session(of: copy) else {
            requests.insert(.board(reference))
            return nil
        }
        return relatedTarget(of: session, atPath: copy.directory.canonicalPath)
    }

    /// Gives the working copy of a loaded related board for a mutation field: the working copy of the run when an
    /// earlier field changed the board, else a new working copy of its session.
    ///
    /// - Parameters:
    ///   - session: The session of the board.
    ///   - path: The canonical path of the repo directory of the board.
    /// - Returns: The board.
    private func relatedTarget(of session: CommitSession, atPath path: String) -> MutationTarget {
        .related(
            relatedWork[path]
                ?? RelatedWork(path: path, session: session, work: session.makeWorkingCopy(stampedBy: work.stamp))
        )
    }

    /// The current board and each loaded related board, as the targets of a mutation field: the boards that `undo`
    /// and `redo` with no board ref search (plan.md §6.5, scope). The list loads no board.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    var loadedTargets: [MutationTarget] {
        get throws(KanbanError) {
            let others = try related.loadedSessions.map { board throws(KanbanError) in
                try CallCancellation.checkPoint()
                return relatedTarget(of: board.session, atPath: board.path)
            }
            return [.current] + others
        }
    }

    /// Adds the loaded related board at each of some paths to the boards of the commit of the run, with no patch
    /// (divergence.md M9, `collectBoards`). The commit then holds the serial gate of each of these boards, and gives
    /// each one its live graph after the commit, also when the commit changes only its files. A board that a field of
    /// the run changed stays as the field left it. A path of a board that the engine did not load adds nothing.
    ///
    /// - Parameter paths: The canonical paths of the repo directories of the boards.
    func addToCommit(loadedBoardsAt paths: [String]) {
        let boards = paths.compactMap { path in
            related.session(atPath: path).map { session in relatedTarget(of: session, atPath: path) }
        }
        for case .related(let board) in boards {
            relatedWork[board.path] = board
        }
    }

    /// Gives each copy with a key that the table of the host has loaded, as the targets of a mutation field: the
    /// copies that `undo` and `redo` look in for a board of a transaction (plan.md §6.5, many boards; divergence.md
    /// X5).
    ///
    /// - Parameter key: The key, with the host in lowercase.
    /// - Returns: The copies, or `nil` when the engine did not read the table for the key yet. The store then records
    ///   the request, and the call runs again after the read. A copy that cannot be read is not in the list.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func loadedTargets(withKey key: String) throws(KanbanError) -> [MutationTarget]? {
        guard let copies = related.loadedCopies(ofKey: key) else {
            requests.insert(.loadedCopies(key: key))
            return nil
        }
        let targets = try copies.map { resolution throws(KanbanError) -> MutationTarget? in
            try CallCancellation.checkPoint()
            return switch resolution {
            case .current:
                .current
            case .copy(let copy):
                related.session(of: copy).map { session in
                    relatedTarget(of: session, atPath: copy.directory.canonicalPath)
                }
            case .notFound, .unreadable:
                nil
            }
        }
        return targets.compactMap(\.self)
    }

    /// Gives the boards that the scan reaches, as the targets of a mutation field: the boards of the list of
    /// `Query.boards` (divergence.md M9, `repairLinks` with `reach`). A board that cannot be read is not in the list,
    /// and the warning of the response names it.
    ///
    /// - Returns: The boards in scan order, or `nil` when the engine did not scan for the list or load a board of it
    ///   yet. The store then records the request, and the call runs again after the load.
    /// - Throws: ``CallCancellation/cancelError`` when the task of the call is cancelled.
    func reachableTargets() throws(KanbanError) -> [MutationTarget]? {
        guard let copies = related.copies else {
            requests.insert(.allCopies)
            return nil
        }
        let boards = copies.map(\.board).filter { board in board != .notFound && board.unreadableBoard == nil }
        return try boards.map { board throws(KanbanError) -> MutationTarget? in
            try CallCancellation.checkPoint()
            guard case .copy(let copy) = board else {
                return .current
            }
            return relatedTarget(of: copy, namedBy: copy.directory.path)
        }
        .allValues()
    }

    /// Gives the working copy of a board of a mutation field as the run sees it now.
    ///
    /// - Parameter target: The board.
    /// - Returns: The working copy.
    func workingCopy(of target: MutationTarget) -> WorkingCopy {
        switch target {
        case .current: work
        case .related(let board): relatedWork[board.path]?.work ?? board.work
        }
    }

    /// Gives the current key of a board of a mutation field.
    ///
    /// - Parameter target: The board.
    /// - Returns: The key.
    func key(of target: MutationTarget) -> String {
        switch target {
        case .current: boardKey
        case .related(let board): board.session.key.description
        }
    }

    /// Gives the read view of a board of a mutation field as the run sees it now.
    ///
    /// - Parameter target: The board.
    /// - Returns: The read view.
    func view(of target: MutationTarget) -> BoardView {
        snapshot(of: target).view(reading: reading)
    }

    /// Gives a board of a mutation field with its working graph now.
    ///
    /// - Parameter target: The board.
    /// - Returns: The board: the current key, the source, and the working graph of the board in the run.
    private func snapshot(of target: MutationTarget) -> KeyedBoard {
        switch target {
        case .current: KeyedBoard.make(key: boardKey, graph: work.graph, source: source)
        case .related(let board): board.session.snapshot(with: workingCopy(of: target).graph)
        }
    }

    /// Runs one mutation field on the working copy of a board: the current board or a related board (plan.md §6.6).
    /// A field that throws keeps none of its patches.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field.
    ///   - target: The board of the field.
    ///   - body: Makes and applies the patches of the field, and checks the graph rules. It gets the working copy of
    ///     the board and the current key of the board.
    /// - Returns: The value of the body, and the read view of the board after the field.
    /// - Throws: The error of the body. Then no working copy changes.
    func runField<Value: Sendable>(
        as operation: String,
        in target: MutationTarget,
        _ body: (inout WorkingCopy, String) throws -> Value
    ) throws -> (value: Value, view: BoardView) {
        let key = key(of: target)
        switch target {
        case .current:
            let value = try work.runField(as: operation, reading: reading) { work in try body(&work, key) }
            return (value, view)
        case .related(var board):
            board.work = workingCopy(of: target)
            let value = try work.runField(as: operation, on: &board.work, reading: reading) { work in
                try body(&work, key)
            }
            relatedWork[board.path] = board
            return (value, view(of: target))
        }
    }

    /// Runs one mutation field on the working copies of many boards, one board after the other (plan.md §6.5, many
    /// boards). Each board runs with the changes of the boards before it. When the body throws for one board, the
    /// field keeps none of its patches in any board.
    ///
    /// - Parameters:
    ///   - operation: The name of the public mutation of the field.
    ///   - targets: The boards of the field, each one time.
    ///   - body: Makes and applies the patches of the field in one board, and checks the graph rules. It gets the
    ///     working copy of the board and the current key of the board.
    /// - Returns: The change of the field in each board, in the order of the boards.
    /// - Throws: The error of the body. Then no working copy changes.
    func runField(
        as operation: String,
        inEach targets: [MutationTarget],
        _ body: (inout WorkingCopy, String) throws -> Void
    ) throws -> [BoardFieldChange] {
        try runAtomically {
            try targets.map { target in
                try CallCancellation.checkPoint()
                let before = view(of: target)
                let keptCount = workingCopy(of: target).kept.count
                let after = try runField(as: operation, in: target, body).view
                let kept = Array(workingCopy(of: target).kept.dropFirst(keptCount))
                return BoardFieldChange(key: key(of: target), events: kept, before: before, after: after)
            }
        }
    }

    /// Runs a body that runs one or more steps of one mutation field, each with ``runField(as:in:_:)``, and keeps the
    /// changes of all steps or of none (plan.md §6.6, one transaction, many boards). When the body throws, the
    /// working copy of each board is the same as before the body.
    ///
    /// - Parameter body: Runs the steps of the field.
    /// - Returns: The value of the body.
    /// - Throws: The error of the body. Then no working copy changes.
    func runAtomically<Value>(_ body: () throws -> Value) throws -> Value {
        let (savedWork, savedRelatedWork) = (work, relatedWork)
        do {
            return try body()
        } catch {
            work = savedWork
            relatedWork = savedRelatedWork
            throw error
        }
    }
}

/// The change of one mutation field in one board of ``BoardStore/runField(as:inEach:_:)``: the events that the field
/// kept in the board, and the read views of the board before and after the field.
struct BoardFieldChange {
    /// The current key of the board.
    let key: String

    /// The events that the field kept in the board, in the order of their ids. They have no `ops` yet.
    let events: [Event]

    /// The read view of the board before the field.
    let before: BoardView

    /// The read view of the board after the field.
    let after: BoardView
}

/// The board that one mutation field writes to, as the run sees it (plan.md §6.6).
enum MutationTarget {
    /// The current board.
    case current

    /// A related board, with its working copy in the run.
    case related(RelatedWork)

    /// The canonical path of the repo directory of a related board, or `nil` for the current board. Two targets with
    /// the same value are the same board.
    var relatedPath: String? {
        switch self {
        case .current: nil
        case .related(let board): board.path
        }
    }
}

/// The context of each resolver of the kanban schemas, and of one run of a document through the toolkit.
struct KanbanContext: GraphQLRunContext {
    /// The graph of the board that the resolvers read and change.
    let store: BoardStore

    /// The clock that gives the time of a change. A test gives a fixed clock,
    /// so that the output is deterministic (plan.md §11).
    let clock: @Sendable () -> DateTime

    /// The ranked search over the tasks of the board, for `Board.searchTasks` (plan.md §6.4).
    let search: TaskSearch

    /// The change feeds of the session view. `Subscription.changes` adds a subscriber to the feed of its board
    /// (plan.md §6.7).
    let feed: SessionFeeds

    /// The warnings of the run: `extensions.warnings` of its response (plan.md §4.4). Each context has a new
    /// collector, so each run has its own list.
    let warnings = ResponseWarnings()

    /// The key of the transaction of the run in the `extensions` object of its response (divergence.md §19).
    static let transactionKey = "txn"

    /// Gives the transaction of the run in `extensions.txn` of its response, when the run writes (divergence.md §19).
    /// The commit writes the events of the run that made the response, so this is the `txn` that `undoChange` takes
    /// to reverse the call. A run that writes nothing gives no key.
    ///
    /// - Returns: The `txn` key with the ULID text of the transaction, or no key.
    func responseExtensions() async -> [String: Map] {
        guard let transaction = await store.writtenTransaction else {
            return [:]
        }
        return [Self.transactionKey: .string(transaction.ulidString)]
    }
}

// MARK: - Arguments

/// The arguments of `Query.board`.
struct BoardArguments: Codable, Sendable {
    /// The board to read: a board key, the name of a repo directory that only one scanned repo has, the path of a
    /// repo, or the full URI of the board (plan.md §6.6). No value reads the current board.
    let id: String?
}

/// The arguments of a field that finds one node by its id: `Board.task` and `Query.node`.
struct NodeArguments: Codable, Sendable {
    /// The node: a full URI or a short form (plan.md §3.2).
    let id: NodeID
}

/// The arguments of `Query.nodes`.
struct NodesArguments: Codable, Sendable {
    /// The nodes, each by a full URI or a short form (plan.md §3.2).
    let ids: [NodeID]
}

/// The arguments of a list of tasks: `Board.tasks`, `Query.tasks`, and the `tasks` fields of `Column`, `Actor`, and
/// `Tag`. The filter of plan.md §6.3 is the only way to select the tasks, and the page is a page of the toolkit
/// (``ListPaging``).
struct TasksArguments: Codable, Sendable {
    /// The filter, for example `#bug && @alice`, or `nil` for no filter. No filter gives each live task, done or not.
    /// The list leaves out the tombstoned tasks unless the filter names `trashed` (plan.md §3.3 rule 3, §6.3).
    let filter: String?

    /// The most tasks of the page, or `nil` for ``ListPaging/defaultSize``. A value below 1 gives `INVALID_PAGE_SIZE`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?

    /// The board of the root field `Query.tasks`, or `nil` for the current board. The other lists have no such
    /// argument.
    var board: String?
}

/// The arguments of the root field `Query.task`: the task, and its board.
struct RootTaskArguments: Codable, Sendable {
    /// The id of the task.
    let id: NodeID

    /// The board of the task, or `nil` for the current board.
    let board: String?
}

/// The arguments of `Board.searchTasks` (plan.md §6.4).
struct SearchTasksArguments: Codable, Sendable {
    /// The query, in the syntax of `QUERY.md` of FoundationModelsMetadataRegistry.
    let query: String

    /// A second query that each task must also pass, or `nil` for none.
    let filter: String?

    /// The most tasks of the page, or `nil` for ``ListPaging/defaultSize``. A value below 1 gives `INVALID_PAGE_SIZE`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?

    /// The board of the root field `Query.searchTasks`, or `nil` for the current board. `Board.searchTasks` has no such
    /// argument.
    var board: String?
}

/// The arguments of `Board.history`: the filter of the change feed, the start, and the page (plan.md §4.1, §6.7).
struct HistoryArguments: Codable, Sendable {
    /// The filter of the updates to keep, for example `#bug || type:column`, or `nil` for no filter.
    let filter: String?

    /// The transaction after which the list starts, or `nil` for all transactions.
    let since: NodeID?

    /// The most changes of the page, or `nil` for ``ListPaging/defaultSize``. A value below 1 gives
    /// `INVALID_PAGE_SIZE`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page: the newest changes.
    let after: String?
}

/// The arguments of `Subscription.changes`: the cursor to resume after, the board to observe, and the filter of the
/// change feed (plan.md §4.1, §6.7, KANBAN-7). `Board.history` takes the same filter.
struct ChangesArguments: Codable, Sendable {
    /// The cursor of a read or of a change to resume after, or `nil` for the new changes only.
    let after: String?

    /// The board to observe: a board key, a repo directory name, a path, or the URI of a board (plan.md §6.6). No
    /// value observes the current board.
    let board: String?

    /// The filter of the updates to keep, for example `#bug || type:column`, or `nil` for no filter.
    let filter: String?
}

/// The arguments of `Board.nextTask`: only a filter (plan.md §6.3).
struct FilterArguments: Codable, Sendable {
    /// The filter, for example `#bug && @alice`, or `nil` for no filter.
    let filter: String?
}

/// The arguments of `Query.boards` (plan.md §6.6): the enabled state of the boards to list, and the page.
struct BoardsArguments: Codable, Sendable {
    /// `true` for the enabled boards only, `false` for the boards that are not enabled only, or `nil` for all boards.
    let enabled: Bool?

    /// The most boards of the page, or `nil` for ``ListPaging/defaultSize``. A value below 1 gives
    /// `INVALID_PAGE_SIZE`.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

// MARK: - Root resolver

/// The root resolver of the kanban schemas.
///
/// Each resolver is `async`. Graphiti calls it with the context of the call.
struct KanbanResolver: Sendable {
    /// Resolves `Query.board`: the current board, or the board that a board ref names (plan.md §6.6).
    ///
    /// The GraphQL field is nullable (plan.md §4.1): an error gives `null` for the field and one item in `errors`,
    /// and the other fields of the call keep their data.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The board to read. No `id` reads the current board.
    /// - Returns: The board. The value is `nil` only in a run that the engine runs again after it loads the board.
    /// - Throws: ``KanbanError/boardNotFound(reference:searchRoots:)`` when the scan finds no board for the `id`.
    ///   ``KanbanError/notFound(type:reference:)`` when the graph has no board node.
    func board(context: KanbanContext, arguments: BoardArguments) async throws(KanbanError) -> BoardObject? {
        try await context.store.view(ofBoard: arguments.id).map { view throws(KanbanError) in
            try BoardObject(in: view)
        }
    }

    /// Resolves `Query.boards`: one page of the copies of each repo that the scan finds, with their paths (plan.md
    /// §6.6). The order is the key of the board, then its path, so that the copies of one repo come together. A copy
    /// whose board cannot be read is not in the list, and the response has a warning that names it. For a board of
    /// the old Rust kanban, the warning is `INCOMPATIBLE_BOARD`, and the call does not stop (divergence.md Q6).
    ///
    /// A cursor of another list stops the call before the scan, so that a wrong cursor costs no scan and no load.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The enabled state of the boards to list, or no value for all boards, and the page.
    /// - Returns: The page. It is empty in a run that the engine runs again after it scans. The value is never `nil`.
    ///   The optional type makes the GraphQL field nullable, so that a wrong page size or cursor gives `null` for this
    ///   field only.
    /// - Throws: ``KanbanError/notFound(type:reference:)`` when a graph has no board node. A loaded board always has
    ///   one. ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    func boards(context: KanbanContext, arguments: BoardsArguments) async throws(KanbanError) -> Page<BoardObject>? {
        let list = PageList(kind: .boards, parts: [arguments.enabled.map(String.init) ?? ""])
        _ = try Self.boardPage(of: [], list: list, arguments: arguments)
        let views = try await context.store.listedViews(enabled: arguments.enabled) ?? []
        let boards = try views.map { view throws(KanbanError) in
            try CallCancellation.checkPoint()
            return try BoardObject(in: view)
        }
        return try Self.boardPage(of: boards, list: list, arguments: arguments)
    }

    /// Cuts one page of the boards of `Query.boards`, in the order of the key of each board, then of its path. A
    /// board in memory only has no path; its key is then its id.
    ///
    /// - Parameters:
    ///   - boards: The boards, in any order.
    ///   - list: The identity of the list.
    ///   - arguments: The page size and the cursor before the page.
    /// - Returns: The page.
    /// - Throws: ``KanbanError/page(_:)`` for a page size below 1 or a text that is not a cursor of the list.
    private static func boardPage(
        of boards: [BoardObject],
        list: PageList,
        arguments: BoardsArguments
    ) throws(KanbanError) -> Page<BoardObject> {
        try KanbanPaging.sortedPage(
            of: boards,
            id: { board in board.path ?? board.key },
            list: list,
            orderValue: { board in .text(board.key) },
            arguments: arguments
        )
    }

    /// Resolves `Query.node`: one node of any type by its full URI or a short form, live or tombstoned (plan.md
    /// §3.3, rule 3). A full URI of a related board reads that board (plan.md §6.6).
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The id of the node.
    /// - Returns: The node, or `nil` when no node has the id. A URI of a board that the scan cannot find names no
    ///   node.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when the id is a prefix of more than one ULID. The
    ///   field is then `null`, and `errors` has the matches.
    func node(context: KanbanContext, arguments: NodeArguments) async throws(KanbanError) -> (any NodeObject)? {
        try await context.store.nodes(for: [arguments.id.text]).first
    }

    /// Resolves `Query.nodes`: the nodes of some ids, in the order of the ids, live or tombstoned (plan.md §4.1).
    ///
    /// The list has no `null` item: an id that names no node is not in the list. Thus a call where no id names a node
    /// gives an empty list. The GraphQL field is nullable: an error gives `null` for the field and one item in
    /// `errors`, and the other fields of the call keep their data.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The ids of the nodes.
    /// - Returns: The nodes of the ids that name a node, in the order of the ids. The value is never `nil`. The
    ///   optional type makes the GraphQL field nullable.
    /// - Throws: ``KanbanError/ambiguousID(reference:matches:)`` when an id is a prefix of more than one ULID, the same
    ///   as `Query.node`.
    func nodes(context: KanbanContext, arguments: NodesArguments) async throws(KanbanError) -> [any NodeObject]? {
        try await context.store.nodes(for: arguments.ids.map(\.text))
    }
}

// MARK: - Node types

/// A node of the graph as a GraphQL object: the `Node` interface (plan.md §4.1). Each node is a document: properties
/// plus one Markdown body.
protocol NodeObject: Sendable {
    /// The full URI of the node.
    var id: NodeID { get }

    /// The Markdown body of the node. It is `""` when no patch set it.
    var body: String { get }

    /// The time of the first patch of the node.
    var created: DateTime { get }

    /// The time of the last patch of the node.
    var updated: DateTime { get }

    /// The time when the node went to the Trash, only on a tombstone (plan.md §3.3).
    var trashedAt: DateTime? { get }

    /// The trash id of the node: the ULID of the event that moved it to the Trash, only on a tombstone.
    var trashID: NodeID? { get }

    /// The version of the node: the ULID of its last event (divergence.md §18), or `nil` for a node that no event
    /// wrote.
    var version: NodeID? { get }

    /// The values of the public fields that a `Change` compares before and after a transaction (plan.md §6.7).
    var trackedFields: TrackedFields { get }
}

extension NodeObject {
    /// The object as a value of the `Node` interface type.
    ///
    /// A key path to this property lets one list of field declarations serve the `Node` interface and each object
    /// type that implements it.
    var nodeInterface: any NodeObject {
        self
    }
}

/// A node that marks tasks, with a name and a color: an actor or a tag.
protocol LabelObject: TaskHolderObject {
    /// The Swift type of the color. Its optionality sets the nullability of the GraphQL `color` field.
    associatedtype Color: Sendable

    /// The name of the node.
    var name: String { get }

    /// The color of the node.
    var color: Color { get }
}

/// The board, as the GraphQL `Board` type: the root of the tree (plan.md §3.1).
struct BoardObject: GraphNodeObject {
    /// The read view of the graph.
    let view: BoardView

    /// The state of the board node.
    let state: BoardNode
}

/// A column, as the GraphQL `Column` type.
struct ColumnObject: SlotNodeObject {
    /// The read view of the graph.
    let view: BoardView

    /// The slot of the column in the graph. The task counts read it. A filter selects the tasks of the column by its
    /// URL.
    let slot: Int

    /// The state of the column node.
    let state: ColumnNode
}

/// An actor, as the GraphQL `Actor` type.
struct ActorObject: SlotNodeObject, LabelObject {
    /// The read view of the graph.
    let view: BoardView

    /// The state of the actor node.
    let state: ActorNode

    /// Makes the object of an actor. An actor field does not use the slot: a filter selects the tasks of the actor
    /// by its URL.
    ///
    /// - Parameters:
    ///   - view: The read view of the graph.
    ///   - state: The state of the actor node.
    init(view: BoardView, slot _: Int, state: ActorNode) {
        self.view = view
        self.state = state
    }
}

/// A tag, as the GraphQL `Tag` type.
struct TagObject: SlotNodeObject, LabelObject {
    /// The read view of the graph.
    let view: BoardView

    /// The state of the tag node.
    let state: TagNode

    /// Makes the object of a tag. A tag field does not use the slot: a filter selects the tasks of the tag by its
    /// URL.
    ///
    /// - Parameters:
    ///   - view: The read view of the graph.
    ///   - state: The state of the tag node.
    init(view: BoardView, slot _: Int, state: TagNode) {
        self.view = view
        self.state = state
    }
}

/// A task, as the GraphQL `Task` type.
struct TaskObject: SlotNodeObject {
    /// The read view of the graph.
    let view: BoardView

    /// The slot of the task in the graph.
    let slot: Int

    /// The state of the task node.
    let state: TaskNode
}

/// A comment, as the GraphQL `Comment` type.
struct CommentObject: SlotNodeObject {
    /// The read view of the graph.
    let view: BoardView

    /// The slot of the comment in the graph.
    let slot: Int

    /// The state of the comment node.
    let state: CommentNode
}

// MARK: - Schema

extension SchemaBuilder where Resolver == KanbanResolver, Context == KanbanContext {
    /// Makes a builder with the parts that the public schema and the internal
    /// `patch` schema share: the scalars, the types, and the query fields.
    ///
    /// GraphQL needs a `Query` type in each schema. Thus the internal schema
    /// gets the same query fields as the public schema.
    ///
    /// - Returns: A builder that has no mutation field.
    static func makeKanbanBuilder() -> SchemaBuilder {
        SchemaBuilder(KanbanResolver.self, KanbanContext.self)
            .addKanbanScalars()
            .addNodeInterface()
            .addBoardTypes()
            .addTaskTypes()
            .addUnifiedSearchTypes(rowID: \SearchRow.nodeID)
            .addChangeTypes()
            .addTimelineTypes()
            .addLinkCheckTypes()
            .addViewerTypes()
            .addQuery {
                Field("board", at: Self.cancellableField(KanbanResolver.board)) {
                    Argument("id", at: \.id).description(SchemaDescription.boardToRead)
                }
                .description(SchemaDescription.queryBoard)
                Field("node", at: Self.cancellableField(KanbanResolver.node)) {
                    Argument("id", at: \.id).description(SchemaDescription.nodeID)
                }
                .description(SchemaDescription.queryNode)
                Field("nodes", at: Self.cancellableField(KanbanResolver.nodes)) {
                    Argument("ids", at: \.ids).description(SchemaDescription.nodeIDs)
                }
                .description(SchemaDescription.queryNodes)
                Self.pageField(
                    BoardStore.boardsField,
                    at: KanbanResolver.boards,
                    description: SchemaDescription.queryBoards,
                    arguments: [Argument("enabled", at: \.enabled).description(SchemaDescription.boardsEnabled)]
                )
                Self.pageField(
                    "checkLinks",
                    at: KanbanResolver.checkLinks,
                    description: SchemaDescription.checkLinks,
                    arguments: [Argument("boards", at: \.boards).description(SchemaDescription.boardsToCheck)]
                )
                Field("cursor", at: Self.cancellableField(KanbanResolver.cursor)) {
                    Argument("board", at: \.board).description(SchemaDescription.cursorBoard)
                }
                .description(SchemaDescription.queryCursor)
                Field("viewer", at: Self.cancellableField(KanbanResolver.viewer))
                    .description(SchemaDescription.queryViewer)
                Self.pageField(
                    "tasks",
                    at: KanbanResolver.tasks,
                    description: SchemaDescription.queryTasks,
                    arguments: [
                        Argument("board", at: \.board).description(SchemaDescription.taskBoard),
                        Argument("filter", at: \.filter).description(SchemaDescription.taskFilter),
                    ]
                )
                Field("task", at: Self.cancellableField(KanbanResolver.task)) {
                    Argument("board", at: \.board).description(SchemaDescription.taskBoard)
                    Argument("id", at: \.id).description(SchemaDescription.nodeID)
                }
                .description(SchemaDescription.queryTask)
                Self.pageField(
                    "searchTasks",
                    at: KanbanResolver.searchTasks,
                    description: SchemaDescription.querySearchTasks,
                    arguments: [Argument("board", at: \.board).description(SchemaDescription.taskBoard)]
                        + Self.searchArguments()
                )
            }
    }

    /// Adds the `Node` interface.
    ///
    /// - Returns: This builder, for method chaining.
    private func addNodeInterface() -> Self {
        add {
            Interface(NodeObject.self, as: GraphQLTypeName.node) {
                // The explicit `return` turns off the result builder, so the closure gives the array as it is.
                return Self.nodeFields(of: \.nodeInterface)
            }
            .description(SchemaDescription.node)
        }
    }

    /// Adds the `Board`, `Column`, `Actor`, `Tag`, `BoardSummary`, and `VirtualTag` types.
    ///
    /// - Returns: This builder, for method chaining.
    private func addBoardTypes() -> Self {
        add {
            Self.nodeType(BoardObject.self, as: GraphQLTypeName.board, description: SchemaDescription.board) {
                Field("key", at: \.key).description(SchemaDescription.boardKey)
                Field("boardId", at: \.boardId).description(SchemaDescription.boardID)
                Field("names", at: \.names).description(SchemaDescription.boardNames)
                Field("name", at: \.name).description(SchemaDescription.boardNameField)
                Field("model", at: \.model).description(SchemaDescription.boardModel)
                Self.pageField("columns", at: BoardObject.columns, description: SchemaDescription.boardColumns)
                Self.pageField("actors", at: BoardObject.actors, description: SchemaDescription.boardActors)
                Self.pageField("tags", at: BoardObject.tags, description: SchemaDescription.boardTags)
                Self.singleItemField("task", at: BoardObject.task, description: SchemaDescription.boardTask)
                Self.singleItemField("column", at: BoardObject.column, description: SchemaDescription.boardColumn)
                Self.singleItemField("actor", at: BoardObject.actor, description: SchemaDescription.boardActor)
                Self.singleItemField("tag", at: BoardObject.tag, description: SchemaDescription.boardTag)
                Self.taskListField(at: BoardObject.tasks, description: SchemaDescription.boardTasks)
                Field("nextTask", at: Self.cancellableField(BoardObject.nextTask)) {
                    Argument("filter", at: \.filter).description(SchemaDescription.nextTaskFilter)
                }
                .description(SchemaDescription.nextTask)
                Self.pageField(
                    "searchTasks",
                    at: BoardObject.searchTasks,
                    description: SchemaDescription.boardSearchTasks,
                    arguments: Self.searchArguments()
                )
                Field("summary", at: \.summary).description(SchemaDescription.boardSummary)
                Self.pageField(
                    "virtualTags",
                    at: BoardObject.virtualTags,
                    description: SchemaDescription.boardVirtualTags
                )
                Field("path", at: \.path).description(SchemaDescription.boardPath)
                Self.pageField(
                    "history",
                    at: BoardObject.history,
                    description: SchemaDescription.boardHistory,
                    arguments: [
                        Argument("filter", at: \.filter).description(SchemaDescription.updateFilter),
                        Argument("since", at: \.since).description(SchemaDescription.historySince),
                    ]
                )
                Field("cursor", at: BoardObject.cursor).description(SchemaDescription.boardCursor)
            }
            Self.nodeType(ColumnObject.self, as: GraphQLTypeName.column, description: SchemaDescription.column) {
                Field("name", at: \.name).description(SchemaDescription.columnNameField)
                Field("order", at: \.order).description(SchemaDescription.columnOrderField)
                Field("trigger", at: \.trigger).description(SchemaDescription.columnTriggerField)
                Field("next", at: \.next).description(SchemaDescription.columnNextField)
                Field("taskCount", at: Self.cancellableField(ColumnObject.taskCount))
                    .description(SchemaDescription.columnTaskCount)
                Field("readyCount", at: Self.cancellableField(ColumnObject.readyCount))
                    .description(SchemaDescription.columnReadyCount)
                Self.taskListField(at: ColumnObject.tasks, description: SchemaDescription.nodeTasks)
            }
            Self.nodeType(ActorObject.self, as: GraphQLTypeName.actor, description: SchemaDescription.actor) {
                // The explicit `return` turns off the result builder, so the closure gives the array as it is.
                return Self.labelFields() + [
                    Field("avatar", at: \.avatar).description(SchemaDescription.actorAvatar),
                    Field("aliases", at: \.aliases).description(SchemaDescription.actorAliases),
                ]
            }
            Self.nodeType(
                TagObject.self,
                as: GraphQLTypeName.tag,
                description: SchemaDescription.tag,
                fields: Self.labelFields
            )
            Type(BoardSummary.self) {
                Field("total", at: \.total).description(SchemaDescription.summaryTotal)
                Field("ready", at: \.ready).description(SchemaDescription.summaryReady)
                Field("blocked", at: \.blocked).description(SchemaDescription.summaryBlocked)
                Field("done", at: \.done).description(SchemaDescription.summaryDone)
                Field("percent", at: \.percent).description(SchemaDescription.summaryPercent)
                Field("totalActors", at: \.totalActors).description(SchemaDescription.summaryTotalActors)
            }
            .description(SchemaDescription.boardSummary)
            Type(VirtualTag.self, as: GraphQLTypeName.virtualTag) {
                Field("name", at: \.rawValue).description(SchemaDescription.virtualTagName)
                Field("color", at: \.color).description(SchemaDescription.virtualTagColor)
                Field("description", at: \.explanation).description(SchemaDescription.virtualTagDescription)
            }
            .description(SchemaDescription.virtualTag)
            GraphQLPage.objectType(of: ColumnObject.self, itemType: GraphQLTypeName.column)
                .description(SchemaDescription.columnPage)
            GraphQLPage.objectType(of: ActorObject.self, itemType: GraphQLTypeName.actor)
                .description(SchemaDescription.actorPage)
            GraphQLPage.objectType(of: TagObject.self, itemType: GraphQLTypeName.tag)
                .description(SchemaDescription.tagPage)
            GraphQLPage.objectType(of: VirtualTag.self, itemType: GraphQLTypeName.virtualTag)
                .description(SchemaDescription.virtualTagPage)
            GraphQLPage.objectType(of: BoardObject.self, itemType: GraphQLTypeName.board)
                .description(SchemaDescription.boardPage)
        }
    }

    /// Adds the `Task`, `Comment`, `Progress`, `TaskPage`, `TaskHit`, and `TaskSearchPage` types. The shared `SearchRow`
    /// of the `rows` of `TaskSearchPage` comes from `addUnifiedSearchTypes(rowID:)` of FoundationModelsExtras.
    ///
    /// - Returns: This builder, for method chaining.
    private func addTaskTypes() -> Self {
        add {
            Self.nodeType(TaskObject.self, as: GraphQLTypeName.task, description: SchemaDescription.task) {
                Field("shortId", at: \.shortID).description(SchemaDescription.shortID)
                Field("title", at: \.title).description(SchemaDescription.taskTitleField)
                Field("column", at: TaskObject.column).description(SchemaDescription.taskColumn)
                Field("ordinal", at: \.ordinal).description(SchemaDescription.taskOrdinal)
                Field("assignees", at: \.assignees).description(SchemaDescription.taskAssignees)
                Field("tags", at: \.tags).description(SchemaDescription.taskTags)
                Field("dependsOn", at: \.dependsOn).description(SchemaDescription.taskDependsOn)
                Field("blockedBy", at: \.blockedBy).description(SchemaDescription.taskBlockedBy)
                Field("unresolvedDependsOn", at: \.unresolvedDependsOn)
                    .description(SchemaDescription.taskUnresolvedDependsOn)
                Field("ready", at: \.ready).description(SchemaDescription.taskReady)
                Field("virtualTags", at: \.virtualTags).description(SchemaDescription.taskVirtualTags)
                Field("progress", at: \.progress).description(SchemaDescription.taskProgress)
                Field("comments", at: Self.cancellableField(TaskObject.listedComments))
                    .description(SchemaDescription.taskComments)
                Field("started", at: \.started).description(SchemaDescription.taskStarted)
                Field("completed", at: \.completed).description(SchemaDescription.taskCompleted)
                Self.pageField("timeline", at: TaskObject.timeline, description: SchemaDescription.taskTimeline)
            }
            Self.nodeType(CommentObject.self, as: GraphQLTypeName.comment, description: SchemaDescription.comment) {
                Field("shortId", at: \.shortID).description(SchemaDescription.shortID)
                Field("task", at: CommentObject.task).description(SchemaDescription.commentTaskField)
                Field("author", at: CommentObject.author).description(SchemaDescription.commentAuthorField)
            }
            Type(TaskProgress.self, as: GraphQLTypeName.progress) {
                Field("total", at: \.total).description(SchemaDescription.progressTotal)
                Field("completed", at: \.completed).description(SchemaDescription.progressCompleted)
                Field("fraction", at: \.fraction).description(SchemaDescription.progressFraction)
                Field("percent", at: \.percent).description(SchemaDescription.progressPercent)
            }
            .description(SchemaDescription.progress)
            GraphQLPage.objectType(of: TaskObject.self, itemType: GraphQLTypeName.task)
                .description(SchemaDescription.taskPage)
            Type(TaskHit.self) {
                Field("task", at: \.task).description(SchemaDescription.theTask)
            }
            .description(SchemaDescription.taskHit)
            Type(TaskSearchPage.self) {
                Field("items", at: \.items).description(SchemaDescription.searchItems)
                Field("nextCursor", at: \.nextCursor).description(SchemaDescription.searchNextCursor)
                Field("unknownKeys", at: \.unknownKeys).description(SchemaDescription.searchUnknownKeys)
                Field(GraphQLPage.totalField, at: \.total).description(SchemaDescription.searchTotal)
                Field(GraphQLPage.rowsField, at: \.rows).description(GraphQLPage.rowsText)
            }
            .description(SchemaDescription.taskSearchPage)
        }
    }

    /// Makes an object type that implements the `Node` interface.
    ///
    /// - Parameters:
    ///   - type: The Swift type of the object.
    ///   - name: The GraphQL name of the type.
    ///   - description: The description of the type.
    ///   - fields: The fields of the type, without the fields of the `Node` interface.
    /// - Returns: The type, with the fields of the `Node` interface first.
    private static func nodeType<Object: NodeObject>(
        _ type: Object.Type,
        as name: String,
        description: String,
        @FieldComponentBuilder<Object, KanbanContext> fields: () -> [FieldComponent<Object, KanbanContext>]
    ) -> Graphiti.`Type`<KanbanResolver, KanbanContext, Object> {
        Graphiti.`Type`(
            resolver: KanbanResolver.self,
            context: KanbanContext.self,
            type,
            as: name,
            interfaces: [NodeObject.self],
            fields: nodeFields(of: \.nodeInterface) + fields()
        )
        .description(description)
    }

    /// Gives the fields of the `Node` interface, for the interface and for each object type that implements it.
    ///
    /// - Parameter node: The key path from the object to its value as the `Node` interface type. The interface
    ///   and the object types have different Swift types, so each field reads through this key path.
    /// - Returns: The fields `id`, `body`, `created`, `updated`, `trashedAt`, `trashID`, and `version`.
    @FieldComponentBuilder<Object, KanbanContext>
    private static func nodeFields<Object: Sendable>(
        of node: KeyPath<Object, any NodeObject>
    ) -> [FieldComponent<Object, KanbanContext>] {
        Field("id", at: node.appending(path: \.id)).description(SchemaDescription.nodeIDField)
        Field("body", at: node.appending(path: \.body)).description(SchemaDescription.nodeBody)
        Field("created", at: node.appending(path: \.created)).description(SchemaDescription.nodeCreated)
        Field("updated", at: node.appending(path: \.updated)).description(SchemaDescription.nodeUpdated)
        Field("trashedAt", at: node.appending(path: \.trashedAt)).description(SchemaDescription.nodeTrashedAt)
        Field("trashID", at: node.appending(path: \.trashID)).description(SchemaDescription.nodeTrashID)
        Field("version", at: node.appending(path: \.version)).description(SchemaDescription.nodeVersion)
    }

    /// Gives the fields of an actor or a tag, after the fields of the `Node` interface.
    ///
    /// - Returns: The fields `name`, `color`, and `tasks`.
    @FieldComponentBuilder<Object, KanbanContext>
    private static func labelFields<Object: LabelObject>() -> [FieldComponent<Object, KanbanContext>] {
        Field("name", at: \.name).description(SchemaDescription.labelName)
        Field("color", at: \.color).description(SchemaDescription.labelColor)
        taskListField(at: Object.tasks, description: SchemaDescription.nodeTasks)
    }

    /// Gives a single-item field of the board: one node by `id:` (EXTRAS-9 rule 5). The field is nullable, and the
    /// resolver gives `null` with no error when no node has the id.
    ///
    /// - Parameters:
    ///   - name: The name of the field, for example `column`.
    ///   - resolver: The resolver of the field on the board.
    ///   - description: The description of the field.
    /// - Returns: The field, with the one argument `id`.
    private static func singleItemField<Item: Sendable>(
        _ name: String,
        at resolver: @escaping SyncResolve<BoardObject, KanbanContext, NodeArguments, Item?>,
        description: String
    ) -> FieldComponent<BoardObject, KanbanContext> {
        Field(name, at: cancellableField(resolver)) {
            Argument("id", at: \.id).description(SchemaDescription.nodeID)
        }
        .description(description)
    }

    /// Gives a `tasks(filter:first:after:)` field: of the board, or of a column, an actor, or a tag. Each one gives a
    /// `TaskPage`, the shared page type of the tasks (``GraphQLPage/objectType(of:itemType:)``).
    ///
    /// - Parameters:
    ///   - resolver: The resolver of the field.
    ///   - description: The description of the field.
    /// - Returns: The field. Its type is nullable, so that a filter that does not parse gives `null` for the field
    ///   only, and the other fields keep their data.
    private static func taskListField<Object: Sendable>(
        at resolver: @escaping @Sendable (Object) -> (KanbanContext, TasksArguments) throws -> Page<TaskObject>?,
        description: String
    ) -> FieldComponent<Object, KanbanContext> {
        pageField(
            "tasks",
            at: resolver,
            description: description,
            arguments: [Argument("filter", at: \.filter).description(SchemaDescription.taskFilter)]
        )
    }

    /// Gives a field that gives a page (``GraphQLPage``): the arguments of the field, then `first` and `after`. Each
    /// list field of the endpoint comes from here, so that each one declares `first` and `after` in the same way.
    ///
    /// - Parameters:
    ///   - name: The name of the field.
    ///   - resolver: The resolver of the field. A resolver that is not `async` is also an `async` resolver.
    ///   - description: The description of the field.
    ///   - arguments: The arguments of the field before `first` and `after`. The default has none.
    /// - Returns: The field.
    private static func pageField<Object: Sendable, Arguments: PagedArguments, Result: Sendable>(
        _ name: String,
        at resolver: @escaping AsyncResolve<Object, KanbanContext, Arguments, Result>,
        description: String,
        arguments: [ArgumentComponent<Arguments>] = []
    ) -> FieldComponent<Object, KanbanContext> {
        Field(name, at: cancellableField(resolver)) {
            // The explicit `return` turns off the result builder, so the closure gives the array as it is.
            return arguments + [firstArgument(), afterArgument()]
        }
        .description(description)
    }

    /// Gives the arguments `query` and `filter` of a search of tasks: `Board.searchTasks` and `Query.searchTasks`.
    ///
    /// - Returns: The arguments.
    private static func searchArguments() -> [ArgumentComponent<SearchTasksArguments>] {
        [
            Argument("query", at: \.query).description(SchemaDescription.searchQuery),
            Argument("filter", at: \.filter).description(SchemaDescription.searchFilter),
        ]
    }

    /// Gives the argument `first` of a field that gives a page: the page size, with the default
    /// ``ListPaging/defaultSize`` and the text of the toolkit (``GraphQLPage``).
    ///
    /// - Returns: The argument.
    static func firstArgument<Arguments: PagedArguments>() -> ArgumentComponent<Arguments> {
        Argument(GraphQLPage.firstArgument, at: \Arguments.first).defaultValue(ListPaging.defaultSize)
            .description(ListPaging.firstText)
    }

    /// Gives the argument `after` of a field that gives a page: the cursor, with the text of the toolkit
    /// (``GraphQLPage``).
    ///
    /// - Returns: The argument.
    static func afterArgument<Arguments: PagedArguments>() -> ArgumentComponent<Arguments> {
        Argument(GraphQLPage.afterArgument, at: \Arguments.after).description(ListPaging.afterText)
    }
}

/// The arguments of a field that gives a page: `first` and `after` (``GraphQLPage``).
protocol PagedArguments: Codable, Sendable {
    /// The most items of the page, or `nil` for ``ListPaging/defaultSize``.
    var first: Int? { get }

    /// The `nextCursor` of the page before, or `nil` for the first page.
    var after: String? { get }
}

extension TasksArguments: PagedArguments {}

extension SearchTasksArguments: PagedArguments {}

extension HistoryArguments: PagedArguments {}

extension TimelineArguments: PagedArguments {}

extension BoardsArguments: PagedArguments {}

extension CheckLinksArguments: PagedArguments {}

/// The GraphQL names of the types whose Swift names are different (plan.md §4.1).
enum GraphQLTypeName {
    /// The name of the interface of all node types.
    static let node = "Node"

    /// The name of the board type.
    static let board = "Board"

    /// The name of the column type.
    static let column = "Column"

    /// The name of the actor type.
    static let actor = "Actor"

    /// The name of the tag type.
    static let tag = "Tag"

    /// The name of the task type.
    static let task = "Task"

    /// The name of the comment type.
    static let comment = "Comment"

    /// The name of the checklist progress type of a task.
    static let progress = "Progress"

    /// The name of the type of a virtual tag: the items of `Board.virtualTags`.
    static let virtualTag = "VirtualTag"

    /// The name of the type of the caller of a call: `Query.viewer` (divergence.md §26).
    static let viewer = "Viewer"
}

/// A step that adds fields to the builder of the public schema before the build, and gives the builder back. A test
/// gives a step that adds a test field, for example a field that adds a warning (plan.md §4.4).
typealias SchemaExtension =
    @Sendable (SchemaBuilder<KanbanResolver, KanbanContext>) -> SchemaBuilder<KanbanResolver, KanbanContext>

/// The public GraphQL schema: the schema that the agent sees.
///
/// The schema does not have the internal `patch` mutation (plan.md §12,
/// item 9). ``PatchSchema`` has it.
///
/// The schema with no extension is built one time and shared by each view and each call of the process. Each build
/// runs through ``SchemaBuildGate``, so that parallel callers do not build at the same time.
struct PublicSchema: API {
    /// The root resolver.
    let resolver = KanbanResolver()

    /// The schema that Graphiti makes from the Swift types.
    let schema: Schema<KanbanResolver, KanbanContext>

    /// The schema with no extension: the schema that the agent sees. The first use builds it, and each later use
    /// shares it.
    private static let sharedSchema = Result { try makeSchema(extendedWith: { builder in builder }) }

    /// Gives the schema.
    ///
    /// - Parameter extend: Adds more fields to the builder after the fields of the public schema, in a schema of its
    ///   own. The default, `nil`, adds no field and gives the shared schema.
    /// - Throws: An error from Graphiti when a type of the schema is not valid.
    init(extendedWith extend: SchemaExtension? = nil) throws {
        schema = try extend.map(Self.makeSchema(extendedWith:)) ?? Self.sharedSchema.get()
    }

    /// Builds a new schema through ``SchemaBuildGate``.
    ///
    /// - Parameter extend: Adds more fields to the builder after the fields of the public schema.
    /// - Returns: The schema.
    /// - Throws: An error from Graphiti when a type of the schema is not valid.
    private static func makeSchema(
        extendedWith extend: SchemaExtension
    ) throws -> Schema<KanbanResolver, KanbanContext> {
        try SchemaBuildGate.build {
            let builder = SchemaBuilder.makeKanbanBuilder()
                .addBoardMutations()
                .addColumnActorMutations()
                .addMoveColumnMutation()
                .addTaskMutations()
                .addTaskOperationMutations()
                .addEmptyTrashMutation()
                .addChecklistItemMutation()
                .addChecklistItemAdditionMutation()
                .addChecklistItemDeletionMutation()
                .addTaskTransferMutations()
                .addCommentMutations()
                .addRejectTaskMutation()
                .addTagMutations()
                .addUndoMutations()
                .addRepairLinksMutation()
                .addCollectBoardsMutation()
                .addChangesSubscription()
            return try extend(builder).build()
        }
    }
}
