// `FilesGraph` — the `files` GraphQL endpoint (MT-11): the files of the
// session folder for the clients of the host, over the same `FileContext`,
// the same root set and the same `PathGuard` as the files capability.
//
// The schema is in `FilesGraphSchema.swift`, the file tree in
// `FilesGraphTree.swift`, the diffs in `FilesGraphDiffs.swift`, and the change
// feed and the `changes` subscription in `FilesGraphChanges.swift`. This file
// holds the endpoint and its coded errors.
//
// The endpoint is read-only for each client (D83): it has queries and a
// subscription, and no mutation. A change to a file is the work of the agent
// and its tools.

import Foundation
import FoundationModelsExtras
import GraphQL

/// The `files` GraphQL endpoint: the file tree, one file, the diffs and the
/// changes of the session folder, over one ``FilesCapability``.
///
/// The endpoint has the session-folder scope: the files capability of one
/// session gives it, and a call reaches the files that the model of that
/// session can see, and no more. The paths go through the `PathGuard` of the
/// capability, so a path outside the root set of the session gives
/// `PATH_REFUSED`.
///
/// - `Query.files` gives the file tree of the session folder, in path order:
///   each file and each folder that the ignore rules of git and the host
///   exclude patterns do not exclude. A package is one leaf.
/// - `Query.file(path:)` gives one file, folder or package, with its size and
///   its text, or `null` when nothing is at the path.
/// - `Query.diffs` gives each file of the work tree that differs from HEAD,
///   with its unified diff, and `Query.diff(path:)` gives one of them.
///
/// Its changes follow EXTRAS-9 rule 9: `Query.cursor` gives the cursor of the
/// newest change, and `Subscription.changes(after:)` gives each change of the
/// tree after a cursor, with the paths that the change added, changed and
/// removed. The endpoint starts its watch of the disk at the first `cursor`
/// or `changes` call.
///
/// The host checks the folder of an external client before the call reaches
/// the endpoint (EXTRAS-9 rule 4): an external client reads only the folders
/// of the sessions that it owns or started.
///
/// The name rewrite takes `tree` and `fileTree` for `files`, `changedFiles`
/// for `diffs`, `fileChanges` for `changes`, and the general query verbs, for
/// example `listFiles` for `files`.
public struct FilesGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "files"

    /// The number of the newest changes that the change log keeps: a
    /// subscription resumes after a cursor at most this many changes old.
    static let changeLogCapacity = 1024

    /// The other names that a call can write for the names of the schema.
    static let rules = GraphQLNameRules(
        aliases: GraphQLAliasTable(
            byType: [
                "Query": ["files": ["tree", "fileTree"], "diffs": ["changedFiles"]],
                "Subscription": ["changes": ["fileChanges"]],
            ])
    )

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "1"

    /// The scope of the endpoint: the session folder.
    public let scope = GraphQLEndpointScope.sessionFolder

    /// The root resolver over the file context.
    private let resolver: FilesGraphResolver

    /// The change feed of the session folder, which the watch of the disk
    /// feeds.
    let changes: FilesGraphChangeFeed

    /// Makes the endpoint over the file context of a files capability.
    ///
    /// - Parameters:
    ///   - context: The file context that the verbs of the capability share.
    ///   - watch: Starts the watch of the session folder. The default is the
    ///     FSEvents watch of the system.
    init(context: FileContext, watch: @escaping FolderTreeWatch.Starter = FolderTreeWatch.fileSystemEvents) {
        resolver = FilesGraphResolver(context: context)
        changes = FilesGraphChangeFeed(context: context, watch: watch, capacity: Self.changeLogCapacity)
    }

    /// The schema of the endpoint in SDL. The schema is built once for each
    /// process; when that build fails, the text is empty and each call throws
    /// the error of the build.
    public var schema: String {
        switch FilesGraphAPI.builtSchema {
        case .success(let built):
            printSchema(schema: built.schema)
        case .failure:
            ""
        }
    }

    /// Runs one GraphQL document.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     host already checked its folder.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer _: GraphQLViewer?
    ) async throws -> String {
        try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context())
    }

    /// Starts one GraphQL subscription: `changes(after:)`, or its alias
    /// `fileChanges`. The stream gives one response for each change of the
    /// tree, and ends with one `RESYNC_REQUIRED` response when a change after
    /// the cursor is lost.
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     host already checked its folder.
    /// - Returns: The GraphQL response of each event as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func subscribe(
        query: String, variables: [String: Map], operationName: String?, viewer _: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context())
    }

    /// The context of one call: the change feed of this endpoint.
    ///
    /// - Returns: The context.
    private func context() -> FilesGraphContext {
        FilesGraphContext(changes: changes)
    }

    /// The Graphiti engine of a call: the schema of the process and the
    /// resolver of this endpoint.
    ///
    /// - Returns: The engine.
    /// - Throws: The error of a schema build that failed.
    private func api() throws -> FilesGraphAPI {
        FilesGraphAPI(resolver: resolver, schema: try FilesGraphAPI.builtSchema.get())
    }
}

/// The coded errors of the `files` endpoint, each with an `UPPER_SNAKE` code
/// in `extensions.code`.
enum FilesGraphError: CodedError, Equatable {
    /// The code of each case.
    enum Code: String, CaseIterable {
        /// The code of ``FilesGraphError/pathRefused(reason:)``.
        case pathRefused = "PATH_REFUSED"

        /// The code of ``FilesGraphError/unreadableFile(path:reason:)``.
        case unreadableFile = "FILE_UNREADABLE"

        /// The code of ``FilesGraphError/gitFailed(reason:)``.
        case gitFailed = "GIT_FAILED"
    }

    /// Each code that the endpoint gives, for the conformance check.
    static let codes = Code.allCases.map(\.rawValue)

    /// `PATH_REFUSED`: the `PathGuard` of the files capability refuses the
    /// path, for example a path outside the root set of the session.
    case pathRefused(reason: String)

    /// `FILE_UNREADABLE`: the file is at the path, but it cannot be read.
    case unreadableFile(path: String, reason: String)

    /// `GIT_FAILED`: libgit2 cannot read the status or the files of the
    /// repository of the session folder.
    case gitFailed(reason: String)

    /// The code of the error, for example `PATH_REFUSED`.
    var code: String {
        switch self {
        case .pathRefused: Code.pathRefused.rawValue
        case .unreadableFile: Code.unreadableFile.rawValue
        case .gitFailed: Code.gitFailed.rawValue
        }
    }

    /// The message of the error: what is wrong, and how to correct the call.
    var message: String {
        switch self {
        case .pathRefused(let reason):
            "The path is not one that this session can read: \(reason) Give a path in the session folder."
        case .unreadableFile(let path, let reason):
            "The file \(path) is in the session folder, but it cannot be read: \(reason)"
        case .gitFailed(let reason):
            "The diffs cannot be read from the git repository of the session folder: \(reason)"
        }
    }
}
