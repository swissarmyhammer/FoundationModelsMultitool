// `Blame` — the `tools.git.blame` verb.
//
// git.md § "Verbs": `tools.git.blame` takes `path`, `startLine?`, `endLine?`,
// and `rev?`, and gives one row for each line. The source is `blame_lines` in
// `../swissarmyhammer/crates/swissarmyhammer-git/src/operations.rs`; the
// `LibGit2` layer (`LibGit2Blame.swift`) ports it, and this verb calls only
// that layer, never the C API (git.md § "Decisions", item 10).
//
// The `rev` argument comes from the `git_blame` tool of docker-agent (task
// `^t9rh6bn`). With no `rev`, the verb blames the file in the work folder.
// With a `rev`, the verb reads the file at that rev through the shared blob
// reader (`GitBlobReader.swift`), the same as `tools.git.show`, and blames it
// against the history up to the commit of the rev.
//
// The verb is a plain `FoundationModels.Tool` that holds the context of the
// git capability, in the pattern of `Capabilities/Files/Glob.swift`. The
// capability supplies the noun, thus this verb's `name` is the bare `blame`
// and the surface path renders as `tools.git.blame`.
//
// The rows are the lines of one text, not a list. `startLine` and `endLine`
// select the range, and `limit` is the number of rows, with no maximum. A call
// in the form of `tools.files.read` works too: `offset` is a name of
// `startLine` (``Blame/argumentAliases``). A range with an `endLine` gives each
// row of the range; a call with neither `endLine` nor `limit` gives
// ``Blame/defaultLineCount`` rows. When rows of the range follow,
// `nextStartLine` is the `startLine` of the rest.
//
// A blame the verb cannot make stays IN BAND, as a `correction` beside no
// line. It is never thrown: a bad line range or limit, a path outside the
// root, a missing, unreadable, or binary file, an unknown rev, a file that the
// commit of the rev does not hold, a root in no repository, and a failed blame
// are each a mistake or a fact the model reads inside the same answer. A
// thrown error would end the answer instead. The one thrown error is the
// cancel of the task of the call: the call of `runCode` ended, and nobody
// reads the answer.

import Foundation
import FoundationModels

/// The arguments of `tools.git.blame`: the file to blame, the lines to blame,
/// the number of rows, and the rev to blame the file at.
@Generable
struct BlameArguments {

    /// The path of the file to blame.
    @Guide(description: "The path of the file to blame, absolute or relative to the session root.")
    var path: String

    /// The 1-based first line to blame, or `nil` for the first line.
    ///
    /// The guide carries ``minimumLine``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The 1-based first line to blame. Omit it to start at the first line.",
        .minimum(BlameArguments.minimumLine))
    var startLine: Int?

    /// The 1-based last line to blame, included, or `nil` for the last line.
    ///
    /// The guide carries ``minimumLine``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The 1-based last line to blame; that line is included. Omit it to blame to the last line.",
        .minimum(BlameArguments.minimumLine))
    var endLine: Int?

    /// The largest number of rows, or `nil` for each row of a range with an
    /// end line, else ``Blame/defaultLineCount`` rows.
    ///
    /// The guide carries ``minimumLimit``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description:
            "The maximum number of rows to return. Omit it to blame each line to endLine, or the default number "
            + "of lines when endLine is omitted too.",
        .minimum(BlameArguments.minimumLimit))
    var limit: Int?

    /// The rev to blame the file at, or `nil` for the file in the work
    /// folder.
    @Guide(
        description:
            "The rev to blame the file at: a branch, a tag, a sha, or a form such as HEAD~1. "
            + "Omit it to blame the file in the work folder.")
    var rev: String?
}

extension BlameArguments {

    /// The smallest accepted `startLine` and `endLine`: the first line. A
    /// line number has no maximum below the last line of the file.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLine = 1

    /// The smallest accepted `limit`: one row. The limit has no maximum,
    /// because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLimit = 1
}

/// One line of `tools.git.blame`: the line, its text, and the commit that
/// last changed it.
@Generable(description: "one line of the file and the commit that last changed it.")
struct BlameLine {

    /// The 1-based number of the line in the file.
    @Guide(description: "The 1-based number of the line in the file.")
    var line: Int

    /// The sha of the commit that last changed the line, or `nil` when no
    /// commit holds the line.
    @Guide(description: "The full sha of the commit that last changed the line; null when state is not committed.")
    var sha: String?

    /// The author of that commit, or `nil` when no commit holds the line.
    @Guide(description: "The author name of that commit; null when state is not committed.")
    var author: String?

    /// The author date of that commit in ISO 8601 (UTC), or `nil` when no
    /// commit holds the line.
    @Guide(description: "The author date of that commit in ISO 8601 (UTC); null when state is not committed.")
    var date: String?

    /// The text of the line, with no newline.
    @Guide(description: "The text of the line, with no newline.")
    var text: String

    /// Where the line comes from: a ``BlameLineState`` raw value.
    @Guide(
        description:
            "committed: a commit holds the line. uncommitted: the work folder changed the line, or git tracks "
            + "the file but no commit holds it yet. untracked: git does not track the file.")
    var state: String
}

/// The result of `tools.git.blame`: one row for each line of the range, or
/// the correction that says why there is none.
///
/// `correction` and the lines are exclusive. A blame that answers lines
/// carries no correction, and a correction carries no line, no cap, and no
/// next start line.
@Generable(description: "one row for each line of the range, or the correction that says why there is none.")
struct BlameResult {

    /// The path of the file, relative to the session root.
    @Guide(description: "The path of the file, relative to the session root.")
    var path: String

    /// The rows, in line order.
    @Guide(description: "One row for each line of the range, in line order.")
    var lines: [BlameLine]

    /// Whether rows of the range follow the last row, thus
    /// ``nextStartLine`` names the rest.
    @Guide(description: "True when rows of the range follow the last row; give nextStartLine as startLine to read them.")
    var isCapped: Bool

    /// The `startLine` of the rows after the last row, or `nil` when the rows
    /// reach the end of the range.
    @Guide(description: "The 1-based line after the last row, to give as startLine; null at the end of the range.")
    var nextStartLine: Int?

    /// Why the blame answered no line, or `nil` when the lines stand.
    @Guide(description: "Why the blame answered no line; null when the lines stand.")
    var correction: String?
}

/// Where one line comes from, as the `state` field of a ``BlameLine`` writes
/// it.
enum BlameLineState: String {

    /// A commit holds the line.
    case committed

    /// No commit holds the line: the work folder changed it, or git tracks
    /// the file but no commit holds it yet.
    case uncommitted

    /// git does not track the file.
    case untracked
}

extension Blame {

    // MARK: Bounds

    /// The number of rows when the call names neither `endLine` nor `limit`.
    ///
    /// No source: commit a5280f62 made the number for the line cap of the
    /// verb, and names no measurement and no decision. A text is not a list,
    /// thus the page of 10 of the user decision of 2026-12-07 (card
    /// `01M988B2M8R3ZCWRV2Z9W21DQJ`) is not for it. The decision of the user
    /// on the share of the free room of the model for one tool result is
    /// open (card `01M977X9QNC5DKNCXR9WR2QBRD`).
    static let defaultLineCount = 1_000

    /// The other names of the arguments: `offset` is the name of the first
    /// line in `tools.files.read`, thus a call in that form blames the same
    /// window.
    static let aliases: [String: Set<String>] = ["startLine": ["offset"]]

    /// The bound on `startLine`: a 1-based line number of
    /// ``BlameArguments/minimumLine`` or more.
    private static let startLineBound = BoundParameter(
        parameterName: "startLine", typeDescription: "1-based line number", minimum: BlameArguments.minimumLine)

    /// The bound on `endLine`: a 1-based line number of
    /// ``BlameArguments/minimumLine`` or more.
    private static let endLineBound = BoundParameter(
        parameterName: "endLine", typeDescription: "1-based line number", minimum: BlameArguments.minimumLine)

    /// The bound on `limit`: a line count of ``BlameArguments/minimumLimit``
    /// or more.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "line count", minimum: BlameArguments.minimumLimit)

    // MARK: Corrective text

    /// The description of a non-UTF-8 (binary) file, before the `: path`
    /// suffix.
    private static let binaryDescription =
        "The file is not valid UTF-8 text and appears to be binary, so it cannot be blamed"

    /// The description of a blame that libgit2 could not make, before the
    /// `: path` suffix.
    private static let failedBlameDescription = "git blame failed"

    // MARK: Execution

    /// Blames the lines of the file, or answers the correction that says why
    /// there is none.
    ///
    /// Checks the line bounds and the order of `startLine` and `endLine`,
    /// then the repository of the root. With no `rev`, it then checks the
    /// path through the context's ``PathGuard``, reads and UTF-8-decodes the
    /// file in the work folder, and blames it against the history of HEAD.
    /// With a `rev`, it reads the file at that rev through the shared blob
    /// reader of the context, and blames it against the history up to the
    /// commit of the rev. Then it checks the range against the line count.
    /// Each recoverable failure comes back as the `correction` field of the
    /// result; nothing here throws.
    ///
    /// - Parameter arguments: The file, the line range, the limit, and the
    ///   rev.
    /// - Returns: One row for each line of the window, or the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func call(arguments: BlameArguments) async throws -> BlameResult {
        let corrective = { (message: String) in Self.corrective(message, path: arguments.path) }
        if let message = Self.rangeViolation(arguments) { return corrective(message) }
        let result = context.repository.resolve(corrective: corrective) { location in
            guard let rev = arguments.rev else {
                return blameWorkFolder(in: location, arguments: arguments, corrective: corrective)
            }
            return blame(atRev: rev, in: location, arguments: arguments, corrective: corrective)
        }
        try Task.checkCancellation()
        return result
    }

    // MARK: Steps

    /// Blames the file in the work folder against the history of HEAD.
    ///
    /// - Parameters:
    ///   - location: The repository of the root.
    ///   - arguments: The arguments of the call.
    ///   - corrective: Makes the result for a correction.
    /// - Returns: The result with its rows, or the correction for a path that
    ///   the guard refuses, an unreadable file, or a failure of
    ///   ``blame(_:at:in:arguments:)``.
    private func blameWorkFolder(
        in location: GitRepositoryLocation,
        arguments: BlameArguments,
        corrective: (String) -> BlameResult
    ) -> BlameResult {
        context.pathGuard.validate(arguments.path, for: .read).resolve(corrective: corrective) { url in
            PathCorrective.readData(at: url, path: arguments.path).resolve(corrective: corrective) { data in
                Self.blame(data, at: url, in: location, arguments: arguments)
                    .resolve(corrective: corrective) { $0 }
            }
        }
    }

    /// Blames the file at `rev` against the history up to the commit of
    /// `rev`. The work folder has no effect.
    ///
    /// The path goes through ``GitContext/repositoryPath(of:in:)``, the same
    /// as in `tools.git.show`, thus a file that a later commit removed from
    /// the work folder is accepted.
    ///
    /// - Parameters:
    ///   - rev: The rev of the call.
    ///   - location: The repository of the root.
    ///   - arguments: The arguments of the call.
    ///   - corrective: Makes the result for a correction.
    /// - Returns: The result with its rows, or the correction for a path that
    ///   the guard refuses, an unknown rev, a path that the commit of the rev
    ///   does not hold, a binary file, a range past the end, or a failed
    ///   blame.
    private func blame(
        atRev rev: String,
        in location: GitRepositoryLocation,
        arguments: BlameArguments,
        corrective: (String) -> BlameResult
    ) -> BlameResult {
        context.repositoryPath(of: arguments.path, in: location).resolve(corrective: corrective) { repositoryPath in
            GitContext.readBlob(atPath: repositoryPath, ref: rev, in: location, requestedPath: arguments.path)
                .flatMap { blob in
                    Self.result(of: blob.text, path: blob.path, arguments: arguments) { lineCount throws(LibGit2Error) in
                        try LibGit2Repository(discoveringFrom: location.workDirectory)
                            .blameLines(atPath: repositoryPath, revision: rev, lineCount: lineCount)
                    }
                }
                .resolve(corrective: corrective) { $0 }
        }
    }

    /// Blames the file bytes that the path guard let through.
    ///
    /// - Parameters:
    ///   - data: The bytes of the file.
    ///   - url: The URL that the path guard gave.
    ///   - location: The repository of the root.
    ///   - arguments: The arguments of the call.
    /// - Returns: The result with its rows, or the correction for a binary
    ///   file, a file outside the work folder, a range past the end, or a
    ///   failed blame.
    private static func blame(
        _ data: Data,
        at url: URL,
        in location: GitRepositoryLocation,
        arguments: BlameArguments
    ) -> Result<BlameResult, CorrectiveRejection> {
        guard let text = String(data: data, encoding: .utf8) else {
            return pathFailure(binaryDescription, path: arguments.path)
        }
        guard let repositoryPath = location.repositoryPath(ofFile: url) else {
            return pathFailure(GitContext.outsideWorkFolderDescription, path: arguments.path)
        }
        let path = location.rootRelativePath(fromRepositoryPath: repositoryPath) ?? arguments.path
        return result(of: text, path: path, arguments: arguments) { lineCount throws(LibGit2Error) in
            try LibGit2Repository(discoveringFrom: location.workDirectory)
                .blameLines(atPath: repositoryPath, content: data, lineCount: lineCount)
        }
    }

    /// The rows of the range of `text`, from the attributions that
    /// `attributions` gives. Both kinds of blame make their result here.
    ///
    /// - Parameters:
    ///   - text: The text of the file that the blame reads.
    ///   - path: The path of the file, relative to the session root.
    ///   - arguments: The arguments of the call.
    ///   - attributions: Blames the file: it takes the number of lines in
    ///     `text`, and gives one attribution for each line.
    /// - Returns: The result with its rows, or the correction for a range past
    ///   the end or a failed blame.
    private static func result(
        of text: String,
        path: String,
        arguments: BlameArguments,
        attributions: (_ lineCount: Int) throws(LibGit2Error) -> [LibGit2LineBlame]
    ) -> Result<BlameResult, CorrectiveRejection> {
        let lines = GitPatch.lines(of: text).map(\.text)
        return window(of: arguments, lineCount: lines.count).flatMap { window in
            let lineAttributions: [LibGit2LineBlame]
            do {
                lineAttributions = try attributions(lines.count)
            } catch {
                return pathFailure(failedBlameDescription, path: "\(arguments.path) (\(error))")
            }
            let shown = window.prefix(rowCount(of: arguments, in: window))
            let rows = shown.map { index in
                row(number: index + 1, text: lines[index], attribution: lineAttributions[index])
            }
            let isCapped = shown.count < window.count
            return .success(
                BlameResult(
                    path: path, lines: rows, isCapped: isCapped, nextStartLine: isCapped ? shown.upperBound + 1 : nil,
                    correction: nil))
        }
    }

    /// The correction for a line bound or a limit out of range, or for a
    /// `startLine` after the `endLine`.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Returns: The correction, or `nil` when the range is acceptable
    ///   before the file is read.
    private static func rangeViolation(_ arguments: BlameArguments) -> String? {
        if let message = startLineBound.violation(arguments.startLine) { return message }
        if let message = endLineBound.violation(arguments.endLine) { return message }
        if let message = limitBound.violation(arguments.limit) { return message }
        guard let startLine = arguments.startLine, let endLine = arguments.endLine, startLine > endLine else {
            return nil
        }
        return "The `startLine` parameter (\(startLine)) is after the `endLine` parameter (\(endLine)). "
            + "Give a startLine that is not after the endLine."
    }

    /// The 0-based indices of the lines that the range selects.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call.
    ///   - lineCount: The number of lines in the file.
    /// - Returns: The indices, or the correction for a `startLine` or an
    ///   `endLine` past the last line.
    private static func window(
        of arguments: BlameArguments,
        lineCount: Int
    ) -> Result<Range<Int>, CorrectiveRejection> {
        for (name, value) in [("startLine", arguments.startLine), ("endLine", arguments.endLine)] {
            if let value, value > lineCount {
                return .failure(
                    CorrectiveRejection(
                        correctiveMessage:
                            "The `\(name)` parameter (\(value)) is past the end of \(arguments.path), "
                            + "which has \(lineCount) lines."))
            }
        }
        return .success(((arguments.startLine ?? 1) - 1)..<(arguments.endLine ?? lineCount))
    }

    /// The number of rows that the call gives from its window: the `limit`,
    /// else each row of a range with an `endLine`, else
    /// ``defaultLineCount`` rows.
    ///
    /// - Parameters:
    ///   - arguments: The arguments of the call.
    ///   - window: The indices of the lines of the range.
    /// - Returns: The number of rows, which can be more than the window holds.
    private static func rowCount(of arguments: BlameArguments, in window: Range<Int>) -> Int {
        arguments.limit ?? (arguments.endLine == nil ? defaultLineCount : window.count)
    }

    /// The row of one line.
    ///
    /// - Parameters:
    ///   - number: The 1-based number of the line.
    ///   - text: The text of the line.
    ///   - attribution: Where the line comes from.
    /// - Returns: The row.
    private static func row(number: Int, text: String, attribution: LibGit2LineBlame) -> BlameLine {
        let (state, commit) = stateAndCommit(of: attribution)
        return BlameLine(
            line: number, sha: commit?.sha, author: commit?.author, date: commit?.formattedDate,
            text: text, state: state.rawValue)
    }

    /// The state of a line, and the commit that holds it.
    ///
    /// - Parameter attribution: Where the line comes from.
    /// - Returns: The state, and the commit, or `nil` when no commit holds the
    ///   line.
    private static func stateAndCommit(
        of attribution: LibGit2LineBlame
    ) -> (state: BlameLineState, commit: LibGit2Commit?) {
        switch attribution {
        case .committed(let commit): (.committed, commit)
        case .uncommitted: (.uncommitted, nil)
        case .untracked: (.untracked, nil)
        }
    }

    // MARK: Corrective results

    /// A failure in the `<description>: <path>` shape of the files
    /// capability.
    ///
    /// - Parameters:
    ///   - description: What went wrong.
    ///   - path: The requested path.
    /// - Returns: The failure.
    private static func pathFailure(_ description: String, path: String) -> Result<BlameResult, CorrectiveRejection> {
        .failure(
            CorrectiveRejection(
                correctiveMessage: PathCorrective.pathErrorMessage(description: description, path: path)))
    }

    /// A result that carries only a correction: no line, no cap, and no next
    /// start line.
    ///
    /// - Parameters:
    ///   - message: The correction the model reads and acts on.
    ///   - path: The requested path.
    /// - Returns: The corrective ``BlameResult``.
    private static func corrective(_ message: String, path: String) -> BlameResult {
        BlameResult(path: path, lines: [], isCapped: false, nextStartLine: nil, correction: message)
    }
}

/// Gives the commit that last changed each line of a file.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const rows = await tools.git.blame({ path: "Sources/App/main.swift", startLine: 40, endLine: 60 });
/// ```
///
/// The contract: one row for each line of the range, with the line number,
/// the text, and a `state`. A `committed` row names the sha, the author, and
/// the author date of the commit that last changed the line. A line that the
/// work folder changed, and each line of a staged file that no commit holds,
/// is `uncommitted`. Each line of a file that git does not track is
/// `untracked`. With a `rev`, each row gives the text of the line at that rev
/// and the commit that last changed it at or before the commit of the rev; a
/// later commit and the work folder have no effect. `limit` is the number of
/// rows; with neither `endLine` nor `limit`, the verb gives
/// ``defaultLineCount`` rows, and `nextStartLine` names the rest. The path is
/// bounded
/// through the session's ``PathGuard``. A bad range, a path outside the root,
/// a missing or binary file, an unknown rev, a file that the commit of the rev
/// does not hold, a root in no repository, and a failed blame each come back
/// as a `correction`, not as an error.
struct Blame: Tool {

    /// The verb this tool renders as, which the git noun stands in front of:
    /// `tools.git.blame`.
    let name = "blame"

    /// The usage instructions, as the model reads them.
    let description = """
        blame tells which commit last changed each line of a file, and who made it and when. \
        It gives one row for each line from startLine to endLine (1-based, both included); omit \
        them to blame the whole file. Each row has the line number, the text, and a state: \
        committed rows name the sha, the author, and the date; uncommitted rows are lines that \
        no commit holds yet; untracked rows are lines of a file that git does not track. Omit rev \
        to blame the file in the work folder; give rev (a branch, a tag, a sha, or a form such as \
        HEAD~1) to blame the file as that commit holds it, with no commit after it. limit is the \
        largest number of rows, and a given limit has no upper bound; with neither endLine nor \
        limit, the result has at most \(Blame.defaultLineCount) rows. offset and limit, as in the read of a file, work too. When \
        isCapped is true, more rows follow: give nextStartLine as startLine to read them. A bad \
        range or limit, a path outside the session root, a missing or binary file, an unknown \
        rev, a file that the commit of the rev does not hold, and a root in no git repository \
        each come back as a correction rather than as an error — read it, correct the call, and \
        ask again.
        """

    /// The session context this verb blames against, which the git capability
    /// owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Blame(context:)`.
    let context: GitContext
}

extension Blame: ArgumentAliasing {

    /// The other names of the arguments of the verb: ``aliases``.
    var argumentAliases: [String: Set<String>] {
        Self.aliases
    }
}
