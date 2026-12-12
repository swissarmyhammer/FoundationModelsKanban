import FolderWatch
import Foundation
import FoundationModels
import FoundationModelsExtras
import GraphQL

/// The session view of the kanban tool: one GraphQL endpoint for one session, over the board of its working
/// directory (plan.md §7.2, divergence.md §16, M9). In a git repo, the board is in the `.kanban/` directory of the top
/// folder of the worktree of the working directory. Outside git, the board is in the nearest folder, from the working
/// directory up, that has a `.kanban/`, else in the working directory.
///
/// Get a view from the host of the process: ``KanbanHost/session(workingDirectory:actor:)``. The tool, a GUI, and the
/// tests use the same view. Each view has its own session actor and its own default board, and a call that names no
/// board goes to that board. The boards themselves are in the ``KanbanHost``: one engine for each board in the
/// process, with one live graph, one file watcher, one serial gate, one search, and one change feed. Many views share
/// one engine, so a write in one session shows at once in a read of each other session.
///
/// Each call runs on a working copy of the live graph of its board. A call that keeps patches commits them at the end
/// of the call, under the lock of the board, and the working copy then becomes the live graph (plan.md §5.4, write
/// through). Each mutation, and each start of a subscription, holds the serial gate of each board that it can write,
/// so it never sees a half-applied batch of a file watcher, and two of them never write one board at the same time
/// (plan.md §7.2). A call that writes many boards takes their gates in a fixed order, so two sessions cannot wait for
/// each other. A query holds no gate: it runs on a snapshot of the board, which is never half of a commit
/// (divergence.md §59).
///
/// The view also reads the related boards: the boards of the other repos that the ``BoardLocator`` finds (plan.md
/// §6.6). A call loads a related board when it names the board (`Query.board(id:)`, `Query.boards`, `node(id:)` with
/// a URI of the board) or when a cross-board dependency reads it. The host keeps the board in memory after that. The
/// view holds each board that it loaded until ``close()``, and the file watches of a board run only while a view holds
/// it (card ^r5v2k7m).
///
/// The view is the `kanban` ``GraphQLEndpoint`` of its folder (KANBAN-5, EXTRAS-9): ``KanbanOperationTool`` gives it
/// in ``KanbanOperationTool/graphQLEndpoints``, so a host and the model use the same engine and the same serial gate.
/// Each call reaches each board, with a ``GraphQLViewer`` or with no viewer. Each door runs the gate of Extras first
/// (divergence.md §51): a mutation of a call with no viewer and no bound ``ToolContext`` gets `UNKNOWN_CALLER`.
public actor KanbanGraph: GraphQLEndpoint {
    /// The working directory of the session. The board is in the `.kanban/` directory of the top folder of its
    /// worktree, or outside git in the nearest folder up that has a `.kanban/` (divergence.md §16, M9).
    private let workingDirectory: URL

    /// The host that holds the engine of each board. A test reads it to run work as work of the host.
    nonisolated let host: KanbanHost

    /// `true` for a view that a test made with its own host: ``close()`` then closes the host too.
    private let ownsHost: Bool

    /// The session actor: the actor of each event that a call with no person writes, for example a model tool call
    /// (``writeActor(of:)``).
    private let sessionActor: SessionActor

    /// Finds the related boards (plan.md §6.6).
    private let locator: BoardLocator

    /// Gets a call when each call starts and ends, or `nil` for no calls.
    private let observer: (any KanbanCallObserver)?

    /// The public schema that each call runs against.
    private let publicSchema: PublicSchema

    /// The schema that the gate of the direct door checks each document against (divergence.md §51). The init builds
    /// it one time from ``publicSchema``, which does not change after the init, so the gate builds no schema for a
    /// call.
    private let gateSchema: GraphQLGateSchema

    /// The operation marks of the root fields of the endpoint (divergence.md §45), from
    /// ``derivedFieldMarks()``.
    ///
    /// The init builds the table one time, from the declared operations, and the table does not change after the
    /// init. The gate reads it on each request, and ``catalogGroup`` and `KanbanOperationTool.graphQLGroups` give the
    /// same table, so no read builds it again.
    public nonisolated let fieldMarks: GraphQLFieldMarks

    /// The change feed of each board that the view loaded. The subscribers of the view are in them (plan.md §6.7).
    private let feeds = SessionFeeds()

    /// The board of the working directory: not found yet, or found.
    private var boardState = ViewBoardState.unresolved

    /// The board in a subfolder of the repo of the working directory that the calls do not read, or `nil` when there
    /// is none or the view did not find its board yet (divergence.md M9).
    private var subfolderBoard: SubfolderBoard? {
        guard case .resolved(_, let subfolderBoard) = boardState else {
            return nil
        }
        return subfolderBoard
    }

    /// The engine of each related board that a call of the view loaded, by the canonical path of its repo directory.
    private var relatedBoards: [String: BoardEngine] = [:]

    /// The canonical path of the repo directory of each related board of the view. A test reads it to prove that the
    /// view kept or forgot a related board.
    var relatedBoardPaths: Set<String> {
        Set(relatedBoards.keys)
    }

    /// The number of operations of the view that run now: the calls and the subscription starts
    /// (``runningOnBoard(postingPlansTo:access:_:)``), and the change rounds (``publish(_:skipping:)``). A ``close()``
    /// during an operation lets go of the boards when the last operation ends (card ^r5v2k7m), so that the watches of
    /// no board stop under a write of the view.
    private var runningOperations = 0

    /// `true` from ``close()`` until the next call or subscription of the view. The view then holds no board, or lets
    /// go of its boards when its last operation ends.
    private var isClosed = false

    /// The number of releases of the view that run now (``startRelease()``).
    private var runningReleases = 0

    /// What a ``close()`` that waits now waits for.
    private enum CloseWait {
        /// Each release of the view that runs, and the release that comes after the last operation of the view: while a
        /// release runs, and while the view is closed and an operation of the view runs. The wait of a close from
        /// outside work of the host.
        case everyRelease

        /// Only each release of the view that runs. The wait of a close from inside work of the host: an operation of
        /// the view can need what that work holds, and a release needs no such thing.
        case runningReleases
    }

    /// Ends the waits of the ``close()`` calls that wait now, by what they wait for. It has no signal for a wait that
    /// no close waits for. The view ends a signal when nothing of its wait is pending any more (``isPending(_:)``).
    private var closeSignals: [CloseWait: ViewReleaseSignal] = [:]

    /// `true` when a view that owns its host closed during one of its own calls. The close of the host waits for each
    /// running call, so the view closes its host after its last running call (``runningOnBoard(postingPlansTo:access:_:)``),
    /// not inside that call.
    private var closesHostAfterCalls = false

    /// The close of the host that a view that owns its host started from inside host work, in a task outside that work
    /// (``close()``), or `nil` when the view started no such close. A test awaits it (``waitForHostClose()``).
    private var hostClosing: Task<Void, Never>?

    /// The number of calls and subscription starts of the view that run now (``runningOnBoard(postingPlansTo:access:_:)``).
    /// A change round is not a call: ``runningOperations`` counts both.
    private var runningCalls = 0

    /// The hold of each engine that the view holds in the host (card ^r5v2k7m): the board of the working directory and
    /// each related board. The view releases each hold one time, so a release never lets go of a later hold.
    private var holds = ViewHolds()

    /// The public schema in the GraphQL schema definition language (SDL), generated from the Graphiti schema.
    public static var schemaSDL: String {
        do {
            return try PublicSchema().sdl
        } catch {
            preconditionFailure("The Graphiti types of the public schema are not valid: \(error)")
        }
    }

    /// Makes the view of one session. The view finds its board at its first call, or when the host prepares it.
    ///
    /// - Parameters:
    ///   - host: The host that holds the engine of each board.
    ///   - ownsHost: `true` for a view of a test with its own host: ``close()`` then closes the host too.
    ///   - workingDirectory: The working directory of the session.
    ///   - actor: The session actor.
    ///   - locator: Finds the related boards.
    ///   - observer: Gets a call when each call starts and ends, or `nil` for no calls.
    ///   - extend: Adds test fields to the public schema. The default adds no field.
    ///   - deriveMarks: Builds the table of ``fieldMarks``. The init calls it one time. The default is
    ///     ``derivedFieldMarks()``; a test gives a function that counts the builds.
    /// - Throws: An error from Graphiti when a type of the public schema is not valid.
    init(
        host: KanbanHost,
        owningHost ownsHost: Bool,
        workingDirectory: URL,
        actingAs actor: SessionActor,
        locatedBy locator: BoardLocator,
        reportingTo observer: (any KanbanCallObserver)? = nil,
        extendingSchemaWith extend: SchemaExtension? = nil,
        derivingMarksWith deriveMarks: @Sendable () -> GraphQLFieldMarks = derivedFieldMarks
    ) throws {
        self.host = host
        self.ownsHost = ownsHost
        self.workingDirectory = workingDirectory
        sessionActor = actor
        self.locator = locator
        self.observer = observer
        publicSchema = try PublicSchema(extendedWith: extend)
        gateSchema = GraphQLGateSchema(schema: publicSchema.schema.schema)
        fieldMarks = deriveMarks()
    }

    /// Makes a view with its own host, with a key reader, a clock, a session actor, a ULID source, a locator, an
    /// embedder, a filter model, and observers that a test gives. The view finds and loads its board at its first
    /// call. ``close()`` closes the host of the view, so that its file watchers stop.
    ///
    /// - Parameters:
    ///   - root: The working directory.
    ///   - keyReader: Reads the key of the board of a repo: the current repo and each related repo.
    ///   - topReader: Reads the top folder of the worktree of a folder: the working directory and the folder of each
    ///     path ref.
    ///   - clock: Gives the time of a change.
    ///   - actor: The session actor.
    ///   - ids: The source of the transaction ULIDs and the event ids.
    ///   - locator: Finds the related boards. The default looks only in the parent directory of the repo.
    ///   - embedder: The embedder of `searchTasks`, or `nil` for BM25 and trigram only.
    ///   - observer: Gets a call when each call starts and ends, or `nil` for no calls.
    ///   - batchObserver: Gets a call when a file watcher applies a batch, or `nil` for no calls.
    ///   - loadObserver: Gets a call at each load, each step of the watches, and the start of a close of the host, or
    ///     `nil` for no calls.
    ///   - logWriter: The writer of the appends of each commit. The default writes the log files.
    ///   - extend: Adds test fields to the public schema, for example a field that adds a warning. The default adds no
    ///     field.
    ///   - folderWatcher: The folder watcher of the file watchers. Each test gives its own watcher.
    ///   - fileVersions: The store of the iCloud conflict versions of the board files. The default is the store of
    ///     iCloud Drive.
    ///   - deriveMarks: Builds the table of ``fieldMarks`` one time. The default is
    ///     ``derivedFieldMarks()``.
    /// - Throws: An error from Graphiti when a type of the public schema is not valid.
    init(
        root: URL,
        readingKeyWith keyReader: @escaping BoardKeyReader,
        findingTopWith topReader: @escaping WorktreeTopReader,
        timedBy clock: @escaping @Sendable () -> DateTime,
        actingAs actor: SessionActor,
        mintingFrom ids: any ULIDSource,
        locatedBy locator: BoardLocator = .default,
        embeddingWith embedder: (any PooledEmbedding)? = nil,
        reportingTo observer: (any KanbanCallObserver)? = nil,
        observingBatchesWith batchObserver: (any LiveGraphObserver)? = nil,
        observingLoadsWith loadObserver: (any BoardLoadObserver)? = nil,
        writingLogsWith logWriter: any EventLogWriter = FileEventLogWriter(),
        extendingSchemaWith extend: SchemaExtension? = nil,
        watchingWith folderWatcher: FolderWatcher,
        readingVersionsWith fileVersions: any FileVersionSource = ICloudFileVersions(),
        derivingMarksWith deriveMarks: @Sendable () -> GraphQLFieldMarks = derivedFieldMarks
    ) throws {
        let configuration = HostConfiguration(
            keyReader: keyReader,
            topReader: topReader,
            clock: clock,
            ids: ids,
            locator: locator,
            embedder: embedder,
            batchObserver: batchObserver,
            logWriter: logWriter,
            loadObserver: loadObserver,
            fileVersions: fileVersions
        )
        try self.init(
            host: KanbanHost(configuration: configuration, watchingWith: folderWatcher),
            owningHost: true,
            workingDirectory: root,
            actingAs: actor,
            locatedBy: locator,
            reportingTo: observer,
            extendingSchemaWith: extend,
            derivingMarksWith: deriveMarks
        )
    }

    /// Gives the session actor of a name: the actor whose slug is the slug of the name, with the name (plan.md §6).
    ///
    /// - Parameter name: The name of the actor, or `nil` for the name of the OS user.
    /// - Returns: The session actor.
    /// - Throws: ``KanbanError/invalidSlug(name:)`` when the name gives an empty slug.
    ///   ``KanbanError/reservedSlug(type:)`` when the name gives the slug ``Slug/reservedForBoard``.
    static func sessionActor(named name: String?) throws(KanbanError) -> SessionActor {
        let actorName = name ?? NSUserName()
        let ref = LocalRef.actor(slug: try Slug(columnOrActorName: actorName).value)
        try ref.checkSlugIsNotReserved()
        return SessionActor(ref: ref, name: actorName)
    }

    /// Gives the write actor of a call: the person of the viewer, else the session actor of the view (divergence.md
    /// §26). A model run has no viewer, so it writes as the session actor.
    ///
    /// - Parameter viewer: The client that makes the call, or `nil`.
    /// - Returns: The write actor, or the error of a person whose id gives no actor ref
    ///   (``SessionActor/init(person:)``).
    private func writeActor(of viewer: GraphQLViewer?) -> Result<SessionActor, KanbanError> {
        guard let person = viewer?.actor else {
            return .success(sessionActor)
        }
        return Result { () throws(KanbanError) in try SessionActor(person: person) }
    }

    /// The file watcher of the board of the working directory while it runs, or `nil` before the board loads and
    /// after the host closes. A test reads it to prove which directory the engine watches, and that a close stopped
    /// the watcher.
    var activeWatch: BoardWatch? {
        get async {
            guard case .resolved(let engine, _) = boardState else {
                return nil
            }
            return await engine.activeWatch
        }
    }

    // MARK: - Endpoint

    /// The name of the endpoint and of its group: the name of the tool (EXTRAS-9 rule 1).
    static let endpointName = KanbanOperationTool.toolName

    /// The scope of the endpoint: the board of the folder of a session (EXTRAS-9 rule 3).
    static let endpointScope = GraphQLEndpointScope.sessionFolder

    /// The name of the endpoint: ``endpointName``.
    public nonisolated let name = endpointName

    /// The version of the schema of the endpoint: ``schemaVersion``.
    public nonisolated let version = schemaVersion

    /// The version of the schema of an endpoint `kanban` (EXTRAS-9 rule 1). A change that removes or renames a field,
    /// or makes a field stricter, increases it. Version 2 gives each mutation the form
    /// `verbNoun(input: VerbNounInput!)` (EXTRAS-9 rule 7): one required argument `input`, whose type has the name of
    /// the mutation. The view and the schema-only group (``schemaOnlyGroup()``) give it.
    static let schemaVersion = "2"

    /// The scope of the endpoint: ``endpointScope``.
    public nonisolated let scope = endpointScope

    /// The name hints of the correction of a wrong name of a direct call of the endpoint (`GraphQLEndpoint.nameHints`):
    /// ``endpointNameHints``.
    public nonisolated let nameHints: [String: String] = endpointNameHints

    /// The name hints of each endpoint `kanban`, of a view and of the schema-only group (``schemaOnlyGroup()``):
    /// none. The hints of the group are ``groupNameHints``: a key on `Mutation` there names a field of the group, for
    /// example `complete`, and the endpoint names the same field `completeTask`, so the endpoint would need a map of
    /// its own (divergence.md §49).
    public static let endpointNameHints: [String: String] = [:]

    /// The public schema of the view in the GraphQL schema definition language (SDL).
    public nonisolated var schema: String {
        publicSchema.sdl
    }

    /// The schema that runs the documents of the endpoint (`GraphQLEndpoint.executableSchema`). A gate reads it, so
    /// that a check gets the arguments that the resolver gets (divergence.md §51). ``schema`` cannot say that an
    /// input of a custom scalar has no default: a gate that is made from the SDL alone refuses a call that leaves out
    /// `priority` of `addTask` or of `updateTask`.
    public nonisolated var executableSchema: GraphQLSchema? {
        publicSchema.schema.schema
    }

    // MARK: - Public API

    /// Runs one GraphQL document against the board (plan.md §5.4).
    ///
    /// A mutation waits until each earlier mutation and subscription start on its boards is done. A query waits for no
    /// call: the call reads the board as it was when the query started, with its cursor, and it holds no gate
    /// (divergence.md §59). The call tells a query from a mutation by the selected operation of the document. A GraphQL
    /// error does not throw: the response has it in `errors`. When a log of the board changed before each commit
    /// attempt, the response has the one error `BOARD_BUSY` and the warnings of the last run in `extensions.warnings`,
    /// and the call wrote nothing.
    ///
    /// A cancel of the task of the call stops its work, and the call does not throw for it (divergence.md §58). A
    /// cancelled mutation document commits nothing: one check before the one commit sees the cancel, so no field is
    /// written, also not a field that ran before the cancel. The response is the one error `CANCELLED` with
    /// `extensions.mutationFieldsRan`, the number of fields that ran. A cancel that comes after the check does not stop
    /// the commit. When the engine discards the run after the cancel, for a changed log or for a related board, each
    /// field of the new run stops, the count is 0, and the call writes nothing. A call that is cancelled while it
    /// waits for its boards, or while it reads them, writes nothing.
    ///
    /// The call has no viewer. So it is a known caller only in a bound ``ToolContext`` (a model run): the gate gives a
    /// mutation with no bound context `UNKNOWN_CALLER`, and the call applies nothing (divergence.md §51). A person
    /// or a client calls ``execute(query:variables:operationName:viewer:)`` with its viewer.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    /// - Returns: The GraphQL response (`{data, errors}`) as JSON text with sorted keys.
    /// - Throws: An I/O fault only: a ``BoardKeyError`` when git cannot give the board key, an ``EventLogError``
    ///   when a log file cannot be read, locked, or written, or a ``FolderWatchError`` when the file watcher of a
    ///   board cannot start. ``KanbanHostClosedError`` after ``KanbanHost/close()``: a closed host does no board work.
    public func execute(query: String, variables: [String: Map], operationName: String?) async throws -> String {
        try await execute(
            query: query, variables: variables, operationName: operationName, viewer: nil, postingPlansTo: nil)
    }

    /// Runs one GraphQL document against the board for a client, as ``execute(query:variables:operationName:)``
    /// does (``GraphQLEndpoint``).
    ///
    /// The call reaches each board, as the call with no viewer does. The viewer gives the write actor of the call.
    ///
    /// A host runs a document of a model through this call with no viewer: the `graphql` tool of the host runs it in
    /// the task of the tool call. So a call with no viewer reads the bound ``ToolContext``, and posts the agent plan of
    /// each board whose tasks the call changed to that context (plan.md §7.3). A call with a viewer is the call of a
    /// client, not of a model, and posts nothing. With no bound context, the call does no plan work.
    ///
    /// A call with no viewer and no bound context has no known caller: the gate gives each mutation of it
    /// `UNKNOWN_CALLER`, and the call applies nothing (divergence.md §51).
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session.
    /// - Returns: The GraphQL response (`{data, errors}`) as JSON text with sorted keys.
    /// - Throws: An I/O fault only, the same as ``execute(query:variables:operationName:)``.
    public func execute(
        query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?
    ) async throws -> String {
        try await execute(
            query: query,
            variables: variables,
            operationName: operationName,
            viewer: viewer,
            postingPlansTo: viewer == nil ? ToolContext.current : nil
        )
    }

    /// Runs one GraphQL document against the board, as ``execute(query:variables:operationName:)`` does, and posts
    /// the agent plan of each board whose tasks the call changed to a tool context (plan.md §7.3).
    ///
    /// A tool reads its ``ToolContext`` one time and gives it here. With no context, the call does no plan work.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session. It gives the write actor of
    ///     the call.
    ///   - context: The context of the tool call that gets the plans, or `nil` for no post.
    /// - Returns: The GraphQL response (`{data, errors}`) as JSON text with sorted keys.
    /// - Throws: An I/O fault only, the same as ``execute(query:variables:operationName:)``.
    func execute(
        query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?,
        postingPlansTo context: ToolContext?
    ) async throws -> String {
        if let refusal = try await gateRefusal(
            of: query, variables: variables, operationName: operationName, viewer: viewer)
        {
            return refusal
        }
        let actor = writeActor(of: viewer)
        let access = Self.access(ofDocument: query, operationName: operationName)
        do {
            do {
                return try await runDocument(
                    query, variables: variables, operationName: operationName, actingAs: actor,
                    postingPlansTo: context, access: access)
            } catch is QueryWrote {
                return try await runDocument(
                    query, variables: variables, operationName: operationName, actingAs: actor,
                    postingPlansTo: context, access: .serial)
            }
        } catch where CallCancellation.isCancel(error) {
            return try Self.cancelledBeforeAnyCommit.responseJSON()
        }
    }

    /// Runs one document on the board with one kind of access, and gives its response.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - actor: The write actor of the call, or the error of a person whose id gives no actor ref.
    ///   - context: The context of the tool call that gets the plans, or `nil` for no post.
    ///   - access: How the call reads the board.
    /// - Returns: The response as JSON text with sorted keys.
    /// - Throws: The errors of ``execute(query:variables:operationName:viewer:postingPlansTo:)``. ``QueryWrote`` when a
    ///   run with ``BoardAccess/snapshot`` kept a patch: the caller runs the document again with ``BoardAccess/serial``.
    private func runDocument(
        _ query: String,
        variables: [String: Map],
        operationName: String?,
        actingAs actor: Result<SessionActor, KanbanError>,
        postingPlansTo context: ToolContext?,
        access: BoardAccess
    ) async throws -> String {
        try await runningOnBoard(postingPlansTo: context, access: access) { board, held in
            try await self.respond(
                to: query,
                variables: variables,
                operationName: operationName,
                on: board,
                holding: held,
                access: access,
                actingAs: actor
            )
        }
    }

    /// Tells how a call reads the board, from the operation that the document selects (divergence.md §59).
    ///
    /// The function parses the document, and selects the operation as the gate of Extras does: the operation that
    /// `operationName` names, or the one operation of a document with no name. It reads the kind of that operation,
    /// and no text of the document. Only a selected query takes ``BoardAccess/snapshot``. A document that does not
    /// parse, that has no selected operation, a mutation, and a subscription take ``BoardAccess/serial``: the gate
    /// refuses or answers each of them as before. The document is one that the gate already admitted, so the parse is
    /// within its ceilings.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - operationName: The operation of the document to run, or `nil`.
    /// - Returns: The kind of access.
    private static func access(ofDocument query: String, operationName: String?) -> BoardAccess {
        guard let document = try? parse(source: Source(body: query), noLocation: true) else {
            return .serial
        }
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        let selected =
            if let operationName {
                operations.first { operation in operation.name?.value == operationName }
            } else {
                operations.count == 1 ? operations.first : nil
            }
        return selected?.operation == .query ? .snapshot : .serial
    }

    /// Starts one GraphQL subscription against the board (plan.md §6.7, §7.2).
    ///
    /// The start goes through the serial gate of the board, and it loads each board that its `dependsOn` edges reach.
    /// The stream does not hold the gate. Each change goes to the stream as one GraphQL response: a commit of this
    /// process at once, also a commit of a different session, and a change of a log file when the file watcher of its
    /// board applies it. Each response reads the board as the engine read it through the gate. A document that does
    /// not parse or validate, and a subscription that cannot start, give a stream with one response with the errors,
    /// and the stream then ends. ``close()`` ends the stream. The gate of the door runs first (divergence.md §51): a
    /// document that it denies gives a stream with the one response of the gate, and no subscription starts.
    ///
    /// The subscriber reads the change log of its board inside the gate, so the stream gets each change that the log
    /// takes after the start, and with `after` first each change of the log after that cursor (KANBAN-7). A
    /// subscription that starts after ``close()`` gets the changes again: the view registers with the host again
    /// before it takes the gate, so that the view logs the changes of its boards. A start whose task is cancelled
    /// while it waits for its boards, or while it reads them, gives a stream with one response with the error
    /// `CANCELLED` (divergence.md §58).
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    /// - Returns: The GraphQL response (`{data, errors}`) of each event, as JSON text with sorted keys.
    /// - Throws: An I/O fault only, the same as ``execute(query:variables:operationName:)``.
    public func subscribe(
        query: String,
        variables: [String: Map],
        operationName: String?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await subscribe(query: query, variables: variables, operationName: operationName, viewer: nil)
    }

    /// Starts one GraphQL subscription against the board for a client, as
    /// ``subscribe(query:variables:operationName:)`` does (``GraphQLEndpoint``).
    ///
    /// The subscription reaches each board, as the subscription with no viewer does. The viewer gives the write
    /// actor of the subscription.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session.
    /// - Returns: The GraphQL response (`{data, errors}`) of each event, as JSON text with sorted keys.
    /// - Throws: An I/O fault only, the same as ``execute(query:variables:operationName:)``.
    public func subscribe(
        query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        if let refusal = try await gateRefusal(
            of: query, variables: variables, operationName: operationName, viewer: viewer)
        {
            return .single(refusal)
        }
        let actor = writeActor(of: viewer)
        await host.register(self)
        do {
            return try await runningOnBoard(postingPlansTo: nil, access: .serial) { board, held in
                try await self.startSubscription(
                    to: query,
                    variables: variables,
                    operationName: operationName,
                    on: board,
                    holding: held,
                    actingAs: actor
                )
            }
        } catch where CallCancellation.isCancel(error) {
            return .single(try Self.cancelledBeforeAnyCommit.responseJSON())
        }
    }

    /// The error of a call that a cancel stopped before a commit, for example while it waited for the gate of the board
    /// or while it read a board. No step after a commit reads the cancel, so such a call wrote nothing.
    private static let cancelledBeforeAnyCommit = KanbanError.cancelled(mutationFieldsRan: 0)

    /// Gives the response of the gate for a document that the gate denies at the direct door, or `nil` when the
    /// document can run (divergence.md §51).
    ///
    /// The door runs `GraphQLGate.check` of Extras before it loads a board and before any resolver runs, as the
    /// package doors of FoundationModelsMultitool and the `graphql` tool of Extras do: with `refusesUnknownCaller:
    /// true`, the viewer of the call, the field marks of the endpoint (``fieldMarks``), the schema of
    /// ``gateSchema``, and no field check, because the checks of a host stay in the gate of the host. A call in a
    /// run whose session has a parent session is a child run.
    ///
    /// A caller is known when the call has a viewer (a person or a client) or runs in a bound ``ToolContext`` (a
    /// model run, at the root or in a child session). A mutation of a call with neither gets `UNKNOWN_CALLER`. Each
    /// denial is final, whatever its code: the door gives the response of the gate, and the document never goes to
    /// the engine.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil`.
    /// - Returns: The JSON response of the denial, or `nil`.
    /// - Throws: An error from the JSON encoder.
    private func gateRefusal(
        of query: String,
        variables: [String: Map],
        operationName: String?,
        viewer: GraphQLViewer?
    ) async throws -> String? {
        try await GraphQLGate.check(
            query: query,
            variables: variables,
            operationName: operationName,
            endpoint: self,
            schema: gateSchema,
            viewer: viewer,
            checks: [],
            isChildRun: ToolContext.current?.parentSessionID != nil,
            refusesUnknownCaller: true,
            nameHints: nameHints
        )?.responseJSON()
    }

    /// Closes this session view: it ends each subscription of the view that runs now, and then the view leaves the
    /// host and lets go of each board that it holds and each folder that it uses (plan.md §7.2, divergence.md §16 and
    /// §56, cards ^r5v2k7m and ^jcjfgrf).
    ///
    /// The subscriptions end at once. The view leaves the host (it gets no more change rounds) and lets go of its
    /// boards when no operation of the view runs: at once, or when the last call, subscription start, or change round
    /// that runs now ends. The close returns only after that release ended: the view let go of each hold and each use,
    /// and the watches that the release stops have stopped. A watch that a different session still uses goes on. When
    /// the host stops a watch of a scan place while a different caller starts it, the new watcher stops at the end of
    /// that start, and the close does not wait for it. After the start of ``KanbanHost/close()``, the release stops no
    /// watch: the close of the host stops each watch, and when that close returns with no cancel of its caller, they
    /// stopped.
    ///
    /// The wait of the close also ends in these two cases:
    ///
    /// - A call or subscription of the view starts before the release. It keeps the view open: the view stays in the
    ///   host and keeps its boards, no release comes, and the waiting close returns at once. A call that starts during
    ///   the release holds its boards again, and the close returns after the release of the earlier holds.
    /// - The task that calls the close is cancelled. The close returns, and the view stays closed: the release goes on,
    ///   or it comes when the last operation of the view ends.
    ///
    /// A close from inside work of the host (a call, a change round, an observer, or a `Task` that such work started;
    /// ``HostTasks/isInsideWork``) never waits for an operation of the view, also not for one that starts while the
    /// close waits: such an operation can be the work that calls the close, or can need what that work holds, for
    /// example the serial gate of a board, so the wait would never end. Such a close waits only for the releases of the
    /// view that run, because a release waits for no operation and no serial gate. Thus when no operation of the view
    /// runs, it returns after its release. When an operation runs and no release runs, it returns at once, and the last
    /// operation lets go of the boards.
    ///
    /// After the view let go of its boards, a later call or subscription finds its board again, and the view holds its
    /// boards and is in the host until its next close.
    ///
    /// The boards stay loaded in the host. The file watches of a board run while a view holds it. When no view holds a
    /// board any more, its file watches stop. When a view holds it again, its watches start again, and the board reads
    /// again the files that changed while no watcher ran, before the first read of that view. A view that a test made
    /// with its own host also closes that host (``KanbanHost/close()``): its file watchers stop, its subscriptions end,
    /// and each later call of the view throws ``KanbanHostClosedError``. When the view closes during one of its own
    /// calls, it closes the host after that call, because the close of the host waits for each running call. When the
    /// view closes inside other work of its host, for example a change round, it starts the close of the host in a
    /// task outside that work, and returns before that close ends (``waitForHostClose()``).
    public func close() async {
        isClosed = true
        feeds.finish()
        if runningOperations == 0 {
            startRelease()
            await waitForRelease()
        }
        if ownsHost {
            await closeOwnedHost()
        }
        await waitForRelease()
    }

    /// Closes the host of a view that owns its host, for ``close()``: now, after the last running call of the view, or,
    /// from inside host work, in a task outside that work.
    private func closeOwnedHost() async {
        guard runningCalls == 0 else {
            closesHostAfterCalls = true
            return
        }
        guard !host.tasks.isInsideWork else {
            // The close comes from inside host work, for example a change round: the close of the host waits for
            // that work, so it runs outside it, in a task that has no mark of host work.
            hostClosing = Task.detached { [host] in
                await host.close()
            }
            return
        }
        await host.close()
    }

    /// Waits for the releases of the view, as far as the caller can wait for them (``CloseWait``), or until the
    /// waiting task is cancelled. It returns at once when nothing of that wait is pending.
    private func waitForRelease() async {
        let wait: CloseWait = host.tasks.isInsideWork ? .runningReleases : .everyRelease
        guard isPending(wait) else {
            return
        }
        let signal = closeSignals[wait] ?? ViewReleaseSignal()
        closeSignals[wait] = signal
        observer?.closeWillWait()
        await signal.wait()
    }

    /// Tells whether something of a wait of a close is pending.
    ///
    /// - Parameter wait: The wait.
    /// - Returns: `true` while the close must wait.
    private func isPending(_ wait: CloseWait) -> Bool {
        switch wait {
        case .everyRelease:
            runningReleases > 0 || (isClosed && runningOperations > 0)
        case .runningReleases:
            runningReleases > 0
        }
    }

    /// Ends each wait of a close that has nothing pending any more.
    private func endCloseWaitsIfReleased() {
        for (wait, signal) in closeSignals where !isPending(wait) {
            signal.end()
            closeSignals[wait] = nil
        }
    }

    /// Lets go of the boards of a view that goes away with no ``close()`` (card ^xgnsy06): the subscriptions of the
    /// view end at once, and a task of the host releases each hold of the view and each use of a folder
    /// (``HostTasks/startUnlessRefused(_:_:)``). The task holds the host and the holds, not the view. Thus a view that
    /// a caller drops stops the watches of its boards, as ``close()`` does, and ``KanbanHost/close()`` waits for that
    /// task. After the start of ``KanbanHost/close()``, no such task starts.
    ///
    /// ``close()`` stays the clean end of a session: it ends the subscriptions at once, and it returns after the view
    /// let go of its boards, so the caller knows when the view let go.
    deinit {
        feeds.finish()
        let (host, released) = (host, holds)
        host.tasks.startUnlessRefused(.droppedViewRelease) {
            await Self.release(released, in: host)
        }
    }

    /// Releases the holds of one period of a view, and then each use of a folder of that period
    /// (``KanbanHost/releaseUses(of:)``).
    ///
    /// - Parameters:
    ///   - released: The holds of the period, with its identity as a user of folders.
    ///   - host: The host of the holds.
    private static func release(_ released: ViewHolds, in host: KanbanHost) async {
        for hold in released.all {
            await host.release(hold)
        }
        await host.releaseUses(of: released.useOwner)
    }

    /// Waits until the close of the host that ``close()`` started from inside host work has ended. It returns at once
    /// when the view started no such close.
    func waitForHostClose() async {
        await hostClosing?.value
    }

    /// Starts one release of the view (card ^r5v2k7m): it takes away each hold of the view, of the board of the
    /// working directory and of each related board, and starts a task of the host that takes the view out of the host
    /// and releases those holds (``finishRelease(of:)``). The view then has no board, and its next call finds its
    /// board again. The streams of the subscribers of the view end.
    ///
    /// The method takes the holds away before it returns, so a call that starts during the release finds its board
    /// again, gets new holds, and uses folders with a new identity (``ViewUseOwner``): the release lets go only of the
    /// holds and the uses of the period that it took away.
    ///
    /// The release runs in a task of its own, so that a cancel ends the wait of a ``close()`` and not the release.
    /// ``KanbanHost/close()`` waits for that task.
    ///
    /// - Returns: The task of the release.
    @discardableResult
    private func startRelease() -> Task<Void, Never> {
        let released = holds
        holds = ViewHolds()
        boardState = .unresolved
        relatedBoards = [:]
        feeds.removeAll()
        runningReleases += 1
        return host.tasks.start(.viewRelease) {
            await self.finishRelease(of: released)
        }
    }

    /// Runs the waiting part of a release of ``startRelease()``: it takes the view out of the host, releases the holds
    /// and the uses, and registers the view again when a call found its board during the release.
    ///
    /// - Parameter released: The holds that the release took away.
    private func finishRelease(of released: ViewHolds) async {
        await host.unregister(self)
        await Self.release(released, in: host)
        if case .resolved = boardState {
            await host.register(self)
        }
        runningReleases -= 1
        endCloseWaitsIfReleased()
    }

    /// Records the start of an operation of the view (``runningOperations``).
    ///
    /// - Parameter reopens: `true` for a call or a subscription start: it keeps the view open after a ``close()``
    ///   whose release did not run yet, and ends the wait of that close. `false` for a change round, which the host
    ///   sends only to a registered view.
    private func operationDidStart(reopening reopens: Bool) {
        runningOperations += 1
        if reopens {
            isClosed = false
            endCloseWaitsIfReleased()
        }
    }

    /// Records the end of an operation of the view. When the view closed during its operations, it leaves the host and
    /// lets go of its boards after the last one.
    private func operationDidFinish() async {
        runningOperations -= 1
        if runningOperations == 0, isClosed {
            await startRelease().value
        }
    }

    // MARK: - Board of the working directory

    /// Finds and loads the board of the working directory, when the view did not find it yet (divergence.md §16,
    /// Gap 2).
    ///
    /// - Throws: A ``BoardKeyError``, an ``EventLogError``, or a ``FolderWatchError`` when the board cannot load.
    func prepareBoard() async throws {
        guard case .unresolved = boardState else {
            return
        }
        _ = try await resolveBoard()
    }

    /// Gives the engine of the board of the working directory, or the error that stops each call.
    ///
    /// - Returns: The engine, or the error.
    private func resolvedBoard() async -> Result<BoardEngine, any Error> {
        do {
            return .success(try await currentBoard())
        } catch {
            return .failure(error)
        }
    }

    /// Gives the engine of the board of the working directory. The first call finds the root directory of the board,
    /// and the host gives the engine of its board: it loads the board when no session loaded it yet.
    ///
    /// - Returns: The engine.
    /// - Throws: A ``BoardKeyError``, an ``EventLogError``, or a ``FolderWatchError`` when the board cannot load. The
    ///   next call then tries again.
    private func currentBoard() async throws -> BoardEngine {
        if case .resolved(let engine, _) = boardState {
            return engine
        }
        return try await resolveBoard()
    }

    /// Finds the board of the working directory and the engine of that board (divergence.md §16, M9). The view then
    /// gets the changes of the board.
    ///
    /// - In a git repo, the board is at the top folder of the worktree. A `.kanban/` in a subfolder between the
    ///   working directory and the top folder is not read: each response of the view warns about it
    ///   (``SubfolderBoard``).
    /// - Outside git, the board is at the nearest folder, from the working directory up, that has a `.kanban/`, or at
    ///   the working directory itself (``BareBoard/root(of:)``). The first write makes its `.kanban/`. After a
    ///   `git init` in that folder, the board takes the git key with no restart
    ///   (``KanbanHost/engine(ofSessionBoardAt:)``).
    ///
    /// When a different call of the view found the board during the waits, the view keeps that board and releases its
    /// new hold.
    ///
    /// - Returns: The engine of the board.
    /// - Throws: A ``BoardKeyError`` other than ``BoardKeyError/notARepo(path:)``, an ``EventLogError``, or a
    ///   ``FolderWatchError`` when the board cannot load. Then the view stays unresolved.
    private func resolveBoard() async throws -> BoardEngine {
        let root: URL
        let subfolderBoard: SubfolderBoard?
        do throws(BoardKeyError) {
            root = try await host.configuration.topReader(workingDirectory)
            subfolderBoard = SubfolderBoard.nearest(from: workingDirectory, below: root)
        } catch .notARepo {
            root = BareBoard.root(of: workingDirectory)
            subfolderBoard = nil
        }
        let held = try await host.engine(ofSessionBoardAt: root)
        if case .resolved(let found, _) = boardState {
            await host.release(held.hold)
            return found
        }
        boardState = .resolved(held.engine, subfolderBoard: subfolderBoard)
        holds.current = held.hold
        await feeds.replace(held.engine.feed, forBoardAt: held.engine.canonicalRoot)
        await host.register(self)
        return held.engine
    }

    // MARK: - Moved boards

    /// Runs an operation on the board of the working directory, after the view follows each board whose folder moved
    /// away from its path (divergence.md §16, Gap 6). When the folder of a board moves during the operation, the commit
    /// of the operation stops before it writes (``MovedBoards``); the view follows the move and runs the operation
    /// again, so that the write goes to the board that is now at the path.
    ///
    /// - Parameter operation: The operation. It gets the board of the working directory, or the error that stops each
    ///   call.
    /// - Returns: The value of the operation.
    /// - Throws: The error of the operation. ``EventLogError/fileSystem(path:detail:)`` when a folder of the operation
    ///   moved during each of ``movedBoardRuns`` runs. Then the operation wrote nothing.
    private func followingMovedBoards<Value: Sendable>(
        _ operation: (Result<BoardEngine, any Error>) async throws -> Value
    ) async throws -> Value {
        var moved: [URL] = []
        for _ in 1...Self.movedBoardRuns {
            try await followMovedBoards()
            do {
                return try await operation(await resolvedBoard())
            } catch let error as MovedBoards {
                moved = error.roots
            }
        }
        throw EventLogError.fileSystem(
            path: moved.map(\.path).joined(separator: ", "),
            detail: "The repo folder at the path changed during each of \(Self.movedBoardRuns) runs of the call"
        )
    }

    /// The number of runs of a call whose board moves away from its path during each run, before the call stops.
    private static let movedBoardRuns = 3

    /// Puts the engine of the folder that is now at each path in the place of each engine of the view whose folder
    /// moved away from its path, for example when a user moved the repo away and made a new repo at the same path
    /// (divergence.md §16, Gap 6). Thus no read and no write of the view goes to an engine whose folder is not at its
    /// path. The board of the working directory resolves again, and the view releases the hold of the old engine. A
    /// related board takes the engine of the folder that is now at its path, and the subscribers of the view move to
    /// that engine (``record(_:)``). A related board that cannot load at its path any more goes away from the view, and
    /// the streams of its subscribers end.
    ///
    /// A board that the host cannot give because the host closed (``KanbanHostClosedError``) does not count as a board
    /// that cannot load: the view keeps its related boards and the streams of their subscribers, and the error goes up.
    ///
    /// - Throws: ``KanbanHostClosedError`` after the start of ``KanbanHost/close()``.
    private func followMovedBoards() async throws(KanbanHostClosedError) {
        if case .resolved(let current, _) = boardState, !current.isAtRoot {
            let oldHold = holds.current
            boardState = .unresolved
            holds.current = nil
            let closed = await closedError { _ = try await resolveBoard() }
            if let oldHold {
                await host.release(oldHold)
            }
            if let closed {
                throw closed
            }
        }
        for (path, engine) in relatedBoards where !engine.isAtRoot {
            try await followMovedRelatedBoard(at: path)
        }
    }

    /// Runs an operation whose other errors the caller does not use, and gives only its ``KanbanHostClosedError``.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The closed error of the operation, or `nil` when the operation did not throw it.
    private func closedError(of operation: () async throws -> Void) async -> KanbanHostClosedError? {
        do {
            try await operation()
            return nil
        } catch let closed as KanbanHostClosedError {
            return closed
        } catch {
            return nil
        }
    }

    /// Puts the engine of the folder that is now at the path of a related board in the place of the engine of the
    /// view, or takes the board away from the view when no board loads at the path (divergence.md §16, Gap 6).
    ///
    /// - Parameter path: The canonical path of the repo directory of the related board.
    /// - Throws: ``KanbanHostClosedError`` after the start of ``KanbanHost/close()``. Then the view keeps the board.
    private func followMovedRelatedBoard(at path: String) async throws(KanbanHostClosedError) {
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        let held: HeldEngine
        do {
            held = try await host.relatedEngine(ofBoardAt: folder, knownKey: nil, usedBy: holds.useOwner)
        } catch let closed as KanbanHostClosedError {
            throw closed
        } catch {
            await forgetRelatedBoard(at: path)
            return
        }
        guard held.engine.canonicalRoot == path, !isCurrentBoard(held.engine) else {
            await host.release(held.hold)
            await forgetRelatedBoard(at: path)
            return
        }
        await record(held)
    }

    /// Takes a related board away from the view, ends the streams of the subscribers of the view on it, and releases
    /// the hold of the view on it. The feed of the path stays when it is the feed of the board of the working
    /// directory.
    ///
    /// - Parameter path: The canonical path of the repo directory of the related board.
    private func forgetRelatedBoard(at path: String) async {
        relatedBoards[path] = nil
        let hold = holds.related.removeValue(forKey: path)
        if !isCurrentPath(path) {
            feeds.remove(forBoardAt: path)
        }
        if let hold {
            await host.release(hold)
        }
    }

    /// Tells whether a path is the path of the board of the working directory.
    ///
    /// - Parameter path: The canonical path of a repo directory.
    /// - Returns: `true` when the view found its board, and the board is at the path.
    private func isCurrentPath(_ path: String) -> Bool {
        guard case .resolved(let current, _) = boardState else {
            return false
        }
        return current.canonicalRoot == path
    }

    /// Tells whether an engine is the engine of the board of the working directory.
    ///
    /// - Parameter engine: The engine.
    /// - Returns: `true` when the view found its board, and that board has the identity of the engine.
    private func isCurrentBoard(_ engine: BoardEngine) -> Bool {
        guard case .resolved(let current, _) = boardState else {
            return false
        }
        return current.identity == engine.identity
    }

    // MARK: - Calls

    /// Runs an operation on the board of the working directory: the view follows each moved board
    /// (``followingMovedBoards(_:)``), and then the operation reads the board as its access tells. An operation with
    /// ``BoardAccess/serial`` holds the serial gate of each board that it can write
    /// (``holdingGates(startingWith:_:)``), and sends the changes of those boards after the operation
    /// (``publishingChanges(of:postingPlansTo:_:)``). An operation with ``BoardAccess/snapshot`` holds no gate, and has
    /// no change to send. Each call of the view and each start of a subscription goes through this order of steps. The
    /// view holds its boards while the operation runs, also after a ``close()`` during the operation.
    ///
    /// - Parameters:
    ///   - context: The context of the tool call that gets the plans, or `nil` for no post.
    ///   - access: How the operation reads the board.
    ///   - operation: The operation. It gets the board of the working directory, or the error that stops each call,
    ///     and the gates that it holds: none for a snapshot.
    /// - Returns: The value of the result of the operation.
    /// The host counts the call from its start until the view let go of the holds of the call
    /// (``KanbanHost/callDidStart()``), so that ``KanbanHost/close()`` returns only after the call ended.
    ///
    /// - Throws: The error of the operation, or the error of ``followingMovedBoards(_:)``. ``KanbanHostClosedError``
    ///   after the start of ``KanbanHost/close()``: then the operation does not run.
    private func runningOnBoard<Value: Sendable>(
        postingPlansTo context: ToolContext?,
        access: BoardAccess,
        _ operation: @Sendable (Result<BoardEngine, any Error>, HeldGates) async throws -> CallResult<Value>
    ) async throws -> Value {
        try await host.callDidStart()
        operationDidStart(reopening: true)
        observer?.callWillTakeGate()
        runningCalls += 1
        let result = await host.tasks.runAsWork {
            await self.callResult(postingPlansTo: context, access: access, operation)
        }
        runningCalls -= 1
        await operationDidFinish()
        await host.callDidFinish()
        if closesHostAfterCalls, runningCalls == 0 {
            closesHostAfterCalls = false
            await host.close()
        }
        return try result.get()
    }

    /// Runs the steps of a call of ``runningOnBoard(postingPlansTo:access:_:)`` as host work, and gives their result.
    ///
    /// - Parameters:
    ///   - context: The context of the tool call that gets the plans, or `nil` for no post.
    ///   - access: How the operation reads the board.
    ///   - operation: The operation.
    /// - Returns: The value of the operation, or its error.
    private func callResult<Value: Sendable>(
        postingPlansTo context: ToolContext?,
        access: BoardAccess,
        _ operation: @Sendable (Result<BoardEngine, any Error>, HeldGates) async throws -> CallResult<Value>
    ) async -> Result<Value, any Error> {
        do {
            return .success(
                try await followingMovedBoards { board in
                    switch access {
                    case .snapshot:
                        try await operation(board, HeldGates(of: [])).value
                    case .serial:
                        try await holdingGates(startingWith: board) { held in
                            try await self.publishingChanges(of: held, postingPlansTo: context) {
                                try await operation(board, held)
                            }
                        }
                    }
                }
            )
        } catch {
            return .failure(error)
        }
    }

    /// Runs an operation while it holds the serial gate of each board that it can write, in the sort order of the
    /// board identities (divergence.md §16, locks across boards).
    ///
    /// The first run holds the gate of the board of the working directory. A run that needs one more board throws
    /// ``GateShortfall`` before it writes. The view then gives back each gate, takes the larger set in order, and runs
    /// the operation again.
    ///
    /// - Parameters:
    ///   - board: The board of the working directory, or the error that stops each call.
    ///   - operation: The operation. It gets the gates that it holds.
    /// - Returns: The value of the operation.
    /// - Throws: The error of the operation.
    private func holdingGates<Value: Sendable>(
        startingWith board: Result<BoardEngine, any Error>,
        _ operation: @Sendable (HeldGates) async throws -> Value
    ) async throws -> Value {
        var gates = HeldGates(of: (try? board.get()).map { engine in [engine] } ?? [])
        while true {
            do {
                return try await gates.run(operation)
            } catch let shortfall as GateShortfall {
                let larger = gates.adding(shortfall.engines)
                guard larger.engines.count > gates.engines.count else {
                    assertionFailure("A call asked again for gates that it holds")
                    Log.kanban.error("A call asked again for the gates of boards that it holds; the call stops")
                    throw shortfall
                }
                gates = larger
            }
        }
    }

    /// Runs one document inside the serial gates, and commits the patches that its mutation fields kept.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - board: The board of the working directory, or the error that stops each call.
    ///   - held: The gates that the call holds.
    ///   - access: How the call reads the board.
    ///   - actor: The write actor of the call, or the error of a person whose id gives no actor ref.
    /// - Returns: The result of the call. Its value is the response as JSON text with sorted keys.
    /// - Throws: A ``BoardKeyError``, a ``FolderWatchError``, or an ``EventLogError`` when a board cannot load or a
    ///   commit cannot write. ``GateShortfall`` when the call needs one more gate. ``QueryWrote`` when a run with
    ///   ``BoardAccess/snapshot`` kept a patch.
    private func respond(
        to query: String,
        variables: [String: Map],
        operationName: String?,
        on board: Result<BoardEngine, any Error>,
        holding held: HeldGates,
        access: BoardAccess,
        actingAs actor: Result<SessionActor, KanbanError>
    ) async throws -> CallResult<String> {
        let answer: (KanbanError, [ResponseWarning]) throws -> String = { failure, warnings in
            try failure.responseJSON(warnings: warnings)
        }
        let run = SchemaRun(board: board, held: held, access: access, actor: actor)
        return try await runSchemaCall(run, answeringFailureWith: answer) { schema, context in
            try await schema.respond(
                to: query,
                variables: variables,
                operationName: operationName,
                nameHints: nameHints,
                formattedWith: .sortedKeys,
                context: context
            )
        }
    }

    /// Starts one subscription document inside the serial gates (plan.md §6.7).
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - board: The board of the working directory, or the error that stops each call.
    ///   - held: The gates that the call holds.
    ///   - actor: The write actor of the subscription, or the error of a person whose id gives no actor ref. Each
    ///     event of the subscription reads the store of the start, so the subscription keeps this actor.
    /// - Returns: The result of the start. Its value is the response of each event as JSON text with sorted keys. A
    ///   subscription that cannot start gives a stream with one response with the error.
    /// - Throws: A ``BoardKeyError``, a ``FolderWatchError``, or an ``EventLogError`` when a board cannot load.
    private func startSubscription(
        to query: String,
        variables: [String: Map],
        operationName: String?,
        on board: Result<BoardEngine, any Error>,
        holding held: HeldGates,
        actingAs actor: Result<SessionActor, KanbanError>
    ) async throws -> CallResult<AsyncThrowingStream<String, Error>> {
        // The warnings list of plan.md §4.4 is for a call: a response of a subscription has no warnings.
        let answer: (KanbanError, [ResponseWarning]) throws -> AsyncThrowingStream<String, Error> = { failure, _ in
            let response = try failure.responseJSON()
            return AsyncThrowingStream { continuation in
                continuation.yield(response)
                continuation.finish()
            }
        }
        let run = SchemaRun(board: board, held: held, access: .serial, actor: actor)
        return try await runSchemaCall(run, answeringFailureWith: answer) { schema, context in
            try await schema.subscribe(
                to: query,
                variables: variables,
                operationName: operationName,
                nameHints: nameHints,
                formattedWith: .sortedKeys,
                context: context
            )
        }
    }

    /// Runs one call of the public schema on the board of the working directory, and gives a ``KanbanError`` of the
    /// run or of the commit as one error response (plan.md §4.4, §5.4). A `.kanban/` with Rust files, of the current
    /// board or of a related board that the call names, gives `INCOMPATIBLE_BOARD` (divergence.md Q6).
    ///
    /// - Parameters:
    ///   - run: The board of the working directory, the gates that the call holds, and the write actor of the call.
    ///   - answer: Gives the output of a ``KanbanError`` that fails the call as a whole, from the error and the
    ///     warnings that the last run of the call collected (plan.md §4.4), for example the warning of the name
    ///     rewrite for a variable that a call that fails with `BOARD_BUSY` does not read.
    ///   - call: Runs the document against the schema and the context of one run, and gives the output.
    /// - Returns: ``CallResult/completed(_:)`` with the output of the run that committed or kept no patch, or
    ///   ``CallResult/failed(_:)`` with the output of `answer`.
    /// - Throws: A ``BoardKeyError``, a ``FolderWatchError``, or an ``EventLogError`` when a board cannot load or a
    ///   commit cannot write. ``GateShortfall`` when the call needs one more gate. An error from the JSON encoder.
    private func runSchemaCall<Output: Sendable>(
        _ run: SchemaRun,
        answeringFailureWith answer: (KanbanError, [ResponseWarning]) throws -> Output,
        _ call: @Sendable (PublicSchema, KanbanContext) async throws -> Output
    ) async throws -> CallResult<Output> {
        let schema = publicSchema
        let lastRun = LastRunWarnings()
        do {
            return .completed(
                try await runCall(run, recordingWarningsIn: lastRun) { context in
                    try await call(schema, context)
                }
            )
        } catch {
            guard let failure = KanbanError(callFailure: error) else {
                throw error
            }
            return .failed(try answer(failure, await lastRun.warnings))
        }
    }

    /// Runs one call on a copy of the session of the board of the working directory (plan.md §5.4). A call with
    /// ``BoardAccess/serial`` commits the patches that its mutation fields kept, inside the gate. A call with
    /// ``BoardAccess/snapshot`` commits nothing, and holds no gate. The call loads the related boards that it asks
    /// for. A related board that cannot be read gives one warning in the response (divergence.md Q7). A related board
    /// of the old Rust kanban that the call names stops the call with `INCOMPATIBLE_BOARD`, and one that only the list
    /// of `Query.boards` reaches gives one warning (divergence.md Q6).
    ///
    /// - Parameters:
    ///   - run: The board of the working directory, the gates that the call holds, how it reads the board, and the
    ///     write actor of the call.
    ///   - lastRun: Gets the warnings collector of each run when the run starts, so that it holds the collector of the
    ///     last run when the call fails as a whole.
    ///   - call: Runs the document against the context of one run, and gives the response.
    /// - Returns: The response of the run that committed, or of the run that kept no patch.
    /// - Throws: The error of `board`. ``GateShortfall`` when the call does not hold the gate of a board that it
    ///   commits. A ``BoardKeyError``, a ``FolderWatchError``, or an ``EventLogError`` when a board cannot load or a
    ///   commit cannot write. A ``KanbanError`` of the commit, for example ``KanbanError/boardBusy(attempts:)``.
    ///   ``QueryWrote`` when a run on a snapshot kept a patch.
    private func runCall<Response: Sendable>(
        _ run: SchemaRun,
        recordingWarningsIn lastRun: LastRunWarnings,
        _ call: @Sendable (KanbanContext) async throws -> Response
    ) async throws -> Response {
        let engine = try run.board.get()
        let actor = try run.actor.get()
        if run.access == .serial, !run.held.holds(engine) {
            throw GateShortfall(engines: [engine])
        }
        await observer?.callDidStart()
        defer { observer?.callDidFinish() }
        switch run.access {
        case .serial:
            return try await runInsideGate(run, on: engine, actingAs: actor, recordingWarningsIn: lastRun, call)
        case .snapshot:
            return try await runOnSnapshot(run, on: engine, actingAs: actor, recordingWarningsIn: lastRun, call)
        }
    }

    /// Reads what one run of a call needs from the view, so that the run needs no hop to the view.
    ///
    /// - Parameters:
    ///   - session: The session that the run reads.
    ///   - lastRun: Gets the warnings collector of each run.
    /// - Returns: The surroundings of the run.
    private func callSurroundings(
        of session: CommitSession,
        recordingWarningsIn lastRun: LastRunWarnings
    ) -> CallSurroundings {
        CallSurroundings(
            clock: host.configuration.clock,
            search: session.source.search,
            feeds: feeds,
            subfolderBoard: subfolderBoard,
            observer: observer,
            lastRun: lastRun
        )
    }

    /// What a run of a call shares between a run inside the gate and a run on a snapshot: the copy of the session that
    /// names the board of the run, the gates that the call holds, the surroundings of the run, and the loader of its
    /// related boards.
    private struct RunSetup {
        /// The copy of the session, for the directory of the board of the run.
        let copy: BoardCopy
        /// The gates that the call holds.
        let held: HeldGates
        /// What the run reads from the view.
        let surroundings: CallSurroundings
        /// Loads the related boards of a run.
        let readRelated: RelatedBoardLoad

        /// Runs the document against the store of one run, in the surroundings of the run.
        ///
        /// - Parameters:
        ///   - store: The store of the run.
        ///   - call: Runs the document against the context of the run, and gives the response.
        /// - Returns: The response of the run, and the number of its mutation fields that ran.
        func run<Response: Sendable>(
            _ store: BoardStore,
            _ call: @Sendable (KanbanContext) async throws -> Response
        ) async throws -> RunOutcome<Response> {
            try await surroundings.run(store, call)
        }
    }

    /// Builds what a run of a call needs, from the session that the run reads. Both ways to run a call (inside the
    /// gate, and on a snapshot) build their run here, so they load related boards and record warnings the same way.
    ///
    /// - Parameters:
    ///   - session: The session that the run reads.
    ///   - run: The board of the working directory, and the gates that the call holds.
    ///   - engine: The engine of the board of the working directory.
    ///   - lastRun: Gets the warnings collector of each run.
    /// - Returns: The setup of the run.
    private func runSetup(
        of session: CommitSession,
        for run: SchemaRun,
        on engine: BoardEngine,
        recordingWarningsIn lastRun: LastRunWarnings
    ) -> RunSetup {
        let held = run.held
        let copy = session.copy(at: engine.root)
        return RunSetup(
            copy: copy,
            held: held,
            surroundings: callSurroundings(of: session, recordingWarningsIn: lastRun),
            readRelated: { related, requests in
                try await self.relatedBoards(updating: related, toAnswer: requests, current: copy, holding: held)
            }
        )
    }

    /// Runs one call on a copy of the newest session of a board whose gate the call holds, and commits the patches that
    /// its mutation fields kept (plan.md §5.4). The new session goes back to the engine while the call holds the gate,
    /// also when the call fails, because a commit check can apply the changed files of a different process before the
    /// call fails.
    ///
    /// - Parameters:
    ///   - run: The board of the working directory, the gates that the call holds, how it reads the board, and the
    ///     write actor of the call.
    ///   - engine: The engine of the board of the working directory.
    ///   - actor: The write actor of the call.
    ///   - lastRun: Gets the warnings collector of each run.
    ///   - call: Runs the document against the context of one run, and gives the response.
    /// - Returns: The response of the run that committed, or of the run that kept no patch.
    /// - Throws: The errors of ``runCall(_:recordingWarningsIn:_:)``, except ``QueryWrote``.
    private func runInsideGate<Response: Sendable>(
        _ run: SchemaRun,
        on engine: BoardEngine,
        actingAs actor: SessionActor,
        recordingWarningsIn lastRun: LastRunWarnings,
        _ call: @Sendable (KanbanContext) async throws -> Response
    ) async throws -> Response {
        var session = await engine.readSessionHoldingGate()
        let setup = runSetup(of: session, for: run, on: engine, recordingWarningsIn: lastRun)
        do {
            let outcome = try await session.run(
                actingAs: actor,
                readingRelatedBoardsWith: setup.readRelated,
                storingRelatedBoardsWith: { sessions, related in
                    await self.storeRelatedBoards(
                        sessions,
                        in: related,
                        around: setup.copy.directory,
                        holding: setup.held
                    )
                },
                admittingCommitsWith: { paths in
                    try await self.admit(paths, holding: setup.held, current: engine)
                },
                checkingBeforeCommitWith: { outcome in
                    // The one check before the one commit: a cancelled document commits nothing (divergence.md §58).
                    guard !Task.isCancelled else {
                        throw KanbanError.cancelled(mutationFieldsRan: outcome.mutationFieldsRan)
                    }
                },
                { store in try await setup.run(store, call) }
            )
            await engine.replaceSession(with: session)
            return outcome.response
        } catch {
            await engine.replaceSession(with: session)
            throw error
        }
    }

    /// Runs one call on a snapshot of a board, with no gate (divergence.md §59). The snapshot is the session that the
    /// change log of the board holds, with the cursor of the log (``BoardEngine/readSession()``). The run commits
    /// nothing, and it gives nothing back to the engine: a snapshot can be older than the session of the engine.
    ///
    /// - Parameters:
    ///   - run: The board of the working directory, the gates that the call holds (none), how it reads the board, and
    ///     the write actor of the call.
    ///   - engine: The engine of the board of the working directory.
    ///   - actor: The write actor of the call.
    ///   - lastRun: Gets the warnings collector of each run.
    ///   - call: Runs the document against the context of one run, and gives the response.
    /// - Returns: The response of the run.
    /// - Throws: The errors of ``runCall(_:recordingWarningsIn:_:)``, except ``GateShortfall``.
    ///   ``QueryWrote`` when the run kept a patch.
    private func runOnSnapshot<Response: Sendable>(
        _ run: SchemaRun,
        on engine: BoardEngine,
        actingAs actor: SessionActor,
        recordingWarningsIn lastRun: LastRunWarnings,
        _ call: @Sendable (KanbanContext) async throws -> Response
    ) async throws -> Response {
        var session = await engine.readSession()
        let setup = runSetup(of: session, for: run, on: engine, recordingWarningsIn: lastRun)
        let outcome = try await session.runQuery(
            actingAs: actor,
            readingRelatedBoardsWith: setup.readRelated,
            { store in try await setup.run(store, call) }
        )
        return outcome.response
    }

    /// Checks the related boards that a run reached and that cannot be read (divergence.md Q7). A board that stops each
    /// call, for example a board of the old Rust kanban that the call names (divergence.md Q6), stops the run with its
    /// error. Else the response of the run gets one warning for each of these boards, with the code of the board, its
    /// key, its `.kanban/` directory, and the reason.
    ///
    /// - Parameters:
    ///   - store: The store of the run. Its related boards are answered for each request of the run.
    ///   - context: The context of the run, whose warnings become `extensions.warnings` of the response.
    /// - Throws: The ``UnreadableBoard/callFailure`` of the first board in the sort order of the path that has one,
    ///   for example ``KanbanError/incompatibleBoard(directory:)``.
    fileprivate static func checkUnreadableBoards(
        of store: BoardStore,
        in context: KanbanContext
    ) async throws(KanbanError) {
        let boards = await store.unreadableBoards
        if let failure = boards.lazy.compactMap(\.callFailure).first {
            throw failure
        }
        await addWarnings(for: boards, in: context)
    }

    /// Adds the warnings of the places of the boards to the response of a run (divergence.md M9): one warning for the
    /// board in a subfolder of the repo that the calls do not read, and one warning for each board ID that more than
    /// one board outside git has in the scan index that the run read.
    ///
    /// - Parameters:
    ///   - store: The store of the run. Its related boards hold the shared board IDs.
    ///   - subfolderBoard: The board in a subfolder of the repo of the view, or `nil` when there is none.
    ///   - context: The context of the run, whose warnings become `extensions.warnings` of the response.
    fileprivate static func addPlaceWarnings(
        of store: BoardStore,
        subfolderBoard: SubfolderBoard?,
        in context: KanbanContext
    ) async {
        await addWarnings(for: subfolderBoard.map { board in [board] } ?? [], in: context)
        await addWarnings(for: store.sharedBoardIDs, in: context)
    }

    /// Adds one warning to the response of a run for each old board name that a board ref or a stored link of the
    /// run used (divergence.md M9). The ref works: it reads the board that has the old name now.
    ///
    /// - Parameters:
    ///   - store: The store of the run. Its related boards hold the resolved board refs.
    ///   - context: The context of the run, whose warnings become `extensions.warnings` of the response.
    fileprivate static func addOldNameWarnings(of store: BoardStore, in context: KanbanContext) async {
        await addWarnings(for: store.oldBoardNames, in: context)
    }

    /// Adds one warning to the response of a run for each fact about a board, in the order of the facts. Each fact
    /// gives its own text and its own code.
    ///
    /// - Parameters:
    ///   - facts: The facts, for example the old board names of the run.
    ///   - context: The context of the run, whose warnings become `extensions.warnings` of the response.
    private static func addWarnings<Fact: BoardWarning>(
        for facts: some Sequence<Fact>,
        in context: KanbanContext
    ) async {
        await context.warnings.add(contentsOf: facts.map(\.responseWarning))
    }

    /// Checks that a call holds the gate of each board of a commit attempt (divergence.md §16, locks across boards),
    /// and that the folder of each of these boards is still at its path (divergence.md §16, Gap 6). Thus an engine
    /// whose folder moved away never reads or writes the files of a new repo at its path.
    ///
    /// - Parameters:
    ///   - paths: The canonical paths of the repo directories of the boards of the commit.
    ///   - held: The gates that the call holds.
    ///   - current: The engine of the board of the working directory.
    /// - Throws: ``MovedBoards`` with the root directory of each board whose folder moved away from it.
    ///   ``GateShortfall`` with the engines whose gates the call does not hold.
    private func admit(_ paths: Set<String>, holding held: HeldGates, current: BoardEngine) throws {
        let engines = paths.sorted().compactMap { (path: String) -> BoardEngine? in
            guard let engine = path == current.canonicalRoot ? current : relatedBoards[path] else {
                assertionFailure("A commit names the board at \(path), and the view did not load it")
                Log.kanban.error("A commit names a board that the view did not load", metadata: ["path": "\(path)"])
                return nil
            }
            return engine
        }
        let moved = engines.filter { engine in !engine.isAtRoot }
        guard moved.isEmpty else {
            throw MovedBoards(roots: moved.map(\.root))
        }
        let missing = engines.filter { engine in !held.holds(engine) }
        guard missing.isEmpty else {
            throw GateShortfall(engines: missing)
        }
    }

    // MARK: - Change feed

    /// Runs one operation inside the serial gates, and then sends the changes of the boards of the gates to each
    /// session view of the process (plan.md §6.7). The changes go out also when the operation throws, because a
    /// commit check can apply the changes of a different process before the call fails.
    ///
    /// When the operation completes and a tool context is given, the same changes also give the agent plan of each
    /// board whose tasks changed (plan.md §7.3). The view decides from the result of the operation: an operation that
    /// throws, and an operation whose commit fails (``CallResult/failed(_:)``, for example `BOARD_BUSY`), post no
    /// plan, because the call wrote nothing.
    ///
    /// - Parameters:
    ///   - held: The gates that the operation holds. Only these boards can change in the operation.
    ///   - context: The context of the tool call that gets the plans, or `nil` for no post.
    ///   - operation: The operation.
    /// - Returns: The value of the result of the operation.
    /// - Throws: The error of the operation.
    private func publishingChanges<Value: Sendable>(
        of held: HeldGates,
        postingPlansTo context: ToolContext?,
        _ operation: @Sendable () async throws -> CallResult<Value>
    ) async throws -> Value {
        let result: CallResult<Value>
        do {
            result = try await operation()
        } catch {
            await logLiveChanges(of: held)
            throw error
        }
        let changed = await logLiveChanges(of: held)
        if case .completed = result {
            await context?.postAgentPlans(of: changed)
        }
        return result.value
    }

    /// Takes the changes of the live graph of each board whose gate an operation holds, sends them to each session
    /// view of the process, which puts them into the change log of each board, and then records for each of these
    /// boards that its log holds them (``BoardEngine/finishLogging()``). Until then, a read of one of these boards that
    /// does not hold its gate gives the board from before the operation.
    ///
    /// - Parameter held: The gates that the operation holds.
    /// - Returns: The changes of each board that changed, by the canonical path of its repo directory.
    @discardableResult
    private func logLiveChanges(of held: HeldGates) async -> [String: BoardChanges] {
        let taken = await held.engines.concurrentMap { engine in
            await engine.takeLiveChanges().map { changes in (engine.canonicalRoot, changes) }
        }
        let changed = Dictionary(taken.compactMap { entry in entry }, uniquingKeysWith: { _, later in later })
        await host.publish(changed)
        for engine in held.engines {
            await engine.finishLogging()
        }
        return changed
    }

    /// The number of change rounds that the view ran: each call of ``publish(_:skipping:)`` that made the changes of
    /// the boards of the view. A test reads it to prove that a write runs no round in a view that did not load the
    /// written board.
    private(set) var changeRoundCount = 0

    /// Puts the changes of some boards into the change log of each board that the view loaded and that no view before
    /// it logged in this round (plan.md §6.7, KANBAN-7). The host calls it after each operation of each session and
    /// after each batch of a file watcher, inside the serial gate of each board that changed.
    ///
    /// Before it makes the changes, the view loads each board that a `dependsOn` edge of its board reaches, and each
    /// board of an assignee that is an actor of a different board (divergence.md Q21), so that the derived fields read
    /// the tasks and the actors of those boards. A related board that cannot load, also a board of the old Rust
    /// kanban, does not stop the changes (divergence.md Q7, X12): the derived fields read no task of that board, and
    /// the changes of the boards that load go into their logs. Only a cancel of the task is recorded with swift-log,
    /// and the view then logs no change.
    ///
    /// A view that loaded no board at a path of `changed` runs no round: no board of the view changed, so the round
    /// gives no change, and the derived fields of its boards read only the boards that it loaded. The check reads only
    /// memory, with no call of the file system, so a write in a host with many boards and views costs a round only in
    /// the views of the written board. The view tells that it logged each engine that it loaded, the same as a round
    /// with no change, so that the host does not start a new change log for them.
    ///
    /// In a round, the view first follows each board whose folder moved away from its path (divergence.md §16, Gap 6),
    /// so that a subscriber from before a new repo replaced its repo gets the changes of the new repo. The new repo has
    /// the same path, so its first write runs a round in the view.
    ///
    /// - Parameters:
    ///   - changed: The changes of each board that changed, by the canonical path of its repo directory.
    ///   - logged: The identities of the engines whose changes a view before this one logged in this round.
    /// - Returns: The identities of the engines whose changes this view logged: each engine that it loaded and that
    ///   `logged` does not hold. No identity when the view did not find its board or could not make the changes.
    func publish(_ changed: [String: BoardChanges], skipping logged: Set<FolderIdentity>) async -> Set<FolderIdentity> {
        operationDidStart(reopening: false)
        await observer?.changeRoundDidStart()
        let loggedNow = await logRound(of: changed, skipping: logged)
        await operationDidFinish()
        return loggedNow
    }

    /// Makes the changes of one round of ``publish(_:skipping:)`` and puts them into the change logs.
    ///
    /// - Parameters:
    ///   - changed: The changes of each board that changed, by the canonical path of its repo directory.
    ///   - logged: The identities of the engines whose changes a view before this one logged in this round.
    /// - Returns: The identities of the engines whose changes this view logged.
    private func logRound(
        of changed: [String: BoardChanges],
        skipping logged: Set<FolderIdentity>
    ) async -> Set<FolderIdentity> {
        guard !changed.isEmpty, case .resolved(let unrouted, _) = boardState else {
            return []
        }
        let loaded = loadedEngines(current: unrouted)
        guard loaded.keys.contains(where: { path in changed[path] != nil }) else {
            return Set(loaded.values.map(\.identity)).subtracting(logged)
        }
        do {
            try await followMovedBoards()
        } catch {
            return []
        }
        guard case .resolved(let current, _) = boardState else {
            return []
        }
        changeRoundCount += 1
        let currentSession = await current.session
        let copy = currentSession.copy(at: current.root)
        let related: RelatedBoards
        do {
            let requests = RelatedBoards.loadable.crossBoardRequests(
                of: currentSession.live.graph,
                inBoard: copy.key.description
            )
            related = try await relatedBoards(
                updating: .loadable,
                toAnswer: requests,
                current: copy,
                holding: gatesOfRelatedBoards(changedIn: changed)
            )
        } catch {
            Log.kanban.error(
                "The change feed stopped while it read the boards of the dependencies; the changes are not logged",
                metadata: ["error": "\(error)"]
            )
            return []
        }
        let engines = loadedEngines(current: current).filter { _, engine in !logged.contains(engine.identity) }
        let sessions = await loadedSessions(current: current)
        let currentPath = copy.directory.canonicalPath
        let round = ChangeRound(
            of: changesOfLoadedEngines(in: changed, amongBoards: sessions, current: current),
            amongBoards: sessions,
            currentPath: currentPath,
            reading: related
        )
        for (path, engine) in engines.sorted(by: { lhs, rhs in lhs.key < rhs.key }) {
            guard let session = sessions[path] else {
                assertionFailure("The view holds the engine of the board at \(path), and has no session of it")
                Log.kanban.error("The view holds a board with no session", metadata: ["path": "\(path)"])
                continue
            }
            await engine.log(
                round.changes(of: session, atPath: path),
                readingNodesOf: round.view(of: session),
                resolvingIn: eventBoard(
                    of: session,
                    reading: eventRelatedBoards(ofBoardAt: path, in: round, current: copy, atPath: currentPath)
                )
            )
        }
        return Set(engines.values.map(\.identity))
    }

    /// The gates of the related boards of the view that changed in a round. The caller of
    /// ``publish(_:skipping:)`` holds them, so the round reads the newest session of these boards.
    ///
    /// - Parameter changed: The changes of each board that changed, by the canonical path of its repo directory.
    /// - Returns: The gates.
    private func gatesOfRelatedBoards(changedIn changed: [String: BoardChanges]) -> HeldGates {
        HeldGates(of: relatedBoards.compactMap { path, engine in
            changed[path]?.identity == engine.identity ? engine : nil
        })
    }

    /// The engine of each board that the view loaded: the board of the working directory and each related board, by
    /// the canonical path of its repo directory.
    ///
    /// - Parameter current: The engine of the board of the working directory.
    /// - Returns: The engines.
    private func loadedEngines(current: BoardEngine) -> [String: BoardEngine] {
        var engines = relatedBoards
        engines[current.canonicalRoot] = current
        return engines
    }

    /// Keeps the changes of each board that the view loaded, and only when the engine that the view holds for the path
    /// made them. When a new repo replaced the repo at a path, the engine of the old repo keeps that path, and its
    /// changes are not changes of the board of the view (divergence.md §16).
    ///
    /// - Parameters:
    ///   - changed: The changes of each board that changed, by the canonical path of its repo directory.
    ///   - sessions: The session of each board that the view loaded, by the canonical path of its repo directory.
    ///   - current: The engine of the board of the working directory.
    /// - Returns: The changes that the view sends to its subscribers.
    private func changesOfLoadedEngines(
        in changed: [String: BoardChanges],
        amongBoards sessions: [String: CommitSession],
        current: BoardEngine
    ) -> [String: BoardChanges] {
        let identities = loadedEngines(current: current).mapValues(\.identity)
        return changed.filter { path, changes in
            sessions[path] != nil && identities[path] == changes.identity
        }
    }

    /// The newest session of each board that the view loaded: the board of the working directory and each related
    /// board, by the canonical path of its repo directory. The changes of a round read the sessions after the round,
    /// also of the boards whose changes are not in their change logs yet.
    ///
    /// - Parameter current: The engine of the board of the working directory.
    /// - Returns: The sessions.
    private func loadedSessions(current: BoardEngine) async -> [String: CommitSession] {
        await loadedEngines(current: current).concurrentMapValues { engine in await engine.session }
    }

    /// Gives the session of each related board that the view loaded for the read of a run, by the canonical path of
    /// its repo directory, each with the cursor of the change log of its board at the same point (KANBAN-7). A board
    /// whose gate the run holds gives its newest session (``BoardEngine/readSessionHoldingGate()``). Each other board
    /// gives the session that its change log holds (``BoardEngine/readSession()``).
    ///
    /// - Parameter held: The gates that the run holds.
    /// - Returns: The sessions.
    private func relatedSessions(holding held: HeldGates) async -> [String: CommitSession] {
        await relatedBoards.concurrentMapValues { engine in
            held.holds(engine) ? await engine.readSessionHoldingGate() : await engine.readSession()
        }
    }

    /// Gives the other boards that the resolvers of the events of a board read: the boards after the operation, as
    /// that board sees them. For a related board, the related board is the current board of the value, and the
    /// current board of the view is a related board (plan.md §6.7). Thus each key reads the board that it names.
    ///
    /// - Parameters:
    ///   - path: The canonical path of the repo directory of the board of the events.
    ///   - round: The changes of the operation.
    ///   - current: The copy of the current board: the top folder of its worktree and its current key.
    ///   - currentPath: The canonical path of the directory of `current`. The caller calculates it one time for all the
    ///     boards of a round, because each calculation is a call of the file system.
    /// - Returns: The other boards.
    private func eventRelatedBoards(
        ofBoardAt path: String,
        in round: ChangeRound,
        current: BoardCopy,
        atPath currentPath: String
    ) -> RelatedBoards {
        guard path != currentPath else {
            return round.after
        }
        return round.after.centered(onBoardAt: path, movingCurrentTo: current)
    }

    /// Gives the board that the resolvers of the events of a board read.
    ///
    /// - Parameters:
    ///   - session: The session of the board.
    ///   - related: The other boards as the reads see them after the operation.
    /// - Returns: The board.
    private func eventBoard(of session: CommitSession, reading related: RelatedBoards) -> EventBoard {
        EventBoard(
            work: session.makeWorkingCopy(
                stampedBy: EventStamp(
                    actingAs: sessionActor.ref,
                    mintingFrom: host.configuration.ids,
                    after: session.live.largestEventID
                )
            ),
            key: session.key.description,
            source: session.source,
            related: related
        )
    }

    // MARK: - Related boards

    /// Loads the related boards that a run of a call asks for, and gives the related boards of the next run (plan.md
    /// §6.6). The loop also loads each board that a cross-board dependency or assignee of a loaded board names, so
    /// that the readiness of a task of a related board reads its own dependencies, and its assignees read their own
    /// boards. The result holds each related board that the view loaded, also when the run asks for no board, because
    /// `undoChange` and `redoChange` with no `txn` search the loaded boards (plan.md §6.5, scope).
    ///
    /// Each round of the loop answers its open requests at the same time (divergence.md §16, L5). Each load goes
    /// through the table of the host, so two requests for the same board wait for one load.
    ///
    /// - Parameters:
    ///   - related: The related boards of the run.
    ///   - requests: The requests of the run.
    ///   - current: The copy of the current board: the top folder of its worktree and its current key.
    ///   - held: The gates that the run holds. Each loaded related board is read as
    ///     ``relatedSessions(holding:)`` tells.
    /// - Returns: The related boards with an answer for each request, and with each loaded related board. A board that
    ///   cannot load is ``BoardResolution/unreadable(_:)`` (divergence.md Q7).
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during a scan or a load.
    private func relatedBoards(
        updating related: RelatedBoards,
        toAnswer requests: Set<BoardRequest>,
        current: BoardCopy,
        holding held: HeldGates
    ) async throws -> RelatedBoards {
        var updated = await withLoadedBoards(for: related, around: current.directory, holding: held)
        var pending = requests.union(updated.loadedCrossBoardRequests)
        while !pending.isEmpty {
            let open = pending.filter { request in !updated.satisfies([request]) }
            let answers = try await Array(open).concurrentMap { request in
                try await self.answer(request, current: current)
            }
            let answered = answers.reduce(into: updated) { related, answer in answer.record(in: &related) }
            updated = await withLoadedBoards(for: answered, around: current.directory, holding: held)
            pending = updated.loadedCrossBoardRequests.filter { request in !updated.satisfies([request]) }
        }
        if requests.contains(where: \.readsScanIndex), let index = await host.scanIndex(around: current.directory) {
            updated.record(sharedBoardIDs: SharedBoardID.shared(among: index.copies))
        }
        return updated
    }

    /// Stores the sessions of the related boards after a commit attempt of a call (plan.md §5.4 step 5, §6.6), and
    /// gives the related boards of the next run. The call holds the gate of each of these boards.
    ///
    /// After a commit, the session holds the new live graph and the new file signatures, so that the file watcher of
    /// the board finds no change for the write of this process. After a changed log, the session holds the changed
    /// files, so that the next run reads them.
    ///
    /// - Parameters:
    ///   - sessions: The session of each related board that the call changed, by the canonical path of its repo
    ///     directory.
    ///   - related: The related boards of the run.
    ///   - root: The top folder of the worktree of the current board.
    ///   - held: The gates that the call holds. Each loaded related board is read as
    ///     ``relatedSessions(holding:)`` tells.
    /// - Returns: The related boards with the stored sessions.
    private func storeRelatedBoards(
        _ sessions: [String: CommitSession],
        in related: RelatedBoards,
        around root: URL,
        holding held: HeldGates
    ) async -> RelatedBoards {
        for (path, session) in sessions {
            guard let engine = relatedBoards[path] else {
                assertionFailure("A call changed the related board at \(path), and the view did not load it")
                Log.kanban.error(
                    "A call changed a related board that the view did not load",
                    metadata: ["path": "\(path)"]
                )
                continue
            }
            await engine.replaceSession(with: session)
            await session.updateSearch()
        }
        return await withLoadedBoards(for: related, around: root, holding: held)
    }

    /// Gives the related boards of a run with the session of each loaded related board and the places of the scan.
    ///
    /// - Parameters:
    ///   - related: The related boards of the run.
    ///   - root: The top folder of the worktree of the current board.
    ///   - held: The gates that the run holds. Each loaded related board is read as ``relatedSessions(holding:)``
    ///     tells.
    /// - Returns: The related boards with the loaded boards.
    private func withLoadedBoards(
        for related: RelatedBoards,
        around root: URL,
        holding held: HeldGates
    ) async -> RelatedBoards {
        var updated = related
        updated.install(boards: await relatedSessions(holding: held), searchRoots: locator.places(around: root))
        return updated
    }

    /// Answers one request: resolves the board ref or scans for the list, and loads each board that the answer
    /// names.
    ///
    /// - Parameters:
    ///   - request: The request.
    ///   - current: The copy of the current board: the top folder of its worktree and its current key.
    /// - Returns: The answer, for the related boards of the next run.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the scan or a load.
    private func answer(_ request: BoardRequest, current: BoardCopy) async throws -> BoardAnswer {
        switch request {
        case .board(let reference):
            .board(reference, try await loadBoard(named: reference, current: current))
        case .allCopies:
            .listing(try await loadEachCopy(around: current.directory))
        case .loadedCopies(let key):
            .loadedCopies(key, try await loadedCopies(withKey: key))
        }
    }

    /// Gives each copy with a key that the table of the host has loaded, and records each one as a board of this view
    /// (plan.md §6.5, many boards; divergence.md X5). The list has no load of a board that the host did not load.
    ///
    /// - Parameter key: The key, with the host in lowercase.
    /// - Returns: The copies: ``BoardResolution/current`` for the board of the working directory, else the copy at the
    ///   root directory of its engine. A board that cannot load is ``BoardResolution/unreadable(_:)``.
    /// - Throws: `CancellationError` when a load fails and the task is cancelled.
    private func loadedCopies(withKey key: String) async throws -> [BoardResolution] {
        try await host.loadedCopies(withKey: key).concurrentMap { copy in
            try await self.loadRelatedBoard(copy)
        }
    }

    /// Finds the board that a board ref names, and loads it when it is a related board.
    ///
    /// - Parameters:
    ///   - reference: The board ref.
    ///   - current: The copy of the current board: the top folder of its worktree and its current key.
    /// - Returns: The board. A board that cannot load is ``BoardResolution/unreadable(_:)``.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the scan or the load.
    private func loadBoard(named reference: String, current: BoardCopy) async throws -> BoardResolution {
        let resolution = try await resolution(of: reference, current: current)
        guard case .copy(let copy) = resolution else {
            return resolution ?? .notFound
        }
        return try await loadRelatedBoard(copy)
    }

    /// Finds the board that a board ref names in the index of the scan of the host (plan.md §6.6, index life, board
    /// refs). The first call scans. A path to a folder that the index does not have gives the board at the top folder
    /// of the worktree of that folder, with no scan (divergence.md §16). The host keeps what git told about that folder
    /// in memory, so that a later call with the same path ref runs no `git` while a view uses the folder, and a later
    /// ref with the key of its board resolves to it, also after each view let go of the folder
    /// (``KanbanHost/pathCopy(namedBy:usedBy:)``, divergence.md §16, Gap 1; divergence.md X4). A later call whose ref
    /// names no copy of the index
    /// and no folder scans again only when a file watcher of a scan place saw a change since the last scan
    /// (divergence.md §16, Gap 1). A key that no copy of the current index has then gives the first board with that
    /// key that a call reached by a path. Else the ref is not found, with no scan and no `git`.
    ///
    /// - Parameters:
    ///   - reference: The board ref.
    ///   - current: The copy of the current board: the top folder of its worktree and its current key.
    /// - Returns: The board (for a path to a folder outside git, the board outside git of that folder), or `nil` when
    ///   no copy of the index, no folder, and no board that a call reached by a path has the ref.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the scan or during a
    ///   read of git for a folder. Each other ``BoardKeyError`` of the read of the top folder of a folder.
    private func resolution(
        of reference: String,
        current: BoardCopy
    ) async throws(BoardKeyError) -> BoardResolution? {
        let resolve = { (index: BoardIndex) in
            index.resolution(of: reference, currentRoot: current.directory, currentNames: current.names)
        }
        if let index = await host.scanIndex(around: current.directory), let found = resolve(index) {
            return found
        }
        if let folder = BoardLocator.folder(namedBy: reference, currentRoot: current.directory),
            let found = try await host.board(ofFolderAt: folder, usedBy: holds.useOwner)
                .resolution(currentRoot: current.directory)
        {
            return found
        }
        if let found = resolve(try await host.currentScanIndex(around: current.directory)) {
            return found
        }
        return try await host.pathCopy(namedBy: reference, usedBy: holds.useOwner).map { copy in
            BoardResolution(of: copy, currentRoot: current.directory)
        }
    }

    /// Gives the copies of `Query.boards` from the current scan index of the host, and loads each copy that is not the
    /// current repo. The host scans only when the index is not current (divergence.md §16, Gap 1). The copies load at
    /// the same time (divergence.md §16, L5).
    ///
    /// - Parameter root: The top folder of the worktree of the current board.
    /// - Returns: The copies, in scan order. A copy whose board cannot load is ``BoardResolution/unreadable(_:)``.
    /// - Throws: ``BoardKeyError/cancelled`` when the task is cancelled during the scan or a load.
    private func loadEachCopy(around root: URL) async throws -> [ListedCopy] {
        let index = try await host.currentScanIndex(around: root)
        return try await index.copies.concurrentMap { copy in
            try await self.listedCopy(of: copy, currentRoot: root)
        }
    }

    /// Gives one copy of the list of `Query.boards`, and loads the copy when it is not the current repo.
    ///
    /// A copy of the old Rust kanban does not stop the call (divergence.md Q6): the load stops at the check of its
    /// `.kanban/` directory before it reads a file, and the list leaves out the copy with an `INCOMPATIBLE_BOARD`
    /// warning. A call that also names the board still stops with `INCOMPATIBLE_BOARD`.
    ///
    /// - Parameters:
    ///   - copy: The copy that the scan found.
    ///   - root: The top folder of the worktree of the current board.
    /// - Returns: The copy in the list. A copy whose board cannot load is ``BoardResolution/unreadable(_:)``.
    /// - Throws: `CancellationError` when the load fails and the task is cancelled.
    private func listedCopy(of copy: BoardCopy, currentRoot root: URL) async throws -> ListedCopy {
        let resolution = BoardResolution(of: copy, currentRoot: root)
        guard case .copy(let related) = resolution else {
            return ListedCopy(board: resolution, isEnabled: copy.isEnabled)
        }
        return ListedCopy(board: try await loadRelatedBoard(related).listed, isEnabled: copy.isEnabled)
    }

    /// Gets the engine of a related board from the host, which loads the board when no session loaded it yet, and
    /// records it as a board of this view.
    ///
    /// The host finds the engine by the identity of the folder. Thus a copy that is the board of the working directory
    /// by a different path gives ``BoardResolution/current``, and a copy whose engine has a different path text gives
    /// the copy at the path of the engine.
    ///
    /// A board that cannot load, for example a log file with no read permission, is
    /// ``BoardResolution/unreadable(_:)`` (divergence.md Q7): a call continues with a warning that names it, and the
    /// change feed continues without it. A board of the old Rust kanban keeps its error as the
    /// ``UnreadableBoard/callFailure``, so it still stops each call that names it with `INCOMPATIBLE_BOARD`
    /// (divergence.md Q6). The list of `Query.boards` changes that error to a warning (``BoardResolution/listed``).
    ///
    /// - Parameter copy: The copy of the related repo.
    /// - Returns: The board: the copy at the root directory of its engine, ``BoardResolution/current``, or
    ///   ``BoardResolution/unreadable(_:)`` when the board cannot load.
    /// - Throws: `CancellationError` when the load fails and the task is cancelled. ``KanbanHostClosedError`` when the
    ///   host closed: then the call stops, and writes nothing.
    private func loadRelatedBoard(_ copy: BoardCopy) async throws -> BoardResolution {
        let held: HeldEngine
        do {
            held = try await host.relatedEngine(ofBoardAt: copy.directory, knownKey: copy.key, usedBy: holds.useOwner)
        } catch let closed as KanbanHostClosedError {
            throw closed
        } catch {
            // A cancelled call does not record the board as unreadable: it stops here.
            try Task.checkCancellation()
            let board = UnreadableBoard(
                copy: copy,
                reason: String(describing: error),
                effect: KanbanError(callFailure: error).map(UnreadableBoard.Effect.callFailure) ?? .warning
            )
            return .unreadable(board)
        }
        let engine = held.engine
        if case .resolved(let current, _) = boardState, current.identity == engine.identity {
            await host.release(held.hold)
            return .current
        }
        await record(held)
        return .copy(BoardCopy(directory: engine.root, key: copy.key, isEnabled: copy.isEnabled, names: copy.names))
    }

    /// Records the engine of a related board as the board of its path, with the hold of the view on it. A path has one
    /// engine and one hold in the view. When a new repo replaced the repo at the path, the engine has a new identity:
    /// it replaces the old engine, the subscribers of the view on the old board move to the feed of the new board
    /// (divergence.md §16), and the view releases the hold of the old engine. The same engine again changes nothing,
    /// and the view releases the new hold, because it holds the engine already.
    ///
    /// - Parameter held: The engine of the related board and the new hold of the view on it.
    private func record(_ held: HeldEngine) async {
        let engine = held.engine
        let path = engine.canonicalRoot
        guard let old = relatedBoards[path] else {
            relatedBoards[path] = engine
            holds.related[path] = held.hold
            feeds.add(engine.feed, forBoardAt: path)
            return
        }
        guard old.identity != engine.identity else {
            await host.release(held.hold)
            return
        }
        relatedBoards[path] = engine
        let oldHold = holds.related.updateValue(held.hold, forKey: path)
        await feeds.replace(engine.feed, forBoardAt: path)
        if let oldHold {
            await host.release(oldHold)
        }
    }
}

// MARK: - Holds

/// The holds of a ``KanbanGraph`` on the engines of the host (card ^r5v2k7m), for one period: from a new view, or from
/// a release of its holds, until the next release.
private struct ViewHolds {
    /// The identity of the view as a user of the folders of its host in this period (card ^xgnsy06): of each folder
    /// that a ref of a call of the view named, and of each board that could not load for a call of the view.
    let useOwner = ViewUseOwner()

    /// The hold of the board of the working directory, or `nil` while the view has no board.
    var current: EngineHold?

    /// The hold of each related board, by the canonical path of its repo directory.
    var related: [String: EngineHold] = [:]

    /// Each hold.
    var all: [EngineHold] {
        Array(related.values) + (current.map { hold in [hold] } ?? [])
    }
}

// MARK: - Board state

/// The board of the working directory of a ``KanbanGraph``.
private enum ViewBoardState {
    /// No call and no preparation found the board yet.
    case unresolved

    /// The view found the engine of the board, and the board in a subfolder of the repo that the calls do not read,
    /// or `nil` when there is none (divergence.md M9).
    case resolved(BoardEngine, subfolderBoard: SubfolderBoard?)
}

// MARK: - Related board answers

/// The answer to one ``BoardRequest`` of a run. The view answers the requests of a round at the same time, and then
/// records each answer in the related boards of the next run.
private enum BoardAnswer: Sendable {
    /// The board that a board ref names, by the ref as the call wrote it.
    case board(String, BoardResolution)

    /// The list of `Query.boards`, in scan order.
    case listing([ListedCopy])

    /// The copies with a key that the table of the host has loaded, by the key.
    case loadedCopies(String, [BoardResolution])

    /// Records the answer in the related boards of a run.
    ///
    /// - Parameter related: The related boards that get the answer.
    func record(in related: inout RelatedBoards) {
        switch self {
        case .board(let reference, let resolution):
            related.record(resolution, forBoard: reference)
        case .listing(let copies):
            related.record(listing: copies)
        case .loadedCopies(let key, let copies):
            related.record(loadedCopies: copies, ofKey: key)
        }
    }
}

extension Array where Element: Sendable {
    /// Runs an operation on each element at the same time, and gives the results in the order of the elements.
    /// Each operation runs to its end, also when the operation of a different element throws.
    ///
    /// - Parameter transform: The operation.
    /// - Returns: The result of the operation for each element, in the order of the elements.
    /// - Throws: The error of the first element, in the order of the elements, whose operation throws. An operation
    ///   that cannot throw makes this call one that cannot throw.
    fileprivate func concurrentMap<Value: Sendable, Failure: Error>(
        _ transform: @escaping @Sendable (Element) async throws(Failure) -> Value
    ) async throws(Failure) -> [Value] {
        let results = await withTaskGroup(of: (position: Int, result: Result<Value, Failure>).self) { group in
            for (position, element) in enumerated() {
                group.addTask {
                    do throws(Failure) {
                        return (position, .success(try await transform(element)))
                    } catch {
                        return (position, .failure(error))
                    }
                }
            }
            return await group.reduce(into: []) { results, entry in results.append(entry) }
        }
        return try results.sorted { lhs, rhs in lhs.position < rhs.position }
            .map { entry throws(Failure) in try entry.result.get() }
    }
}

extension Dictionary where Key: Sendable, Value: Sendable {
    /// Runs an operation on each value at the same time, and gives the results under the keys of their values.
    ///
    /// - Parameter transform: The operation.
    /// - Returns: The result of the operation for each value, under the key of the value.
    fileprivate func concurrentMapValues<NewValue: Sendable>(
        _ transform: @escaping @Sendable (Value) async -> NewValue
    ) async -> [Key: NewValue] {
        let results = await Array(self).concurrentMap { key, value in (key, await transform(value)) }
        return [Key: NewValue](uniqueKeysWithValues: results)
    }
}

// MARK: - Schema run

/// How a call reads the boards (divergence.md §59).
private enum BoardAccess: Sendable {
    /// The call holds the serial gate of each board that it can write, reads the newest session of these boards, and
    /// commits its patches. Each mutation, each subscription start, and each document that is not a selected query.
    case serial

    /// The call holds no gate. It reads the session that the change log of each board holds, with the cursor of the
    /// log, and it commits nothing. A document whose selected operation is a query.
    case snapshot
}

/// The inputs of one run of the public schema: the board of the working directory, the gates that the call holds, how
/// it reads the board, and the write actor of the call.
private struct SchemaRun: Sendable {
    /// The board of the working directory, or the error that stops each call.
    let board: Result<BoardEngine, any Error>

    /// The gates that the call holds. A call with ``BoardAccess/snapshot`` holds none.
    let held: HeldGates

    /// How the call reads the board.
    let access: BoardAccess

    /// The write actor of the call, or the error of a person whose id gives no actor ref (divergence.md §26).
    let actor: Result<SessionActor, KanbanError>
}

/// The response of one run of a call, and the number of its mutation fields that ran. A cancel that comes before the
/// commit answers with the count, and writes nothing (divergence.md §58).
private struct RunOutcome<Response: Sendable>: Sendable {
    /// The response of the run.
    let response: Response

    /// The number of mutation fields of the run that ran (``CallCancellation/mutationFieldsRan``).
    let mutationFieldsRan: Int
}

/// What one run of a call reads from its view, before the run starts: it makes the context of the run from the store
/// of the run. A run reads the view only through this value, so the work of the run needs no hop to the view.
private struct CallSurroundings: Sendable {
    /// The clock of the host.
    let clock: @Sendable () -> DateTime

    /// The ranked search of the board of the run.
    let search: TaskSearch

    /// The change feed of each board that the view loaded.
    let feeds: SessionFeeds

    /// The board in a subfolder of the repo of the view, or `nil`.
    let subfolderBoard: SubfolderBoard?

    /// Gets the cancellation points of the run, or `nil`.
    let observer: (any KanbanCallObserver)?

    /// Gets the warnings collector of each run.
    let lastRun: LastRunWarnings

    /// Runs the call of one run against its store: it makes the context of the run, adds the warnings of the board
    /// places, and binds the cancellation points of the run.
    ///
    /// - Parameters:
    ///   - store: The store of the run.
    ///   - call: Runs the document against the context of the run, and gives the response.
    /// - Returns: The response, and the number of mutation fields of the run that ran.
    /// - Throws: The error of the unreadable boards check, or of the call.
    func run<Response: Sendable>(
        _ store: BoardStore,
        _ call: @Sendable (KanbanContext) async throws -> Response
    ) async throws -> RunOutcome<Response> {
        let context = KanbanContext(store: store, clock: clock, search: search, feed: feeds)
        await lastRun.record(context.warnings)
        try await KanbanGraph.checkUnreadableBoards(of: store, in: context)
        await KanbanGraph.addPlaceWarnings(of: store, subfolderBoard: subfolderBoard, in: context)
        await KanbanGraph.addOldNameWarnings(of: store, in: context)
        let cancellation = CallCancellation(reportingTo: observer)
        let response = try await CallCancellation.$current.withValue(cancellation) {
            try await call(context)
        }
        return RunOutcome(response: response, mutationFieldsRan: cancellation.mutationFieldsRan)
    }
}

// MARK: - Call result

/// The result of one operation of a ``KanbanGraph`` inside the serial gates: a call or the start of a subscription.
/// The result tells the agent plan if the operation wrote its changes (plan.md §7.3).
private enum CallResult<Value: Sendable>: Sendable {
    /// The operation committed its patches, or it kept no patch.
    case completed(Value)

    /// A ``KanbanError`` of the run or of the commit failed the call as a whole, for example `BOARD_BUSY`. The call
    /// wrote nothing. The value holds the error response.
    case failed(Value)

    /// The value of the operation: its output, or the error response of a failed call.
    var value: Value {
        switch self {
        case .completed(let value), .failed(let value):
            value
        }
    }
}

// MARK: - Warnings of the last run

/// The warnings collector of the last run of one call (plan.md §4.4).
///
/// Each run of a call gets a new ``KanbanContext``, and thus a new collector. A call that fails as a whole after its
/// runs, for example with `BOARD_BUSY`, gives an error response in place of the response of its last run. The error
/// response reads the warnings of the last run here, so that the agent sees them on this path too.
actor LastRunWarnings {
    /// The collector of the run that started last, or `nil` before the first run.
    private var collector: ResponseWarnings?

    /// Records the collector of a run that starts. It replaces the collector of the run before it.
    ///
    /// - Parameter warnings: The collector of the context of the run.
    func record(_ warnings: ResponseWarnings) {
        collector = warnings
    }

    /// The warnings of the last run, in the order that the run added them, or no warning when no run started.
    var warnings: [ResponseWarning] {
        get async {
            await collector?.list ?? []
        }
    }
}

// MARK: - Serial gate

/// Gets a call when each call of a ``KanbanGraph`` starts and ends, inside the serial gate of a mutation (a query holds
/// no gate), when a call starts before it takes that gate, when a change round of the view starts, when a close of the
/// view waits, and at each cancellation point of a run (``CallCancellation``).
///
/// A test uses it to record the order of the calls, to hold a call or a change round, to know that a call runs or
/// that a close waits, and to cancel a call at one point.
protocol KanbanCallObserver: Sendable {
    /// Tells that a call or a subscription start of the view started. It counts as an operation of the view now, and
    /// it did not take a serial gate yet.
    func callWillTakeGate()

    /// Tells that a call started. The call waits until this method returns.
    func callDidStart() async

    /// Tells that a call ended.
    func callDidFinish()

    /// Tells that a change round of the view started (``KanbanGraph/publish(_:skipping:)``). The round waits until
    /// this method returns.
    func changeRoundDidStart() async

    /// Tells that a ``KanbanGraph/close()`` of the view is about to wait for the release of the view.
    func closeWillWait()

    /// Tells that a run of a call came to a cancellation point (``CallCancellation/checkPoint(in:)``). The run reads
    /// the cancel of its task after this method returns.
    ///
    /// - Parameter function: The function that has the point.
    func reachedCancellationPoint(in function: String)

    /// Tells that a derivation of the readiness of a board came to a cancellation point that cannot throw
    /// (``CallCancellation/derivationIsCancelled()``). The derivation reads the cancel of its task after this method
    /// returns.
    func reachedDerivationPoint()
}

extension KanbanCallObserver {
    /// Does nothing. An observer that follows only the calls inside the gate does not follow their starts before it.
    func callWillTakeGate() {}

    /// Does nothing. An observer that follows only the calls does not hold a change round.
    func changeRoundDidStart() async {}

    /// Does nothing. An observer that follows only the work does not follow the waits of a close.
    func closeWillWait() {}

    /// Does nothing. An observer that follows only the work does not follow the cancellation points.
    func reachedCancellationPoint(in function: String) {}

    /// Does nothing. An observer that follows only the work does not follow the points of a derivation.
    func reachedDerivationPoint() {}
}

/// Gets a call when a file watcher of a board engine applies a batch to a live graph, inside the serial gate.
///
/// A test uses it to count the applies and to wait for a batch. A batch whose files all have their recorded
/// signatures (for example the write of this process) applies nothing and gives no call.
protocol LiveGraphObserver: Sendable {
    /// Tells that a batch changed a live graph.
    ///
    /// - Parameter paths: The node files that the apply read again, in the sort order of their refs.
    func didApply(changedPaths paths: [URL])
}

/// An async queue that runs a fixed number of operations at a time, in the order that the operations arrive.
///
/// The gate of a board engine has one slot, so it runs one operation at a time (plan.md §7.2). An actor alone does not
/// do this: it can start a second call at each `await` of the first call. The gate keeps the operations that wait in
/// a queue, and starts the next one only when a running one ends.
actor SerialGate {
    /// The number of slots of the gate of an engine: one operation at a time.
    static let serialSlots = 1

    /// The number of slots that no operation holds.
    private var freeSlots: Int

    /// The operations that wait, in the order that they arrived.
    private var waiters: [Waiter] = []

    /// The number of the last wait that a cancel can end. Each such wait gets the next number, so that a cancel ends
    /// only its own wait.
    private var lastWaitNumber = 0

    /// An operation that waits for a slot.
    private struct Waiter {
        /// The number of the wait, or `nil` for a wait that no cancel ends.
        let number: Int?

        /// Resumes the operation: `true` when it has a slot, `false` when a cancel ended its wait.
        let continuation: CheckedContinuation<Bool, Never>
    }

    /// The number of operations that wait for a slot now, whatever way they wait. A test reads it to prove that the
    /// operations of a gate wait in its queue.
    var waitingCount: Int {
        waiters.count
    }

    /// The number of operations that wait for a slot now and whose wait a cancel can end
    /// (``runUnlessCancelled(inSlot:)``). A test reads it to prove that a call waits at the gate.
    var waitingCancellableCount: Int {
        waiters.count { waiter in waiter.number != nil }
    }

    /// Makes a gate.
    ///
    /// - Parameter slots: The number of operations that can run at the same time. It must be one or more.
    init(slots: Int = serialSlots) {
        precondition(slots > 0, "A gate needs one slot or more, not \(slots)")
        freeSlots = slots
    }

    /// Runs an operation while it holds one slot of the gate. The operation starts after each earlier operation got
    /// a slot.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The result of the operation.
    /// - Throws: The error of the operation. The gate then gives the slot to the next operation.
    func run<Value: Sendable>(inSlot operation: @Sendable () async throws -> Value) async rethrows -> Value {
        await enter()
        defer { leave() }
        return try await operation()
    }

    /// Runs an operation as ``run(inSlot:)`` does, but a cancel of the task ends the wait for the slot: the operation
    /// then leaves the queue and does not run. A cancel after the operation got its slot does not stop it here.
    ///
    /// - Parameter operation: The operation.
    /// - Returns: The result of the operation.
    /// - Throws: `CancellationError` when the task is cancelled before the operation gets a slot, also when a slot is
    ///   free. The error of the operation.
    func runUnlessCancelled<Value: Sendable>(inSlot operation: @Sendable () async throws -> Value) async throws -> Value {
        try await enterUnlessCancelled()
        defer { leave() }
        return try await operation()
    }

    /// Takes one slot when a slot is free.
    ///
    /// - Returns: `true` when the caller has a slot now.
    private func takeFreeSlot() -> Bool {
        guard freeSlots > 0 else {
            return false
        }
        freeSlots -= 1
        return true
    }

    /// Takes one free slot, or waits until a running operation gives its slot.
    private func enter() async {
        guard !takeFreeSlot() else {
            return
        }
        _ = await withCheckedContinuation { continuation in
            waiters.append(Waiter(number: nil, continuation: continuation))
        }
    }

    /// Takes one free slot, or waits until a running operation gives its slot or the task is cancelled.
    ///
    /// - Throws: `CancellationError` when the task is cancelled before it has a slot.
    private func enterUnlessCancelled() async throws {
        try Task.checkCancellation()
        guard !takeFreeSlot() else {
            return
        }
        lastWaitNumber += 1
        let number = lastWaitNumber
        let hasSlot = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // The cancel can come before this point. Its handler then found no waiter, so the wait ends here.
                guard !Task.isCancelled else {
                    continuation.resume(returning: false)
                    return
                }
                waiters.append(Waiter(number: number, continuation: continuation))
            }
        } onCancel: {
            Task { await self.endWait(number) }
        }
        guard hasSlot else {
            throw CancellationError()
        }
    }

    /// Ends the wait of a cancelled operation, when it still waits.
    ///
    /// - Parameter number: The number of the wait.
    private func endWait(_ number: Int) {
        guard let index = waiters.firstIndex(where: { waiter in waiter.number == number }) else {
            return
        }
        waiters.remove(at: index).continuation.resume(returning: false)
    }

    /// Gives the slot to the next operation that waits, or marks the slot free.
    private func leave() {
        guard !waiters.isEmpty else {
            freeSlots += 1
            return
        }
        waiters.removeFirst().continuation.resume(returning: true)
    }
}
