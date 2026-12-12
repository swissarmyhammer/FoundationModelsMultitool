// The texts and the answers of the `files` tool: the description of the
// tool, the guide of each parameter, the corrections of the tool itself, and
// the JSON forms of a result and of a page.

import Foundation
import FoundationModels
import FoundationModelsExtras
import MCP

/// The texts that the model reads in the schema and in the answers of the
/// `files` tool.
enum FilesToolText {
    /// The description of the tool.
    static let toolDescription = """
        Search, read, write, edit, list and trash the files of this session. Paths are relative to the session \
        folder, or absolute in it. Each answer is JSON. A call that cannot run gives a correction field: read it, \
        correct the call, and call again.
        """

    // MARK: - The guides

    /// The `pattern` guide of `search files`.
    static let pattern = """
        Optional. The text or the regular expression (Swift Regex syntax) that a line must match. With a pattern, \
        the items are lines. With no pattern, the search is by name, and the items are paths.
        """

    /// The `glob` guide of `search files`.
    static let glob = """
        Optional. The name pattern that a file must match, for example *.swift or Sources/**/*.swift: *, ?, [...] \
        and ** work.
        """

    /// The `path` guide of `search files`.
    static let searchPath = """
        Optional. The folder to search, or one file for a text search. None: the session folder. A search by name \
        with a broad glob, such as * or **/*.swift, must give a path.
        """

    /// The `type` guide of `search files`.
    static let type = "Optional. Only the files of a known type, such as swift, py or md. A text search only."

    /// The `caseSensitive` guide of `search files`.
    static let caseSensitive = """
        Optional. Whether the match is sensitive to case. None: a name matches with no case, and a text matches \
        with case.
        """

    /// The `contextLines` guide of `search files`.
    static let contextLines = """
        Optional. The number of context lines on each side of a matched line. None: no context line, as in grep. \
        A text search only.
        """

    /// The `outputMode` guide of `search files`.
    static let outputMode = """
        Optional. content (the default) gives the lines, filesWithMatches gives the paths of the files with a match, \
        and count gives only matchCount and fileCount. A text search only.
        """

    /// The `respectGitIgnore` guide of `search files`.
    static let respectGitIgnore = """
        Optional. False to also find the files that git ignores. None: the ignore rules apply. A search by name only.
        """

    /// The `path` guide of an operation on one file.
    static let filePath = "The path of the file, relative to the session folder: the id of the file."

    /// The `format` guide of `read file`.
    static let format = """
        Optional. hashline (the default) tags each line as N:HH|text with its line number and hash, for edit file. \
        plain gives the text only.
        """

    /// The `content` guide of `write file`.
    static let content = "The full content of the file. It replaces the file that is there."

    /// The `path` guide of `edit file`.
    static let editPath = "The path of the file to change. Give it with find and replace, or with content."

    /// The `find` guide of `edit file`.
    static let find = """
        Optional. The texts to find, one for each change, for example ["old text"]. A text can be a hashline \
        anchor N:HH|text from read file.
        """

    /// The `replace` guide of `edit file`.
    static let replace = """
        Optional. The texts that replace the find texts, one for each find, or one for all of them.
        """

    /// The `replacesAll` guide of `edit file`.
    static let replacesAll = "Optional. True changes each occurrence of each find text. None: one occurrence."

    /// The `occurrence` guide of `edit file`.
    static let occurrence = "Optional. The 1-based occurrence to change when a find text is found more than one time."

    /// The `content` guide of `edit file`.
    static let editContent = """
        Optional. The full new content of the file, in place of find and replace. The file must be there.
        """

    /// The `patch` guide of `edit file`.
    static let patch = """
        Optional. A patch envelope, from *** Begin Patch to *** End Patch, with Add, Update, Delete and Move file \
        sections and absolute paths. Give it alone, with no path.
        """

    /// The `path` guide of `list files`.
    static let listPath = "Optional. The folder to list. None: the session folder."

    /// The `path` guide of `trash file`.
    static let trashPath = "The path of the file or the folder to move to the Trash."

    /// The `recursive` guide of `trash file`.
    static let recursive = """
        Optional. True moves a folder that is not empty, with each file and folder in it. None: only an empty \
        folder.
        """

    // MARK: - The corrections

    /// The words of a correction of a verb of the files capability that name
    /// a verb, each with the words of the operation of this tool that does
    /// the work. A correction of a reused verb goes through
    /// ``withOwnNames(_:)``, so the model reads the name of an operation it
    /// can call.
    private static let ownNames: [(verbWords: String, operationWords: String)] = [
        ("the `write` verb cannot change files", "write file cannot change files"),
        ("the `edit` verb cannot change files", "edit file cannot change files"),
        ("the `patch` verb cannot change files", "edit file cannot change files"),
        ("the `makeDirectory` verb cannot make a directory", "write file cannot make a folder"),
        ("the `delete` verb cannot delete a file", "trash file cannot move a file to the Trash"),
        ("the `removeDirectory` verb cannot remove a directory", "trash file cannot move a folder to the Trash"),
        ("The file could not be deleted", "The file could not be moved to the Trash"),
        ("The directory could not be removed completely", "The folder could not be moved to the Trash"),
        ("removeFolder of the files group", "trash file"),
        ("removeFile of the files group", "trash file"),
        ("tools.files.read", "read file"),
    ]

    /// A correction of a verb of the files capability, with the name of each
    /// verb in it replaced by the name of the operation of this tool
    /// (``ownNames``).
    ///
    /// - Parameter correction: The correction of the verb.
    /// - Returns: The correction that the tool gives.
    static func withOwnNames(_ correction: String) -> String {
        ownNames.reduce(correction) { text, names in
            text.replacingOccurrences(of: names.verbWords, with: names.operationWords)
        }
    }

    /// The sentence that tells how to read the rest of an item of a page that
    /// does not fit alone in the room of the call.
    static let readingItem = "The rest of this item does not fit in your context now. Read the file with read file."

    /// The correction of `edit file` with a patch and another field.
    static let patchAlone = """
        Give patch alone. A patch names its files, so it takes no path, find, replace, replacesAll, occurrence or \
        content. To change one file, call edit file again with path and find and replace.
        """

    /// The correction of `edit file` with no path and no patch.
    static let editNeedsPathOrPatch = """
        Give path with find and replace, or path with content, or a patch alone.
        """

    /// The correction of `search files` with a pattern and `respectGitIgnore`
    /// false.
    static let gitIgnoreNeedsNameSearch = """
        respectGitIgnore works only for a search by name. A text search always skips the files that git ignores. \
        Call again with no respectGitIgnore, or with glob and no pattern.
        """

    /// The correction of `search files` with a parameter of a text search and
    /// no pattern.
    static let textSearchParametersNeedPattern = """
        type, contextLines and outputMode work only for a text search. Give a pattern, or call again with no type, \
        contextLines or outputMode.
        """
}

// MARK: - The answers

/// The JSON forms of the answers of the `files` tool.
enum FilesToolAnswer {
    /// The JSON value of the result of a verb of the files capability, with
    /// the fields of the result. A correction names the operations of the
    /// tool (``FilesToolText/withOwnNames(_:)``).
    ///
    /// - Parameter result: The result of the verb.
    /// - Returns: The value.
    static func value(of result: some ConvertibleToGeneratedContent) -> Value {
        let value = GeneratedContentCodec.value(from: result.generatedContent)
        guard case .object(var fields) = value, case .string(let correction)? = fields[correctionKey] else {
            return value
        }
        fields[correctionKey] = .string(FilesToolText.withOwnNames(correction))
        return .object(fields)
    }

    /// The JSON value of a correction of the tool itself: one `correction`
    /// field, as a verb gives it.
    ///
    /// - Parameter text: The correction.
    /// - Returns: The value.
    static func correction(_ text: String) -> Value {
        .object([correctionKey: .string(text)])
    }

    /// The text of one argument in the identity of a list
    /// (``FilesPage/cut(_:id:item:list:limit:cursor:)``). An argument that the call
    /// leaves out has another text than each value that it gives.
    ///
    /// - Parameter value: The argument, or `nil` when the call leaves it out.
    /// - Returns: The text.
    static func listPart(_ value: (some CustomStringConvertible)?) -> String {
        value.map { "=\($0)" } ?? ""
    }

    /// The key of a correction in an answer, as the result of a verb names it.
    private static let correctionKey = "correction"
}

/// One page of `list files` or of `search files`.
///
/// The JSON form has `items` and, while more items follow, `nextCursor`, as
/// each page of `ListPaging`. A text search adds `matchCount` and
/// `fileCount`, the counts of the whole search, and `skipped`, the files that
/// it did not search. A refused call gives no item and its `correction`.
struct FilesPage<Item: Encodable & Sendable>: Encodable, Sendable {
    /// The items of the page.
    var items: [Item]

    /// The cursor of the next page, or `nil` on the last page.
    var nextCursor: String?

    /// The number of matched lines of the whole text search, or `nil` for
    /// another page.
    var matchCount: Int?

    /// The number of files with a matched line of the whole text search, or
    /// `nil` for another page.
    var fileCount: Int?

    /// The files that the whole text search did not search, or `nil` when it
    /// searched each file, and for another page.
    var skipped: GrepSkipped?

    /// Why the call gave no item, or `nil` when the items stand.
    var correction: String?

    /// Cuts one page from the whole list, with `ListPaging`, and makes it fit
    /// the room of the call.
    ///
    /// The list keeps the order of the verb, so the cursor is the id of the
    /// last item of the page before (a user order of `ListPaging`). A page that
    /// does not fit the text budget of the call gives the first items that
    /// fit, and its cursor names the last item that stays, so the next call
    /// gives the first item that was cut (``fit(_:in:item:)``).
    ///
    /// - Parameters:
    ///   - sources: The whole list, in the order of the verb.
    ///   - id: Gives the id of an element of the list, unique in the list.
    ///   - item: Gives the item of the page of an element of the list.
    ///   - list: The identity of the list: the operation, and each argument
    ///     that changes the set or the order of its items. A cursor of
    ///     another list gives `INVALID_CURSOR`.
    ///   - limit: The size of the page, or `nil` for the default size.
    ///   - cursor: The cursor of the page before, or `nil` for the first page.
    /// - Returns: The page, or the correction of a size below 1 or of a
    ///   cursor of another list.
    /// - Throws: The error of the token counter of the host, and
    ///   `CancellationError` when the task of the call is cancelled.
    static func cut<Source: Sendable>(
        _ sources: [Source], id: (Source) -> String, item: (Source) -> Item, list: PageList, limit: Int?,
        cursor: String?
    ) async throws -> Self {
        let page: Page<Source>
        do throws(PageError) {
            page = try ListPaging.page(
                of: sources, id: id, order: nil, request: try PageRequest(size: limit, cursor: cursor), list: list)
        } catch {
            return refused(error)
        }
        return try await fit(page, in: ToolContext.current?.modelTextBudget, item: item)
    }

    /// Makes the page of a list fit the text budget of the call: the first
    /// items that fit, and the cursor of `ListPaging` after the last of them.
    /// A page that fits stays whole. One item always stays, so that each call
    /// moves forward.
    ///
    /// - Parameters:
    ///   - page: The page that `ListPaging` cut.
    ///   - budget: The budget of the call, or `nil` for no limit.
    ///   - item: Gives the item of the page of an element of the list.
    /// - Returns: The page.
    /// - Throws: The error of the token counter of the host.
    static func fit<Source: Sendable>(
        _ page: Page<Source>, in budget: ModelTextBudget?, item: (Source) -> Item
    ) async throws -> Self {
        let fitted = try await page.fitted(in: budget) { shown in
            Self(items: shown.map(item), nextCursor: page.cursor(afterShowing: shown.count)).jsonText
        } readingItem: { _ in
            FilesToolText.readingItem
        }
        return Self(items: page.items.prefix(fitted.itemCount).map(item), nextCursor: fitted.nextCursor)
    }

    /// The JSON text of the page, as the model reads it.
    private var jsonText: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// A page with no item and the correction of a bad page: the shared code
    /// of the error, then its text. Each branch of `search files` gives a bad
    /// page in this one form.
    ///
    /// - Parameter error: The error of the page request.
    /// - Returns: The page.
    static func refused(_ error: PageError) -> Self {
        corrected("\(error.code): \(error.message)")
    }

    /// A page with no item and a correction, which names the operations of
    /// the tool (``FilesToolText/withOwnNames(_:)``).
    ///
    /// - Parameter text: The correction.
    /// - Returns: The page.
    static func corrected(_ text: String) -> Self {
        Self(items: [], correction: FilesToolText.withOwnNames(text))
    }

    /// Adds the counts of the whole text search.
    ///
    /// - Parameters:
    ///   - matches: The number of matched lines.
    ///   - files: The number of files with a matched line.
    mutating func counts(matches: Int, files: Int) {
        matchCount = matches
        fileCount = files
    }
}
