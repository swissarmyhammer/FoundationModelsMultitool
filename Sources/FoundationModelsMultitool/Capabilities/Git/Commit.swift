// `Commit` — the `tools.git.commit` verb.
//
// git.md § "Verbs": `tools.git.commit` takes `ref?`, and gives the facts of
// one commit: the author, the date, the full message, the parents, and the
// changed files with their line counts. It is the same as the `git_show` tool
// of docker-agent. The `LibGit2` layer (`LibGit2CommitDetail.swift`) reads the
// commit, and this verb calls only that layer, never the C API (git.md §
// "Decisions", item 10).
//
// The verb is a plain `FoundationModels.Tool` that holds the context of the
// git capability, in the pattern of `Capabilities/Files/Glob.swift`. The
// capability supplies the noun, thus this verb's `name` is the bare `commit`
// and the surface path renders as `tools.git.commit`.
//
// Each path is relative to the root, and a file outside the root is not in
// the list (git.md § "Decisions", item 8), the same as in `tools.git.status`.
// A rename from outside the root is a new file below the root, and a rename
// from the root to a path outside the root is a removal of the old path.
//
// The files are a list, thus they come in pages of `ListPaging.defaultSize`
// with a cursor: the decision of the user of 2026-12-07 (card
// `01M988B2M8R3ZCWRV2Z9W21DQJ`). `limit` gives another count, with no maximum.
// `total` is the number of files of the commit below the root: the read of the
// commit holds each file. `nextCursor` holds the sha of
// the commit and the number of files before the next page (`GitPageCursor`),
// thus a new commit between two calls does not move a page when the ref is a
// branch or HEAD. A call that a host mounts directly has a text budget; a page
// that does not fit in it gives the files that fit, and `nextCursor` names the
// first file that was cut (`ModelTextRoom+Pages.swift`).
//
// A commit the verb cannot read stays IN BAND, as a `correction` beside no
// commit. It is never thrown: a limit out of range, a wrong cursor, an unknown
// ref, a ref that names no commit, a root in no repository, and a failed read
// are each a mistake or a fact the model reads inside the same answer. A
// thrown error would end the answer instead. The one thrown error is the
// cancel of the task of the call: the call of `runCode` ended, and nobody
// reads the answer.

import Foundation
import FoundationModels
import libgit2
import FoundationModelsExtras

/// The arguments of `tools.git.commit`: the ref of the commit to show, the
/// largest number of files, and the cursor of a page before.
@Generable
struct CommitArguments {

    /// The ref of the commit, or `nil` for HEAD.
    @Guide(
        description:
            "The ref of the commit to show: a branch, a tag, a sha, or a form such as HEAD~1. "
            + "Omit it to show HEAD.")
    var ref: String?

    /// The largest number of files, or `nil` for `ListPaging.defaultSize`.
    ///
    /// The guide carries ``minimumLimit``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The largest number of files to give. Omit it to give a page of \(ListPaging.defaultSize).",
        .minimum(CommitArguments.minimumLimit))
    var limit: Int?

    /// The `nextCursor` of a result before, or `nil` for the first page.
    @Guide(
        description:
            "The nextCursor of the result before, to read the next page of files. Give the same limit and no "
            + "ref. Omit it to read the first page.")
    var cursor: String?
}

extension CommitArguments {

    /// The smallest accepted `limit`: one file. The limit has no maximum,
    /// because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLimit = 1
}

/// One file that the commit of `tools.git.commit` changes.
@Generable(description: "one file that the commit changes, with its line counts.")
struct CommitFile {

    /// The path of the file after the commit, relative to the session root.
    @Guide(
        description:
            "The path of the file after the commit, relative to the session root. For a deleted file, "
            + "the path before the commit.")
    var path: String

    /// The path of the file before the commit, only for a rename.
    @Guide(description: "The path before the commit, relative to the session root; null when the file is not renamed.")
    var oldPath: String?

    /// The change: added, modified, deleted, or renamed.
    @Guide(description: "The change: added, modified, deleted, or renamed.")
    var status: String

    /// The number of lines that the commit adds, or `nil` for a binary file.
    @Guide(description: "The number of lines that the commit adds to the file; null for a binary file.")
    var additions: Int?

    /// The number of lines that the commit removes, or `nil` for a binary
    /// file.
    @Guide(description: "The number of lines that the commit removes from the file; null for a binary file.")
    var deletions: Int?
}

/// The result of `tools.git.commit`: the facts of one commit, or the
/// correction that says why there is none.
///
/// `correction` and the facts are exclusive. A result that answers a commit
/// carries no correction, and a correction carries empty facts, no parent, no
/// file, no cap, and no cursor.
@Generable(description: "the facts of one commit, or the correction that says why there is none.")
struct CommitResult {

    /// The full sha of the commit.
    @Guide(description: "The full sha of the commit; empty when there is a correction.")
    var sha: String

    /// The first characters of the sha.
    @Guide(description: "The short form of the sha: its first characters.")
    var shortSha: String

    /// The author of the commit.
    @Guide(description: "The author name of the commit.")
    var author: String

    /// The author date of the commit in ISO 8601 (UTC).
    @Guide(description: "The author date of the commit in ISO 8601 (UTC).")
    var date: String

    /// The full message of the commit: the subject, and the body after it.
    @Guide(description: "The full message of the commit: the subject, and the body after it.")
    var message: String

    /// The full sha of each parent, the first parent first.
    @Guide(description: "The full sha of each parent, the first parent first; empty for the first commit.")
    var parents: [String]

    /// One page of the files below the root that the commit changes against
    /// its first parent.
    @Guide(
        description: "One page of the files below the session root that the commit changes against its first parent.")
    var files: [CommitFile]

    /// Whether more files follow the last one, thus ``nextCursor`` names the
    /// next page.
    @Guide(description: "True when more files follow the last one; give nextCursor as cursor to read them.")
    var isCapped: Bool

    /// The cursor of the next page of files, or `nil` when no file follows.
    @Guide(
        description:
            "The cursor of the next page of files: give it as cursor to read the next files. Null when no file "
            + "follows.")
    var nextCursor: String?

    /// The number of files below the root that the commit changes, also the
    /// files of the other pages; `nil` with a correction.
    @Guide(description: "The number of files of the commit, on each page; null when there is a correction.")
    var total: Int?

    /// Why the verb answered no commit, or `nil` when the commit stands.
    @Guide(description: "Why the verb answered no commit; null when the commit stands.")
    var correction: String?
}

extension Commit {

    // MARK: Bounds

    /// The bound on `limit`: a file count of
    /// ``CommitArguments/minimumLimit`` or more.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "file count", minimum: CommitArguments.minimumLimit)

    // MARK: Corrective text

    /// The description of a read that libgit2 could not make, before the
    /// `: ref` suffix.
    private static let failedCommitDescription = "git commit failed"

    // MARK: Execution

    /// Reads the commit of the ref, or answers the correction that says why
    /// there is none.
    ///
    /// Checks the limit and the cursor, then the repository of the root, then
    /// reads the commit through the `LibGit2` layer, and keeps the files below
    /// the root. The page of the files then fits in the budget of the call.
    /// Each recoverable failure comes back as the `correction` field of the
    /// result.
    ///
    /// - Parameter arguments: The ref, the limit, and the cursor.
    /// - Returns: The facts of the commit with one page of its files, or the
    ///   correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func call(arguments: CommitArguments) async throws -> CommitResult {
        let found = Self.start(of: arguments).flatMap { start in
            read(at: start.ref).map { (detail, files) in (start, detail, files) }
        }
        try Task.checkCancellation()
        switch found {
        case .failure(let rejection):
            return Self.corrective(rejection.correctiveMessage)
        case .success(let (start, detail, files)):
            let page = files.dropFirst(start.skip).prefix(arguments.limit ?? ListPaging.defaultSize)
            let hasMore = start.skip + page.count < files.count
            let place = FilePlace(skip: start.skip, total: files.count)
            return try await ModelTextRoom.fitPage(
                Self.result(of: detail, files: Array(page), place: place, hasMore: hasMore), count: page.count,
                in: ToolContext.current?.modelTextBudget, text: { $0.generatedContent.jsonString }, cut: Self.messageCut
            ) { count in
                Self.result(
                    of: detail, files: Array(page.prefix(count)), place: place, hasMore: hasMore || count < page.count)
            }
        }
    }

    // MARK: Steps

    /// The commit and the place of the page: the cursor, or the `ref`
    /// argument and the first file.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The commit to read, as a ref, and the number of files before
    ///   the page; or the correction for a limit out of range, a cursor with a
    ///   `ref`, and a wrong cursor.
    private static func start(of arguments: CommitArguments) -> Result<GitPageStart, CorrectiveRejection> {
        if let message = limitBound.violation(arguments.limit) {
            return .failure(CorrectiveRejection(correctiveMessage: message))
        }
        return GitPageStart.of(ref: arguments.ref, skip: nil, cursor: arguments.cursor)
    }

    /// Reads the commit of a ref, and the files below the root that it
    /// changes. A file whose path, or whose path before a rename, is in a
    /// denied path of the host is not in the list.
    ///
    /// - Parameter ref: The ref of the commit.
    /// - Returns: The detail and the files, or the correction for a root in no
    ///   repository, an unknown ref, and a failed read.
    private func read(at ref: String) -> Result<(LibGit2CommitDetail, [CommitFile]), CorrectiveRejection> {
        context.repository.flatMap { location in
            GitContext.read(at: ref, in: location, failedDescription: Self.failedCommitDescription) {
                repository throws(LibGit2Error) in
                // The result tells of each file whether the commit changed it, and counts the changed lines.
                if let commit = try repository.commit(forRevision: ref) {
                    defer { git_commit_free(commit) }
                    try repository.noteReads(
                        ofCommit: commit, limitedTo: nil,
                        omitting: context.deniedPathCheck(below: location.workDirectory))
                }
                return try repository.commitDetail(forRevision: ref)
            }
            .map { detail in
                // The check reads the paths of the repository, before the root
                // rule: a rename from a denied path outside the root is a new
                // file for the root, and it holds the content of that path.
                let openFiles = context.deniedPathCheck(below: location.workDirectory).map { isDenied in
                    detail.files.filter { stat in ![stat.path, stat.oldPath].compactMap(\.self).contains(where: isDenied) }
                } ?? detail.files
                return (detail, openFiles.compactMap { stat in Self.file(of: stat, in: location) })
            }
        }
    }

    /// The result of a commit detail with one page of its files.
    ///
    /// - Parameters:
    ///   - detail: The detail that the `LibGit2` layer gave.
    ///   - files: The files of the page.
    ///   - place: The number of files before the page, and of the commit.
    ///   - hasMore: Whether more files follow the page.
    /// - Returns: The result, with the cursor of the first file that the page
    ///   does not hold.
    private static func result(
        of detail: LibGit2CommitDetail, files: [CommitFile], place: FilePlace, hasMore: Bool
    ) -> CommitResult {
        CommitResult(
            sha: detail.facts.sha, shortSha: detail.facts.shortSha, author: detail.facts.author,
            date: detail.facts.formattedDate, message: detail.message, parents: detail.parentShas,
            files: files, isCapped: hasMore,
            nextCursor: hasMore ? GitPageCursor(sha: detail.facts.sha, skip: place.skip + files.count).text : nil,
            total: place.total, correction: nil)
    }

    /// The cut of a page whose first file alone does not fit: the message of
    /// the commit, with a mark that names the verb with the rest.
    private static let messageCut = ModelTextRoom.PageCut<CommitResult>(
        parts: { page in
            [ModelTextRoom.Part(text: page.message) { _ in "The rest of the message is in tools.git.show with ref \(page.sha)." }]
        },
        showing: { page, texts in
            var shown = page
            if let message = texts.first?.text { shown.message = message }
            return shown
        })

    /// The file of one changed file, as the root sees it.
    ///
    /// A file below the root keeps its status, with each path relative to the
    /// root. A rename from outside the root is added: the root did not hold
    /// the old path. A rename from the root to a path outside the root is
    /// deleted at its old path: the root does not hold the new path. The line
    /// counts are the counts of the commit for that file.
    ///
    /// - Parameters:
    ///   - stat: The file that the `LibGit2` layer gave.
    ///   - location: The repository of the root.
    /// - Returns: The file, or `nil` when no path of it is below the root.
    private static func file(of stat: LibGit2FileStat, in location: GitRepositoryLocation) -> CommitFile? {
        let oldPath = stat.oldPath.flatMap(location.rootRelativePath(fromRepositoryPath:))
        guard let path = location.rootRelativePath(fromRepositoryPath: stat.path) else {
            return oldPath.map { oldPath in
                file(of: stat, path: oldPath, oldPath: nil, status: LibGit2FileStat.deletedStatus)
            }
        }
        let isRenameIntoTheRoot = stat.oldPath != nil && oldPath == nil
        let status = isRenameIntoTheRoot ? LibGit2FileStat.addedStatus : stat.status
        return file(of: stat, path: path, oldPath: oldPath, status: status)
    }

    /// The file of one changed file, with its paths and its status as the
    /// root sees them, and its line counts.
    ///
    /// - Parameters:
    ///   - stat: The file that the `LibGit2` layer gave.
    ///   - path: The path relative to the root.
    ///   - oldPath: The old path relative to the root, or `nil`.
    ///   - status: The status as the root sees it.
    /// - Returns: The file.
    private static func file(
        of stat: LibGit2FileStat,
        path: String,
        oldPath: String?,
        status: String
    ) -> CommitFile {
        CommitFile(
            path: path, oldPath: oldPath, status: status, additions: stat.additions, deletions: stat.deletions)
    }

    // MARK: Corrective results

    /// A result that carries only a correction: empty facts, no parent, no
    /// file, no cap, and no cursor.
    ///
    /// - Parameter message: The correction the model reads and acts on.
    /// - Returns: The corrective ``CommitResult``.
    private static func corrective(_ message: String) -> CommitResult {
        CommitResult(
            sha: "", shortSha: "", author: "", date: "", message: "", parents: [], files: [], isCapped: false,
            nextCursor: nil, total: nil, correction: message)
    }
}

/// Gives the facts of one commit: the author, the date, the full message, the
/// parents, and the changed files with their line counts.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const commit = await tools.git.commit({ ref: "HEAD~1" });
/// ```
///
/// The contract: the sha, the short sha, the author, the author date in ISO
/// 8601, the full message, the sha of each parent, and the files that the
/// commit changes against its first parent, each with its status and its line
/// counts. The ref is a branch, a tag, a sha, or a form such as `HEAD~1`; with
/// no ref, the verb reads HEAD. Each path is relative to the root, and a file
/// outside the root is not in the list. The files come in pages of
/// `ListPaging.defaultSize` files, or of `limit` files, with the `total` of the
/// files; `isCapped` says that more files
/// follow, and `nextCursor` reads them. The verb only reads. A limit out of
/// range, a wrong cursor, an unknown ref, a ref that names no commit, a root in
/// no repository, and a failed read each come back as a `correction`, not as an
/// error.
struct Commit: Tool {

    /// The verb this tool renders as, which the git noun stands in front of:
    /// `tools.git.commit`.
    let name = "commit"

    /// The usage instructions, as the model reads them.
    let description = """
        commit only reads: it shows one commit and changes nothing. It gives the sha, the short \
        sha, the author, the date, the full message, the sha of each parent, and the files that \
        the commit changes against its first parent, each with its status (added, modified, \
        deleted, or renamed) and the number of lines it adds and removes (null for a binary \
        file). ref is a branch, a tag, a sha, or a form such as HEAD~1; omit it to show HEAD. \
        Each path is relative to the session root, and a file outside the session root is not \
        in the list. files is one page: limit is the largest number of files: \(ListPaging.defaultSize) \
        when omitted, and a given limit has no upper bound. total is the number of files of the \
        commit. When isCapped is true, more files follow: give nextCursor \
        as cursor, with the same limit and no ref, to read the next page. A limit out of range, a \
        wrong cursor, an unknown ref, a ref that names no commit, and a root in no git repository \
        each come back as a correction rather than as an error — read it, correct the call, and \
        ask again.
        """

    /// The session context this verb reads against, which the git capability
    /// owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Commit(context:)`.
    let context: GitContext
}

/// The place of one page of the files of `tools.git.commit` in the list of
/// the files of the commit.
private struct FilePlace {

    /// The number of files before the page.
    let skip: Int

    /// The number of files of the commit below the root.
    let total: Int
}
