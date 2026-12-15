// `Log` — an engine of the `git` GraphQL group.
//
// git.md § "Verbs": `log` of the group `git` takes `ref?`, `path?`, and `limit?`, and
// gives the commits with sha, author, date, and subject. The source MCP tool
// has no log; the revwalk is new. The `LibGit2` layer (`LibGit2Log.swift`)
// walks the commits, and this verb calls only that layer, never the C API
// (git.md § "Decisions", item 10).
//
// The engine is a plain `FoundationModels.Tool` that holds the context of the
// git capability, in the pattern of `Capabilities/Files/Glob.swift`. No
// registry mounts it as a verb: the `git` GraphQL group calls it.
//
// The log gives pages of `ListPaging.defaultSize` commits with a cursor: the
// decision of the user of 2026-12-07 (card `01M988B2M8R3ZCWRV2Z9W21DQJ`).
// `limit` gives another count, with no maximum. `total` is the number of
// commits of the whole log; a log with a path has a null `total`, because the
// count reads the tree diff of each commit of the history. Each call is one
// walk of the whole history (the sort reads each commit first), thus a snippet
// that reads the whole log gives `limit: total` in one call, and does not read
// it page by page. `nextCursor` holds the sha that the ref named at the first
// call and the number of commits before the next page (`GitPageCursor`), thus
// a new commit between two calls does not move a page. The sha of the last
// commit as the next ref is not a cursor: the next walk gives that commit a
// second time, and it loses the commits of the other branch of a merge. `skip`
// leaves out that number of commits from the start of this log, in its order
// and after its path filter. That is not always `git log --skip`: the order of
// a merge history can differ (each commit before its parents, then by time),
// and the path filter reads the first parent of a merge, where `git log`
// simplifies the history. A call that a
// host mounts directly has a text budget; a page that does not fit in it gives
// the commits that fit, and `nextCursor` names the first commit that was cut
// (`ModelTextRoom+Pages.swift`). The path goes through the `PathGuard` of the
// context, the same as the path of `show` of the group `git`.
//
// A log the verb cannot make stays IN BAND, as a `correction` beside no
// commit. It is never thrown: a limit or a skip out of range, a wrong cursor,
// an unknown ref, a path outside the root, a root in no repository, and a
// failed walk are each a mistake or a fact the model reads inside the same
// answer. A thrown error would end the answer instead. The one thrown error is
// the cancel of the task of the call: the call of `runCode` ended, and nobody
// reads the answer.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The arguments of `log` of the group `git`: where the log starts, the path that each
/// commit must change, the number of commits to leave out, the largest number
/// of commits, and the cursor of a page before.
@Generable
struct LogArguments {

    /// The ref to start the log at, or `nil` for HEAD.
    @Guide(
        description:
            "The ref to start the log at: a branch, a tag, a sha, or a form such as HEAD~1. "
            + "Omit it to start at HEAD.")
    var ref: String?

    /// The path that each commit must change, or `nil` for each commit.
    @Guide(
        description:
            "Give only the commits that change this file or a file below this folder, absolute or "
            + "relative to the session root. Omit it to give each commit.")
    var path: String?

    /// The number of commits to leave out before the first commit of the
    /// result, or `nil` for none.
    ///
    /// The guide carries ``minimumSkip``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description:
            "The number of commits to leave out from the start of this log, in its order and after its path "
            + "filter. Omit it to start at the newest commit. To read the next page, give nextCursor as cursor "
            + "instead.",
        .minimum(LogArguments.minimumSkip))
    var skip: Int?

    /// The largest number of commits, or `nil` for
    /// `ListPaging.defaultSize`.
    ///
    /// The guide carries ``minimumLimit``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description:
            "The largest number of commits to give, newest first. Omit it to give a page of "
            + "\(ListPaging.defaultSize). Give total to read the whole log in one call.",
        .minimum(LogArguments.minimumLimit))
    var limit: Int?

    /// The `nextCursor` of a result before, or `nil` for the first page.
    @Guide(
        description:
            "The nextCursor of the result before, to read the next page. Give the same path and limit, and "
            + "no ref and no skip. Omit it to read the first page.")
    var cursor: String?

    /// A text that the message of each commit must have, with no case, or
    /// `nil` for each commit.
    @Guide(
        description:
            "Give only the commits whose message has this text, with no case, as git log -i --grep reads a fixed "
            + "string. Omit it to give each commit.")
    var message: String?
}

extension LogArguments {

    /// The smallest accepted `limit`: one commit. The limit has no maximum,
    /// because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLimit = 1

    /// The smallest accepted `skip`: no commit to leave out. The skip has no
    /// maximum; a skip after the end gives no commit.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumSkip = 0
}

/// One commit of `log` of the group `git`.
@Generable(description: "one commit of the log.")
struct LogCommit {

    /// The full sha of the commit.
    @Guide(description: "The full sha of the commit.")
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

    /// The subject of the commit: the first line of its message.
    @Guide(description: "The subject of the commit: the first line of its message.")
    var subject: String
}

/// The result of `log` of the group `git`: one page of the commits, newest first, or
/// the correction that says why there is none.
///
/// `correction` and the commits are exclusive. A log that answers commits
/// carries no correction, and a correction carries no commit, no cap, and no
/// cursor.
@Generable(description: "one page of the commits, newest first, or the correction that says why there is none.")
struct LogResult {

    /// The commits, newest first.
    @Guide(description: "The commits, newest first.")
    var commits: [LogCommit]

    /// Whether more commits stand behind the last one, thus ``nextCursor``
    /// names the next page.
    @Guide(description: "True when more commits stand behind the last one; give nextCursor as cursor to read them.")
    var isCapped: Bool

    /// The cursor of the next page, or `nil` when no commit follows.
    @Guide(
        description:
            "The cursor of the next page: give it as cursor, with the same path, to read the next commits. "
            + "A new commit between two calls does not move the page. Null when no commit follows.")
    var nextCursor: String?

    /// The number of commits of the whole log, or `nil` for a log with a
    /// path.
    @Guide(
        description:
            "The number of commits of the whole log, also the commits before this page. Null with a path: "
            + "the count would read the diff of each commit. Give it as limit to read the whole log in one call.")
    var total: Int?

    /// Why the log answered no commit, or `nil` when the commits stand.
    @Guide(description: "Why the log answered no commit; null when the commits stand.")
    var correction: String?
}

extension Log {

    // MARK: Bounds

    /// The bound on `limit`: a commit count of ``LogArguments/minimumLimit``
    /// or more.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "commit count", minimum: LogArguments.minimumLimit)

    /// The bound on `skip`: a commit count of ``LogArguments/minimumSkip`` or
    /// more.
    private static let skipBound = BoundParameter(
        parameterName: "skip", typeDescription: "commit count", minimum: LogArguments.minimumSkip)

    // MARK: Corrective text

    /// The description of a walk that libgit2 could not make, before the
    /// `: ref` suffix.
    private static let failedLogDescription = "git log failed"

    // MARK: Execution

    /// Walks one page of the commits of the ref, or answers the correction
    /// that says why there is none.
    ///
    /// Checks the bounds and the cursor, then the repository of the root,
    /// then the path through the context's ``PathGuard``, and walks the
    /// commits through the `LibGit2` layer. The page then fits in the budget
    /// of the call. Each recoverable failure comes back as the `correction`
    /// field of the result.
    ///
    /// - Parameter arguments: The ref, the path, the skip, the limit, and the
    ///   cursor.
    /// - Returns: The commits, newest first, or the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func call(arguments: LogArguments) async throws -> LogResult {
        let found = Self.start(of: arguments).flatMap { start in
            walk(from: start, arguments: arguments).map { log in (start, log) }
        }
        try Task.checkCancellation()
        switch found {
        case .failure(let rejection):
            return Self.corrective(rejection.correctiveMessage)
        case .success(let (start, log)):
            return try await ModelTextRoom.fitPage(
                Self.page(of: log, from: start, count: log.commits.count), count: log.commits.count,
                in: ToolContext.current?.modelTextBudget, text: { $0.generatedContent.jsonString }, cut: Self.subjectCut
            ) { count in Self.page(of: log, from: start, count: count) }
        }
    }

    // MARK: Steps

    /// Where the call starts: the cursor, or the `ref` and `skip` arguments.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The start, or the correction for a bound out of range, a
    ///   cursor with a `ref` or a `skip`, and a wrong cursor.
    private static func start(of arguments: LogArguments) -> Result<GitPageStart, CorrectiveRejection> {
        if let message = limitBound.violation(arguments.limit) ?? skipBound.violation(arguments.skip) {
            return .failure(CorrectiveRejection(correctiveMessage: message))
        }
        return GitPageStart.of(ref: arguments.ref, skip: arguments.skip, cursor: arguments.cursor)
    }

    /// Walks the commits of one call.
    ///
    /// - Parameters:
    ///   - start: Where the call starts.
    ///   - arguments: The arguments of the call.
    /// - Returns: The log, or the correction for a root in no repository, a
    ///   path that the guard refuses, an unknown ref, and a failed walk.
    private func walk(from start: GitPageStart, arguments: LogArguments) -> Result<LibGit2Log, CorrectiveRejection> {
        context.repository.flatMap { location in
            repositoryPath(of: arguments.path, in: location).flatMap { path in
                GitContext.read(at: start.ref, in: location, failedDescription: Self.failedLogDescription) {
                    repository throws(LibGit2Error) in
                    try repository.log(
                        fromRevision: start.ref, touching: path, matching: arguments.message, skip: start.skip,
                        limit: arguments.limit ?? ListPaging.defaultSize)
                }
            }
        }
    }

    /// Sends the optional path argument through the path guard.
    ///
    /// - Parameters:
    ///   - path: The path argument, or `nil`.
    ///   - location: The repository of the root.
    /// - Returns: The repository path, `nil` for no path argument, or the
    ///   correction for a path that the guard refuses.
    private func repositoryPath(
        of path: String?,
        in location: GitRepositoryLocation
    ) -> Result<String?, CorrectiveRejection> {
        guard let path else { return .success(nil) }
        return context.repositoryPath(of: path, in: location).map { $0 }
    }

    /// The page with the first commits of a log.
    ///
    /// - Parameters:
    ///   - log: The log of the call.
    ///   - start: Where the call starts.
    ///   - count: The number of the first commits of `log` on the page.
    /// - Returns: The page, with the cursor of the first commit that it does
    ///   not hold.
    private static func page(of log: LibGit2Log, from start: GitPageStart, count: Int) -> LogResult {
        let isCapped = count < log.commits.count || log.hasMore
        return LogResult(
            commits: log.commits.prefix(count).map(row), isCapped: isCapped,
            nextCursor: isCapped ? GitPageCursor(sha: log.startSha, skip: start.skip + count).text : nil,
            total: log.total, correction: nil)
    }

    /// The cut of a page whose first commit alone does not fit: the subject
    /// of that commit, with a mark that names the verb with the rest.
    private static let subjectCut = ModelTextRoom.PageCut<LogResult>(
        parts: { page in
            page.commits.prefix(1).map { commit in
                ModelTextRoom.Part(text: commit.subject) { _ in
                    "The rest of the subject is in the field commit of the group git with ref \(commit.sha)."
                }
            }
        },
        showing: { page, texts in
            var shown = page
            if let subject = texts.first?.text, !shown.commits.isEmpty { shown.commits[0].subject = subject }
            return shown
        })

    /// The row of one commit.
    ///
    /// - Parameter commit: The facts of the commit.
    /// - Returns: The row.
    private static func row(_ commit: LibGit2Commit) -> LogCommit {
        LogCommit(
            sha: commit.sha, shortSha: commit.shortSha, author: commit.author,
            date: commit.formattedDate, subject: commit.subject)
    }

    // MARK: Corrective results

    /// A result that carries only a correction: no commit, no cap, and no
    /// cursor.
    ///
    /// - Parameter message: The correction the model reads and acts on.
    /// - Returns: The corrective ``LogResult``.
    private static func corrective(_ message: String) -> LogResult {
        LogResult(commits: [], isCapped: false, nextCursor: nil, total: nil, correction: message)
    }
}

/// Gives one page of the commits that a ref reaches, newest first.
///
/// The contract: at most `limit` commits (`ListPaging.defaultSize` when the
/// call names none), newest first, each with the sha, the short sha, the author, the
/// author date in ISO 8601, and the subject. The ref is a branch, a tag, a
/// sha, or a form such as `HEAD~1`; with no ref, the log starts at HEAD. A
/// path keeps only the commits that change the file at the path, or a file
/// below the folder at the path. `skip` leaves out that number of commits
/// from the start of the log, in its order and after its path filter.
/// `isCapped` says that more commits stand behind the last one, and
/// `nextCursor` reads them; a new commit between two calls does not move a
/// page. `total` is the number of commits of the whole log, or `nil` with a
/// path. The path is bounded through the session's ``PathGuard``. A limit or a
/// skip out of range, a wrong cursor, an unknown ref, a path outside the root,
/// a root in no repository, and a failed walk each come back as a
/// `correction`, not as an error.
struct Log: Tool {

    /// The verb this tool renders as, which the git noun stands in front of:
    /// `log` of the group `git`.
    let name = "log"

    /// The usage instructions, as the model reads them.
    let description = """
        log gives one page of the commits that a ref reaches, newest first: each with the sha, \
        the short sha, the author, the date, and the subject. ref is a branch, a tag, a sha, or \
        a form such as HEAD~1; omit it to start at HEAD. path keeps only the commits that change \
        that file or a file below that folder. limit is the largest number of commits on the \
        page: \(ListPaging.defaultSize) when omitted, and a given limit has no upper bound. skip \
        leaves out that number of commits from the start of this log, in its order and after its \
        path filter. total is the number of commits of the whole log, and null with a path, because a path costs \
        one tree diff for each commit of the history. When \
        isCapped is true, more commits follow: give nextCursor as cursor, with the same path and \
        limit and with no ref and no skip, to read the next page. A new commit between two calls \
        does not move the pages. Each call walks the whole history: to read the whole log in a \
        snippet, give limit: total in one call, not each page. A limit or a skip out of range, a wrong \
        cursor, an unknown ref, a path outside the session root, and a root in no git repository \
        each come back as a correction rather than as an error — read it, correct the call, and \
        ask again.
        """

    /// The session context this verb walks against, which the git capability
    /// owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Log(context:)`.
    let context: GitContext
}
