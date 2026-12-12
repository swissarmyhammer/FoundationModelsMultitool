// `Glob` — an engine of the `files` noun tool and of the `files` GraphQL group.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// Operations/GlobFiles.swift`. The sibling is an `@Operation` that takes a
// `FileContext` through its `execute(in:)`; this package has no operation
// machinery, thus the verb is a plain `FoundationModels.Tool` that holds
// the context it searches, in the pattern of `Capabilities/Shell/
// GetLines.swift`. The sibling's `@OperationParam` aliases (`file_path`,
// `absolute_path`) do not port: plain `@Generable` arguments keep only the
// canonical names.
//
// The engine is a plain `Tool`. No registry mounts it as a verb: the
// `files` noun tool and of the `files` GraphQL group calls it.
//
// A search the engine cannot make stays IN BAND, as a `correction` beside
// an empty match list. It is never thrown: a bad pattern, a broad pattern
// with no `path`, a bad `path`, and a missing directory are each a mistake
// the model corrects inside the same answer. A thrown error would end the
// answer instead.
//
// The page takes `limit` and `cursor`, the names of a page of each tool verb
// (`ListPaging.limitText`, `ListPaging.cursorText`). `first` and `after` are
// the names of the endpoint field `Query.glob` only. The verb took `first` and
// `after` before; it keeps no alias of them.

import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.files.search`: the pattern to match, and how to
/// match it.
@Generable
struct GlobArguments {

    /// The glob pattern to match against each file's relative path.
    @Guide(
        description:
            "The glob pattern to match: `*`, `?`, `[...]`, and `**` are supported. A pattern "
            + "with no `/` and no `**` matches file names alone; each other pattern matches the "
            + "path relative to the searched directory. Omit it with a path to list every file "
            + "under the path.")
    var pattern: String?

    /// The directory to search, or `nil` to search the session root.
    @Guide(
        description:
            "The directory to search. Omit it to search the session root. A broad pattern such "
            + "as `*` or `**/*.swift` must give a path.")
    var path: String?

    /// Whether matching is case-sensitive, or `nil` for the default (`false`).
    @Guide(description: "Whether matching is case-sensitive. Omit it for case-insensitive matching.")
    var caseSensitive: Bool?

    /// Whether a present repository's ignore rules are honored, or `nil` for
    /// the default (`true`).
    ///
    /// `false` turns off the `.gitignore` rules only. The host exclude
    /// patterns of the files capability stay on: the model sets this
    /// argument, but the host patterns are the rule of the host, and the
    /// model must not turn them off. Otherwise one glob with
    /// `respectGitIgnore: false` finds the hidden files (for example the
    /// transcripts of an agent) again.
    @Guide(
        description:
            "Whether the ignore rules of a git repository are honored. Omit it to honor them; "
            + "pass false to also match ignored files.")
    var respectGitIgnore: Bool?

    /// The most files of the page, or `nil` for ``ListPaging/defaultSize``.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

/// The result of `tools.files.search`: one page of the matching files, or the
/// correction that says why there are none.
///
/// `correction` and the matches are exclusive. A search that answers matches
/// carries no correction, and a correction carries no file, a `total` of
/// zero, and no `nextCursor`.
@Generable(
    description: "one page of the matching files, newest first, or the correction that says why there are none.")
struct GlobResult {

    /// The glob pattern this search matched against.
    var pattern: String

    /// The matching paths of the page, most recently modified first: relative
    /// to the session root, and absolute for a file in another root of the
    /// session.
    var files: [String]

    /// The number of matching files of the whole search, not of the page.
    var total: Int

    /// The cursor of the next page, or `nil` on the last page.
    var nextCursor: String?

    /// The denied paths that hold a file the pattern matches, each one time
    /// with the reason `denied`, or `nil` when the search skipped no file.
    var skipped: GrepSkipped?

    /// Why the search answered no file, or `nil` when the matches stand.
    var correction: String?
}

extension Glob {

    /// The case sensitivity the verb uses when `caseSensitive` is absent.
    private static let defaultCaseSensitive = false

    /// The gitignore behavior the verb uses when `respectGitIgnore` is absent.
    private static let defaultRespectGitIgnore = true

    /// The pattern the verb uses when `pattern` is absent: every file.
    private static let everyFilePattern = "*"

    /// The arguments of a call with the defaults of the verb in place of
    /// each absent one.
    private struct Resolved {
        /// The glob pattern.
        let pattern: String

        /// Whether matching is case-sensitive.
        let caseSensitive: Bool

        /// Whether a present repository's ignore rules are honored.
        let respectGitIgnore: Bool

        /// Puts the defaults of the verb in place of each absent argument.
        ///
        /// `tools.listFiles({ path: "." })` (noturn24 django__django-14855):
        /// a path with no pattern lists every file under the path. With no
        /// path either, `*` meets the broad-pattern guard, which says so.
        ///
        /// - Parameter arguments: The arguments of the call.
        init(_ arguments: GlobArguments) {
            pattern = arguments.pattern ?? Glob.everyFilePattern
            caseSensitive = arguments.caseSensitive ?? Glob.defaultCaseSensitive
            respectGitIgnore = arguments.respectGitIgnore ?? Glob.defaultRespectGitIgnore
        }
    }

    /// Checks the page of a call before the search: the size and the cursor,
    /// with the defaults of the verb. An endpoint calls it, thus a bad page
    /// gives the shared page code and not the correction of the verb.
    ///
    /// - Parameter arguments: The arguments of the call.
    /// - Throws: ``PageError/pageSizeBelowOne`` for a `limit` below 1, and
    ///   ``PageError/invalidCursor`` for a `cursor` that is not a cursor of
    ///   this search.
    static func checkPage(of arguments: GlobArguments) throws(PageError) {
        let resolved = Resolved(arguments)
        _ = try GlobEngine.pageRequest(
            PageArguments(first: arguments.limit, after: arguments.cursor),
            in: GlobEngine.pageList(
                pattern: resolved.pattern, path: arguments.path, caseSensitive: resolved.caseSensitive,
                respectGitIgnore: resolved.respectGitIgnore))
    }

    /// Finds the matching files and answers them newest first, or answers
    /// the correction that says why there are none.
    ///
    /// Applies the parameter defaults and delegates to
    /// ``GlobEngine/run(pattern:path:caseSensitive:respectGitIgnore:page:in:)``,
    /// which performs the validation, the broad-pattern guard, the
    /// search-root bounding through ``PathGuard``, the walk, the matching,
    /// the newest-first order, and the page. Each recoverable failure comes
    /// back as the `correction` field of the result; nothing here throws
    /// for a bad page, a bad pattern, a broad pattern, a bad path, or a
    /// missing directory.
    ///
    /// - Parameter arguments: What to match, and how.
    /// - Returns: The matches newest first, or the correction.
    /// - Throws: `CancellationError` when the task of the call is cancelled:
    ///   a cancel stops the git-aware listing of the files, and the answer
    ///   would hold no file.
    func call(arguments: GlobArguments) async throws -> GlobResult {
        try await pageWithCursors(arguments: arguments).result
    }

    /// Finds the matching files as ``call(arguments:)`` does, and gives the
    /// cursor after each file of the page too. A caller that cuts the page to
    /// fit the room of the call uses them.
    ///
    /// - Parameter arguments: What to match, and how.
    /// - Returns: The matches newest first, or the correction, and the cursor
    ///   after each file of the page (none for the correction).
    /// - Throws: `CancellationError` when the task of the call is cancelled.
    func pageWithCursors(arguments: GlobArguments) async throws -> (result: GlobResult, cursors: [String]) {
        let resolved = Resolved(arguments)
        let pattern = resolved.pattern
        let output = await GlobEngine().run(
            pattern: pattern,
            path: arguments.path,
            caseSensitive: resolved.caseSensitive,
            respectGitIgnore: resolved.respectGitIgnore,
            page: PageArguments(first: arguments.limit, after: arguments.cursor),
            in: context
        )
        try Task.checkCancellation()
        switch output {
        case .content(let matches):
            let result = GlobResult(
                pattern: matches.pattern,
                files: matches.files,
                total: matches.total,
                nextCursor: matches.nextCursor,
                skipped: GrepSkipped.of(matches.deniedPaths.map { GrepSkip(file: $0, reason: .denied) }),
                correction: nil
            )
            return (result, matches.cursors)
        case .corrective(let message):
            let result = GlobResult(
                pattern: pattern,
                files: [],
                total: 0,
                nextCursor: nil,
                skipped: nil,
                correction: message
            )
            return (result, [])
        }
    }
}

/// Finds the files whose relative path matches a glob pattern, newest first.
///
/// The contract: matches come back as paths relative to the session root,
/// or as absolute paths for the files in another root of the session,
/// sorted by modification time with the newest first, one page at a time:
/// `limit` is the size of the page, and the `nextCursor` of a page, sent
/// as `cursor`, gives the next page. The walk is
/// git-aware — inside a repository the ignore rules hide ignored files
/// unless `respectGitIgnore` is off — and the search root is bounded
/// through the session's ``PathGuard``, thus the search never leaves the
/// workspace and never walks the filesystem root. A bad pattern, a broad
/// pattern with no `path`, a bad `path`, a missing directory, and a bad
/// page each come back as a `correction` rather than as an error.
///
/// The context it searches is the context the files capability owns, thus
/// each verb of one capability answers for the same session.
struct Glob: Tool {

    /// The name of this engine. No registry mounts it as a verb: it does the work
    /// of `tools.files.search`.
    let name = "glob"

    /// The usage instructions, as the model reads them.
    let description = """
        glob finds files by name, for when you know what a file is called and not where it \
        stands. It answers by name alone and says nothing about which files you have changed: \
        run git status through tools.shell.run for that. It finds the files whose relative \
        path matches a glob pattern, newest first. \
        `*`, `?`, `[...]`, and `**` are supported, and matching is case-insensitive unless \
        caseSensitive is true. Matches are relative to the session root, or absolute for \
        a file in another folder of the session. They come one page at a time: limit is the \
        most files of the page (the default is \(ListPaging.defaultSize)), and the nextCursor \
        of a page, sent as cursor, gives the next page. total counts each match of the search. Inside a git repository the ignore \
        rules apply unless respectGitIgnore is false. A broad pattern such as `*` or \
        `**/*.swift` must give a path. A bad pattern, a broad pattern with no path, a bad \
        path, a missing directory, and a bad page or cursor each come back as a correction \
        rather than as an error — read it, correct the call, and ask again.
        """

    /// The session context this verb searches, which the files capability owns.
    let context: FileContext

    /// Makes the verb over one session context.
    ///
    /// - Parameter context: The per-session state of the file verbs.
    init(context: FileContext) {
        self.context = context
    }
}
