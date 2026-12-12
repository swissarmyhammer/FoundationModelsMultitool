// The operations of the `files` tool: `search files`, `read file`,
// `write file`, `edit file`, `list files` and `trash file`.
//
// Each operation calls the verbs of the files capability over the context of
// the tool, and gives their result. The verb keeps its correctives, so a
// refused call gives the same correction in the tool and in `tools.files`.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP
import Operations

// MARK: - Search

/// Searches the files by name, by text, or by the two (`search files`).
@Generable
@Operation(
    verb: "search", noun: "files",
    description: """
        Find files by a name pattern (glob), find the lines of the files that match a text or a regular \
        expression (pattern), or the two together. Gives a page of paths or of lines.
        """,
    isReadOnly: true, exposure: .both)
struct SearchFiles {
    /// The text or the regular expression that each line must match.
    @Guide(description: FilesToolText.pattern)
    var pattern: String?

    /// The name pattern that each file must match.
    @Guide(description: FilesToolText.glob)
    var glob: String?

    /// The folder or the file to search.
    @Guide(description: FilesToolText.searchPath)
    var path: String?

    /// A known file type that each file must have.
    @Guide(description: FilesToolText.type)
    var type: String?

    /// Whether the match is sensitive to case.
    @Guide(description: FilesToolText.caseSensitive)
    var caseSensitive: Bool?

    /// The number of context lines on each side of a matched line.
    @Guide(description: FilesToolText.contextLines)
    var contextLines: Int?

    /// The form of the items of a text search.
    @Guide(description: FilesToolText.outputMode)
    var outputMode: String?

    /// Whether the ignore rules of git apply to a name search.
    @Guide(description: FilesToolText.respectGitIgnore)
    var respectGitIgnore: Bool?

    /// The most items of the page.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The cursor of the page before.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

extension SearchFiles {
    /// Searches by text with the `grep` verb when the call gives a pattern,
    /// and by name with the `glob` verb when it does not.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: One page of the paths or the lines, or the correction.
    func execute(in context: FileContext) async throws -> FilesPage<FileSearchItem> {
        guard let pattern else {
            return try await searchByName(in: context)
        }
        let hits = try await textHits(matching: pattern, in: context)
        if let correction = hits.correction {
            return .corrected(correction)
        }
        var page = try await FilesPage.cut(
            hits.items, id: \.pageID, item: { $0 }, list: pageList, limit: limit, cursor: cursor)
        page.counts(matches: hits.matchCount, files: hits.fileCount)
        page.skipped = hits.skipped
        return page
    }

    /// Searches by text with the `grep` verb, with no page. The `files`
    /// endpoint cuts its own page of these hits.
    ///
    /// - Parameters:
    ///   - pattern: The text or the regular expression that each line must
    ///     match.
    ///   - context: The session context of the search.
    /// - Returns: Each hit, in the order of the verb, or the correction.
    func textHits(matching pattern: String, in context: FileContext) async throws -> FileSearchHits {
        guard respectGitIgnore != false else {
            return FileSearchHits(correction: FilesToolText.gitIgnoreNeedsNameSearch)
        }
        let result = try await Grep(context: context)
            .call(
                arguments: GrepArguments(
                    pattern: pattern, path: path, glob: glob, type: type, caseInsensitive: caseSensitive.map { !$0 },
                    contextLines: contextLines, outputMode: outputMode))
        if let correction = result.correction {
            return FileSearchHits(correction: correction)
        }
        let items =
            result.matches.map { lines in lines.map(FileSearchItem.init(line:)) }
            ?? (result.files ?? []).map(FileSearchItem.path)
        return FileSearchHits(
            items: items, matchCount: result.matchCount, fileCount: result.fileCount, skipped: result.skipped)
    }

    /// Searches by name with the `glob` verb: the paths of the files whose
    /// names match ``glob``, newest first. With no `glob`, each file under
    /// ``path``. The verb cuts the page from its whole sorted list, with
    /// ``limit`` and ``cursor``. A bad page is
    /// ``FilesPage/refused(_:)``, the form of the text search. The page names
    /// the denied paths that the verb skipped, as a text search does.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: One page of the paths, or the correction.
    private func searchByName(in context: FileContext) async throws -> FilesPage<FileSearchItem> {
        guard type == nil, contextLines == nil, outputMode == nil else {
            return .corrected(FilesToolText.textSearchParametersNeedPattern)
        }
        let arguments = GlobArguments(
            pattern: glob, path: path, caseSensitive: caseSensitive, respectGitIgnore: respectGitIgnore, limit: limit,
            cursor: cursor)
        do throws(PageError) {
            try Glob.checkPage(of: arguments)
        } catch {
            return .refused(error)
        }
        let (result, cursors) = try await Glob(context: context).pageWithCursors(arguments: arguments)
        if let correction = result.correction {
            return .corrected(correction)
        }
        let whole = Page(items: result.files, nextCursor: result.nextCursor, cursors: cursors)
        var page = try await FilesPage.fit(whole, in: ToolContext.current?.modelTextBudget, item: FileSearchItem.path)
        page.skipped = result.skipped
        return page
    }

    /// The identity of the list of the search: each argument but the page.
    private var pageList: PageList {
        PageList(
            Self.opString,
            parts: [
                FilesToolAnswer.listPart(pattern), FilesToolAnswer.listPart(glob), FilesToolAnswer.listPart(path),
                FilesToolAnswer.listPart(type), FilesToolAnswer.listPart(caseSensitive),
                FilesToolAnswer.listPart(contextLines), FilesToolAnswer.listPart(outputMode),
                FilesToolAnswer.listPart(respectGitIgnore),
            ])
    }
}

/// The hits of one text search of the files, with no page.
struct FileSearchHits: Sendable {
    /// The hits, in the order of the verb.
    var items: [FileSearchItem] = []

    /// The number of matched lines.
    var matchCount = 0

    /// The number of files with a matched line.
    var fileCount = 0

    /// The files that the search did not search, or `nil` when it searched
    /// each file.
    var skipped: GrepSkipped?

    /// Why the search gave no hit, or `nil` when the hits stand.
    var correction: String?
}

/// One item of the page of `search files`: the path of a file, or one line
/// of a text search.
enum FileSearchItem: Encodable, Sendable {
    /// The path of a file.
    case path(String)

    /// One matched line or context line.
    case line(GrepMatch)

    /// Makes the item of one line of the `grep` verb.
    ///
    /// - Parameter line: The line.
    init(line: GrepLine) {
        self = .line(GrepMatch(file: line.file, line: line.line, text: line.text, isMatch: line.isMatch))
    }

    /// The id of the item in its page: the path, or the line number and the
    /// path of a line. A text search gives each line of a file one time.
    var pageID: String {
        switch self {
        case .path(let path): path
        case .line(let line): "\(line.line):\(line.file)"
        }
    }

    /// Encodes a path as a string, and a line as its object.
    ///
    /// - Parameter encoder: The encoder.
    /// - Throws: The error of the encoder.
    func encode(to encoder: any Encoder) throws {
        switch self {
        case .path(let path):
            var container = encoder.singleValueContainer()
            try container.encode(path)
        case .line(let line):
            try line.encode(to: encoder)
        }
    }
}

// MARK: - Read

/// Reads the whole text of one file, or the lines from `start` to `end`
/// (`read file`).
///
/// The decision of the user (2026-12-08): a read of a file is not a page. A
/// read gives the whole file, or the one range of lines that the call names,
/// as `read shell` does. It has no cursor.
@Generable
@Operation(
    verb: "read", noun: "file",
    description: """
        Read the whole text of one file, or the lines from start to end. Give start and end for a range, the \
        same start and end for one line, or neither for the whole file, for example { op: "read file", path: \
        "Sources/App.swift", start: 40, end: 80 }.
        """,
    isReadOnly: true, exposure: .both)
struct ReadFile {
    /// The path of the file: its id.
    @Guide(description: FilesToolText.filePath)
    var path: String

    /// The first line number to read, or `nil` for the first line.
    @Guide(description: LineRange.startText)
    var start: Int?

    /// The last line number to read, or `nil` for the last line.
    @Guide(description: LineRange.endText)
    var end: Int?

    /// The format of the lines.
    @Guide(description: FilesToolText.format)
    var format: String?
}

extension ReadFile {
    /// Reads the lines from ``start`` to ``end`` with the `read` verb.
    ///
    /// A range that reads nothing gives the correction of ``LineRange``. Each
    /// other refusal is the correction of the verb.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: The result of the `read` verb, or the correction.
    func execute(in context: FileContext) async throws -> Value {
        let first = start ?? LineRange.firstLineNumber
        if let repair = LineRange.repair(start: first, end: end) {
            return FilesToolAnswer.correction(repair)
        }
        let count = end.map { $0 - first + 1 }
        let result = try await Read(context: context)
            .call(arguments: ReadArguments(path: path, offset: start, limit: count, format: format))
        return FilesToolAnswer.value(of: result)
    }
}

// MARK: - Write

/// Writes the whole content of one file (`write file`).
@Generable
@Operation(
    verb: "write", noun: "file",
    description: """
        Write the whole content of one file. The write replaces a file that is there, and makes each folder of the \
        path that is not there.
        """,
    facts: [.read, .change], exposure: .both)
struct WriteFile {
    /// The path of the file.
    @Guide(description: FilesToolText.filePath)
    var path: String

    /// The full content of the file. An empty content writes an empty file.
    @Guide(description: FilesToolText.content)
    @OperationParam(acceptsEmptyText: true)
    var content: String
}

extension WriteFile {
    /// Makes the folder of the file with the `makeDirectory` verb, with its
    /// parent folders, and writes the file with the `write` verb.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: The result of the `write` verb, or the correction of the
    ///   `makeDirectory` verb.
    func execute(in context: FileContext) async throws -> Value {
        let folder = (path as NSString).deletingLastPathComponent
        if !folder.isEmpty {
            let made = try await MakeDirectory(context: context)
                .call(arguments: MakeDirectoryArguments(path: folder, parents: true))
            if let correction = made.correction {
                return FilesToolAnswer.correction(correction)
            }
        }
        let result = try await Write(context: context).call(arguments: WriteArguments(path: path, content: content))
        return FilesToolAnswer.value(of: result)
    }
}

// MARK: - Edit

/// Changes one file by find and replace, or applies a patch
/// (`edit file`).
///
/// A patch can delete a file, and a move can replace one, thus the facts have
/// `delete`, as the facts of the `patch` verb do.
@Generable
@Operation(
    verb: "edit", noun: "file",
    description: """
        Change one file: replace each find text with its replace text, or replace the whole content. Or apply a \
        patch that changes one or more files.
        """,
    facts: [.read, .change, .delete], exposure: .both)
struct EditFile {
    /// The path of the file.
    @Guide(description: FilesToolText.editPath)
    var path: String?

    /// The texts to find.
    @Guide(description: FilesToolText.find)
    var find: [String]?

    /// The texts that replace them. An empty text removes the found text.
    @Guide(description: FilesToolText.replace)
    @OperationParam(acceptsEmptyText: true)
    var replace: [String]?

    /// Whether each occurrence of each find text changes.
    @Guide(description: FilesToolText.replacesAll)
    var replacesAll: Bool?

    /// The occurrence to change when a find text is found more than one time.
    @Guide(description: FilesToolText.occurrence)
    var occurrence: Int?

    /// The full new content of the file. An empty content makes the file
    /// empty.
    @Guide(description: FilesToolText.editContent)
    @OperationParam(acceptsEmptyText: true)
    var content: String?

    /// The patch envelope.
    @Guide(description: FilesToolText.patch)
    var patch: String?
}

extension EditFile {
    /// Applies the patch with the `patch` verb, or edits the file with the
    /// `edit` verb.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: The result of the verb, or the correction.
    func execute(in context: FileContext) async throws -> Value {
        if let patch {
            guard path == nil, find == nil, replace == nil, replacesAll == nil, occurrence == nil, content == nil else {
                return FilesToolAnswer.correction(FilesToolText.patchAlone)
            }
            let result = try await Patch(context: context).call(arguments: PatchArguments(patch: patch))
            return FilesToolAnswer.value(of: result)
        }
        guard let path else {
            return FilesToolAnswer.correction(FilesToolText.editNeedsPathOrPatch)
        }
        let result = try await Edit(context: context)
            .call(
                arguments: EditArguments(
                    path: path, find: find, replace: replace, replacesAll: replacesAll, occurrence: occurrence,
                    content: content))
        return FilesToolAnswer.value(of: result)
    }
}

// MARK: - List

/// Lists the names in one folder (`list files`).
@Generable
@Operation(
    verb: "list", noun: "files",
    description: "List the names in one folder, a page at a time. A folder has a trailing slash.",
    isReadOnly: true, exposure: .both)
struct ListFiles {
    /// The folder to list.
    @Guide(description: FilesToolText.listPath)
    var path: String?

    /// The most names of the page.
    @Guide(description: ListPaging.limitText)
    var limit: Int?

    /// The cursor of the page before.
    @Guide(description: ListPaging.cursorText)
    var cursor: String?
}

extension ListFiles {
    /// Lists the folder with the `list` verb.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: One page of the names, or the correction.
    func execute(in context: FileContext) async throws -> FilesPage<String> {
        let result = try await List(context: context).call(arguments: ListArguments(path: path))
        if let correction = result.correction {
            return .corrected(correction)
        }
        let list = PageList(Self.opString, parts: [FilesToolAnswer.listPart(path)])
        return try await .cut(result.entries, id: { $0 }, item: { $0 }, list: list, limit: limit, cursor: cursor)
    }
}

// MARK: - Trash

/// Moves one file or one folder to the macOS Trash (`trash file`).
///
/// The decision of the user (2026-12-08): a trash moves the item to the
/// macOS Trash with `FileManager.trashItem(at:resultingItemURL:)`, and the
/// user puts it back from the Trash in Finder. So the noun `file` has no
/// `restore` and no `empty trash`. The checks of the `delete` and
/// `removeDirectory` verbs stay: the path guard, the read-only session, the
/// `.git` folder, the host exclude patterns, a root of the session, and
/// `recursive` for a folder that is not empty.
@Generable
@Operation(
    verb: "trash", noun: "file",
    description: """
        Move one file or one folder to the Trash. The user can put it back from the Trash in Finder. A folder that \
        is not empty needs recursive true.
        """,
    facts: [.read, .change], exposure: .both)
struct TrashFile {
    /// The path of the file or the folder.
    @Guide(description: FilesToolText.trashPath)
    var path: String

    /// Whether a folder that is not empty goes, with each file and folder in
    /// it.
    @Guide(description: FilesToolText.recursive)
    var recursive: Bool?
}

extension TrashFile {
    /// Moves a folder to the Trash with the checks of the `removeDirectory`
    /// verb, and each other path with the checks of the `delete` verb. The
    /// `delete` verb gives the correction of a path with nothing at it.
    ///
    /// - Parameter context: The session context of the tool.
    /// - Returns: The path, whether the item went to the Trash, its path in
    ///   the Trash, or the correction.
    func execute(in context: FileContext) async throws -> TrashFileResult {
        let trash = FileRemoval.Trash()
        guard case .success(let url) = context.pathGuard.validatePath(path), FileWalker.isDirectory(url.path) else {
            let result = try await Delete(context: context, removal: trash.removal)
                .call(arguments: DeleteArguments(path: path))
            return TrashFileResult(
                path: result.path, trashed: result.deleted, trashPath: trash.resultingPath, filesTrashed: nil,
                correction: result.correction.map(FilesToolText.withOwnNames))
        }
        let result = try await RemoveDirectory(context: context, removal: trash.removal)
            .call(arguments: RemoveDirectoryArguments(path: path, recursive: recursive))
        return TrashFileResult(
            path: result.path, trashed: result.removed, trashPath: trash.resultingPath,
            filesTrashed: result.filesRemoved, correction: result.correction.map(FilesToolText.withOwnNames))
    }
}

/// The result of `trash file`.
struct TrashFileResult: Encodable, Sendable {
    /// The absolute path of the item before the trash, or empty for a
    /// correction.
    let path: String

    /// Whether the call moved the item to the Trash.
    let trashed: Bool

    /// The path of the item in the Trash, or `nil` when the system gives
    /// none.
    let trashPath: String?

    /// The number of files in a folder that went to the Trash, or `nil` for
    /// a file.
    let filesTrashed: Int?

    /// Why nothing went to the Trash, or `nil` when the item went.
    let correction: String?
}
