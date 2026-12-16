// `GitGraph` — the `git` GraphQL endpoint (task `^21ch58j`): the repository
// of the session folder as a graph, for the one GraphQL namespace of the
// host (Extras `docs/SHARED-SURFACES.md`, "The unified namespace": git is
// GraphQL only, and it is a graph).
//
// The schema is in `GitGraphSchema.swift`, and the nodes are in
// `GitGraphCommits.swift`, `GitGraphBranches.swift` and
// `GitGraphWorkTree.swift`. This file holds the endpoint and its coded
// errors.
//
// The git capability gives the endpoint only as the group `git` of the
// namespace (``GitGraph/catalogGroup``), and no tool: git is a GraphQL group
// only. The change feed is in `GitGraphChanges.swift`.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The `git` GraphQL endpoint: the commits, the branches, the changes, the
/// blame, the diff and the status of the repository of the session folder,
/// as one graph.
///
/// ```swift
/// let graph = GitGraph(root: sessionFolder)
/// let json = try await graph.execute(
///     query: "{ commit(ref: \"HEAD\") { subject parents { sha } files { items { path status } } } }",
///     variables: [:], operationName: nil, viewer: nil)
/// ```
///
/// The endpoint has the session-folder scope: it reads the repository that
/// holds the session folder, and the paths go through the path guard of the
/// git capability, so a path outside the session folder gives
/// `PATH_REFUSED`.
///
/// The graph:
///
/// - A `GitCommit` is a node. Its edges are its `parents`, its changed
///   `files`, its `diff` and the `blame` of a file at the commit.
/// - A `GitBranch` points to its `commit` and to its `parent` branch, and
///   gives its `changes`.
/// - The `GitStatus` is the working tree: its `branch`, its `head` commit,
///   and its changed `files`, each with its `diff`.
/// - Each `GitBlameLine` points to the `commit` that last changed it.
///
/// Each list gives pages of the Extras form: `first` and `after`, and a
/// `<Item>Page` with `items` and `nextCursor`.
///
/// The git group is read-only, by the decision that keeps the git
/// capability read-only (git.md, "Decisions", item 2): it has no mutation,
/// and no `commit` mutation. `GitCommit` and `Query.commit` read a commit, as
/// `Commit` does.
///
/// The endpoint has a change feed, the `changes(after:)` subscription and the
/// `cursor` query. Its source is a watch of the work folder and the `.git`
/// folder with the one `FolderWatcher` of the host (`FilesFolderWatch`, the
/// value of the files capability). A change says what to read again: `head`,
/// `branch:<name>` or `status:<path>`. A host that gives no folder watcher
/// (`FilesFolderWatch.none`, the default) gets no feed: `cursor` and
/// `changes` refuse with `NO_CHANGE_FEED`, and the client queries status,
/// branches and commits again.
///
/// Each root query field reads the repository, and no query runs an operation
/// of a tool, thus the endpoint has no marks.
///
/// A document is strict (Extras SHARED-SURFACES, "GraphQL is strict"): each
/// field and argument has one name. A wrong name fails validation, with a
/// correction that names the real names.
public struct GitGraph: GraphQLEndpoint, SchemaOnlyGroupSource {
    /// The name of the endpoint.
    public static let endpointName = "git"

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    static let schemaVersion = "1"

    /// The version of the schema (``schemaVersion``).
    public let version = schemaVersion

    /// The scope of the endpoint: the session folder.
    static let endpointScope = GraphQLEndpointScope.sessionFolder

    /// The scope of the endpoint (``endpointScope``).
    public let scope = endpointScope

    /// The name hints of the group `git` and of this endpoint alone: the
    /// long names of the read of each field (``GroupNameHints``). The
    /// initializer makes them one time.
    let groupNameHints: GroupNameHints

    /// The name hints of this endpoint alone (``GroupNameHints/package``): a door in front of the endpoint gives them
    /// in its correction of a wrong name.
    public var nameHints: [String: String] {
        groupNameHints.package
    }

    /// The root resolver over the git context of the session folder.
    private let resolver: GitGraphResolver

    /// The change feed of the repository: the change log, and the watch that
    /// fills it.
    let changes: GitChangeFeed

    /// Makes the endpoint over a session folder.
    ///
    /// The initializer finds the repository that holds the folder one time,
    /// as `GitCapability` does. It never throws: a folder in no repository
    /// gives `GIT_FAILED` at each call.
    ///
    /// - Parameters:
    ///   - root: The session folder: the boundary of each path, and the base
    ///     of a relative path. It can be a subfolder of the repository.
    ///   - folderWatch: How the change feed watches the repository: with the
    ///     ONE `FolderWatcher` of the host, or with no watch. The default is
    ///     `.none`: the package makes no watcher, and the group then has no
    ///     change feed (`NO_CHANGE_FEED`).
    public init(root: URL, folderWatch: FilesFolderWatch = .none) {
        self.init(context: GitContext(root: root), folderWatch: folderWatch)
    }

    /// Makes the endpoint over the git context of a capability, so that the
    /// endpoint and the verbs read one repository.
    ///
    /// - Parameters:
    ///   - context: The git context of the session folder.
    ///   - folderWatch: How the change feed watches the repository.
    ///   - readState: Reads the state of the repository for the change feed.
    ///     The default reads it with libgit2.
    init(
        context: GitContext, folderWatch: FilesFolderWatch,
        readState: @escaping GitChangeFeed.StateReader = { location in try GitRepositoryState.read(location: location) }
    ) {
        resolver = GitGraphResolver(git: context)
        changes = GitChangeFeed(context: context, folderWatch: folderWatch, readState: readState)
        groupNameHints = Self.endpointNameHints
    }

    /// The root query fields of the endpoint that are fields of the group
    /// `git` with the same name. `cursor` is the standard field of the group.
    static let queryFields = ["status", "branches", "branch", "commit", "show", "commits", "log", "changes", "blame", "diff"]

    /// The group `git` of the namespace: a graph with a change feed. The feed
    /// is the `gitChanged` subscription and the `cursor` query. With no folder
    /// watcher the feed refuses with `NO_CHANGE_FEED`.
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: Self.group(endpoint: { [self] _ in self }))
    }

    /// The group `git` over an endpoint resolver: a graph with changes. Its
    /// standard fields are `cursor` only, and each other root query field of
    /// the endpoint is a field of the group with the same name.
    ///
    /// - Parameter endpoint: Gives the endpoint of the group for the id of a
    ///   session, or for `nil`.
    /// - Returns: The group.
    static func group(endpoint: @escaping @Sendable (String?) -> any GraphQLEndpoint) -> GraphQLCatalogGroup {
        GraphQLCatalogGroup(
            name: endpointName,
            owner: GraphQLCatalogGroup.multitoolOwner,
            scope: endpointScope,
            form: .graph,
            hasChanges: true,
            sdl: schemaText,
            standardFields: GraphQLCatalogGroup.Fields(
                query: [GraphQLCatalogGroup.Standard.cursor: GraphQLCatalogGroup.Standard.cursor]),
            extraFields: GraphQLCatalogGroup.Fields(
                query: Dictionary(uniqueKeysWithValues: queryFields.map { field in (field, field) })),
            feeds: GraphQLCatalogGroup.feeds(ofGroup: endpointName),
            endpoint: endpoint)
    }

    /// The name hints of the group and of each endpoint, from the static SDL and tables of the `git` tool
    /// (``GroupNameHints``). They are the same for each endpoint, and the process makes them one time: the build of
    /// the schema of the hints is never freed.
    static let endpointNameHints = describedNameHints()

    /// The schema-only form of the group `git`: the same group as
    /// ``catalogGroup``, with an endpoint that refuses each call with
    /// `STORE_NOT_BOUND`. It opens no repository and reads no file. The host
    /// binds the endpoint of the folder of a session at the call with
    /// `with(endpoint:)`.
    ///
    /// - Returns: The group.
    /// - Throws: The error of the build of the schema.
    public static func schemaOnlyGroup() throws -> GraphQLCatalogGroup {
        try makeSchemaOnlyGroup()
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        Self.schemaText
    }

    /// The schema that the process built one time in Swift (``GitGraphAPI/builtSchema``), or the error of that
    /// build.
    static var builtGraphQLSchema: Result<GraphQLSchema, any Error> {
        GitGraphAPI.builtSchema.map(\.schema)
    }

    /// Runs one GraphQL document.
    ///
    /// A document that the engine cannot read without a crash gets the coded refusal of ``GraphQLDocumentDoor`` from
    /// `respond`. A wrong name gets its correction with the real name of a name hint of the endpoint (``nameHints``).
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
        let hints = nameHints
        return try await api().respond(
            to: query, variables: variables, operationName: operationName, nameHints: hints,
            formattedWith: .sortedKeys, context: GitGraphContext(changes: changes))
    }

    /// Starts one GraphQL subscription: the `changes` subscription of the
    /// change feed.
    ///
    /// A document that the engine cannot read without a crash gives one response with the coded refusal of
    /// ``GraphQLDocumentDoor``, and the stream ends with no run of the engine.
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
        let hints = nameHints
        return try await api().subscribe(
            to: query, variables: variables, operationName: operationName, nameHints: hints,
            formattedWith: .sortedKeys, context: GitGraphContext(changes: changes))
    }

    /// Closes the endpoint at the end of its session: it stops the watch of
    /// the repository that a `cursor` or a `changes` call started, and ends
    /// each running `changes` subscription. When the call returns, the folder
    /// watcher of the host watches no folder for this endpoint, and no later
    /// call starts the watch again: `cursor` and `changes` then refuse with
    /// `ENDPOINT_CLOSED`. The other fields still read the repository. Each
    /// copy of the endpoint shares the close, and a second call does nothing.
    ///
    /// `MultiTool.Registry.close()` calls it for the endpoint of the git
    /// capability. A host that made the endpoint itself calls it at the end
    /// of its session.
    public func close() async {
        await changes.close()
    }

    /// The Graphiti engine of a call: the schema of the process and the
    /// resolver of this endpoint.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of a schema build that failed.
    private func api() throws -> GitGraphAPI {
        GitGraphAPI(resolver: resolver, schema: try GitGraphAPI.builtSchema.get())
    }
}

/// The coded errors of the `git` endpoint, each with an `UPPER_SNAKE` code in
/// `extensions.code`. A bad page gives the `PageError` of Extras.
enum GitGraphError: CodedError, Equatable, PathRefusalCoding {
    /// The code of each case.
    enum Code: String, CaseIterable {
        /// The code of ``GitGraphError/pathRefused(reason:)``.
        case pathRefused = "PATH_REFUSED"

        /// The code of ``GitGraphError/gitFailed(reason:)``.
        case gitFailed = "GIT_FAILED"

        /// The code of ``GitGraphError/invalidRequest(correction:)``.
        case invalidRequest = "INVALID_GIT_REQUEST"

        /// The code of ``GitGraphError/noChangeFeed``.
        case noChangeFeed = "NO_CHANGE_FEED"

        /// The code of ``GitGraphError/watchNotStarted``.
        case watchNotStarted = "WATCH_NOT_STARTED"

        /// The code of ``GitGraphError/watchEnded``.
        case watchEnded = "WATCH_ENDED"
    }

    /// Each code of the endpoint itself, for the conformance check. The
    /// toolkit and the pages of Extras own their own codes.
    static let codes = Code.allCases.map(\.rawValue)

    /// `PATH_REFUSED`: the path guard of the git capability refuses the
    /// path, for example a path outside the session folder.
    case pathRefused(reason: String)

    /// `GIT_FAILED`: the repository of the session folder cannot be read: the
    /// folder is in no repository, the repository has no work folder, or
    /// libgit2 cannot read it.
    case gitFailed(reason: String)

    /// `INVALID_GIT_REQUEST`: the git verb that does the work of the call
    /// gave a correction, for example a ref that names no commit, an unknown
    /// branch or a bad line range. The correction says how to correct the
    /// call.
    case invalidRequest(correction: String)

    /// `NO_CHANGE_FEED`: the host gave no folder watcher to the git capability,
    /// so the repository has no watch and the group has no change feed. `cursor`
    /// and each `changes` subscription refuse with it.
    case noChangeFeed

    /// `WATCH_NOT_STARTED`: the folder watcher cannot start the watch of the
    /// repository. Each `changes` subscription ends with it. The error of the
    /// watcher goes to the log, and not to the client, because its text has
    /// the path of the disk.
    case watchNotStarted

    /// `WATCH_ENDED`: the stream of the watch of the repository ended after it
    /// started: the host stopped its folder watcher. The feed gives no change
    /// from then on.
    case watchEnded

    /// The code of the error, for example `PATH_REFUSED`.
    var code: String {
        switch self {
        case .pathRefused: Code.pathRefused.rawValue
        case .gitFailed: Code.gitFailed.rawValue
        case .invalidRequest: Code.invalidRequest.rawValue
        case .noChangeFeed: Code.noChangeFeed.rawValue
        case .watchNotStarted: Code.watchNotStarted.rawValue
        case .watchEnded: Code.watchEnded.rawValue
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .pathRefused(let reason):
            "The path is not one that this session can read: \(reason) Give a path in the session folder."
        case .gitFailed(let reason):
            "The git repository of the session folder cannot be read: \(reason)"
        case .invalidRequest(let correction):
            correction
        case .noChangeFeed:
            "The host gave no folder watcher to the git capability, so the repository has no change feed. "
                + "Query status, branches and commits to see the changes."
        case .watchNotStarted:
            "The watch of the repository cannot start, so no change of the repository can come. "
                + "Query status, branches and commits to see the changes."
        case .watchEnded:
            "The watch of the repository ended, so no change of the repository can come. "
                + "Query status, branches and commits to see the changes."
        }
    }
}
