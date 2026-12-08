// The GraphQL schema of the `files` endpoint (MT-11): the object types, the
// arguments, the context, the resolver and the Graphiti API over one
// `FileContext`. The mutations are in `FilesGraphMutations.swift`, and the
// `glob` and `grep` queries in `FilesGraphSearch.swift`.
//
// Each path of a call goes through the `PathGuard` of the files capability,
// the same guard that the `tools.files` verbs of the model use. The size and
// the text of a file are field resolvers, so a query that does not select
// them reads no file.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - Object type

/// The `File` object: one file, folder or package.
struct FilesGraphFile: Codable, Sendable {
    /// The id of the item: its path.
    let id: ToolkitID

    /// The path of the item, relative to the session folder, or absolute for
    /// an item of another root of the session.
    let path: String

    /// The last component of the path.
    let name: String

    /// The kind of the item.
    let kind: FilesGraphKind

    /// The location of the item on the disk. Not a field: the `size` and
    /// `text` resolvers read it.
    let url: URL

    /// The first line of `text`, or `nil` for the first line of the file. Not a
    /// field: the `text` resolver reads it.
    let offset: Int?

    /// The maximum number of lines of `text`, or `nil` for each line. Not a
    /// field: the `text` resolver reads it.
    let limit: Int?

    /// Makes the object of an item.
    ///
    /// - Parameters:
    ///   - path: The path of the item that a client sees.
    ///   - kind: The kind of the item.
    ///   - url: The location of the item on the disk.
    ///   - offset: The first line of `text`, or `nil` for the first line of the
    ///     file.
    ///   - limit: The maximum number of lines of `text`, or `nil` for each line.
    init(path: String, kind: FilesGraphKind, url: URL, offset: Int? = nil, limit: Int? = nil) {
        id = ToolkitID(path)
        self.path = path
        name = url.lastPathComponent
        self.kind = kind
        self.url = url
        self.offset = offset
        self.limit = limit
    }

    /// Resolves `File.size`: the size in bytes of a file, or the sum of the
    /// sizes of the files of a package.
    ///
    /// The field is a GraphQL `Float`, because a GraphQL `Int` stops at
    /// 2^31 - 1 and a file can be larger than 2 GiB. A `Float` holds each
    /// byte count up to 2^53 exactly.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The size, or `nil` for a folder.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when the
    ///   size cannot be read.
    func size(context _: FilesGraphContext, arguments _: NoArguments) throws -> Double? {
        switch kind {
        case .folder:
            return nil
        case .file:
            return Double(try readSize(of: url))
        case .package:
            return Double(try readPackageSize())
        }
    }

    /// Resolves `File.text`: the text of a file that is UTF-8 text, or the lines
    /// of it that the call of `Query.file` selects.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The text, or `nil` for a folder, a package, and a file that
    ///   is not UTF-8 text.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when the
    ///   file cannot be read.
    func text(context _: FilesGraphContext, arguments _: NoArguments) throws -> String? {
        guard kind == .file else {
            return nil
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw FilesGraphError.unreadableFile(path: path, reason: error.localizedDescription)
        }
        let text = String(data: data, encoding: .utf8)
        guard offset != nil || limit != nil else {
            return text
        }
        return text.map { Read.windowText(of: $0, offset: offset, limit: limit) }
    }

    /// The sum of the sizes in bytes of the files of a package.
    ///
    /// - Returns: The size.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when a
    ///   folder of the package cannot be read, or when the attributes of a
    ///   file cannot be read.
    private func readPackageSize() throws -> Int {
        var walkFailure: (any Error)?
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) { _, error in
            walkFailure = error
            return false
        }
        let sizes = try (files?.allObjects ?? []).compactMap { $0 as? URL }.map { file in try readSize(of: file) }
        if let walkFailure {
            throw FilesGraphError.unreadableFile(path: path, reason: walkFailure.localizedDescription)
        }
        return sizes.reduce(0, +)
    }

    /// The size in bytes of one item, when it is a regular file.
    ///
    /// - Parameter file: The location of the item.
    /// - Returns: The size, or 0 for an item that is not a regular file.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when the
    ///   attributes cannot be read.
    private func readSize(of file: URL) throws -> Int {
        do {
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            return values.isRegularFile == true ? values.fileSize ?? 0 : 0
        } catch {
            throw FilesGraphError.unreadableFile(path: path, reason: error.localizedDescription)
        }
    }
}

// MARK: - Arguments

/// The arguments of `Query.files`: the parameters of the `list` verb.
struct FilesGraphFilesArguments: Codable, Sendable {
    /// The folder, relative to the session folder or absolute, or `nil` for
    /// the session folder.
    let path: String?
}

/// The arguments of `Query.file`: the parameters of the `read` verb, with no
/// `format`.
struct FilesGraphFileArguments: Codable, Sendable {
    /// The path, relative to the session folder or absolute.
    let path: String

    /// The 1-based line number of the first line of `text`, or `nil` for the
    /// first line of the file.
    let offset: Int?

    /// The maximum number of lines of `text`, or `nil` for each line.
    let limit: Int?
}

/// The arguments of `Query.diff`.
struct FilesGraphPathArguments: Codable, Sendable {
    /// The path, relative to the session folder or absolute.
    let path: String
}

// MARK: - Resolver and context

/// The context of one call of the `files` endpoint.
struct FilesGraphContext: GraphQLRunContext {
    /// The warnings of the call.
    let warnings = ResponseWarnings()

    /// The change feed of the session folder, for the `cursor` query and the
    /// `changes` subscription. A subscription holds it through its context,
    /// and a mutation reads the tree again through it.
    let changes: FilesGraphChangeFeed

    /// The client of the call, or `nil` for the agent.
    let viewer: GraphQLViewer?
}

/// The root resolver of the `files` endpoint over the file context.
struct FilesGraphResolver: Sendable {
    /// The file context that the verbs of the files capability share, where
    /// each message has the paths that a client sees.
    let context: FileContext

    /// Makes the resolver over the file context of a files capability.
    ///
    /// - Parameter context: The file context that the verbs of the capability
    ///   share.
    init(context: FileContext) {
        self.context = FileContext(of: context, showingPathsAs: .relativeToRoot)
    }

    /// The canonical session folder: the base of each relative path that the
    /// endpoint gives.
    private var root: URL {
        FileWalker.canonicalDirectory(context.root)
    }

    /// Resolves `Query.files`: the file tree of the session folder, or the part
    /// of it below one folder.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The folder, or none for the session folder.
    /// - Returns: Each file, folder and package of the tree, in path order. Each
    ///   path is the path that ``clientPath(of:)`` gives for the item.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``FilesGraphError/invalidFile(correction:)`` for
    ///   another path that the `list` verb refuses; `CancellationError` when
    ///   the task of the call is cancelled, because a cancel stops the listing
    ///   of the files (the toolkit gives it the code `INTERNAL`).
    func files(context _: FilesGraphContext, arguments: FilesGraphFilesArguments) async throws -> [FilesGraphFile] {
        let sessionRoot = root
        let (base, folder) = try arguments.path.map(listedFolder(at:)) ?? (sessionRoot, "")
        let treeRoot = FilesGraphTreeRoot(base, sessionFolder: sessionRoot, excluding: context.excludePatterns)
        let files = await FilesGraphTree.items(below: folder, under: treeRoot).map { item in
            let url = treeRoot.url.appendingPathComponent(item.path)
            let path = treeRoot.shownPath(of: item.path)
            return FilesGraphFile(path: path.isEmpty ? clientPath(of: sessionRoot) : path, kind: item.kind, url: url)
        }
        try Task.checkCancellation()
        return files.sorted { $0.path < $1.path }
    }

    /// Finds the folder of a call by the rules of the `list` verb.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The canonical root of the session that holds the folder, and
    ///   the path of the folder relative to that root. The session folder comes
    ///   before the other roots.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``FilesGraphError/invalidFile(correction:)`` for
    ///   another path that the `list` verb refuses.
    private func listedFolder(at path: String) throws -> (root: URL, folder: String) {
        _ = try guardedURL(of: path)
        switch List(context: context).readDirectory(at: path) {
        case .success(let directory):
            let roots = context.pathGuard.allWorkspaceRoots.lazy.map(FileWalker.canonicalDirectory)
            let holder = roots.compactMap { root in
                FileWalker.relativePath(ofAbsolute: directory.url.path, under: root.path).map { (root, $0) }
            }
            return holder.first ?? (directory.url, "")
        case .failure(let violation):
            throw FilesGraphError.invalidFile(correction: violation.correctiveMessage)
        }
    }

    /// Resolves `Query.file`: one file, folder or package.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The path, and the lines of `text` to give.
    /// - Returns: The item, or `nil` when nothing is at the path.
    /// - Throws: ``FilesGraphError/invalidFile(correction:)`` for an `offset` or
    ///   a `limit` that the `read` verb refuses;
    ///   ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses; ``FilesGraphError/unreadableFile(path:reason:)`` when
    ///   the attributes of the path cannot be read for another cause than an
    ///   absent path.
    func file(context _: FilesGraphContext, arguments: FilesGraphFileArguments) throws -> FilesGraphFile? {
        try Self.require(no: Read.windowViolation(offset: arguments.offset, limit: arguments.limit))
        return try item(at: try guardedURL(of: arguments.path), offset: arguments.offset, limit: arguments.limit)
    }

    /// The item at a location that the guard gave.
    ///
    /// - Parameters:
    ///   - url: The location.
    ///   - offset: The first line of `text`, or `nil` for the first line of the
    ///     file.
    ///   - limit: The maximum number of lines of `text`, or `nil` for each line.
    /// - Returns: The item, or `nil` when nothing is at the location.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when the
    ///   attributes of the location cannot be read for another cause than an
    ///   absent path.
    func item(at url: URL, offset: Int? = nil, limit: Int? = nil) throws -> FilesGraphFile? {
        let path = clientPath(of: url)
        return try Self.kind(at: url, reportedAs: path).map { kind in
            FilesGraphFile(path: path, kind: kind, url: url, offset: offset, limit: limit)
        }
    }

    /// The kind of the item at a location.
    ///
    /// - Parameters:
    ///   - url: The location that the guard gave.
    ///   - path: The path of the location that a client sees, for the error.
    /// - Returns: The kind, or `nil` when nothing is at the location.
    /// - Throws: ``FilesGraphError/unreadableFile(path:reason:)`` when the
    ///   attributes of the location cannot be read for another cause than an
    ///   absent path.
    static func kind(at url: URL, reportedAs path: String) throws -> FilesGraphKind? {
        // A URL keeps the resource values that it read. A mutation reads the
        // kind before and after its change, so each read starts again from
        // the disk.
        var url = url
        url.removeAllCachedResourceValues()
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        } catch where FilesGraphTree.isAbsentPathError(error) {
            return nil
        } catch {
            throw FilesGraphError.unreadableFile(path: path, reason: error.localizedDescription)
        }
        return values.isDirectory == true ? (values.isPackage == true ? .package : .folder) : .file
    }

    /// Resolves `Query.diffs`: each file of the work tree that differs from
    /// HEAD.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The diffs, in path order, or none for a folder in no
    ///   repository.
    /// - Throws: ``FilesGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   read the repository; `CancellationError` when the task of the call
    ///   is cancelled (the toolkit gives it the code `INTERNAL`).
    func diffs(context _: FilesGraphContext, arguments _: NoArguments) throws -> [FilesGraphDiff] {
        try FilesGraphDiffReader(root: root).diffs()
    }

    /// Resolves `Query.diff`: the diff of one file.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The path.
    /// - Returns: The diff, or `nil` when the file does not differ from HEAD.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses; ``FilesGraphError/gitFailed(reason:)`` when libgit2
    ///   cannot read the repository; `CancellationError` when the task of the
    ///   call is cancelled (the toolkit gives it the code `INTERNAL`).
    func diff(context _: FilesGraphContext, arguments: FilesGraphPathArguments) throws -> FilesGraphDiff? {
        let path = clientPath(of: try guardedURL(of: arguments.path))
        return try FilesGraphDiffReader(root: root).diffs().first { $0.path == path }
    }

    /// Sends a path through the `PathGuard` of the files capability. The
    /// folders of the path can be absent, so an absent path gives no file and
    /// no error.
    ///
    /// - Parameter path: The path of the call.
    /// - Returns: The absolute location.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses.
    func guardedURL(of path: String) throws -> URL {
        switch context.pathGuard.validatePath(path, absentFolders: .accepted) {
        case .success(let url):
            return url
        case .failure(let violation):
            throw FilesGraphError.pathRefused(reason: violation.correctiveMessage)
        }
    }

    /// The path of a location that a client sees: relative to the session
    /// folder, `.` for the session folder, or absolute for a location of another
    /// root of the session. It is the form of the paths in the messages, and
    /// each field takes it as a path.
    ///
    /// - Parameter url: The location that the guard gave.
    /// - Returns: The path.
    func clientPath(of url: URL) -> String {
        context.pathGuard.shownPath(of: url)
    }
}

// MARK: - The API

/// The Graphiti engine of the `files` endpoint.
struct FilesGraphAPI: API {
    /// One type of the schema.
    typealias SchemaType = TypeComponent<FilesGraphResolver, FilesGraphContext>

    /// One root field of the schema: a query, a mutation or a subscription.
    typealias SchemaField = FieldComponent<FilesGraphResolver, FilesGraphContext>

    /// The schema of the endpoint, built once. It does not depend on a
    /// session folder: the resolver that a call gives holds the file context.
    static let builtSchema = Result { try makeSchema() }

    /// The text of the description of the `path` argument.
    static let pathDescription =
        "The path, relative to the session folder. A path outside the folders of the session gives PATH_REFUSED."

    /// The root resolver.
    let resolver: FilesGraphResolver

    /// The schema.
    let schema: Schema<FilesGraphResolver, FilesGraphContext>

    /// Builds the schema of the endpoint. The `cursor` query, the `changes`
    /// subscription and its type are in `FilesGraphChanges.swift`, the
    /// mutations and their types in `FilesGraphMutations.swift`, and the
    /// search queries and their types in `FilesGraphSearch.swift`.
    ///
    /// - Returns: The schema.
    /// - Throws: An error of the schema builder.
    private static func makeSchema() throws -> Schema<FilesGraphResolver, FilesGraphContext> {
        try SchemaBuilder(FilesGraphResolver.self, FilesGraphContext.self)
            .addToolkitScalars()
            .addToolkitIDScalar()
            .add {
                kindEnum()
                fileType()
                diffStatusEnum()
                diffType()
                changeType()
                addFileInput()
                updateFileInput()
                removeFileInput()
                patchFilesInput()
                addFolderInput()
                removeFolderInput()
                removeFilePayloadType()
                patchFilesPayloadType()
                addFolderPayloadType()
                removeFolderPayloadType()
                globResultType()
                grepLineType()
                grepResultType()
            }
            .addQuery {
                filesField()
                fileField()
                Field("diffs", at: FilesGraphResolver.diffs)
                    .description(
                        "Each file of the work tree that differs from HEAD, in path order, with its unified diff. "
                            + "None when the session folder is in no git repository. A work-tree file that cannot "
                            + "be read gives a 'Binary files ... differ' diff, and the read failure goes to the log of "
                            + "the server.")
                Field("diff", at: FilesGraphResolver.diff) {
                    Argument("path", at: \.path).description(pathDescription)
                }
                .description("The diff of one file, or null when the file does not differ from HEAD.")
                globField()
                grepField()
                cursorField()
            }
            .addMutation(mutationFields)
            .addSubscription {
                changesField()
            }
            .build()
    }

    /// The `Query.files` field.
    ///
    /// - Returns: The field.
    private static func filesField() -> SchemaField {
        Field("files", at: FilesGraphResolver.files) {
            Argument("path", at: \.path)
                .description(
                    "The folder whose tree to give, relative to the session folder. None: the session folder. A path "
                        + "outside the folders of the session gives PATH_REFUSED. The path of each item in the session "
                        + "folder stays relative to it; the path of each other item is absolute.")
        }
        .description(
            "The file tree of the session folder, in path order: each file, folder and package that the ignore rules "
                + "of git and the exclude patterns of the host do not exclude. A package is one leaf. Hidden files "
                + "are not in the tree. The exclude patterns are for the session folder only. "
                + "With a path, it gives the items of the tree below that folder, and none for "
                + "a folder that the tree does not show. For a folder in another, inner repository, the tree is "
                + "that of the inner repository. The changes subscription tells only about the tree that a call "
                + "with no path gives. A path that is not a folder gives INVALID_FILE.")
    }

    /// The `Query.file` field.
    ///
    /// - Returns: The field.
    private static func fileField() -> SchemaField {
        Field("file", at: FilesGraphResolver.file) {
            Argument("path", at: \.path).description(pathDescription)
            Argument("offset", at: \.offset)
                .description(
                    "The 1-based number of the first line that text gives, in the range of tools.files.read. None: "
                        + "the first line of the file.")
            Argument("limit", at: \.limit)
                .description(
                    "The maximum number of lines that text gives, in the range of tools.files.read. None: each line "
                        + "to the end of the file.")
        }
        .description(
            "One file, folder or package, or null when nothing is at the path. A path whose attributes cannot be read "
                + "gives FILE_UNREADABLE. offset and limit select the lines of text only; each other field is for the "
                + "whole file. An offset or a limit out of its range gives INVALID_FILE.")
    }

    /// The `FileKind` enum.
    ///
    /// - Returns: The type.
    private static func kindEnum() -> SchemaType {
        Enum(FilesGraphKind.self, as: "FileKind") {
            Value(.file).description("A regular file.")
            Value(.folder).description("A folder.")
            Value(.package).description("A folder that the Finder shows as one file, for example an .rtfd document.")
        }
        .description("The kind of an item of the file tree.")
    }

    /// The `File` type.
    ///
    /// - Returns: The type.
    private static func fileType() -> SchemaType {
        Type(FilesGraphFile.self, as: "File") {
            Field("id", at: \.id).description("The id of the item: its path.")
            Field("path", at: \.path)
                .description(
                    "The path, relative to the session folder; absolute for another folder of the session. The path "
                        + "of the session folder is '.'.")
            Field("name", at: \.name).description("The last component of the path.")
            Field("kind", at: \.kind).description("The kind of the item.")
            Field("size", at: FilesGraphFile.size)
                .description(
                    "The size in bytes: of the whole file, also when text gives a part of it, or of all the files "
                        + "of a package. Null for a folder. A Float, "
                        + "because a file can be larger than the largest Int; each size up to 2^53 is exact. A file "
                        + "or a package folder that cannot be read gives FILE_UNREADABLE.")
            Field("text", at: FilesGraphFile.text)
                .description(
                    "The text of a file that is UTF-8 text. With offset or limit in the call of file, only the "
                        + "selected lines, each with its line end, and an empty text when offset is after the last "
                        + "line. Null for a folder, a package and a file that is not UTF-8 text. Select size first "
                        + "for a large file.")
        }
        .description("One file, folder or package of the session folder.")
    }

    /// The `FileDiffStatus` enum.
    ///
    /// - Returns: The type.
    private static func diffStatusEnum() -> SchemaType {
        Enum(FilesGraphDiffStatus.self, as: "FileDiffStatus") {
            Value(.added).description("A file that HEAD does not hold.")
            Value(.modified).description("A file with other content than in HEAD.")
            Value(.deleted).description("A file that HEAD holds and the work tree does not.")
            Value(.renamed).description("A file with a staged rename from oldPath.")
        }
        .description("The status of a file of the work tree against HEAD.")
    }

    /// The `FileDiff` type.
    ///
    /// - Returns: The type.
    private static func diffType() -> SchemaType {
        Type(FilesGraphDiff.self, as: "FileDiff") {
            Field("id", at: \.id).description("The id of the diff: the path of the file.")
            Field("path", at: \.path).description("The path of the file, relative to the session folder.")
            Field("oldPath", at: \.oldPath).description("The path of the file in HEAD before a rename, or null.")
            Field("status", at: \.status).description("The status of the file against HEAD.")
            Field("diff", at: \.diff)
                .description(
                    "The unified diff from HEAD to the work tree, as git diff gives it. A side that is not UTF-8 "
                        + "text, or a work-tree file that cannot be read, gives a 'Binary files ... differ' line.")
        }
        .description("One file of the work tree that differs from HEAD.")
    }
}
