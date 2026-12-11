// `SessionsGraph` — the `sessions` GraphQL endpoint (MT-10): the sessions of
// the server and their messages for the clients of the host, over the same
// `SessionDirectory` that the `sessions` tool reads (session.md section 11).
//
// The schema is in `SessionsGraphSchema.swift`, its mutations are in
// `SessionsGraphMutations.swift`, its page query is in
// `SessionsGraphPages.swift`, its message page query is in
// `SessionsGraphMessagePages.swift`, its search query is in
// `SessionsGraphSearch.swift`, the `SessionImportProvenance` type is in
// `SessionsGraphProvenance.swift`, its external session query, subscriptions
// and mutation are in `SessionsGraphExternal.swift`, its object types are in
// `SessionsGraphTypes.swift`, its change feed and `changes` subscription
// are in `SessionsGraphChanges.swift`, and its field marks are in
// `SessionsGraphMarks.swift`. This file holds the endpoint, its name rules,
// and the one endpoint of each directory.

import Foundation
import FoundationModelsExtras
import GraphQL
import Synchronization

/// The `sessions` GraphQL endpoint: the queries and the mutations of the
/// sessions of the server and of their messages, over one
/// ``SessionDirectory``.
///
/// The endpoint has the server scope. Its queries are flat root fields
/// (EXTRAS-9 rule 5):
///
/// - `Query.sessions(first:after:filter:)` gives one `SessionPage` of the
///   page standard of Extras: the sessions, live and recorded, that match the
///   filter, the newest first, `ListPaging.defaultSize` of them when the call
///   gives no `first`. The filter
///   is the one query text of the metadata registry. A page has no session in
///   the Trash unless the filter names `trashed` (`is:trashed`).
/// - `Query.session(id:)` gives one session, or `null`. A `Session` gives its
///   `parent`, its `startedBy`, its `children` (the subagent tree of a client)
///   and its `unreadCount`. Its `export(format:thoughts:)` gives the text
///   of its transcript from the exporter of the endpoint, and writes no file
///   (D202 (g)); with no exporter it gives `MISSING_EXPORTER`. Its
///   `messages(offset:entry:limit:thoughts:)` gives one page of the messages of
///   its transcript, with the rules of the `read session` op of the tool;
///   with no message source it gives `MISSING_MESSAGE_SOURCE`.
/// - `Query.searchSessions(query:folder:session:archived:first:after:)` gives
///   the sessions whose transcripts match a query, each with its `Session`
///   from the directory and its hits (D207 (h)). A result has no score: the
///   place of a result in its group (the preferred folder, then the others)
///   is its rank. The `folder` is
///   the folder of the tab of the client: its sessions come first, and the
///   `folder:.` token names it. With `session`, it gives each hit of that
///   session, up to `first`. With no searcher it gives `MISSING_SEARCHER`.
/// - `Query.externalSessions(source:folder:automated:first:after:)` gives one
///   page of the external sessions of the index of the host (D212): the
///   sessions of other agents, such as Claude Code or Codex, the newest
///   first, with the `indexState` of the index and the sources with no
///   access. It reads the index and never waits for the build of the index.
///   With no external session host it gives `EXTERNAL_SESSIONS_UNAVAILABLE`.
/// - `Query.externalSessionCounts(source:folder:)` gives the numbers of the
///   typed and the automated external sessions of the index, with no pages,
///   and the `indexState` of the scope (D212).
/// - `Query.inbox(sessionId:limit:)` gives the unread messages to a session,
///   the oldest first. It marks none read (D72): only the `read inbox` op of
///   the tool and the `updateMessage` mutation do.
/// - `Query.messages(sessionId:filter:first:after:)` gives the read and
///   unread messages to a session in pages, in the order of their delivery
///   numbers, and marks none read. Its `total` is null. Its cursor is a
///   keyset on the delivery number, so a read mark or a new message between
///   two pages does not break it. The keys of its filter are the names of the
///   fields of `Message`, and `read` (`is:read`, `not:read`).
/// - `Query.message(id:sessionId:)` gives one message to a session, read or
///   not read, and marks nothing. Its `isRead` is one state for the account
///   (``SessionsGraphMessage/isReadOnEachDevice(_:)``).
///
/// Its mutations (EXTRAS-9 rule 7) have the names of the tool ops, the verb
/// and the noun in camel case, and share their work and their correctives:
/// `addSession` (and `startSession`, its old name), `updateSession` for the
/// tool op `edit session`, `tagSession`, `untagSession`, the Trash
/// `trashSession`, `restoreSession` and `emptyTrash`, `forkSession`,
/// `sendMessage`,
/// `replyMessage`, `updateMessage`, which no tool op has (a mark as read is
/// only in the endpoint), and
/// `addShare`, `updateShare` and `removeShare` for the
/// tool ops `add share`, `edit share` and `remove share` (D208 (k)), each
/// with one `input`, and
/// `continueExternalSession` (D212). Each `continueExternalSession` makes a
/// new session, and gives that `Session`. `rebuildExternalSessionIndex(source:)`
/// makes the index of one source again and gives true when the new find
/// starts, with one `input`. A `Session` gives its
/// `share` from the sharer of the endpoint; with no sharer, the field and the
/// share mutations give `SHARING_UNAVAILABLE`.
/// A client acts as its user, and a call with no viewer acts as the caller
/// session. A start from a client opens a tab only on that client (section
/// 11.5, D90).
///
/// Its changes follow EXTRAS-9 rule 9: `Query.cursor` gives the cursor of
/// the newest change, and `Subscription.changes(after:)` gives each change
/// after a cursor, one `SessionChange` for each event of the directory. A
/// started session, a new root session and a fork among them, is `added`; a change of
/// its facts, its state or its inbox, its trash and its restore, is `changed`,
/// and a session that `emptyTrash` deleted is `removed`. A change
/// of its share is `changed` too: each share, update and stop that a tool op
/// or a mutation makes through the sharer of the endpoint, and each id that
/// the `shareChanges()` stream of that sharer gives. A
/// subscription gives each change, and ends with `RESYNC_REQUIRED` when the
/// endpoint cannot resume after its cursor. The endpoint keeps the newest
/// change of each session, and no count (Extras `KeyedChangeLog`).
///
/// Two more subscriptions follow the external sessions (D212):
/// `Subscription.externalSessionChanges(folder:)` gives each change of the
/// index of the host for a folder, and
/// `Subscription.externalSessionUpdates(source:id:)` gives the history of one
/// external session in batches, for a read-only view. Each stops the stream of
/// the host when the client stops the subscription.
///
/// An id argument reads a session id in any letter case, as the tool does,
/// and a text that is not a session id gives `INVALID_SESSION` with the
/// corrective of the tool. A reference that names no session gives
/// `NOT_FOUND`. Each refusal is a ``SessionsRefusal``.
///
/// There is one kind of connection: a client with a valid token has full
/// access. Thus each caller, the agent or a client, sees and changes each
/// session, through ``SessionsVisibility``, which the `sessions` tool reads
/// too.
///
/// One directory has one endpoint (EXTRAS-9 rule 1): ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` gives
/// the same instance for each call over the same directory, thus each copy of
/// ``SessionsTool``, of each session and each fork, gives the same endpoint,
/// with one change log and one cursor.
///
/// The name rewrite takes the general query verbs, for example `listSessions`
/// for `sessions`, and the aliases of ``rules``, which include the aliases
/// of the `sessions` tool (``SessionNames``).
public final class SessionsGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "sessions"

    /// The other names that a call can write for the names of the schema
    /// (D86).
    ///
    /// The aliases of the root fields, of the arguments and of the input
    /// fields come from the tables of ``SessionNames``, which the `sessions`
    /// tool reads too. The aliases here are only those of the result types:
    /// the tool has no such names.
    static let rules = GraphQLNameRules(
        aliases: GraphQLAliasTable(byType: [
            "Session": [
                "agentId": ["agent"], "cwd": ["folder"], "shortId": ["short_id", "shortID"],
                "export": SessionNames.session.fieldAliases(of: "export", for: ExportSession.self),
                "messages": SessionNames.session.fieldAliases(of: "messages", for: ReadSession.self)
                    + ["transcript", "read"],
                "recap": ["sessionRecap"], "recapAt": ["recapTime"], "importedFrom": ["imported_from", "provenance"],
            ],
            "SessionImportProvenance": [
                "sourceId": ["source_id", "sourceID"], "sourcePath": ["source_path"],
                "sourceTitle": ["source_title"],
                "sourceLastDate": ["source_last_date"], "importedAt": ["imported_at"],
                "skippedRecordCount": ["skipped_record_count", "skipped"],
            ],
            "SessionPage": ["items": ["nodes"], "nextCursor": ["endCursor"]],
            "SessionSearchConnection": ["results": ["items", "nodes", "sessions"], "nextCursor": ["endCursor"]],
            "SessionSearchHit": ["at": ["date"]],
            "TranscriptMessagePage": ["messages": ["items", "nodes"]],
            "TranscriptMessage": ["at": ["date"]],
            "ExternalSessionPage": ["sessions": ["items", "nodes"], "nextCursor": ["endCursor"]],
            "ExternalSession": [
                "sourceId": ["sourceID", "source_id"], "cwd": ["folder"],
                "continuedSessions": ["continued_sessions", "continuations"],
                "filePath": ["file_path", "absolutePath"],
            ],
            "ExternalSessionContinuation": ["id": ["sessionId"], "createdAt": ["created_at"]],
            "ExternalSessionKey": ["sourceId": ["sourceID", "source_id"]],
            "ExternalSessionCounts": ["typedCount": ["typed"], "automatedCount": ["automated"]],
        ]),
        nouns: SessionNames.tables)

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    ///
    /// Version 2 has the error codes of the catalog contract (TestudoApp
    /// D250) in place of these codes of version 1:
    ///
    /// - `INVALID_SESSION_ID` is `NOT_FOUND` for a reference that names no
    ///   session, and `INVALID_SESSION` for an argument that takes only a full
    ///   id.
    /// - `INVALID_VALUE`, `INVALID_TAG` and `MISSING_TAGS` are
    ///   `INVALID_SESSION`.
    /// - `INVALID_FOLDER` is `INVALID_QUERY` for a `folder:` token of the query
    ///   of a search, and `INVALID_SESSION` for each folder argument.
    /// - `BLANK_TEXT` is `INVALID_QUERY` for the query of a search, and
    ///   `INVALID_SESSION` for each other text.
    /// - `SEARCH_FAILED` is `INVALID_CURSOR` for a wrong `after` of
    ///   `searchSessions`, and stays for each other error of the searcher.
    ///
    /// The message of an `INVALID_SESSION` names the argument and its rule.
    ///
    /// Version 3 has the names of TestudoApp D250 (each operation is a verb
    /// and a noun): the mutations `renameSession`, `pinSession`,
    /// `unpinSession` and `unarchiveSession` are fields of `updateSession`, and
    /// `archiveSession` is an alias of `removeSession` with its payload;
    /// `updateSession` takes `addTags` and `removeTags` in place of the full
    /// `tags`; the share is a noun (`share(id:)`, `addShare`, `updateShare`,
    /// `removeShare`) in place of `shareSession`, `updateSessionShare` and
    /// `stopSharingSession`, `SessionShare` has the flat fields `thoughts` and
    /// `toolOutput` in place of `options`, and the new code `SHARE_EXISTS`.
    ///
    /// Version 4 has the Trash of a session (Extras SHARED-SURFACES, Form 3)
    /// in place of the archive: `trashSession`, `restoreSession` and
    /// `emptyTrash` in place of `removeSession` and of `archived` of
    /// `updateSession`; the state `TRASHED` in place of `ARCHIVED`; the field
    /// `trashedAt` in place of `archivedAt`; the codes `TRASHED_SESSION` and
    /// `NOT_IN_TRASH` in place of `ARCHIVED_SESSION` and `NOT_ARCHIVED`; the
    /// receipt note `trashed` in place of `archived`; and `removed` in the
    /// change feed for a deleted session.
    ///
    /// Version 5 has the page standard of Extras for the two lists of
    /// sessions: `sessions` gives a `SessionPage` (`items`, `nextCursor`,
    /// `unknownKeys` and `total`) in place of a list, and takes `first`,
    /// `after` and `filter`; `recentSessions` gives a `SessionPage` and takes
    /// `first` and `after` in place of `limit`. The query `sessionPage`, its
    /// aliases `sessionsPage` and `pagedSessions`, and the input object
    /// `SessionFilter` are gone, and `SessionPage.sessions` is
    /// `SessionPage.items`.
    public let version = "5"

    /// The scope of the endpoint: the server.
    public let scope = GraphQLEndpointScope.server

    /// The marks of the fields (``endpointFieldMarks``): the operation of the
    /// `sessions` tool of each root field, and the read of each nested field
    /// that gives the content of a transcript or of a message. The gate reads
    /// them, and the group `sessions` (``catalogGroup``) gives the same marks.
    public var fieldMarks: GraphQLFieldMarks {
        Self.endpointFieldMarks
    }

    /// The directory that each call reads.
    private let directory: any SessionDirectory

    /// The change log of the endpoint, which the events of ``directory``
    /// feed from the moment the endpoint is made.
    private let changes: SessionsGraphChangeFeed

    /// The exporter that ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` keeps, or `nil`.
    private let storedExporter = Mutex<(any SessionTranscriptExporter)?>(nil)

    /// The searcher that ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` keeps, or `nil`.
    private let storedSearcher = Mutex<(any SessionTranscriptSearcher)?>(nil)

    /// The sharer that ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` keeps, or `nil`: a
    /// ``SessionsGraphRecordingSharer`` over the sharer of the host.
    private let storedSharer = Mutex<(any SessionSharer)?>(nil)

    /// The external session host that
    /// ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` keeps, or `nil`.
    private let storedExternalSessionHost = Mutex<(any ExternalSessionHost)?>(nil)

    /// The message source that
    /// ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)`` keeps, or `nil`.
    private let storedMessageSource = Mutex<(any SessionTranscriptMessageSource)?>(nil)

    /// Makes the endpoint over a directory, and starts its change feed. A
    /// caller outside this type gets the endpoint with ``endpoint(of:exporter:searcher:sharer:externalSessionHost:messageSource:accessSource:)``,
    /// which makes one for each directory.
    ///
    /// - Parameter directory: The directory that the `sessions` tool also
    ///   reads.
    private init(directory: any SessionDirectory) {
        self.directory = directory
        changes = SessionsGraphChangeFeed(directory: directory)
    }

    /// Gives the one endpoint of `directory` (EXTRAS-9 rule 1), and keeps
    /// `exporter`, `searcher`, `sharer`, `externalSessionHost` and
    /// `messageSource` with it.
    ///
    /// The first call for a directory makes the endpoint, and each later call
    /// gives the same instance while a caller holds it. A directory with no
    /// identity, a value type, gets a new endpoint for each call. This call
    /// does no I/O.
    ///
    /// A call with an exporter puts it on the endpoint in place of the
    /// exporter that an earlier call gave. A call with no exporter keeps the
    /// exporter of the endpoint. Thus a tool that a host makes with no
    /// exporter does not remove the exporter of the directory. The searcher,
    /// the sharer, the external session host and the message source follow
    /// the same rule.
    ///
    /// The endpoint keeps these values only while a caller holds it. After the
    /// last caller releases it, the next call makes a new endpoint with only
    /// the values of that call. Thus a host gives each value in each call.
    ///
    /// The endpoint keeps the sharer inside a recorder, which puts each share
    /// change into the change feed, and reads the `shareChanges()` stream of
    /// the first sharer that a call gives into the change feed too. A later
    /// call starts no second read of a stream. The read ends when the last
    /// caller releases the endpoint.
    ///
    /// - Parameters:
    ///   - directory: The session directory, for example the one of the
    ///     Router, or an `InMemorySessionDirectory` in a test.
    ///   - exporter: The exporter of the transcripts of the sessions, or
    ///     `nil` to keep the exporter of the endpoint.
    ///   - searcher: The searcher of the transcripts of the sessions, or
    ///     `nil` to keep the searcher of the endpoint.
    ///   - sharer: The sharer of the sessions, or `nil` to keep the sharer
    ///     of the endpoint.
    ///   - externalSessionHost: The host of the sessions of other agents in
    ///     its index (D212), or `nil` to keep the host of the endpoint.
    ///   - messageSource: The source of the messages of the transcripts, or
    ///     `nil` to keep the source of the endpoint.
    ///   - accessSource: Has no effect. Each client sees each session, so the
    ///     endpoint does not ask for the sessions of a client. The parameter
    ///     goes with the external client (step B of "The external client
    ///     goes" in the `docs/SHARED-SURFACES.md` of FoundationModelsExtras).
    /// - Returns: The endpoint.
    public static func endpoint(
        of directory: any SessionDirectory, exporter: (any SessionTranscriptExporter)? = nil,
        searcher: (any SessionTranscriptSearcher)? = nil, sharer: (any SessionSharer)? = nil,
        externalSessionHost: (any ExternalSessionHost)? = nil,
        messageSource: (any SessionTranscriptMessageSource)? = nil, accessSource _: (any SessionAccessSource)? = nil
    ) -> SessionsGraph {
        let endpoint = sharedEndpoint(of: directory)
        storeIfPresent(exporter, in: endpoint.storedExporter)
        storeIfPresent(searcher, in: endpoint.storedSearcher)
        endpoint.keep(sharer)
        storeIfPresent(externalSessionHost, in: endpoint.storedExternalSessionHost)
        storeIfPresent(messageSource, in: endpoint.storedMessageSource)
        return endpoint
    }

    /// Puts a value in a store of the endpoint. A call with no value keeps
    /// the value of the store: this is the one place of that rule.
    ///
    /// - Parameters:
    ///   - value: The value to keep, or `nil` to keep the stored value.
    ///   - store: The store of the endpoint.
    private static func storeIfPresent<Value: Sendable>(_ value: Value?, in store: borrowing Mutex<Value?>) {
        guard let value else {
            return
        }
        store.withLock { $0 = value }
    }

    /// Keeps a sharer of the host inside a recorder of the change feed, and
    /// starts the read of its share changes when the feed reads none yet. A
    /// call with no sharer keeps the sharer of the endpoint.
    ///
    /// - Parameter sharer: The sharer of the host, or `nil`.
    private func keep(_ sharer: (any SessionSharer)?) {
        guard let sharer else {
            return
        }
        changes.followShareChanges(of: sharer)
        let recording: any SessionSharer = SessionsGraphRecordingSharer(base: sharer, recorder: changes.recorder)
        Self.storeIfPresent(recording, in: storedSharer)
    }

    /// Reads the value of a store of the endpoint.
    ///
    /// - Parameter store: The store of the endpoint.
    /// - Returns: The stored value, or `nil` when no host gave one.
    private static func read<Value: Sendable>(_ store: borrowing Mutex<Value?>) -> Value? {
        store.withLock { $0 }
    }

    /// The one endpoint of `directory`: the endpoint that a caller holds now,
    /// or a new one.
    ///
    /// - Parameter directory: The session directory.
    /// - Returns: The endpoint.
    private static func sharedEndpoint(of directory: any SessionDirectory) -> SessionsGraph {
        guard type(of: directory) is AnyObject.Type else {
            return SessionsGraph(directory: directory)
        }
        let key = ObjectIdentifier(directory as AnyObject)
        return endpoints.withLock { endpoints in
            endpoints = endpoints.filter { $0.value.endpoint != nil }
            if let endpoint = endpoints[key]?.endpoint {
                return endpoint
            }
            let endpoint = SessionsGraph(directory: directory)
            endpoints[key] = WeakEndpoint(endpoint: endpoint)
            return endpoint
        }
    }

    /// The exporter that a host gave for the directory, or `nil` when no host
    /// gave one: the `export session` operation of the `sessions` tool and
    /// the `export` field of a session read it (D202 (g)).
    var exporter: (any SessionTranscriptExporter)? {
        Self.read(storedExporter)
    }

    /// The searcher that a host gave for the directory, or `nil` when no host
    /// gave one: the `search sessions` operation of the `sessions` tool and
    /// the `searchSessions` query read it (D207 (g), (h)).
    var searcher: (any SessionTranscriptSearcher)? {
        Self.read(storedSearcher)
    }

    /// The sharer that a host gave for the directory, inside the recorder of
    /// the change feed, or `nil` when no host gave one: the share operations
    /// of the `sessions` tool, the `share` field of a session and the share
    /// mutations read it (D208 (k)).
    var sharer: (any SessionSharer)? {
        Self.read(storedSharer)
    }

    /// The external session host that a host gave for the directory, or
    /// `nil` when no host gave one: the external session operations of the
    /// `sessions` tool, the `externalSessions` query, the
    /// `externalSessionChanges` and `externalSessionUpdates` subscriptions
    /// and the `continueExternalSession` and `rebuildExternalSessionIndex`
    /// mutations read it (D212).
    var externalSessionHost: (any ExternalSessionHost)? {
        Self.read(storedExternalSessionHost)
    }

    /// The message source that a host gave for the directory, or `nil` when
    /// no host gave one: the `read session` operation of the `sessions` tool
    /// and the `messages` field of a session read it.
    var messageSource: (any SessionTranscriptMessageSource)? {
        Self.read(storedMessageSource)
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        switch SessionsGraphAPI.builtSchema {
        case .success(let built):
            printSchema(schema: built.schema)
        case .failure:
            ""
        }
    }

    /// The schema that runs the documents (``SessionsGraphAPI/builtSchema``), so that the
    /// gate reads each default as the resolver gets it. The SDL of
    /// ``schema`` does not hold each default of a schema that is built in
    /// Swift. With a build that failed, the endpoint gives none, and the gate
    /// denies each call.
    public var executableSchema: GraphQLSchema? {
        try? SessionsGraphAPI.builtSchema.get().schema
    }

    /// The rules that run each document: ``rules``, with the aliases of the
    /// result types, for example `transcript`. A check of a nested field
    /// reads them to find the field that runs.
    public var nameRules: GraphQLNameRules {
        Self.rules
    }

    /// Runs one GraphQL document.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, on: self)
        {
            return try limit.responseJSON()
        }
        return try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: nameRules,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// Starts one GraphQL subscription: `changes(after:)`, or its aliases
    /// `sessionChanges` and `sessionsChanges`. `since` is an alias of `after`.
    /// The stream gives one response for each change, and ends with one
    /// `RESYNC_REQUIRED` response when a change after the cursor is lost.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, on: self)
        {
            return .single(try limit.responseJSON())
        }
        return try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: nameRules,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// The context of one call: the directory with the viewer, the change
    /// feed, and the exporter, the searcher, the sharer, the external session
    /// host and the message source of the endpoint.
    ///
    /// - Parameter viewer: The client that makes the call, or `nil` for the
    ///   agent.
    /// - Returns: The context.
    private func context(of viewer: GraphQLViewer?) -> SessionsGraphContext {
        SessionsGraphContext(
            sessions: SessionsVisibility(directory: directory, viewer: viewer), changes: changes, exporter: exporter,
            searcher: searcher, sharer: sharer, externalSessionHost: externalSessionHost,
            messageSource: messageSource)
    }

    /// The Graphiti engine of a call: the schema of the process.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of a schema build that failed.
    private func api() throws -> SessionsGraphAPI {
        SessionsGraphAPI(schema: try SessionsGraphAPI.builtSchema.get())
    }

    // MARK: - The one endpoint of each directory

    /// One endpoint that ``endpoints`` holds weakly: the table never keeps an
    /// endpoint, or its directory, alive. While a caller holds the endpoint,
    /// the endpoint holds its directory, thus no other directory can take the
    /// object identifier of the key.
    private struct WeakEndpoint {
        /// The endpoint, or `nil` after the last caller released it.
        weak var endpoint: SessionsGraph?
    }

    /// The endpoint of each directory that a caller holds now, by the object
    /// identifier of the directory.
    private static let endpoints = Mutex<[ObjectIdentifier: WeakEndpoint]>([:])
}
