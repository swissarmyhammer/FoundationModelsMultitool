// The search queries of the `files` GraphQL endpoint (D251 (i)): `glob` and
// `grep` do the work of the verbs of `tools.files` with the same names, over
// the same `FileContext`.
//
// A query calls its verb, and the fields of its result are the fields of the
// result of the verb. The verb gives a refusal in band, as a `correction`;
// the query gives it as `INVALID_FILE`. A `path` goes through the guard
// before the verb runs, so a path outside the session gives `PATH_REFUSED` and
// a path that the host denies gives `PATH_DENIED`, the same codes as the other
// queries.

import Foundation
import FoundationModelsExtras
import Graphiti
import GraphQL

// MARK: - The arguments

/// The arguments of `Query.glob`: the parameters of the `glob` verb.
struct FilesGraphGlobArguments: Codable, Sendable {
    /// The glob pattern, or `nil` for each file under the path.
    let pattern: String?

    /// The folder to search, or `nil` for the session folder.
    let path: String?

    /// Whether the match is sensitive to case, or `nil` for no.
    let caseSensitive: Bool?

    /// Whether the ignore rules of git apply, or `nil` for yes.
    let respectGitIgnore: Bool?

    /// The most files of the page, or `nil` for ``ListPaging/defaultSize``.
    let first: Int?

    /// The `nextCursor` of the page before, or `nil` for the first page.
    let after: String?
}

/// The arguments of `Query.grep`: the parameters of the `grep` verb.
struct FilesGraphGrepArguments: Codable, Sendable {
    /// The regular expression to match against each line.
    let pattern: String

    /// The file or the folder to search, or `nil` for the session folder.
    let path: String?

    /// A filter of the file names of a folder walk, or `nil` for none.
    let glob: String?

    /// A filter of a known file type, or `nil` for none.
    let type: String?

    /// Whether the match ignores case, or `nil` for no.
    let caseInsensitive: Bool?

    /// The number of context lines on each side of a match, or `nil` for
    /// none, as in grep.
    let contextLines: Int?

    /// The output mode: `content`, `filesWithMatches` or `count`, or `nil`
    /// for `content`.
    let outputMode: String?
}

// MARK: - The resolvers

extension FilesGraphResolver {
    /// Resolves `Query.glob`: the work of the `glob` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The parameters of the verb.
    /// - Returns: The result of the verb.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, `PageError` with the shared page code for a bad
    ///   `first` or `after`, and ``FilesGraphError/invalidFile(correction:)``
    ///   for another correction of the verb.
    func glob(context _: FilesGraphContext, arguments: FilesGraphGlobArguments) async throws -> GlobResult {
        try guardSearchPath(arguments.path)
        let globArguments = GlobArguments(
            pattern: arguments.pattern, path: arguments.path, caseSensitive: arguments.caseSensitive,
            respectGitIgnore: arguments.respectGitIgnore, limit: arguments.first, cursor: arguments.after)
        try Glob.checkPage(of: globArguments)
        let result = try await Glob(context: context).call(arguments: globArguments)
        try Self.require(no: result.correction)
        return result
    }

    /// Resolves `Query.grep`: the work of the `grep` verb.
    ///
    /// - Parameters:
    ///   - context: The context of the call.
    ///   - arguments: The parameters of the verb.
    /// - Returns: The result of the verb.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses, and ``FilesGraphError/invalidFile(correction:)`` for a
    ///   correction of the verb.
    func grep(context _: FilesGraphContext, arguments: FilesGraphGrepArguments) async throws -> GrepResult {
        try guardSearchPath(arguments.path)
        let result = try await Grep(context: context)
            .call(
                arguments: GrepArguments(
                    pattern: arguments.pattern, path: arguments.path, glob: arguments.glob, type: arguments.type,
                    caseInsensitive: arguments.caseInsensitive, contextLines: arguments.contextLines,
                    outputMode: arguments.outputMode))
        try Self.require(no: result.correction)
        return result
    }

    /// Sends the path of a search through the guard, when the call gives
    /// one.
    ///
    /// - Parameter path: The path of the call, or `nil` for the session
    ///   folder.
    /// - Throws: ``FilesGraphError/pathRefused(reason:)`` for a path that the
    ///   guard refuses.
    func guardSearchPath(_ path: String?) throws {
        if let path {
            _ = try guardedURL(of: path)
        }
    }
}

// MARK: - The schema

extension FilesGraphAPI {
    /// The text of the description of the `path` argument of a search.
    ///
    /// - Parameter target: What the path can name, for example `The folder`.
    /// - Returns: The text.
    private static func searchPathDescription(of target: String) -> String {
        "\(target) to search, relative to the session folder. None: the session folder. A path outside "
            + "the folders of the session gives PATH_REFUSED, and a path that the host denies gives PATH_DENIED."
    }

    /// The `GlobResult` type: the result of the `glob` verb.
    ///
    /// - Returns: The type.
    static func globResultType() -> SchemaType {
        Type(GlobResult.self, as: "GlobResult") {
            Field("pattern", at: \.pattern).description("The glob pattern of the search.")
            Field("files", at: \.files)
                .description(
                    "The paths of the matching files, newest first: relative to the session folder, or absolute for a "
                        + "file of another folder of the session.")
            Field("total", at: \.total)
                .description("The number of matching files of the whole search, not of the page.")
            Field(GraphQLPage.nextCursorField, at: \.nextCursor)
                .description("The cursor of the next page, for the argument after. Null on the last page.")
            Field("skipped", at: \.skipped)
                .description(
                    "The denied paths that hold a matching file, each one time with the reason denied, or null when "
                        + "the search skipped no file.")
        }
        .description("The result of glob: one page of the result of tools.files.glob.")
    }

    /// The `GrepLine` type: one line of the result of the `grep` verb.
    ///
    /// - Returns: The type.
    static func grepLineType() -> SchemaType {
        Type(GrepLine.self, as: "GrepLine") {
            Field("file", at: \.file).description(clientPathDescription)
            Field("line", at: \.line).description("The 1-based line number of the line in its file.")
            Field("text", at: \.text).description("The text of the line, with no line terminator.")
            Field("isMatch", at: \.isMatch).description("Whether the line matched, and is not a context line.")
        }
        .description("One matched line or context line of grep.")
    }

    /// The `GrepResult` type: the result of the `grep` verb.
    ///
    /// - Returns: The type.
    static func grepResultType() -> SchemaType {
        Type(GrepResult.self, as: "GrepResult") {
            Field("matches", at: \.matches).description("The matched lines and the context lines: content mode only.")
            Field("files", at: \.files)
                .description(
                    "The paths of the files with a match, relative to the session folder, or absolute for a file of "
                        + "another folder of the session: filesWithMatches mode only.")
            Field("matchCount", at: \.matchCount)
                .description("The number of matched lines; context lines do not count.")
            Field("fileCount", at: \.fileCount).description("The number of files with a matched line.")
            Field("elapsedMs", at: \.elapsedMs).description("The time of the search, in milliseconds.")
            Field("skipped", at: \.skipped).description(skippedDescription)
        }
        .description("The result of grep: the result of tools.files.grep.")
    }

    /// The text of the description of the path of a file in a result: the
    /// form of ``FilesGraphResolver/clientPath(of:)``.
    static let clientPathDescription =
        "The path of the file, relative to the session folder; absolute for a file of another folder of the session."

    /// The text of the description of a `skipped` field.
    static let skippedDescription =
        "The files that the search did not search, or null when it searched each file. The search is never cut "
        + "silently."

    /// The `GrepSkippedFile` type: one file that the `grep` verb did not
    /// search.
    ///
    /// - Returns: The type.
    static func grepSkippedFileType() -> SchemaType {
        Type(GrepSkippedFile.self, as: "GrepSkippedFile") {
            Field("file", at: \.file).description(clientPathDescription)
            Field("reason", at: \.reason)
                .description("Why grep did not search the file: \(GrepSkipReason.describedList).")
        }
        .description("One file that grep did not search, and why.")
    }

    /// The `GrepSkipped` type: the files that the `grep` verb did not
    /// search.
    ///
    /// - Returns: The type.
    static func grepSkippedType() -> SchemaType {
        Type(GrepSkipped.self, as: "GrepSkipped") {
            Field("count", at: \.count).description("The number of files that grep did not search.")
            Field("files", at: \.files)
                .description("Each file that grep did not search, in the order of the search.")
        }
        .description("The files that grep did not search: their count, and each one with its reason.")
    }

    /// The `Query.glob` field.
    ///
    /// - Returns: The field.
    static func globField() -> SchemaField {
        Field("glob", at: FilesGraphResolver.glob) {
            Argument("pattern", at: \.pattern)
                .description(
                    "The glob pattern: *, ?, [...] and ** work. A pattern with no / and no ** matches file names. "
                        + "None, with a path: each file under the path.")
            Argument("path", at: \.path).description(searchPathDescription(of: "The folder"))
            Argument("caseSensitive", at: \.caseSensitive).description("Whether the match is sensitive to case.")
            Argument("respectGitIgnore", at: \.respectGitIgnore)
                .description("Whether the ignore rules of git apply. None: they apply.")
            Argument(GraphQLPage.firstArgument, at: \.first).defaultValue(ListPaging.defaultSize)
                .description(ListPaging.firstText)
            Argument(GraphQLPage.afterArgument, at: \.after).description(ListPaging.afterText)
        }
        .description(
            "Finds files by a glob pattern, as tools.files.glob does, one page at a time, newest first. A broad "
                + "pattern needs a path. A first below 1 gives \(PageError.pageSizeBelowOne.code), and an after "
                + "that is not a cursor of this search gives \(PageError.invalidCursor.code). Another refused call "
                + "gives INVALID_FILE with the correction of the verb.")
    }

    /// The `Query.grep` field.
    ///
    /// - Returns: The field.
    static func grepField() -> SchemaField {
        Field("grep", at: FilesGraphResolver.grep) {
            Argument("pattern", at: \.pattern).description("The regular expression, in Swift Regex syntax.")
            Argument("path", at: \.path).description(searchPathDescription(of: "The file or the folder"))
            Argument("glob", at: \.glob).description("A filter of the file names of a folder walk, such as *.swift.")
            Argument("type", at: \.type).description("A filter of a known file type, such as swift, py or md.")
            Argument("caseInsensitive", at: \.caseInsensitive).description("Whether the match ignores case.")
            Argument("contextLines", at: \.contextLines)
                .description("The number of context lines on each side of a match. None: no context line, as in grep.")
            Argument("outputMode", at: \.outputMode)
                .description("content (the default), filesWithMatches, or count.")
        }
        .description(
            "Searches the content of files by a regular expression, as tools.files.grep does. A refused call gives "
                + "INVALID_FILE with the correction of the verb.")
    }
}
