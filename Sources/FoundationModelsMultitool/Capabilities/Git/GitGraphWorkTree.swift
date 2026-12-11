// The working tree of the `git` GraphQL endpoint (task `^21ch58j`): the
// `GitStatus` of the session folder with its changed files and their diffs,
// the `GitBlame` of a file whose lines point to commits, and the semantic
// `GitDiff`, by `tools.git.status`, `tools.git.blame` and `tools.git.diff`.
//
// The diff of a changed file is the diff of the `files` endpoint
// (`FilesGraphDiffReader`): the same text for the same file.

import Foundation
import FoundationModelsExtras
import Graphiti

// MARK: - Status

/// The `GitStatus` object: the uncommitted files below the session folder.
struct GitGraphStatus: Sendable {
    /// The resolver of the endpoint, for the edges of the status.
    let resolver: GitGraphResolver

    /// The status that the reader of the git verbs gave.
    let status: GitStatus

    /// Resolves `GitStatus.branch`: the branch that HEAD names.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The branch, or `nil` for a detached HEAD and for a
    ///   repository with no commit.
    /// - Throws: The errors of ``GitGraphResolver/branch(named:)``.
    func branch(context _: GitGraphContext, arguments _: NoArguments) async throws -> GitGraphBranch? {
        guard let name = status.branch else {
            return nil
        }
        return try await resolver.branch(named: name)
    }

    /// Resolves `GitStatus.head`: the commit of HEAD.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The commit, or `nil` for a repository with no commit.
    /// - Throws: The errors of ``GitGraphResolver/commit(at:)``.
    func head(context _: GitGraphContext, arguments _: NoArguments) throws -> GitGraphCommit? {
        try resolver.commit(at: GitContext.defaultRef)
    }

    /// Resolves `GitStatus.files`: one page of the uncommitted files, in path
    /// order.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor.
    func files(context _: GitGraphContext, arguments: PageArguments) throws -> GitGraphPage<GitGraphStatusFile> {
        let files = status.allFiles.map { path in
            GitGraphStatusFile(
                resolver: resolver, path: path, oldPath: status.oldPathsOfRenamedFiles[exactly: path],
                isStaged: status.staged.containsBytes(of: path), isUnstaged: status.unstaged.containsBytes(of: path),
                isUntracked: status.untracked.containsBytes(of: path),
                isRenamed: status.renamed.containsBytes(of: path))
        }
        return try GitGraphPage.cut(
            files, arguments: arguments, named: { file in file.path },
            list: PageList("statusFiles"))
    }
}

/// The `GitStatusFile` object: one uncommitted file of the working tree.
struct GitGraphStatusFile: Sendable {
    /// The resolver of the endpoint, for the diff of the file.
    let resolver: GitGraphResolver

    /// The path of the file, relative to the session folder.
    let path: String

    /// The path in HEAD before a staged rename, or `nil`.
    let oldPath: String?

    /// `true` when the index holds a change of the file.
    let isStaged: Bool

    /// `true` when the work folder holds a change that is not in the index,
    /// or a merge conflict.
    let isUnstaged: Bool

    /// `true` when git does not track the file.
    let isUntracked: Bool

    /// `true` for a staged rename.
    let isRenamed: Bool

    /// The id of the file: its path.
    var id: ToolkitID {
        ToolkitID(path)
    }

    /// Resolves `GitStatusFile.diff`: the unified diff from HEAD to the
    /// working tree, as the `files` endpoint gives it.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The diff, or `nil` when the file does not differ from HEAD.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` when libgit2 cannot
    ///   read the repository; `CancellationError` when the task of the call
    ///   is cancelled.
    func diff(context _: GitGraphContext, arguments _: NoArguments) throws -> String? {
        let reader = FilesGraphDiffReader(root: FileWalker.canonicalDirectory(resolver.git.root))
        do {
            return try reader.diff(ofPath: path, renamedFrom: oldPath)?.diff
        } catch FilesGraphError.gitFailed(let reason) {
            throw GitGraphError.gitFailed(reason: reason)
        }
    }
}

// MARK: - Blame

/// The `GitBlame` object: the lines of one file, each with the commit that
/// last changed it.
struct GitGraphBlame: Sendable {
    /// The path of the file, relative to the session folder.
    let path: String

    /// The lines, in line order.
    let lines: [GitGraphBlameLine]

    /// The `startLine` of the rest of the range, or `nil` at its end.
    let nextStartLine: Int?
}

/// Where a line of a blame comes from.
enum GitGraphBlameState: String, Codable, CaseIterable, Sendable {
    /// A commit holds the line.
    case committed = "COMMITTED"

    /// No commit holds the line: the work folder changed it, or git tracks
    /// the file but no commit holds it yet.
    case uncommitted = "UNCOMMITTED"

    /// git does not track the file.
    case untracked = "UNTRACKED"

    /// The state of a state of `tools.git.blame`.
    ///
    /// - Parameter state: The state of the verb.
    init(_ state: BlameLineState) {
        switch state {
        case .committed: self = .committed
        case .uncommitted: self = .uncommitted
        case .untracked: self = .untracked
        }
    }
}

/// The `GitBlameLine` object: one line of a blame.
struct GitGraphBlameLine: Sendable {
    /// The resolver of the endpoint, for the commit of the line.
    let resolver: GitGraphResolver

    /// The line, as `tools.git.blame` gives it.
    let line: BlameLine

    /// Where the line comes from.
    let state: GitGraphBlameState

    /// Resolves `GitBlameLine.commit`: the commit that last changed the line.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The commit, or `nil` when no commit holds the line.
    /// - Throws: The errors of ``GitGraphResolver/commit(at:)``.
    func commit(context _: GitGraphContext, arguments _: NoArguments) throws -> GitGraphCommit? {
        guard let sha = line.sha else {
            return nil
        }
        return try resolver.commit(at: sha)
    }
}

/// The arguments of the lines of a blame: the parameters of
/// `tools.git.blame` with no `rev`.
protocol GitGraphLines: Decodable, Sendable {
    /// The path of the file.
    var path: String { get }

    /// The 1-based first line, or `nil` for the first line.
    var startLine: Int? { get }

    /// The 1-based last line, included, or `nil` for the last line.
    var endLine: Int? { get }

    /// The most lines, or `nil` for the default of the verb.
    var limit: Int? { get }
}

extension GitGraphLines {
    /// The arguments of `tools.git.blame` at a rev.
    ///
    /// - Parameter rev: The rev, or `nil` for the file in the work folder.
    /// - Returns: The arguments.
    func blameArguments(rev: String?) -> BlameArguments {
        BlameArguments(path: path, startLine: startLine, endLine: endLine, limit: limit, rev: rev)
    }
}

/// The arguments of `GitCommit.blame`.
struct GitGraphLinesArguments: GitGraphLines, Codable {
    /// The path of the file.
    let path: String

    /// The 1-based first line, or `nil` for the first line.
    let startLine: Int?

    /// The 1-based last line, included, or `nil` for the last line.
    let endLine: Int?

    /// The most lines, or `nil` for the default of the verb.
    let limit: Int?
}

/// The arguments of `Query.blame`: the parameters of `tools.git.blame`.
struct GitGraphBlameArguments: GitGraphLines, Codable {
    /// The path of the file.
    let path: String

    /// The ref to blame the file at, or `nil` for the file in the work
    /// folder.
    let ref: String?

    /// The 1-based first line, or `nil` for the first line.
    let startLine: Int?

    /// The 1-based last line, included, or `nil` for the last line.
    let endLine: Int?

    /// The most lines, or `nil` for the default of the verb.
    let limit: Int?
}

// MARK: - Diff

/// The `GitDiff` object: a semantic diff, as `tools.git.diff` gives it.
struct GitGraphDiff: Sendable {
    /// The result of the verb.
    let result: GitDiffResult

    /// The identity of the list of the changes: the arguments of the diff, so
    /// that a cursor of another diff gives `INVALID_CURSOR`.
    let list: PageList

    /// Resolves `GitDiff.changes`: one page of the changes, in the order of
    /// the verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The size and the cursor of the page.
    /// - Returns: The page.
    /// - Throws: ``PageError`` for a bad size or cursor.
    func changes(context _: GitGraphContext, arguments: PageArguments) throws -> GitGraphPage<GitGraphEntityChange> {
        let changes = result.changes.enumerated().map { index, change in
            GitGraphEntityChange(index: index, change: change)
        }
        return try GitGraphPage.cut(
            changes, arguments: arguments, id: { change in String(change.index) },
            order: PageOrder { change in .integer(Int64(change.index)) }, list: list)
    }
}

/// The `GitEntityChange` object: one change of a semantic diff.
struct GitGraphEntityChange: Sendable {
    /// The place of the change in the diff, from 0. A change has no other
    /// unique id: two changes can name one entity.
    let index: Int

    /// The change, as `tools.git.diff` gives it.
    let change: DiffChange

    /// The id of the change: its place in the diff.
    var id: ToolkitID {
        ToolkitID(String(index))
    }
}

/// The arguments of `Query.diff`: the parameters of `tools.git.diff`.
struct GitGraphDiffArguments: Codable, Sendable {
    /// The old side of the file mode: a path, or `path@ref`.
    let left: String?

    /// The new side of the file mode: a path, or `path@ref`.
    let right: String?

    /// The old text of the inline mode.
    let leftText: String?

    /// The new text of the inline mode.
    let rightText: String?

    /// The language of the two texts of the inline mode.
    let language: String?
}

// MARK: - Root queries

extension GitGraphResolver {
    /// Resolves `Query.status`: the working tree of the session folder.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: No argument.
    /// - Returns: The status.
    /// - Throws: ``GitGraphError/gitFailed(reason:)`` for a session folder in
    ///   no repository, and for a status that libgit2 cannot read.
    func status(context _: GitGraphContext, arguments _: NoArguments) throws -> GitGraphStatus {
        switch git.status() {
        case .success(let status):
            return GitGraphStatus(resolver: self, status: status)
        case .failure(let rejection):
            throw GitGraphError.gitFailed(reason: rejection.correctiveMessage)
        }
    }

    /// Resolves `Query.blame`: each line of one file, by `tools.git.blame`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The file, the ref and the lines.
    /// - Returns: The blame.
    /// - Throws: The errors of ``blame(_:)``.
    func blame(context _: GitGraphContext, arguments: GitGraphBlameArguments) async throws -> GitGraphBlame {
        try await blame(arguments.blameArguments(rev: arguments.ref))
    }

    /// Resolves `Query.diff`: a semantic diff, by `tools.git.diff`.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The sides of the diff, or none for the working tree.
    /// - Returns: The diff.
    /// - Throws: ``GitGraphError/pathDenied(reason:)`` for a side in a denied
    ///   path; ``GitGraphError/invalidRequest(correction:)`` for a
    ///   correction of the verb, for example a missing side or a side that
    ///   cannot be read.
    func diff(context _: GitGraphContext, arguments: GitGraphDiffArguments) async throws -> GitGraphDiff {
        for side in [arguments.left, arguments.right].compactMap(\.self) {
            try checkPath(DiffFileSpec(parsing: side).path, refusing: [.denied])
        }
        let verb = Diff(context: git)
        let verbArguments = DiffArguments(
            left: arguments.left, right: arguments.right, leftText: arguments.leftText,
            rightText: arguments.rightText, language: arguments.language)
        let result = try await Self.unbudgeted { try await verb.call(arguments: verbArguments) }
        try Self.require(no: result.correction)
        let list = GitGraphPageList.of(
            "diffChanges",
            arguments: [
                arguments.left, arguments.right, arguments.leftText, arguments.rightText, arguments.language,
            ])
        return GitGraphDiff(result: result, list: list)
    }

    /// The blame of one file, by `tools.git.blame`.
    ///
    /// - Parameter arguments: The arguments of the verb.
    /// - Returns: The blame.
    /// - Throws: ``GitGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses; ``GitGraphError/gitFailed(reason:)`` for a session
    ///   folder in no repository; ``GitGraphError/invalidRequest(correction:)``
    ///   for a correction of the verb, for example a bad line range or a file
    ///   that the rev does not hold.
    func blame(_ arguments: BlameArguments) async throws -> GitGraphBlame {
        _ = try location()
        try checkPath(arguments.path)
        let verb = Blame(context: git)
        let result = try await Self.unbudgeted { try await verb.call(arguments: arguments) }
        try Self.require(no: result.correction)
        return GitGraphBlame(
            path: result.path, lines: try result.lines.map(blameLine(of:)), nextStartLine: result.nextStartLine)
    }

    /// The object of one line of `tools.git.blame`.
    ///
    /// - Parameter line: The line of the verb.
    /// - Returns: The object.
    /// - Throws: The `INTERNAL` error of the toolkit for a state that is not
    ///   a ``BlameLineState``: a change of the verb that this type does not
    ///   know yet.
    private func blameLine(of line: BlameLine) throws -> GitGraphBlameLine {
        guard let state = BlameLineState(rawValue: line.state) else {
            throw GraphQLToolkitError.internalFailure(detail: "tools.git.blame gave the unknown state \(line.state).")
        }
        return GitGraphBlameLine(resolver: self, line: line, state: GitGraphBlameState(state))
    }
}

// MARK: - Schema

extension GitGraphAPI {
    /// The name of the `GitStatusFile` type.
    static let statusFileTypeName = "GitStatusFile"

    /// The name of the `GitEntityChange` type.
    static let entityChangeTypeName = "GitEntityChange"

    /// The arguments of the lines of a blame, after the arguments that a
    /// field puts before them.
    ///
    /// A field writes them with `return`, because the argument builder of
    /// Graphiti takes no list.
    ///
    /// - Parameter arguments: The arguments type of the field.
    /// - Returns: The arguments `path`, `startLine`, `endLine` and `limit`.
    static func linesArguments<Arguments: GitGraphLines>(of arguments: Arguments.Type) -> [ArgumentComponent<Arguments>] {
        [
            Argument("path", at: \Arguments.path).description(pathDescription),
            Argument("startLine", at: \Arguments.startLine)
                .description("The 1-based first line to blame. None: the first line."),
            Argument("endLine", at: \Arguments.endLine)
                .description("The 1-based last line to blame, included. None: the last line."),
            Argument("limit", at: \Arguments.limit)
                .description("The most lines to give. None: each line of the range. nextStartLine then reads the rest."),
        ]
    }

    /// The `GitStatus` type.
    ///
    /// - Returns: The type.
    static func statusType() -> SchemaType {
        Type(GitGraphStatus.self, as: "GitStatus") {
            Field("branch", at: GitGraphStatus.branch)
                .description(
                    "The branch that HEAD names, or null for a detached HEAD and for a repository with no commit.")
            Field("head", at: GitGraphStatus.head)
                .description("The commit of HEAD, or null for a repository with no commit.")
            Field("isClean", at: \.status.isClean)
                .description("True when no file below the session folder differs from HEAD.")
            Field("files", at: GitGraphStatus.files) { return pageArguments(of: PageArguments.self) }
                .description("Each uncommitted file below the session folder, in path order. " + deniedFilesSentence)
        }
        .description("The working tree of the session folder: its uncommitted files.")
    }

    /// The `GitStatusFile` type.
    ///
    /// - Returns: The type.
    static func statusFileType() -> SchemaType {
        Type(GitGraphStatusFile.self, as: statusFileTypeName) {
            Field("id", at: \.id).description("The id of the file: its path.")
            Field("path", at: \.path).description("The path of the file, relative to the session folder.")
            Field("oldPath", at: \.oldPath).description("The path in HEAD before a staged rename, or null.")
            Field("isStaged", at: \.isStaged).description("True when the index holds a change of the file.")
            Field("isUnstaged", at: \.isUnstaged)
                .description("True when the work folder holds a change that is not in the index, or a merge conflict.")
            Field("isUntracked", at: \.isUntracked).description("True when git does not track the file.")
            Field("isRenamed", at: \.isRenamed).description("True for a staged rename from oldPath.")
            Field("diff", at: GitGraphStatusFile.diff)
                .description(
                    "The unified diff from HEAD to the working tree, as the files endpoint gives it, or null when the "
                        + "file does not differ from HEAD. A side that is not UTF-8 text gives a 'Binary files ... "
                        + "differ' line.")
        }
        .description("One uncommitted file of the working tree.")
    }

    /// The `GitBlameState` enum.
    ///
    /// - Returns: The type.
    static func blameStateEnum() -> SchemaType {
        Enum(GitGraphBlameState.self, as: "GitBlameState") {
            Value(.committed).description("A commit holds the line.")
            Value(.uncommitted)
                .description("The work folder changed the line, or git tracks the file but no commit holds it yet.")
            Value(.untracked).description("git does not track the file.")
        }
        .description("Where a line of a blame comes from.")
    }

    /// The `GitBlame` type.
    ///
    /// - Returns: The type.
    static func blameType() -> SchemaType {
        Type(GitGraphBlame.self, as: "GitBlame") {
            Field("path", at: \.path).description("The path of the file, relative to the session folder.")
            Field("lines", at: \.lines).description("One line for each line of the range, in line order.")
            Field("nextStartLine", at: \.nextStartLine)
                .description("The startLine of the rest of the range, or null at the end of the range.")
        }
        .description("The lines of one file, each with the commit that last changed it, as tools.git.blame gives them.")
    }

    /// The `GitBlameLine` type.
    ///
    /// - Returns: The type.
    static func blameLineType() -> SchemaType {
        Type(GitGraphBlameLine.self, as: "GitBlameLine") {
            Field("line", at: \.line.line).description("The 1-based number of the line in the file.")
            Field("text", at: \.line.text).description("The text of the line, with no newline.")
            Field("state", at: \.state).description("Where the line comes from.")
            Field("commit", at: GitGraphBlameLine.commit)
                .description("The commit that last changed the line, or null when state is not COMMITTED.")
        }
        .description("One line of a blame.")
    }

    /// The `GitDiffSummary` type.
    ///
    /// - Returns: The type.
    static func diffSummaryType() -> SchemaType {
        Type(DiffSummary.self, as: "GitDiffSummary") {
            Field("files", at: \.files)
                .description("The number of files with at least one change. The inline mode counts its one text pair.")
            Field("added", at: \.added).description("The number of added entities.")
            Field("modified", at: \.modified).description("The number of modified entities.")
            Field("deleted", at: \.deleted).description("The number of deleted entities.")
            Field("moved", at: \.moved).description("The number of entities that moved to another file.")
            Field("renamed", at: \.renamed).description("The number of renamed entities.")
        }
        .description("The counts of the changes of a semantic diff.")
    }

    /// The `GitEntityChange` type.
    ///
    /// - Returns: The type.
    static func entityChangeType() -> SchemaType {
        Type(GitGraphEntityChange.self, as: entityChangeTypeName) {
            Field("id", at: \.id).description("The id of the change: its place in the diff, from 0.")
            Field("changeType", at: \.change.changeType)
                .description("What happened to the entity: added, modified, deleted, moved, or renamed.")
            Field("entityType", at: \.change.entityType)
                .description(
                    "The kind of the entity, for example function, class, or property; lines for changed lines that "
                        + "no entity holds.")
            Field("entityName", at: \.change.entityName).description("The name of the entity.")
            Field("entityId", at: \.change.entityId).description("The id of the entity.")
            Field("filePath", at: \.change.filePath)
                .description("The path of the file that holds the entity, relative to the session folder.")
            Field("oldFilePath", at: \.change.oldFilePath)
                .description("The path of the file that held the entity before a move, or null.")
            Field("isStructuralChange", at: \.change.isStructuralChange)
                .description(
                    "For a modified entity: true when its structure changed, false when only comments or format "
                        + "changed; null otherwise.")
            Field("beforeContent", at: \.change.beforeContent)
                .description("The source text of the entity before the change, or null for an added entity.")
            Field("afterContent", at: \.change.afterContent)
                .description("The source text of the entity after the change, or null for a deleted entity.")
        }
        .description("One changed entity of a semantic diff, or one changed run of lines that no entity holds.")
    }

    /// The `GitDiff` type.
    ///
    /// - Returns: The type.
    static func diffType() -> SchemaType {
        Type(GitGraphDiff.self, as: "GitDiff") {
            Field("summary", at: \.result.summary).description("The counts of the changes.")
            Field("changes", at: GitGraphDiff.changes) { return pageArguments(of: PageArguments.self) }
                .description("The changes, file by file, in the order of tools.git.diff.")
        }
        .description("A semantic diff, as tools.git.diff gives it: the counts and the changes of the entities.")
    }

    /// The `Query.status` field.
    ///
    /// - Returns: The field.
    static func statusField() -> SchemaField {
        Field("status", at: GitGraphResolver.status)
            .description(
                "The working tree of the session folder. A session folder in no git repository gives GIT_FAILED.")
    }

    /// The `Query.blame` field.
    ///
    /// - Returns: The field.
    static func blameField() -> SchemaField {
        Field("blame", at: GitGraphResolver.blame) {
            return [
                Argument("ref", at: \GitGraphBlameArguments.ref)
                    .description("\(refDescription) None: the file in the work folder.")
            ] + linesArguments(of: GitGraphBlameArguments.self)
        }
        .description(
            "Each line of one file, with the commit that last changed it, as tools.git.blame gives them. A bad line "
                + "range, a file that the ref does not hold and a binary file give INVALID_GIT_REQUEST.")
    }

    /// The `Query.diff` field.
    ///
    /// - Returns: The field.
    static func diffField() -> SchemaField {
        Field("diff", at: GitGraphResolver.diff) {
            Argument("left", at: \.left)
                .description(
                    "The old side for the file mode: a path, or path@ref to read the file at a ref. Give it with "
                        + "right.")
            Argument("right", at: \.right)
                .description("The new side for the file mode: a path, or path@ref. A path with no ref reads the work "
                    + "folder. Give it with left.")
            Argument("leftText", at: \.leftText)
                .description("The old source text for the inline mode. Give it with rightText and language.")
            Argument("rightText", at: \.rightText)
                .description("The new source text for the inline mode. Give it with leftText and language.")
            Argument("language", at: \.language)
                .description(
                    "The language of the inline texts, for example swift, rust, typescript, or python. An unknown "
                        + "language compares chunks of lines.")
        }
        .description(
            "A semantic diff, as tools.git.diff gives it: of two texts, of two files, or with no argument of each "
                + "uncommitted file against HEAD. A missing side and a side that cannot be read give "
                + "INVALID_GIT_REQUEST.")
    }
}
