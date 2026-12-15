// The commits of the `git` GraphQL endpoint (task `^21ch58j`): the
// `GitCommit` node and its edges (the parents, the changed files, the diff
// and the blame), and the root queries `commit` and `commits`.
//
// The facts of a commit come from the `LibGit2` layer. The page of the
// history is the page of `Log`, and the page of the files of a
// commit is the page of `Commit`, so the endpoint and the verbs
// give the same pages with the same cursors.

import Foundation
import FoundationModelsExtras
import Graphiti

// MARK: - Objects

/// The `GitCommit` object: one commit, a node of the git graph.
struct GitGraphCommit: Sendable {
    /// The resolver of the endpoint, for the edges of the commit.
    let resolver: GitGraphResolver

    /// The facts of the commit.
    let facts: LibGit2Commit

    /// The id of the commit: its full sha.
    var id: ToolkitID {
        ToolkitID(facts.sha)
    }

    /// The author date of the commit.
    var date: DateTime {
        DateTime(facts.date)
    }

    /// Resolves `GitCommit.message`: the whole message.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The message.
    /// - Throws: The errors of ``detail()``.
    func message(context _: GitGraphContext, arguments _: NoArguments) throws -> String {
        try detail().message
    }

    /// Resolves `GitCommit.parents`: the parent commits, the first parent
    /// first.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The parents, or none for a root commit.
    /// - Throws: The errors of ``detail()``.
    func parents(context _: GitGraphContext, arguments _: NoArguments) throws -> [GitGraphCommit] {
        try detail().parentShas.compactMap { sha in try resolver.commit(at: sha) }
    }

    /// Resolves `GitCommit.files`: one page of the files that the commit
    /// changed against its first parent, by `Commit`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor, also a cursor of
    ///   another commit; ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction of the verb.
    func files(context _: GitGraphContext, arguments: PageArguments) async throws -> GitGraphPage<GitGraphCommitFile> {
        let cursor = try GitGraphPage<GitGraphCommitFile>.verbCursor(first: arguments.first, after: arguments.after)
        if let cursor, cursor.sha != facts.sha {
            throw PageError.invalidCursor
        }
        let verb = Commit(context: resolver.git)
        let verbArguments = CommitArguments(
            ref: cursor == nil ? facts.sha : nil, limit: arguments.first, cursor: arguments.after)
        let result = try await GitGraphResolver.unbudgeted { try await verb.call(arguments: verbArguments) }
        try GitGraphResolver.require(no: result.correction)
        return GitGraphPage(
            items: try result.files.map { file in try GitGraphCommitFile(sha: facts.sha, file: file) },
            nextCursor: result.nextCursor, total: result.total)
    }

    /// Resolves `GitCommit.diff`: the unified diff of the commit against its
    /// first parent, as `git show` prints it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The path that limits the diff, or none for the session
    ///     folder.
    /// - Returns: The diff, with the paths of the repository.
    /// - Throws: ``GitGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses or that is not in the work folder; the errors of
    ///   ``GitGraphResolver/reading(_:)``.
    func diff(context _: GitGraphContext, arguments: GitGraphOptionalPathArguments) throws -> String {
        let location = try resolver.location()
        let limit = try arguments.path.map { path in try repositoryPath(of: path, in: location) }
            ?? location.repositoryPath(fromRootRelativePath: Self.sessionFolderPath)
        let repositoryLimit = limit == Self.sessionFolderPath ? nil : limit
        let patch = try resolver.reading { repository throws(LibGit2Error) in
            try repository.commitPatch(forRevision: facts.sha, limitedTo: repositoryLimit)
        }
        return patch ?? ""
    }

    /// Resolves `GitCommit.blame`: each line of one file at this commit, by
    /// `Blame`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The file and the lines.
    /// - Returns: The blame.
    /// - Throws: The errors of ``GitGraphResolver/blame(_:)``.
    func blame(context _: GitGraphContext, arguments: GitGraphLinesArguments) async throws -> GitGraphBlame {
        try await resolver.blame(arguments.blameArguments(rev: facts.sha))
    }

    /// The path of the session folder, relative to itself.
    private static let sessionFolderPath = "."

    /// The detail of the commit: its message and its parents.
    ///
    /// - Returns: The detail.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` when the commit cannot
    ///   be read.
    private func detail() throws -> LibGit2CommitDetail {
        let detail = try resolver.reading { repository throws(LibGit2Error) in
            try repository.commitDetail(forRevision: facts.sha)
        }
        guard let detail else {
            throw GitGraphError.gitFailed(reason: "The commit \(facts.sha) is not in the repository any more.")
        }
        return detail
    }

    /// Sends a path through the path guard, and changes it into a path of
    /// the repository.
    ///
    /// - Parameters:
    ///   - path: The path of the call.
    ///   - location: The repository of the session folder.
    /// - Returns: The path relative to the work folder.
    /// - Throws: ``GitGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses or that is not in the work folder.
    private func repositoryPath(of path: String, in location: GitRepositoryLocation) throws -> String {
        switch GitContext.repositoryPath(ofGuarded: try resolver.guardedURL(of: path), in: location, requestedPath: path) {
        case .success(let repositoryPath):
            return repositoryPath
        case .failure(let rejection):
            throw GitGraphError.pathRefused(reason: rejection.correctiveMessage)
        }
    }
}

/// The `GitCommitFile` object: one file that a commit changed.
struct GitGraphCommitFile: Sendable {
    /// The id of the file: `<sha>:<path>`.
    let id: ToolkitID

    /// The file, as `Commit` gives it.
    let file: CommitFile

    /// The status of the file against the first parent.
    let status: FilesGraphDiffStatus

    /// The status of each status text of `Commit`.
    private static let statuses: [String: FilesGraphDiffStatus] = [
        LibGit2FileStat.addedStatus: .added,
        LibGit2FileStat.modifiedStatus: .modified,
        LibGit2FileStat.deletedStatus: .deleted,
        LibGit2FileStat.renamedStatus: .renamed,
    ]

    /// Makes the object of one file of a commit.
    ///
    /// The `LibGit2` layer gives each delta that has no status of its own
    /// the status `modified`, thus each status text is in ``statuses``.
    ///
    /// - Parameters:
    ///   - sha: The sha of the commit.
    ///   - file: The file, as `Commit` gives it.
    /// - Throws: The `INTERNAL` error of the toolkit for a status text that is
    ///   not in ``statuses``: a change of the `LibGit2` layer that this type
    ///   does not know yet.
    init(sha: String, file: CommitFile) throws {
        guard let status = Self.statuses[file.status] else {
            throw GraphQLToolkitError.internalFailure(detail: "The commit gave the unknown status \(file.status).")
        }
        id = ToolkitID("\(sha):\(file.path)")
        self.file = file
        self.status = status
    }
}

// MARK: - Arguments

/// The arguments of `Query.commit`.
struct GitGraphRefArguments: Codable, Sendable {
    /// The ref of the commit, or `nil` when the call gives ``id``.
    let ref: String?

    /// The other name of ``ref`` (default24b django__django-14667: `commit(id: ...)`), or `nil`.
    let id: String?
}

/// The arguments of `Query.show`: the standard `id` of a `show`, which is the ref of the commit.
struct GitGraphShowArguments: Codable, Sendable {
    /// The ref of the commit.
    let id: String
}

/// The arguments of `Query.commits`: the parameters of `Log`, with
/// `first` and `after` for `limit` and `cursor`.
struct GitGraphCommitsArguments: GitGraphPaged, Codable {
    /// The ref to start at, or `nil` for HEAD.
    let ref: String?

    /// The path that the commits must change, or `nil` for each commit.
    let path: String?

    /// The text that the message of each commit has, with no case, or `nil` for each commit.
    let message: String?

    /// The most commits of the page, or `nil` for the default.
    let first: Int?

    /// The cursor of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `GitCommit.diff`.
struct GitGraphOptionalPathArguments: Codable, Sendable {
    /// The path that limits the diff, or `nil` for the session folder.
    let path: String?
}

// MARK: - Root queries

extension GitGraphResolver {
    /// Resolves `Query.commit`: the commit that a ref names.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The ref.
    /// - Returns: The commit, or `nil` when the ref names no commit.
    /// - Throws: The errors of ``commit(at:)``.
    func commit(context _: GitGraphContext, arguments: GitGraphRefArguments) throws -> GitGraphCommit? {
        guard let ref = arguments.ref ?? arguments.id else {
            throw GitGraphError.invalidRequest(correction: Self.missingRefCorrection)
        }
        return try commit(at: ref)
    }

    /// Resolves `Query.show`: the standard `show(id:)` of a group, the word of `git show`, with the ref of the
    /// commit as its id.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The ref of the commit, as its id.
    /// - Returns: The commit, or `nil` when the ref names no commit.
    /// - Throws: The errors of ``commit(context:arguments:)``.
    func show(context: GitGraphContext, arguments: GitGraphShowArguments) throws -> GitGraphCommit? {
        try commit(at: arguments.id)
    }

    /// The correction of a `commit` call with no `ref` and no `id`.
    static let missingRefCorrection =
        "commit needs the ref of the commit: a branch, a tag, a sha, or a form such as HEAD~1. Send "
        + "commit(ref: \"HEAD\") { sha subject }."

    /// Resolves `Query.commits`: one page of the commits that a ref reaches,
    /// newest first, by `Log`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The ref, the path, and the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor;
    ///   ``GitGraphError/pathRefused(reason:)`` for a path that the guard
    ///   refuses; ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository; ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction of the verb, for example a ref that names no commit.
    func commits(context _: GitGraphContext, arguments: GitGraphCommitsArguments) async throws
        -> GitGraphPage<GitGraphCommit>
    {
        let cursor = try GitGraphPage<GitGraphCommit>.verbCursor(first: arguments.first, after: arguments.after)
        _ = try location()
        if let path = arguments.path {
            try checkPath(path)
        }
        let verb = Log(context: git)
        let verbArguments = LogArguments(
            ref: cursor == nil ? arguments.ref : nil, path: arguments.path, skip: nil, limit: arguments.first,
            cursor: arguments.after, message: arguments.message)
        let result = try await Self.unbudgeted { try await verb.call(arguments: verbArguments) }
        try Self.require(no: result.correction)
        return GitGraphPage(
            items: try result.commits.map(commit(of:)), nextCursor: result.nextCursor, total: result.total)
    }

    /// The node of one row of `Log`.
    ///
    /// - Parameter row: The row.
    /// - Returns: The commit.
    /// - Throws: An error of the date parser for a date that is not ISO 8601.
    private func commit(of row: LogCommit) throws -> GitGraphCommit {
        GitGraphCommit(
            resolver: self,
            facts: LibGit2Commit(
                sha: row.sha, author: row.author, date: try Date(row.date, strategy: .iso8601), subject: row.subject))
    }
}

// MARK: - Schema

extension GitGraphAPI {
    /// The name of the `GitCommit` type.
    static let commitTypeName = "GitCommit"

    /// The name of the `GitCommitFile` type.
    static let commitFileTypeName = "GitCommitFile"

    /// The `GitFileStatus` enum.
    ///
    /// - Returns: The type.
    static func fileStatusEnum() -> SchemaType {
        Enum(FilesGraphDiffStatus.self, as: "GitFileStatus") {
            Value(.added).description("A file that the side before does not hold.")
            Value(.modified).description("A file with other content than on the side before.")
            Value(.deleted).description("A file that the side before holds and the side after does not.")
            Value(.renamed).description("A file with a rename from oldPath.")
        }
        .description("The status of a file against the side before it.")
    }

    /// The `GitCommit` type.
    ///
    /// - Returns: The type.
    static func commitType() -> SchemaType {
        Type(GitGraphCommit.self, as: commitTypeName) {
            Field("id", at: \.id).description("The id of the commit: its full sha.")
            Field("sha", at: \.facts.sha).description("The full sha of the commit.")
            // `oid`, the word of the GitHub API (default24b django__django-14855).
            Field("oid", at: \.facts.sha).description("The same as sha.")
            Field("shortSha", at: \.facts.shortSha).description("The first 7 characters of the sha.")
            Field("author", at: \.facts.author).description("The name of the author.")
            Field("date", at: \.date).description("The author date.")
            Field("subject", at: \.facts.subject).description("The first line of the message.")
            // `summary` and `messageShort` name the one-line message (default24b django__django-14997).
            Field("summary", at: \.facts.subject).description("The same as subject.")
            Field("message", at: GitGraphCommit.message).description("The whole message.")
            Field("parents", at: GitGraphCommit.parents)
                .description("The parent commits, the first parent first. None for a root commit.")
            Field("files", at: GitGraphCommit.files) { return pageArguments(of: PageArguments.self) }
                .description(
                    "The files that the commit changed against its first parent, in path order, with the paths of "
                        + "the session folder. A file outside the session folder is not in the list.")
            Field("diff", at: GitGraphCommit.diff) {
                Argument("path", at: \.path)
                    .description("\(pathDescription) None: each file of the session folder.")
            }
            .description(
                "The unified diff of the commit against its first parent, as git show prints it, with the paths of "
                    + "the repository. Empty for a commit that changed no file of the path.")
            Field("blame", at: GitGraphCommit.blame) { return linesArguments(of: GitGraphLinesArguments.self) }
                .description("Each line of one file at this commit, with the commit that last changed it.")
        }
        .description("One commit of the repository of the session folder: a node of the git graph.")
    }

    /// The `GitCommitFile` type.
    ///
    /// - Returns: The type.
    static func commitFileType() -> SchemaType {
        Type(GitGraphCommitFile.self, as: commitFileTypeName) {
            Field("id", at: \.id).description("The id of the file: <sha>:<path>.")
            Field("path", at: \.file.path).description("The path of the file, relative to the session folder.")
            Field("oldPath", at: \.file.oldPath)
                .description("The path before a rename, relative to the session folder, or null.")
            Field("status", at: \.status).description("The status of the file against the first parent.")
            Field("additions", at: \.file.additions)
                .description("The number of lines that the commit added, or null for a binary file.")
            Field("deletions", at: \.file.deletions)
                .description("The number of lines that the commit removed, or null for a binary file.")
        }
        .description("One file that a commit changed.")
    }

    /// The `Query.show` field: the standard `show(id:)` of a group, with the ref of the commit as its id (default24b
    /// django__django-14667: `git { show(...) }`, the word of `git show`).
    ///
    /// - Returns: The field.
    static func showField() -> SchemaField {
        Field("show", at: GitGraphResolver.show) {
            Argument("id", at: \.id).description(refDescription)
        }
        .description("The same as commit, the word of git show: one commit, or null when the ref names no commit.")
    }

    /// The `Query.commit` field.
    ///
    /// - Returns: The field.
    static func commitField() -> SchemaField {
        Field("commit", at: GitGraphResolver.commit) {
            Argument("ref", at: \.ref)
                .description(refDescription + " Give ref or id; with neither, INVALID_GIT_REQUEST.")
            Argument("id", at: \.id).description("The same as ref.")
        }
        .description("One commit, or null when the ref names no commit.")
    }

    /// The `Query.commits` field, or its other name `Query.log`.
    ///
    /// - Parameter name: The name of the field: `commits`, or `log`, the word of `git log` (default24b
    ///   django__django-14580).
    /// - Returns: The field.
    static func commitsField(named name: String = "commits") -> SchemaField {
        Field(name, at: GitGraphResolver.commits) {
            return [
                Argument("ref", at: \GitGraphCommitsArguments.ref)
                    .description(
                        "\(refDescription) None: HEAD. The cursor of after holds the commit, thus a call with after "
                            + "does not read ref."),
                Argument("path", at: \GitGraphCommitsArguments.path)
                    .description("\(pathDescription) Only the commits that change the file, or a file below the folder."),
                // `git log --grep` (default24b django__django-14915).
                Argument("message", at: \GitGraphCommitsArguments.message)
                    .description(
                        "Only the commits whose message has this text, with no case, as git log -i --grep reads a "
                            + "fixed string. A page with message has a null total. Give the same message with after."),
            ] + pageArguments(of: GitGraphCommitsArguments.self)
        }
        .description(
            (name == "commits" ? "" : "The same as commits, the word of git log. ")
                + "The commits that a ref reaches, newest first. A new commit between two "
                + "calls does not move a page. A ref that names no commit gives INVALID_GIT_REQUEST.")
    }
}
