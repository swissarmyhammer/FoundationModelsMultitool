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
// the same `FileContext`.

import FolderWatch
import Foundation
import FoundationModelsExtras
import GraphQL
import Logging

/// The `files` GraphQL endpoint: the file tree, one file, the diffs and the
/// changes of the session folder, over one ``FilesCapability``.
///
/// The endpoint has the session-folder scope: the files capability of one
/// session gives it, and a call reaches the files that the model of that
/// session can see, and no more. The paths go through the `PathGuard` of the
/// capability, so a path outside the root set of the session gives
/// `PATH_REFUSED`.
///
/// - `Query.files(path:filter:first:after:)` gives one page of one level of
///   the file tree, in path order: each file and each folder that the ignore
///   rules of git and the host exclude patterns do not exclude. A package is
///   one leaf. With a `path`, the level is that folder, and it refuses the
///   paths that the `list` verb refuses. The filter term `under:<folder>`
///   gives each level below that folder.
/// - `Query.file(id:)` gives one file, folder or package by its id, its path,
///   or `null` when nothing is at the path. `File.text(start:end:)` gives its
///   whole text, or the lines from `start` to `end`, by the window of the
///   `read` verb.
/// - `Query.search` gives a page of the hits of the search of the
///   `files` tool.
/// - `Query.diffs` gives each file of the work tree that differs from HEAD,
///   with its unified diff, and `Query.diff(path:)` gives one of them.
/// - `Query.glob` and `Query.grep` do the work of the `glob` and `grep` verbs.
/// - `Mutation.addFile`, `updateFile`, `trashFile` and `removeFile` are the
///   catalog operations of the `file` noun. `trashFile` moves an item to the
///   macOS Trash with the `trash file` engine of the `files` tool. `addFile` does the work of the `write` verb
///   for a new file, and gives `FILE_EXISTS` for a path that has a file.
///   `updateFile` does the work of the `write` or the `edit` verb for a file
///   that is there, and `removeFile` does the work of the `delete` verb.
///   `Mutation.patchFiles`, `addFolder` and `removeFolder` do the work of the
///   `patch`, `makeDirectory` and `removeDirectory` verbs.
///
/// A mutation on a read-only session gives `FILE_READ_ONLY`. A write goes to the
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
/// The name rewrite takes the names of ``FileNames``, the one alias table of
/// the noun `file`: for example `tree` and `listFiles` for `files`, `writeFile`
/// for `addFile`, `since` for the `after` of `changes`, and `id` for a `path`.
/// The verbs of `tools.files` read the same table, so a field and its verb take
/// the same names for a parameter.
public struct FilesGraph: GraphQLEndpoint {
    /// The name of the endpoint.
    public static let endpointName = "files"

    /// The other names that a call can write for the names of the schema: the
    /// table of the noun `file`, which the verbs of `tools.files` read too.
    static let rules = GraphQLNameRules(nouns: [FileNames.file])

    /// The name of the endpoint.
    public let name = endpointName

    /// The version of the schema.
    public let version = "1"

    /// The scope of the endpoint: the session folder.
    public let scope = GraphQLEndpointScope.sessionFolder

    /// The root resolver over the file context.
    private let resolver: FilesGraphResolver

    /// The folder watcher of the `files` endpoints of this package when the
    /// host gives none: one for the process. Each such endpoint watches its
    /// session folder with it, so these endpoints have one FSEvents stream
    /// for all session folders (FolderWatch, "One watcher for each process").
    /// It is the default value of the `folderWatcher` parameter of
    /// ``FilesCapability`` and `withFiles`, so it is `@usableFromInline`.
    @usableFromInline static let processWatcher = FolderWatcher()

    /// The change feed of the session folder, which the watch of the disk
    /// feeds.
    let changes: FilesGraphChangeFeed

    /// The marks of the fields: the marks of the group `files`
    /// (``marks(of:)``). The gate reads them, and the group gives the same.
    public private(set) var fieldMarks: GraphQLFieldMarks

    /// Makes the endpoint over the file context of a files capability.
    ///
    /// - Parameters:
    ///   - context: The file context that the verbs of the capability share.
    ///   - watcher: The folder watcher that watches the session folder, or
    ///     `nil` for no watch of the disk. The default is
    ///     ``processWatcher``.
    ///   - batchLogger: The logger of the reads that the batches of the watch
    ///     start, or `nil` for the logger of the library. A test gives the
    ///     logger of its capture.
    init(context: FileContext, watcher: FolderWatcher? = FilesGraph.processWatcher, batchLogger: Logger? = nil) {
        resolver = FilesGraphResolver(context: context)
        changes = FilesGraphChangeFeed(
            context: context, watcher: watcher, batchLogger: batchLogger)
        fieldMarks = .none
        fieldMarks = Self.marks(of: group(marks: .none))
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

    /// The schema that runs the documents (``FilesGraphAPI/builtSchema``), so that the
    /// gate reads each default as the resolver gets it. The SDL of
    /// ``schema`` does not hold each default of a schema that is built in
    /// Swift. With a build that failed, the endpoint gives none, and the gate
    /// denies each call.
    public var executableSchema: GraphQLSchema? {
        try? FilesGraphAPI.builtSchema.get().schema
    }

    /// The rules that run each document: the aliases of the noun `file`. The
    /// gate reads them here, so a rule sees a call that writes one.
    public var nameRules: GraphQLNameRules {
        Self.rules
    }

    /// Runs one GraphQL document.
    ///
    /// - Parameters:
    ///   - query: The GraphQL document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     endpoint does not read it: each caller has full access.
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
            formattedWith: .sortedKeys, context: context)
    }

    /// Starts one GraphQL subscription: `changes(after:)`, or its alias
    /// `fileChanges`. The stream gives one response for each change of the
    /// tree, and ends with one `RESYNC_REQUIRED` response when the change log
    /// cannot resume after the cursor. The log keeps the newest change of
    /// each path, and no count (``IDChangeLog``).
    ///
    /// - Parameters:
    ///   - query: The subscription document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client that makes the call, or `nil` for the agent. The
    ///     endpoint does not read it: each caller has full access.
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
            formattedWith: .sortedKeys, context: context)
    }

    /// The context of one call: the change feed of this endpoint.
    private var context: FilesGraphContext {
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

extension FilesGraph: FileTouching {
    /// The guard of the files of the endpoint.
    var touchedPathGuard: PathGuard {
        resolver.context.pathGuard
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

        /// The code of ``FilesGraphError/editNeedsRead``.
        case editNeedsRead = "FILE_EDIT_NEEDS_READ"

        /// The code of ``FilesGraphError/watchNotStarted``.
        case watchNotStarted = "WATCH_NOT_STARTED"
    }

    /// Each code of the endpoint itself, for the conformance check. The
    /// toolkit owns its own codes, for example `NOT_FOUND`.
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

    /// `FILE_EDIT_NEEDS_READ`: a check of the host denies the read of a file
    /// that the call edits by its content (``FileReadAccess``). The call
    /// looked at no file.
    case editNeedsRead

    /// `WATCH_NOT_STARTED`: the folder watcher could not start the watch of
    /// the session folder, so the change feed gives no change of the disk.
    /// Each `changes` subscription ends with it. The error of the watcher goes
    /// to the log, and not to the client, because its text has the path of
    /// the disk.
    case watchNotStarted

    /// The code of the error, for example `PATH_REFUSED`.
    var code: String {
        switch self {
        case .pathRefused: Code.pathRefused.rawValue
        case .unreadableFile: Code.unreadableFile.rawValue
        case .gitFailed: Code.gitFailed.rawValue
        case .readOnly: Code.readOnly.rawValue
        case .fileExists: Code.fileExists.rawValue
        case .invalidFile: Code.invalidFile.rawValue
        case .editNeedsRead: Code.editNeedsRead.rawValue
        case .watchNotStarted: Code.watchNotStarted.rawValue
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
        case .editNeedsRead:
            FileReadAccess.editRefusalReason
        case .watchNotStarted:
            "The watch of the session folder cannot start, so no change of the disk can come. "
                + "Query the files to see the changes."
        }
    }
}
