// `Read` — the `tools.files.read` verb.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// Operations/ReadFile.swift`. The sibling is an `@Operation` that takes a
// `FileContext` through its `execute(in:)`. This package mounts an
// `OperationDescribing` tool of a host (`Surface/OperationVerbTool.swift`),
// and it links the `Operations` product of FoundationModelsExtras, but the
// files verbs are not `@Operation` types. Thus the verb is a plain
// `FoundationModels.Tool` that holds the context it reads against, in the
// pattern of `Capabilities/Files/Glob.swift`. The sibling's
// `@OperationParam` aliases (`file_path`, `absolute_path`) do not port:
// plain `@Generable` arguments keep only the canonical names. The sibling's
// `ReadOutput` enum does not port either: the flat result carries a
// `correction` field in its place.
//
// eventplan.md § "Registration of capabilities: noun/verb": the capability
// supplies the noun, thus this verb's `name` is the bare `read` and the
// surface path renders as `tools.files.read`.
//
// A read the verb cannot make stays IN BAND, as a `correction` beside
// empty content. It is never thrown: an out-of-range `offset` or `limit`,
// an unknown `format`, a path outside the root, a missing or unreadable
// file, and a binary file are each a mistake the model corrects inside
// the same answer. A thrown error would end the answer instead.

import Foundation
import FoundationModels

/// The arguments of `tools.files.read`: the file to read, the window to
/// select, and the format to render.
@Generable
struct ReadArguments {

    /// The path of the file to read.
    @Guide(description: "The path of the file to read, absolute or relative to the session root.")
    var path: String

    /// The 1-based line number to start reading from, or `nil` for the
    /// first line.
    ///
    /// The guide carries ``minimumOffset``, thus a guided generator cannot
    /// write a value that the verb refuses.
    @Guide(
        description: "The 1-based line number to start reading from. Omit it to start at the first line.",
        .minimum(ReadArguments.minimumOffset))
    var offset: Int?

    /// The maximum number of lines to return, or `nil` for the whole tail.
    ///
    /// The guide carries ``minimumLimit``, thus a guided generator cannot
    /// write `0`. A live run of the on-device model wrote `limit: 0`, read
    /// the correction, and answered that a one-line file held no lines.
    @Guide(
        description: "The maximum number of lines to return. Omit it to read to the end of the file.",
        .minimum(ReadArguments.minimumLimit))
    var limit: Int?

    /// The output format name: `hashline` anchors (the default) or `plain`
    /// text, or `nil` for the default.
    @Guide(
        description:
            "The output format. `hashline` (the default) tags each line as `N:HH|text` with its "
            + "absolute line number and content hash; `plain` returns the raw text.")
    var format: String?
}

extension ReadArguments {

    /// The smallest accepted `offset`: the first line of the file. The offset
    /// has no upper end: a window past the end of the file gives a note.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumOffset = LineRange.firstLineNumber

    /// The smallest accepted `limit`: one line. A window of no line reads
    /// nothing. The limit has no upper end: a window stops at the end of the
    /// file.
    ///
    /// The generation schema and the verb's own bound check read this one
    /// value, thus the two cannot disagree.
    static let minimumLimit = 1
}

/// The result of `tools.files.read`: the windowed lines, or the correction
/// that says why there are none.
///
/// `correction` and the content are exclusive. A read that answers content
/// carries no correction, and a correction carries an empty `hash`, no
/// line, and no note.
@Generable(
    description: "the file's lines in the requested format, or the correction that says why there are none.")
struct ReadResult {

    /// The whole-file freshness token: the lowercase-hex MD5 over the full
    /// on-disk bytes. It reflects the full file regardless of the window,
    /// thus it is identical across windows of one file. Empty on a
    /// correction.
    var hash: String

    /// The selected window of lines: `N:HH|text` anchors in the `hashline`
    /// format, or the raw text in the `plain` format.
    var lines: [String]

    /// The description of the window, or `nil` for a whole-file read.
    var note: String?

    /// Why the read answered no content, or `nil` when the content stands.
    var correction: String?
}

extension Read {

    // MARK: Bounds

    /// The bound on `offset`: a 1-based line number of
    /// ``ReadArguments/minimumOffset`` or more.
    private static let offsetBound = BoundParameter(
        parameterName: "offset",
        typeDescription: "1-based line number",
        minimum: ReadArguments.minimumOffset
    )

    /// The bound on `limit`: a line count of ``ReadArguments/minimumLimit``
    /// or more.
    private static let limitBound = BoundParameter(
        parameterName: "limit",
        typeDescription: "line count",
        minimum: ReadArguments.minimumLimit
    )

    // MARK: Format names

    /// The format name selecting hashline-anchored output.
    private static let hashlineFormatName = "hashline"

    /// The format name selecting plain, untagged output.
    private static let plainFormatName = "plain"

    /// The format used when the `format` parameter is absent.
    private static let defaultFormatName = hashlineFormatName

    // MARK: Window-note text

    /// The leading text of a window note (before the start line number).
    private static let windowNotePrefix = "showing lines "

    /// The separator between the window's start and end line numbers (an en dash).
    private static let windowNoteRangeSeparator = "\u{2013}"

    /// The text between the window's end line number and the file's total.
    private static let windowNoteTotalPrefix = " of "

    // MARK: Output format

    /// The resolved output format of a read.
    private enum ReadFormat {
        /// Each line carries an absolute `N:HH|text` hashline anchor.
        case hashline

        /// Each line is the raw text, with no anchor or per-line tag.
        case plain
    }

    /// The mapping from an accepted `format` name to its resolved ``ReadFormat``.
    ///
    /// Format resolution is data, not control flow: this table is the
    /// single place that enumerates the accepted names, thus
    /// ``resolveFormat(_:)`` is one lookup and the valid names in
    /// ``unknownFormatMessage`` cannot drift out of step with what the verb
    /// actually accepts. The canonical names (`hashline`, `plain`) are
    /// exactly what ``unknownFormatMessage`` shows the model;
    /// ``formatMapByFoldedName`` is the case-folded lookup derived from
    /// this table.
    private static let formatMap: [String: ReadFormat] = [
        hashlineFormatName: .hashline,
        plainFormatName: .plain,
    ]

    /// ``formatMap`` re-keyed by lowercased name, for the case-folded lookup.
    ///
    /// Derived from the canonical table rather than written out again, thus
    /// the two cannot diverge. The canonical spellings stay the ones
    /// ``unknownFormatMessage`` shows the model; only the *lookup* folds
    /// case. ``formatMap``'s keys happen to be all-lowercase today, but
    /// deriving the folded table keeps a future camelCase format name from
    /// silently breaking the lookup. The grep verb's `outputMode` and
    /// `type` parameters (card ^2j06zb7) resolve the same way when they
    /// arrive, thus the string-enum parameters of the file verbs do not
    /// disagree about whether `Plain` is spelled acceptably.
    private static let formatMapByFoldedName: [String: ReadFormat] =
        Dictionary(uniqueKeysWithValues: formatMap.map { ($0.key.lowercased(), $0.value) })

    // MARK: Execution

    /// Reads the file and answers the windowed content, or the correction
    /// that says why there is none.
    ///
    /// Validates the `offset` / `limit` / `format` bounds, then the path
    /// via the context's ``PathGuard``, then reads and UTF-8-decodes the
    /// full bytes (rejecting a binary file), and finally windows and tags
    /// the text. Each recoverable failure comes back as the `correction`
    /// field of the result; nothing here throws for a bad parameter, path,
    /// or file.
    ///
    /// - Parameter arguments: What to read, the window, and the format.
    /// - Returns: The windowed content, or the correction.
    func call(arguments: ReadArguments) async throws -> ReadResult {
        if let message = Self.windowViolation(offset: arguments.offset, limit: arguments.limit) {
            return Self.corrective(message)
        }
        guard let resolvedFormat = Self.resolveFormat(arguments.format) else {
            return Self.corrective(Self.unknownFormatMessage)
        }

        return context.pathGuard.validate(arguments.path, for: .read)
            .resolve(corrective: Self.corrective) { url in
                PathCorrective.readData(at: url, path: arguments.path)
                    .resolve(corrective: Self.corrective) { data in
                        guard let content = String(data: data, encoding: .utf8) else {
                            return Self.corrective(
                                PathCorrective.pathErrorMessage(
                                    description: Self.binaryDescription, path: arguments.path))
                        }

                        let hash = Hashline.wholeFileHash(bytes: data)
                        return Self.window(
                            content: content, hash: hash, offset: arguments.offset, limit: arguments.limit,
                            format: resolvedFormat)
                    }
            }
    }

    // MARK: Format resolution

    /// Resolves the requested format name to a ``ReadFormat``, or `nil` when unknown.
    ///
    /// An absent name resolves to the default (`hashline`); each other name
    /// is looked up in ``formatMapByFoldedName``, thus the accepted set
    /// lives in one place. The lookup ignores case.
    ///
    /// - Parameter name: the requested format name, or `nil`.
    /// - Returns: the resolved format, or `nil` when the name is unrecognized.
    private static func resolveFormat(_ name: String?) -> ReadFormat? {
        formatMapByFoldedName[(name ?? defaultFormatName).lowercased()]
    }

    // MARK: Windowing

    /// The correction of a window that the verb refuses, or `nil` for a window
    /// that it accepts.
    ///
    /// `Query.file` of the `files` endpoint uses this function too, thus the
    /// verb and the field refuse the same values.
    ///
    /// - Parameters:
    ///   - offset: the requested 1-based start line, or `nil` for the first line.
    ///   - limit: the requested maximum line count, or `nil` for the whole tail.
    /// - Returns: the corrective message, or `nil`.
    static func windowViolation(offset: Int?, limit: Int?) -> String? {
        offsetBound.violation(offset) ?? limitBound.violation(limit)
    }

    /// The text of the lines that a window selects, each with its terminator.
    ///
    /// `Query.file` of the `files` endpoint gives this text.
    ///
    /// - Parameters:
    ///   - content: the full content.
    ///   - offset: the requested 1-based start line, or `nil` for the first line.
    ///   - limit: the requested maximum line count, or `nil` for the whole tail.
    /// - Returns: the text, empty for a window past the end of the file.
    static func windowText(of content: String, offset: Int?, limit: Int?) -> String {
        let lines = Hashline.splitLines(content)
        return text(of: lines[windowRange(total: lines.count, offset: offset, limit: limit)])
    }

    /// The indexes of the lines that a window selects, clamped to the file's
    /// bounds.
    ///
    /// - Parameters:
    ///   - total: the number of lines of the file.
    ///   - offset: the requested 1-based start line, or `nil` for the first line.
    ///   - limit: the requested maximum line count, or `nil` for the whole tail.
    /// - Returns: the 0-based indexes.
    private static func windowRange(total: Int, offset: Int?, limit: Int?) -> Range<Int> {
        let startIndex = min(max((offset ?? 1) - 1, 0), total)
        let requestedCount = limit ?? (total - startIndex)
        return startIndex..<min(startIndex + max(requestedCount, 0), total)
    }

    /// The text of some lines, each with its terminator.
    ///
    /// - Parameter lines: the lines.
    /// - Returns: the text.
    private static func text(of lines: ArraySlice<Hashline.Line>) -> String {
        lines.map { $0.text + $0.terminator }.joined()
    }

    /// Windows the decoded content by line and tags it in the requested format.
    ///
    /// Splits the content into physical lines, selects the `offset` /
    /// `limit` window (clamped to the file's bounds), and renders each
    /// windowed line — as an absolute hashline anchor via
    /// ``Hashline/tag(lines:startingAtLine:)`` for the `hashline` format,
    /// or verbatim for `plain`. The result's `hash` is carried through
    /// unchanged, thus it reflects the full file, not the window.
    ///
    /// - Parameters:
    ///   - content: the full UTF-8 file content.
    ///   - hash: the whole-file freshness token over the full on-disk bytes.
    ///   - offset: the requested 1-based start line, or `nil` for the first line.
    ///   - limit: the requested maximum line count, or `nil` for the whole tail.
    ///   - format: the resolved output format.
    /// - Returns: the windowed ``ReadResult``, with no correction.
    private static func window(
        content: String,
        hash: String,
        offset: Int?,
        limit: Int?,
        format: ReadFormat
    ) -> ReadResult {
        let physicalLines = Hashline.splitLines(content)
        let total = physicalLines.count
        let range = windowRange(total: total, offset: offset, limit: limit)
        let windowSlice = physicalLines[range]

        let lines: [String]
        switch format {
        case .plain:
            lines = windowSlice.map(\.text)
        case .hashline:
            let tagged = Hashline.tag(lines: text(of: windowSlice), startingAtLine: range.lowerBound + 1)
            lines = Hashline.splitLines(tagged).map(\.text)
        }

        let note = windowNote(startIndex: range.lowerBound, endIndex: range.upperBound, total: total)
        return ReadResult(hash: hash, lines: lines, note: note, correction: nil)
    }

    /// Builds the window note, or `nil` when the window is the whole file.
    ///
    /// Returns `nil` for a whole-file read (the window covers every line).
    /// For a non-empty subset it reports the inclusive 1-based line range
    /// and total; a window that begins past the end of the file reports
    /// that instead.
    ///
    /// - Parameters:
    ///   - startIndex: the 0-based index of the window's first line.
    ///   - endIndex: the 0-based index one past the window's last line.
    ///   - total: the total number of lines in the file.
    /// - Returns: the window note, or `nil` for a whole-file read.
    private static func windowNote(startIndex: Int, endIndex: Int, total: Int) -> String? {
        if startIndex == 0 && endIndex == total { return nil }
        if endIndex == startIndex { return pastEndMessage(total: total) }
        return
            "\(windowNotePrefix)\(startIndex + 1)\(windowNoteRangeSeparator)\(endIndex)\(windowNoteTotalPrefix)\(total)"
    }

    // MARK: Corrective messages

    /// A result carrying only a correction: empty hash, no line, no note.
    ///
    /// - Parameter message: the correction the model reads and acts on.
    /// - Returns: the corrective ``ReadResult``.
    private static func corrective(_ message: String) -> ReadResult {
        ReadResult(hash: "", lines: [], note: nil, correction: message)
    }

    /// The corrective message naming the valid `format` values.
    ///
    /// The valid names are derived from the authoritative ``formatMap``
    /// keys, thus the message cannot drift out of step with the set of
    /// formats the verb actually accepts; adding a format requires editing
    /// only the map.
    private static var unknownFormatMessage: String {
        EnumParameter.unknownValueMessage(validNames: formatMap.keys, parameterName: "format")
    }

    /// The description of a non-UTF-8 (binary) file, which is never decoded, before the `: path` suffix.
    ///
    /// Composed with ``PathCorrective/pathErrorMessage(description:path:reason:)``
    /// at the call site; the unreadable-path description lives there too
    /// (``PathCorrective/unreadableDescription``), since it is
    /// byte-identical to the edit verb's, while this wording is
    /// read-specific.
    private static let binaryDescription =
        "The file is not valid UTF-8 text and appears to be binary, so it cannot be read as text"

    /// The window note for a window that begins past the end of the file.
    ///
    /// - Parameter total: the total number of lines in the file.
    /// - Returns: the window note.
    private static func pastEndMessage(total: Int) -> String {
        "\(windowNotePrefix)none; the window begins past the end of the file\(windowNoteTotalPrefix)\(total)"
    }
}

/// Reads a file's contents, windowed by line and tagged with hashline anchors.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const page = await tools.files.read({ path: "Sources/App/main.swift", offset: 40, limit: 20 });
/// ```
///
/// The contract: the default `hashline` format tags each windowed line
/// with an absolute `N:HH|text` anchor — the line number and content hash
/// the edit verb resolves against — and the `plain` format returns the raw
/// text instead. `offset` (a 1-based line number) and `limit` (a line
/// count) select a window, and the `note` reports the window when the
/// lines are a strict subset of the file. The `hash` is the whole-file
/// freshness token over the full on-disk bytes, thus it never changes with
/// the window, and a later write or edit re-derives it to detect
/// staleness. The path is bounded through the session's ``PathGuard``. An
/// out-of-range `offset` or `limit`, an unknown `format`, a path outside
/// the root, a missing or unreadable file, and a binary (non-UTF-8) file
/// each come back as a `correction` rather than as an error.
///
/// The context it reads against is the context the files capability owns,
/// thus each verb of one capability answers for the same session.
struct Read: Tool {

    /// The verb this tool renders as, which the files noun stands in front
    /// of: `tools.files.read`.
    let name = "read"

    /// The usage instructions, as the model reads them.
    let description = """
        read looks at a file that stands on disk — a source file, a note, a log file a run left \
        behind. What a command printed while it ran is not on disk: tools.shell.getLines reads \
        that. It reads a file's contents, windowed by line. offset is the 1-based line to start \
        from and limit is the maximum number of lines, thus a large file is read one window \
        at a time. The default hashline format tags each line as N:HH|text with its absolute \
        line number and content hash; format plain returns the raw text instead. The hash in \
        the result is the whole-file freshness token over the full bytes, identical across \
        windows. An out-of-range offset or limit, an unknown format, a path outside the \
        session root, a missing or unreadable file, and a binary file each come back as a \
        correction rather than as an error — read it, correct the call, and ask again.
        """

    /// The session context this verb reads against, which the files capability owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Read(context:)`.
    let context: FileContext
}
