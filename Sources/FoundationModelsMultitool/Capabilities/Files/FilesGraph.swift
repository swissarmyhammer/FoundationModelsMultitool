// `FilesGraph` — the `files` GraphQL endpoint (MT-11): the files of the
// session folder for the clients of the host, over the same `FileContext`,
// the same root set and the same `PathGuard` as the files capability.
//
// The schema is in `FilesGraphSchema.swift`, the file tree in
// `FilesGraphTree.swift`, the diffs in `FilesGraphDiffs.swift`, the change
// feed and the `changes` subscription in `FilesGraphChanges.swift`, the
// mutations in `FilesGraphMutations.swift`, and the `glob` and `grep` queries
// in `FilesGraphSearch.swift`. This file holds the endpoint and its coded
// errors.
//
// The endpoint does the same work as the verbs of `tools.files` (D251 (i)):
// each mutation and each search query calls the verb that does its work, over
// the same `FileContext`. An external client reads, and changes nothing.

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
/// - `Query.glob` and `Query.grep` do the work of the `glob` and `grep` verbs.
/// - `Mutation.addFile`, `updateFile` and `removeFile` are the catalog
///   operations of the `file` noun. `addFile` does the work of the `write` verb
///   for a new file, and gives `FILE_EXISTS` for a path that has a file.
///   `updateFile` does the work of the `write` or the `edit` verb for a file
///   that is there, and `removeFile` does the work of the `delete` verb.
///   `Mutation.patchFiles`, `addFolder` and `removeFolder` do the work of the
///   `patch`, `makeDirectory` and `removeDirectory` verbs.
///
/// A mutation of an external client gives `EXTERNAL_CLIENT_READ_ONLY`, and a
/// mutation on a read-only session gives `FILE_READ_ONLY`. A write goes to the
/// change journal of the session, as a write of the verb does. The endpoint
/// runs the writes one after the other and reads the tree again after each
/// one, so each write gives one change, and the change is in the change feed
/// when the response comes.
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
/// for `diffs`, `globFiles` and `matchFiles` for `glob`, `grepFiles` and
/// `searchFiles` for `grep`, `fileChanges` for `changes`, `id` for the `path`
/// of `file`, and the general query verbs, for example `listFiles` for `files`. A
/// mutation takes the names of its verb and of the catalog as aliases, for
/// example `writeFile` and `write` for `addFile`. The parameters of a mutation
/// and of a search query take the aliases that the verb takes, for example
/// `file` for `path` (``ToolInvoker/argumentSynonyms``).
public struct FilesGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "files"

    /// The number of the newest changes that the change log keeps: a
    /// subscription resumes after a cursor at most this many changes old.
    static let changeLogCapacity = 1024

    /// The aliases of the parameters of the verbs of `tools.files`, by the
    /// canonical name: the table that the tool reads, so a field and its verb
    /// take the same names.
    static let verbParameterAliases = ToolInvoker.argumentSynonyms.mapValues { $0.sorted() }

    /// The other names that a call can write for the names of the schema.
    static let rules = GraphQLNameRules(
        aliases: GraphQLAliasTable(
            inEachInput: verbParameterAliases,
            byType: [
                "Query": [
                    "files": ["tree", "fileTree"], "diffs": ["changedFiles"], "glob": ["globFiles", "matchFiles"],
                    "grep": ["grepFiles", "searchFiles"],
                ],
                "Mutation": [
                    "addFile": ["createFile", "writeFile", "write"], "updateFile": ["editFile", "edit"],
                    "removeFile": ["deleteFile", "delete"], "patchFiles": ["patch"],
                    "addFolder": ["makeDirectory"], "removeFolder": ["removeDirectory"],
                ],
                "Subscription": ["changes": ["fileChanges"]],
            ],
            byField: [
                "Query.file": ["path": ["id"]], "Query.glob": verbParameterAliases,
                "Query.grep": verbParameterAliases,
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
    ///     host already checked its folder. A mutation of an external client
    ///     gives `EXTERNAL_CLIENT_READ_ONLY`.
    /// - Returns: The GraphQL response as JSON text.
    /// - Throws: A fault that is not a GraphQL error, for example the error of
    ///   a schema build that failed.
    public func execute(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> String {
        try await api().respond(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context(of: viewer))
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
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?
    ) async throws -> AsyncThrowingStream<String, Error> {
        try await api().subscribe(
            to: query, variables: variables, operationName: operationName, rules: Self.rules,
            formattedWith: .sortedKeys, context: context(of: viewer))
    }

    /// The context of one call: the change feed of this endpoint, and the
    /// client of the call.
    ///
    /// - Parameter viewer: The client of the call, or `nil` for the agent.
    /// - Returns: The context.
    private func context(of viewer: GraphQLViewer?) -> FilesGraphContext {
        FilesGraphContext(changes: changes, viewer: viewer)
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

        /// The code of ``FilesGraphError/readOnly``.
        case readOnly = "FILE_READ_ONLY"

        /// The code of ``FilesGraphError/fileExists(reason:)``.
        case fileExists = "FILE_EXISTS"

        /// The code of ``FilesGraphError/invalidFile(correction:)``.
        case invalidFile = "INVALID_FILE"
    }

    /// Each code of the endpoint itself, for the conformance check. The
    /// toolkit owns its own codes, for example `EXTERNAL_CLIENT_READ_ONLY`.
    static let codes = Code.allCases.map(\.rawValue)

    /// `PATH_REFUSED`: the `PathGuard` of the files capability refuses the
    /// path, for example a path outside the root set of the session.
    case pathRefused(reason: String)

    /// `FILE_UNREADABLE`: the file is at the path, but it cannot be read.
    case unreadableFile(path: String, reason: String)

    /// `GIT_FAILED`: libgit2 cannot read the status or the files of the
    /// repository of the session folder.
    case gitFailed(reason: String)

    /// `FILE_READ_ONLY`: the session is read-only, so no mutation can change
    /// a file.
    case readOnly

    /// `FILE_EXISTS`: the path of `addFile` has a file, a folder or a
    /// package, and `addFile` does not replace it. The reason is
    /// ``fileExistsReason(path:)``, with each file that the call leaves.
    case fileExists(reason: String)

    /// `INVALID_FILE`: the input of the call is not correct, or the verb that
    /// does the work of the call refused it, for example an edit whose find
    /// text is not in the file. The correction says how to correct the call.
    case invalidFile(correction: String)

    /// The code of the error, for example `PATH_REFUSED`.
    var code: String {
        switch self {
        case .pathRefused: Code.pathRefused.rawValue
        case .unreadableFile: Code.unreadableFile.rawValue
        case .gitFailed: Code.gitFailed.rawValue
        case .readOnly: Code.readOnly.rawValue
        case .fileExists: Code.fileExists.rawValue
        case .invalidFile: Code.invalidFile.rawValue
        }
    }

    /// The sentence of ``fileExists(reason:)`` that names the path.
    ///
    /// - Parameter path: The path that a client sees.
    /// - Returns: The sentence.
    static func fileExistsReason(path: String) -> String {
        "A file or a folder is at \(path) already."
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
        case .readOnly:
            "The session is read-only, so no file of the session can change."
        case .fileExists(let reason):
            "\(reason) To change a file that is there, call updateFile."
        case .invalidFile(let correction):
            correction
        }
    }
}
