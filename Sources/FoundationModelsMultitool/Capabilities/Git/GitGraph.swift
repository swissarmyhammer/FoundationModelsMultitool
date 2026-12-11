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
// The git capability does not give the endpoint in `graphQLEndpoints`,
// because a host would then serve it at once. It gives it only as the group
// `git` of the namespace (``GitGraph/catalogGroup``, step 3). The git verbs of
// `tools.git` stay as they are.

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
/// `tools.git.commit` does. The endpoint has no change feed: the git
/// capability has no watch source of the repository, thus no `changes`
/// subscription and no `cursor` query.
///
/// Each root field is a query. Each one reads as the verb of `tools.git` that
/// does the same work (``readVerbs``), so a rule on the verb stops the field.
///
/// The name rewrite takes the names of ``GitNames``, the one alias table of
/// the noun `commit` that the git verbs read too: for example `sha` and
/// `revision` for a `ref`.
public struct GitGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "git"

    /// The other names that a call can write for the names of the schema:
    /// the table of the noun `commit`, which the verbs of `tools.git` read
    /// too.
    static let rules = GraphQLNameRules(nouns: [GitNames.commit])

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "1"

    /// The scope of the endpoint: the session folder.
    public let scope = GraphQLEndpointScope.sessionFolder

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

    /// The fields that read the repository, each with the verb of
    /// `tools.git` that does the same work, by the coordinate of the field:
    /// each root field, and the nested fields that run the work of another
    /// verb (the blame of a commit and the changes of a branch). No operation
    /// tool has an operation of git
    /// (``GraphQLToolFieldMarks/verbReadMarks(_:noun:)``).
    static let readVerbs = [
        "Query.status": "status", "Query.branches": "branches", "Query.branch": "branches",
        "Query.commit": "commit", "Query.commits": "log", "Query.changes": "changes", "Query.blame": "blame",
        "Query.diff": "diff", "GitCommit.blame": "blame", "GitBranch.changes": "changes",
    ]

    /// The marks of the fields: the read of a verb of each field of
    /// ``readVerbs``, and the mark `read file` of each field of
    /// ``contentFields``. The group gives the same.
    public let fieldMarks = GraphQLFieldMarks(
        GraphQLToolFieldMarks.verbReadMarks(readVerbs, noun: endpointName)
            .merging(FileContentMarks.marks(of: contentFields, tool: FileContentMarks.describingTool())) { root, _ in
                root
            })

    /// Makes the endpoint over a session folder.
    ///
    /// The initializer finds the repository that holds the folder one time,
    /// as `GitCapability` does. It never throws: a folder in no repository
    /// gives `GIT_FAILED` at each call.
    ///
    /// - Parameter root: The session folder: the boundary of each path, and
    ///   the base of a relative path. It can be a subfolder of the
    ///   repository.
    public init(root: URL) {
        self.init(context: GitContext(root: root))
    }

    /// Makes the endpoint over the git context of a capability, so that the
    /// endpoint and the verbs read one repository.
    ///
    /// - Parameter context: The git context of the session folder.
    init(context: GitContext) {
        resolver = GitGraphResolver(git: context)
    }

    /// The root query fields of the endpoint. Each one is a field of the group
    /// `git` with the same name.
    static let queryFields = ["status", "branches", "branch", "commit", "commits", "changes", "blame", "diff"]

    /// The group `git` of the namespace: a graph with no changes. The endpoint
    /// has no change feed (card 01M9AX34RMMMEDS0S7HDC0CPE0).
    public var catalogGroup: GraphQLCatalogGroup {
        .readOnlyGraph(of: self, queryFields: Self.queryFields)
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        switch GitGraphAPI.builtSchema {
        case .success(let built):
            printSchema(schema: built.schema)
        case .failure:
            ""
        }
    }

    /// The schema that runs the documents (``GitGraphAPI/builtSchema``), so that the
    /// gate reads each default as the resolver gets it. The SDL of
    /// ``schema`` does not hold each default of a schema that is built in
    /// Swift. With a build that failed, the endpoint gives none, and the gate
    /// denies each call.
    public var executableSchema: GraphQLSchema? {
        try? GitGraphAPI.builtSchema.get().schema
    }

    /// The rules of the name rewrite, so that the gate sees the canonical
    /// name of each field.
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
        query: String, variables: [String: Map], operationName: String?, viewer _: GraphQLViewer?
    ) async throws -> String {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, on: self)
        {
            return try limit.responseJSON()
        }
        return try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: nameRules,
            formattedWith: .sortedKeys, context: GitGraphContext())
    }

    /// Starts one GraphQL subscription. The schema has no subscription, thus
    /// the stream gives one response with the error, and ends.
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
        query: String, variables: [String: Map], operationName: String?, viewer _: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, on: self)
        {
            return .single(try limit.responseJSON())
        }
        return try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: nameRules,
            formattedWith: .sortedKeys, context: GitGraphContext())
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
enum GitGraphError: CodedError, Equatable {
    /// The code of each case.
    enum Code: String, CaseIterable {
        /// The code of ``GitGraphError/pathRefused(reason:)``.
        case pathRefused = "PATH_REFUSED"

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
        case .gitFailed: Code.gitFailed.rawValue
        case .invalidRequest: Code.invalidRequest.rawValue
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
        }
    }
}

extension GitGraph: FileTouching {
    /// The guard of the files that a field of the endpoint names.
    var touchedPathGuard: PathGuard {
        resolver.git.pathGuard
    }
}
