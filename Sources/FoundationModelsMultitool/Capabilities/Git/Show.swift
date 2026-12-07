// `Show` — the `tools.git.show` verb.
//
// git.md § "Verbs": `tools.git.show` takes `path` and `ref?`, and gives the
// content of the file at the ref. The source MCP tool has no such verb; the
// blob read is new. This verb reads through the shared reader of the
// capability (`GitBlobReader.swift`), which `tools.git.diff` reads through for
// `path@ref` too, and the reader calls only the `LibGit2` layer, never the C
// API (git.md § "Decisions", item 10).
//
// The verb is a plain `FoundationModels.Tool` that holds the context of the
// git capability, in the pattern of `Capabilities/Files/Glob.swift`. The
// capability supplies the noun, thus this verb's `name` is the bare `show`
// and the surface path renders as `tools.git.show`.
//
// The content is the lines of one text, not a list. It takes the window of
// `tools.files.read`: `offset` is the 1-based first line and `limit` is the
// number of lines, with no maximum, thus a model has one form for the two
// verbs. A call with no `limit` gives ``Show/defaultLineCount`` lines. A
// window that ends before the last line sets `isCapped`, and `nextOffset` is
// the `offset` of the rest. The window counts lines in git's line model
// (`GitPatch.lines(of:)`), the same as `tools.git.blame`.
//
// A file the verb cannot show stays IN BAND, as a `correction` beside no
// content. It is never thrown: an offset or a limit out of range, an unknown
// ref, an unknown path, a folder path, a binary file, a path outside the root,
// and a root in no repository are each a mistake or a fact the model reads
// inside the same answer. A thrown error would end the answer instead. The one
// thrown error is the cancel of the task of the call: the call of `runCode`
// ended, and nobody reads the answer.

import Foundation
import FoundationModels

/// The arguments of `tools.git.show`: the file to show, the ref to read it
/// at, and the window of lines.
@Generable
struct ShowArguments {

    /// The path of the file to show, or `nil` for the whole commit.
    @Guide(
        description:
            "The path of the file to show, absolute or relative to the session root. "
            + "Omit it to show the whole commit: its message and its patch.")
    var path: String?

    /// The ref to read the file at, or `nil` for HEAD.
    @Guide(
        description:
            "The ref to read the file at: a branch, a tag, a sha, or a form such as HEAD~1. "
            + "Omit it to read the file at HEAD.")
    var ref: String?

    /// The 1-based first line of the window, or `nil` for the first line.
    ///
    /// The guide carries ``minimumOffset``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The 1-based line number to start reading from. Omit it to start at the first line.",
        .minimum(ShowArguments.minimumOffset))
    var offset: Int?

    /// The number of lines of the window, or `nil` for
    /// ``Show/defaultLineCount``.
    ///
    /// The guide carries ``minimumLimit``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The maximum number of lines to return. Omit it to read the default number of lines.",
        .minimum(ShowArguments.minimumLimit))
    var limit: Int?
}

extension ShowArguments {

    /// The smallest accepted `offset`: the first line. The offset has no
    /// maximum below the last line of the text.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumOffset = 1

    /// The smallest accepted `limit`: one line. The limit has no maximum,
    /// because the caller selects it.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLimit = 1
}

/// The result of `tools.git.show`: the content of the file at the ref, or the
/// correction that says why there is none.
///
/// `correction` and the content are exclusive. A show that answers content
/// carries no correction, and a correction carries no content, no cap, and no
/// next offset.
@Generable(description: "the content of the file at the ref, or the correction that says why there is none.")
struct ShowResult {

    /// The path of the file, relative to the session root.
    @Guide(description: "The path of the file, relative to the session root.")
    var path: String

    /// The ref that the verb read the file at.
    @Guide(description: "The ref that the file was read at.")
    var ref: String

    /// The text of the file at the ref, or `nil` with a correction.
    @Guide(description: "The text of the file at the ref; null when there is a correction.")
    var content: String?

    /// Whether lines follow the window, thus ``nextOffset`` names the rest.
    @Guide(description: "True when lines follow the last line of content; give nextOffset as offset to read them.")
    var isCapped: Bool

    /// The `offset` of the lines after the window, or `nil` when the window
    /// reaches the last line.
    @Guide(description: "The 1-based line after the last line of content, to give as offset; null at the end.")
    var nextOffset: Int?

    /// Why the show answered no content, or `nil` when the content stands.
    @Guide(description: "Why the show answered no content; null when the content stands.")
    var correction: String?
}

extension Show {

    // MARK: Bounds

    /// The number of lines when the call names no limit.
    ///
    /// No source: commit 09806b4c made the number for the line cap of the
    /// verb, and names no measurement and no decision. A text is not a list,
    /// thus the page of 10 of the user decision of 2026-12-07 (card
    /// `01M988B2M8R3ZCWRV2Z9W21DQJ`) is not for it. The decision of the user
    /// on the share of the free room of the model for one tool result is
    /// open (card `01M977X9QNC5DKNCXR9WR2QBRD`).
    static let defaultLineCount = 1_000

    /// The bound on `offset`: a 1-based line number of
    /// ``ShowArguments/minimumOffset`` or more.
    private static let offsetBound = BoundParameter(
        parameterName: "offset", typeDescription: "1-based line number", minimum: ShowArguments.minimumOffset)

    /// The bound on `limit`: a line count of ``ShowArguments/minimumLimit`` or
    /// more.
    private static let limitBound = BoundParameter(
        parameterName: "limit", typeDescription: "line count", minimum: ShowArguments.minimumLimit)

    /// The text that ends a line in git's line model.
    private static let lineTerminator = "\n"

    /// The path of a result that shows the whole commit: the root.
    private static let wholeCommitPath = "."

    /// The description of a commit read that libgit2 could not make, before
    /// the `: ref` suffix.
    private static let failedShowDescription = "git show failed"

    // MARK: Execution

    /// Reads the file at the ref, or answers the correction that says why
    /// there is no content.
    ///
    /// Checks the window bounds, then reads the file through the shared
    /// reader of the context, which checks the repository of the root, the
    /// path through the context's ``PathGuard``, the ref, the path in the
    /// commit of the ref, and the binary rule. Then it gives the window of the
    /// text. Each recoverable failure comes back as the `correction` field of
    /// the result.
    ///
    /// - Parameter arguments: The file, the ref, and the window.
    /// - Returns: The content of the file at the ref, or the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func call(arguments: ShowArguments) async throws -> ShowResult {
        let ref = arguments.ref ?? GitContext.defaultRef
        let path = arguments.path ?? Self.wholeCommitPath
        let window = ShowWindow(offset: arguments.offset ?? ShowArguments.minimumOffset, limit: arguments.limit)
        let result: ShowResult
        if let message = Self.offsetBound.violation(arguments.offset) ?? Self.limitBound.violation(arguments.limit) {
            result = Self.corrective(message, path: path, ref: ref)
        } else if arguments.path == nil {
            result = commitResult(ref: ref, window: window)
        } else {
            let corrective = { (message: String) in Self.corrective(message, path: path, ref: ref) }
            result = context.blob(path: path, ref: ref).resolve(corrective: corrective) { blob in
                Self.windowResult(of: blob.text, path: blob.path, ref: ref, window: window)
            }
        }
        try Task.checkCancellation()
        return result
    }

    // MARK: Steps

    /// The whole commit of the ref, as `git show <ref>` prints it: the
    /// header, the message, and the patch of the files below the root.
    ///
    /// SWE-bench run bench24-1023b, django__django-14999: the model called
    /// `tools.git.show({ sha })` with no path, and wanted the commit.
    ///
    /// - Parameters:
    ///   - ref: The ref of the call.
    ///   - window: The window of lines of the call.
    /// - Returns: The text of the commit, or the correction.
    private func commitResult(ref: String, window: ShowWindow) -> ShowResult {
        let corrective = { (message: String) in Self.corrective(message, path: Self.wholeCommitPath, ref: ref) }
        return context.repository.resolve(corrective: corrective) { location in
            let rootPath = location.repositoryPath(fromRootRelativePath: Self.wholeCommitPath)
            let limit = rootPath == Self.wholeCommitPath ? nil : rootPath
            return GitContext.read(at: ref, in: location, failedDescription: Self.failedShowDescription) {
                repository throws(LibGit2Error) in
                guard let detail = try repository.commitDetail(forRevision: ref),
                    let patch = try repository.commitPatch(forRevision: ref, limitedTo: limit)
                else { return nil }
                return Self.commitText(of: detail, patch: patch)
            }
            .resolve(corrective: corrective) { text in
                Self.windowResult(of: text, path: Self.wholeCommitPath, ref: ref, window: window)
            }
        }
    }

    /// The text of a commit in the form of `git show`: the `commit`,
    /// `Author:`, and `Date:` lines, the message with each line indented by
    /// four spaces, and the patch.
    ///
    /// - Parameters:
    ///   - detail: The detail that the `LibGit2` layer gave.
    ///   - patch: The patch of the commit.
    /// - Returns: The text.
    private static func commitText(of detail: LibGit2CommitDetail, patch: String) -> String {
        let message = detail.message.split(separator: "\n", omittingEmptySubsequences: false)
            .reversed().drop(while: \.isEmpty).reversed()
            .map { line in line.isEmpty ? "" : "    " + line }
        let header = [
            "commit \(detail.facts.sha)", "Author: \(detail.facts.author)", "Date:   \(detail.facts.formattedDate)", "",
        ]
        return (header + message + [""]).joined(separator: lineTerminator) + lineTerminator + patch
    }

    /// The result for the window of a text.
    ///
    /// - Parameters:
    ///   - text: The file, or the whole commit.
    ///   - path: The path of the result.
    ///   - ref: The ref of the call.
    ///   - window: The window of lines of the call.
    /// - Returns: The result with the lines of the window, an honest
    ///   `isCapped` flag, and the next offset; or the correction for an
    ///   offset after the last line.
    private static func windowResult(of text: String, path: String, ref: String, window: ShowWindow) -> ShowResult {
        let lines = GitPatch.lines(of: text)
        let first = window.offset - 1
        guard first == 0 || first < lines.count else {
            return corrective(
                "The `offset` parameter (\(window.offset)) is past the end of \(path), which has \(lines.count) lines.",
                path: path, ref: ref)
        }
        let count = min(window.limit ?? defaultLineCount, lines.count - first)
        let end = first + count
        guard first > 0 || end < lines.count else {
            return ShowResult(path: path, ref: ref, content: text, isCapped: false, nextOffset: nil, correction: nil)
        }
        let content = lines[first..<end].map { line in line.text + (line.isTerminated ? lineTerminator : "") }
        let isCapped = end < lines.count
        return ShowResult(
            path: path, ref: ref, content: content.joined(), isCapped: isCapped, nextOffset: isCapped ? end + 1 : nil,
            correction: nil)
    }

    // MARK: Corrective results

    /// A result that carries only a correction: no content, no cap, and no
    /// next offset.
    ///
    /// - Parameters:
    ///   - message: The correction the model reads and acts on.
    ///   - path: The requested path.
    ///   - ref: The ref of the call.
    /// - Returns: The corrective ``ShowResult``.
    private static func corrective(_ message: String, path: String, ref: String) -> ShowResult {
        ShowResult(path: path, ref: ref, content: nil, isCapped: false, nextOffset: nil, correction: message)
    }
}

/// Gives the content of a file at a ref.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const old = await tools.git.show({ path: "Sources/App/main.swift", ref: "HEAD~1" });
/// ```
///
/// The contract: the text of the file as the commit of the ref holds it, and
/// the path relative to the root. The ref is a branch, a tag, a sha, or a form
/// such as `HEAD~1`; with no ref, the verb reads HEAD. A file that a later
/// commit removed from the work folder is readable at an older ref.
/// `offset` and `limit` select a window of lines, as in `tools.files.read`; a
/// call with no limit gives ``defaultLineCount`` lines, and `nextOffset` names
/// the rest. The path is
/// bounded through the session's ``PathGuard``. An unknown ref, an unknown
/// path, a folder path, a binary file, a path outside the root, and a root in
/// no repository each come back as a `correction`, not as an error.
struct Show: Tool {

    /// The verb this tool renders as, which the git noun stands in front of:
    /// `tools.git.show`.
    let name = "show"

    /// The usage instructions, as the model reads them.
    let description = """
        show gives the content of a file as a commit holds it: the file at a branch, a tag, a \
        sha, or a form such as HEAD~1. Omit ref to read the file at HEAD. Omit path to show the \
        whole commit, as git show prints it: the header, the message, and the patch of each \
        file, with path ".". To compare it with the \
        work folder, use tools.git.diff: a path with no ref reads the work folder. A file that \
        a later commit removed can be read at an older ref. offset is the 1-based line to start \
        from and limit is the largest number of lines, as in the read of a file: at most \
        \(Show.defaultLineCount) lines when limit is omitted, and a given limit has no upper bound. When isCapped is true, more lines follow: \
        give nextOffset as offset to read them. An offset or a limit out of range, an \
        unknown ref, a path that the commit does not hold, a folder, a binary file, a path \
        outside the session root, and a root in no git repository each come back as a \
        correction rather than as an error — read it, correct the call, and ask again.
        """

    /// The session context this verb reads against, which the git capability
    /// owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Show(context:)`.
    let context: GitContext
}

/// The window of lines of one call of `tools.git.show`.
private struct ShowWindow {

    /// The 1-based first line.
    let offset: Int

    /// The number of lines, or `nil` for ``Show/defaultLineCount``.
    let limit: Int?
}
