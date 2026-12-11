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
// only.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The `git` GraphQL endpoint: the commits, the branches, the changes, the
/// blame, the diff and the status of the repository of the session folder,
/// as one graph.
///
/// ```swift
/// let graph = GitGraph(root: sessionFolder, deniedPaths: .none)
/// let json = try await graph.execute(
///     query: "{ commit(ref: \"HEAD\") { subject parents { sha } files { items { path status } } } }",
///     variables: [:], operationName: nil, viewer: nil)
/// ```
///
/// The endpoint has the session-folder scope: it reads the repository that
/// holds the session folder, and the paths go through the path guard of the
/// git capability, so a path outside the session folder gives
/// `PATH_REFUSED`, and a denied path of the host gives `PATH_DENIED`. A list
/// and a diff leave out each file in a denied path.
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
/// `Commit` does. The endpoint has no change feed: the git
/// capability has no watch source of the repository, thus no `changes`
/// subscription and no `cursor` query.
///
/// Each root field is a query, and no query runs an operation of a tool,
/// thus the endpoint has no marks.
///
/// A document is strict (Extras SHARED-SURFACES, "GraphQL is strict"): each
/// field and argument has one name. A wrong name fails validation, with a
/// correction that names the real names.
public struct GitGraph: GraphQLEndpoint, ReadOnlyGraphGroupSource {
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

    /// The schema of the endpoint, which the gate at its door checks each document against: the schema that the
    /// process built one time (``GitGraphAPI/builtSchema``), so the gate builds no schema for a call.
    static let gateSchema = GraphQLGateSchema.package(named: endpointName, built: GitGraphAPI.builtSchema)

    /// The root resolver over the git context of the session folder.
    private let resolver: GitGraphResolver

    /// The fields of the endpoint that give the content of a file, each as
    /// `Type.field`: the diffs, the lines of a blame and the content of an
    /// entity change. Each one runs `read file` of the `files` tool
    /// (``FileContentMarks``).
    static let contentFields = [
        "GitCommit.diff", "GitStatusFile.diff", "GitBlameLine.text", "GitEntityChange.beforeContent",
        "GitEntityChange.afterContent",
    ]

    /// The fields that read the repository, each with the verb of its read, by
    /// the coordinate of the field: each root field, and the nested fields that
    /// do the work of another read (the blame of a commit and the changes of a
    /// branch). No operation tool has an operation of git
    /// (``GraphQLToolFieldMarks/verbReadMarks(_:noun:)``).
    static let readVerbs = [
        "Query.status": "status", "Query.branches": "branches", "Query.branch": "branches",
        "Query.commit": "commit", "Query.commits": "log", "Query.changes": "changes", "Query.blame": "blame",
        "Query.diff": "diff", "GitCommit.blame": "blame", "GitBranch.changes": "changes",
    ]

    /// The marks of the fields: the read of a verb of each field of
    /// ``readVerbs``, and the mark `read file` of each field of
    /// ``contentFields``. The group gives the same.
    static let endpointFieldMarks = GraphQLFieldMarks(
        GraphQLToolFieldMarks.verbReadMarks(readVerbs, noun: endpointName)
            .merging(FileContentMarks.marks(of: contentFields, tool: FileContentMarks.describingTool())) { root, _ in
                root
            })

    /// The marks of the fields (``endpointFieldMarks``). The group gives the
    /// same.
    public let fieldMarks = endpointFieldMarks

    /// Makes the endpoint over a session folder.
    ///
    /// The initializer finds the repository that holds the folder one time,
    /// as `GitCapability` does. It never throws: a folder in no repository
    /// gives `GIT_FAILED` at each call.
    ///
    /// - Parameters:
    ///   - root: The session folder: the boundary of each path, and the base
    ///     of a relative path. It can be a subfolder of the repository.
    ///   - deniedPaths: The paths whose content the endpoint does not give
    ///     (``FilesDeniedPaths``): a path argument in one gives
    ///     `PATH_DENIED`. No default: a host that denies nothing gives
    ///     `.none`.
    public init(root: URL, deniedPaths: FilesDeniedPaths) {
        self.init(context: GitContext(root: root, deniedPaths: deniedPaths))
    }

    /// Makes the endpoint over the git context of a capability, so that the
    /// endpoint and the verbs read one repository.
    ///
    /// - Parameter context: The git context of the session folder.
    init(context: GitContext) {
        resolver = GitGraphResolver(git: context)
        groupNameHints = Self.describedNameHints(marks: Self.endpointFieldMarks)
    }

    /// The root query fields of the endpoint. Each one is a field of the group
    /// `git` with the same name.
    static let queryFields = ["status", "branches", "branch", "commit", "commits", "changes", "blame", "diff"]

    /// The group `git` of the namespace: a graph with no changes. The endpoint
    /// has no change feed (card 01M9AX34RMMMEDS0S7HDC0CPE0).
    public var catalogGroup: GraphQLCatalogGroup {
        groupNameHints.applied(to: Self.group(marks: fieldMarks, endpoint: { [self] _ in self }))
    }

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

    /// The schema that runs the documents, so that the gate reads each default as the resolver gets it.
    public var executableSchema: GraphQLSchema? {
        try? GitGraphAPI.builtSchema.get().schema
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        Self.schemaText
    }

    /// The SDL of the schema that the process built one time (``GitGraphAPI/builtSchema``), or the error of that build.
    static var builtSDL: Result<String, any Error> {
        GraphQLCatalogGroup.sdl(of: GitGraphAPI.builtSchema)
    }

    /// Runs one GraphQL document.
    ///
    /// The gate runs at the door for each call, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a document that does not parse, does not validate or cannot run never
    /// reaches the engine. A wrong name gets its correction with the real
    /// name of a name hint of the endpoint (``nameHints``).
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
        return try await gatedRun(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().respond(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: GitGraphContext())
        }
    }

    /// Starts one GraphQL subscription. The schema has no subscription, thus
    /// the stream gives one response with the error, and ends.
    ///
    /// The gate runs at the door first, and its denial is final
    /// (``gateRefusal(query:variables:operationName:viewer:nameHints:gateSchema:)``):
    /// a denied document gives one response with the denial, and the stream
    /// ends with no run of the engine.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     gate at the door reads it.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        let hints = nameHints
        return try await gatedFeed(
            query: query, variables: variables, operationName: operationName, viewer: viewer, nameHints: hints,
            gateSchema: Self.gateSchema
        ) {
            try await api().subscribe(
                to: query, variables: variables, operationName: operationName, nameHints: hints,
                formattedWith: .sortedKeys, context: GitGraphContext())
        }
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

        /// The code of ``GitGraphError/pathDenied(reason:)``.
        case pathDenied = "PATH_DENIED"

        /// The code of ``GitGraphError/gitFailed(reason:)``.
        case gitFailed = "GIT_FAILED"

        /// The code of ``GitGraphError/invalidRequest(correction:)``.
        case invalidRequest = "INVALID_GIT_REQUEST"
    }

    /// Each code of the endpoint itself, for the conformance check. The
    /// toolkit and the pages of Extras own their own codes.
    static let codes = Code.allCases.map(\.rawValue)

    /// `PATH_REFUSED`: the path guard of the git capability refuses the
    /// path, for example a path outside the session folder.
    case pathRefused(reason: String)

    /// `PATH_DENIED`: the host denies the path to the session
    /// (``FilesDeniedPaths``), the same code as the `files` endpoint. No
    /// correction of the call gets to the path, so the advice of
    /// `PATH_REFUSED` ("give a path in the session folder") does not apply.
    case pathDenied(reason: String)

    /// `GIT_FAILED`: the repository of the session folder cannot be read: the
    /// folder is in no repository, the repository has no work folder, or
    /// libgit2 cannot read it.
    case gitFailed(reason: String)

    /// `INVALID_GIT_REQUEST`: the git verb that does the work of the call
    /// gave a correction, for example a ref that names no commit, an unknown
    /// branch or a bad line range. The correction says how to correct the
    /// call.
    case invalidRequest(correction: String)

    /// The code of the error, for example `PATH_REFUSED`.
    var code: String {
        switch self {
        case .pathRefused: Code.pathRefused.rawValue
        case .pathDenied: Code.pathDenied.rawValue
        case .gitFailed: Code.gitFailed.rawValue
        case .invalidRequest: Code.invalidRequest.rawValue
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .pathRefused(let reason):
            "The path is not one that this session can read: \(reason) Give a path in the session folder."
        case .pathDenied(let reason):
            reason
        case .gitFailed(let reason):
            "The git repository of the session folder cannot be read: \(reason)"
        case .invalidRequest(let correction):
            correction
        }
    }
}

extension GitGraph: FileTouching {
    /// The guard of the files that a field of the endpoint names.
    var touchedPathGuard: PathGuard {
        resolver.git.pathGuard
    }
}
