// `Edit` — the `tools.files.edit` verb.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// Operations/EditFile.swift`. The sibling is an `@Operation` that takes a
// `FileContext` through its `execute(in:)`; this package has no operation
// machinery, thus the verb is a plain `FoundationModels.Tool` that holds
// the context it edits against, in the pattern of `Capabilities/Files/
// Write.swift`. The sibling's `@OperationParam` aliases (`path`,
// `absolute_path`, the find and replace dialects) do not port: plain
// `@Generable` arguments keep only the canonical names. The sibling's
// `EditOutput` enum does not port either: the flat result carries a
// `correction` field in its place, and the per-pair outcomes ride as JSON
// text encoded from the `EditOutcomeProjection` wire types. The sibling
// folded compiler diagnostics into its result through `DiagnosticsBridge`;
// decision 2026-08-11 in eventplan.md removes the bridge from this package,
// thus the result carries no diagnostics field and the edit folds nothing.
//
// eventplan.md § "Registration of capabilities: noun/verb": the capability
// supplies the noun, thus this verb's `name` is the bare `edit` and the
// surface path renders as `tools.files.edit`.
//
// An edit the verb cannot make stays IN BAND, as a `correction` beside
// empty envelope fields. It is never thrown: a payload that cannot
// normalize, a path outside the root, a missing or binary file, a
// read-only target, a read-only session, and a failed commit are each a
// mistake the model corrects inside the same answer. A thrown error would end
// the answer instead. The structured retryable outcomes (`ambiguous`,
// `nearMiss`, `alreadyApplied`, `consumedTarget`) are not corrections:
// they ride in the result's `status` and `outcomes`, and they leave the
// file byte-identical.

import Foundation
import FoundationModels
import FoundationModelsExtras

/// The arguments of `tools.files.edit`: the file to edit, and the
/// find/replace batch to apply or the full content to put in place.
@Generable
struct EditArguments {

    /// The path of the file to edit.
    @Guide(description: "The path of the file to edit, absolute or relative to the session root.")
    var path: String

    /// The `find` values to locate: one for a scalar edit, several for a
    /// parallel-array batch. Each value is a literal text or a hashline
    /// anchor. One string is also accepted: `ToolInvoker` wraps it in an
    /// array of one item.
    @Guide(
        description:
            "The find values to locate: one for a single edit, several for a batch, for example "
            + "find: [\"old text\"], replace: [\"new text\"]. One string is also accepted as one "
            + "value. Each value is a literal text, one N:HH|text hashline anchor from a prior "
            + "read or write, or a run of tagged lines pasted back as one value, which names that "
            + "whole span. The find and replace arrays are separate pairs, matched by position: to "
            + "rewrite a block of lines, send the lines as one find value joined by \\n.")
    var find: [String]?

    /// The `replace` values: one per `find`, or a single value broadcast
    /// across every `find`. One string is also accepted: `ToolInvoker`
    /// wraps it in an array of one item. Each value is written without
    /// the `N:HH|` prefixes a read pasted into it.
    @Guide(
        description:
            "The replace values: one per find, or a single value applied to every find, for "
            + "example replace: [\"new text\"]. One string is also accepted as one value. Replace "
            + "values are written as given, without N:HH| prefixes: a prefix pasted from a read is "
            + "removed.")
    var replace: [String]?

    /// Whether every occurrence of each `find` is rewritten rather than a
    /// single one, or `nil` for the default (`false`).
    @Guide(
        description:
            "Whether every occurrence of each find is rewritten. Omit it to rewrite a single "
            + "occurrence.")
    var replacesAll: Bool?

    /// The 1-based occurrence selector that disambiguates among literal
    /// candidates, or `nil` for none.
    @Guide(
        description:
            "The 1-based occurrence to select when a find matches several sites. Omit it when "
            + "the find is unique.")
    var occurrence: Int?

    /// The full content that replaces the whole file, or `nil` for a
    /// find/replace batch. It is the last argument, thus the values of a call
    /// by position keep their meaning.
    @Guide(
        description:
            "The full new content of the file, in place of find and replace. It replaces the whole "
            + "file, which must exist. Give content or the find/replace pairs, and not the two.")
    var content: String?
}

extension EditArguments {

    /// Whether the call gives an argument of the find/replace batch.
    fileprivate var hasPairs: Bool {
        find != nil || replace != nil || replacesAll != nil || occurrence != nil
    }
}

/// The result of `tools.files.edit`: the batch status with its per-pair
/// outcomes and — when applied — the commit envelope, or the correction
/// that says why nothing was resolved.
///
/// `correction` and the batch fields are exclusive. A resolved batch
/// carries no correction, and a correction carries an empty `path`, an
/// empty `status`, a zero `applied`, no outcome, and no commit field. The
/// commit-only fields (`bytesWritten`, `encoding`, `lineEndings`, `hash`,
/// `taggedContent`) are `nil` unless the `status` is `applied`: a
/// structured retryable outcome commits nothing and leaves the file
/// byte-identical.
///
/// A caller that cannot read the file (``FileReadAccess``) gets no content of
/// it: an applied result has no `bytesWritten`, `encoding`, `lineEndings`,
/// `hash` or `taggedContent`, and its `note` says so, and the candidates and
/// near-misses of the `outcomes` have their line numbers and no text.
@Generable(
    description:
        "the edit batch's status, per-pair outcomes, and commit envelope, or the correction that says why nothing was resolved."
)
struct EditResult {

    /// The absolute path edited, resolved through the session's path guard. Empty on a correction.
    var path: String

    /// The whole-batch status: `applied`, `ambiguous`, `nearMiss`,
    /// `alreadyApplied`, or `consumedTarget`. Empty on a correction.
    var status: String

    /// The number of pairs applied; `0` unless `status` is `applied`. A full
    /// content that replaced the file counts as `1`.
    var applied: Int

    /// The per-pair outcomes as JSON text with sorted keys, one entry per
    /// pair: each carries `matchedBy` and `find`, plus the resolved `line`
    /// for an anchor match, the `candidates` of an ambiguous outcome, the
    /// `nearMisses` diffs of a near-miss, or the `note` of a
    /// reclassification. One entry per applied pair for an `applied`
    /// result, or the single unresolved pair otherwise. Empty on a
    /// correction, and for a full content.
    var outcomes: [String]

    /// The 1-based numbers of the pairs skipped because their find and
    /// replace are identical once `N:HH|` prefixes are removed, so they made
    /// no change; `nil` when no pair was skipped and on a correction.
    var skipped: [Int]?

    /// The sentence that names the ``skipped`` pairs and says they made no
    /// change; `nil` when no pair was skipped and on a correction.
    var note: String?

    /// The number of bytes committed, or `nil` when nothing was committed.
    var bytesWritten: Int?

    /// The encoding of the committed bytes (`utf-8`, `utf-8 bom`), which a batch preserves, or `nil` when nothing was committed.
    var encoding: String?

    /// The line-ending convention of the file (`lf`, `crlf`, `cr`, `mixed`),
    /// which a batch preserves, or `nil` when nothing was committed or the
    /// file has no line break.
    var lineEndings: String?

    /// The whole-file freshness token over the committed bytes, exactly as
    /// a subsequent read computes it, or `nil` when nothing was committed.
    var hash: String?

    /// The committed content tagged with absolute `N:HH|text` hashline
    /// anchors, identical to a subsequent read's lines, or `nil` when
    /// nothing was committed or the caller cannot read the file.
    var taggedContent: [String]?

    /// Why nothing was resolved, or `nil` when the batch fields stand.
    var correction: String?
}

extension EditResult {

    /// This result for a caller that cannot read the file: an applied result
    /// without its content and each field that comes from the content, with
    /// the note that says so. Another result has none of them, and stays as it
    /// is.
    fileprivate var withoutCommittedContent: EditResult {
        guard status == EditOutcomeProjection.appliedStatus else { return self }
        var hidden = self
        hidden.bytesWritten = nil
        hidden.encoding = nil
        hidden.lineEndings = nil
        hidden.hash = nil
        hidden.taggedContent = nil
        hidden.note = [note, FileReadAccess.hiddenContentNote].compactMap(\.self).joined(separator: " ")
        return hidden
    }
}

extension Edit {

    // MARK: Parameter defaults

    /// The `replacesAll` behavior used when the parameter is absent.
    private static let defaultReplacesAll = false

    // MARK: Corrective messages

    /// The corrective message for an edit on a read-only session.
    private static let readOnlySessionMessage =
        "The session is read-only, so the `edit` verb cannot change files."

    /// The description of a non-UTF-8 (binary) file, which is never decoded, before the `: path` suffix.
    ///
    /// Composed with ``PathCorrective/pathErrorMessage(description:path:reason:)``
    /// at the call site; the unreadable-path description lives there too
    /// (``PathCorrective/unreadableDescription``), since it is
    /// byte-identical to the read verb's, while this wording is
    /// edit-specific.
    private static let binaryDescription =
        "The file is not valid UTF-8 text and appears to be binary, so it cannot be edited as text"

    /// The corrective message for a call that gives the full content and the
    /// find/replace batch, or none of them.
    private static let contentOrPairsMessage =
        "Give `content` to replace the whole file, or `find` and `replace` to edit it. Give one of the two, and not "
        + "the two together."

    /// The description of a resolved batch whose atomic commit failed, before the `: path` suffix.
    private static let commitFailureDescription = "The edit resolved but could not be committed"

    /// A result carrying only a correction: empty path, empty status, zero
    /// applied, no outcome, no commit field.
    ///
    /// - Parameter message: the correction the model reads and acts on.
    /// - Returns: the corrective ``EditResult``.
    private static func corrective(_ message: String) -> EditResult {
        EditResult(
            path: "",
            status: "",
            applied: 0,
            outcomes: [],
            bytesWritten: nil,
            encoding: nil,
            lineEndings: nil,
            hash: nil,
            taggedContent: nil,
            correction: message
        )
    }

    // MARK: Execution

    /// Edits the file and answers the batch status with its envelope, or
    /// the correction that says why nothing was resolved.
    ///
    /// Rejects a read-only session, then validates the path via the
    /// context's ``PathGuard`` for an edit (the file must exist and must
    /// not be read-only). A call gives the full content or a find/replace
    /// batch; a call with the two or with none of them is rejected. The full
    /// content replaces the file with the work of the `write` verb. For a
    /// batch, the verb reads and decodes the on-disk bytes (rejecting a
    /// binary file), records the detected line ending, normalizes the
    /// arguments through ``EditEngine/normalize(_:)``, and resolves the
    /// whole batch in memory through ``EditEngine/apply(_:to:)``. A fully
    /// resolved batch is committed atomically with the detected encoding;
    /// an unresolved batch answers a structured outcome and leaves the
    /// file byte-identical. Each recoverable failure comes back as the
    /// `correction` field of the result; nothing here throws for a bad
    /// payload, path, file, or commit.
    ///
    /// The answer shows content of the file only when each check of the host
    /// allows `read file` of it (``FileReadAccess``). A denial does not stop
    /// the edit.
    ///
    /// **The ambient context is read one time, at the start.** eventplan.md
    /// § "The ambient context" makes that rule mandatory: work that inherits
    /// no task local sees none, so a second read of the ambient context
    /// after an `await` would find `nil`. The value captured here is what
    /// the commit posts through.
    ///
    /// - Parameter arguments: What to edit, and the find/replace batch or the
    ///   full content.
    /// - Returns: The batch status with its envelope, or the correction.
    /// - Throws: What ``Write/call(arguments:)`` throws for a full content.
    func call(arguments: EditArguments) async throws -> EditResult {
        let toolContext = ToolContext.current
        if context.readOnly { return Self.corrective(Self.readOnlySessionMessage) }

        let url: URL
        switch context.pathGuard.validate(arguments.path, for: .edit) {
        case .success(let location): url = location
        case .failure(let violation): return Self.corrective(violation.correctiveMessage)
        }
        let showsContent = await FileReadAccess.canRead(
            [context.pathGuard.absolutePath(of: arguments.path), url.path])
        let result: EditResult
        switch (arguments.content, arguments.hasPairs) {
        case (let content?, false):
            result = try await replaceContent(with: content, at: arguments.path)
        case (nil, true):
            result = await applyPairs(of: arguments, to: url, showsContent: showsContent, through: toolContext)
        case (_?, true), (nil, false):
            result = Self.corrective(Self.contentOrPairsMessage)
        }
        return showsContent ? result : result.withoutCommittedContent
    }

    /// Replaces the whole file with the work of the `write` verb: the same
    /// atomic write and the same change record.
    ///
    /// - Parameters:
    ///   - content: the full content.
    ///   - path: the requested path, where there is a file.
    /// - Returns: the applied ``EditResult``, or the correction of the write.
    /// - Throws: What ``Write/call(arguments:)`` throws.
    private func replaceContent(with content: String, at path: String) async throws -> EditResult {
        let written = try await Write(context: context).call(arguments: WriteArguments(path: path, content: content))
        if let correction = written.correction { return Self.corrective(correction) }
        return EditResult(
            path: written.path,
            status: EditOutcomeProjection.appliedStatus,
            applied: 1,
            outcomes: [],
            bytesWritten: written.bytesWritten,
            encoding: AtomicWriter.decode(Data(content.utf8))?.encoding.rawValue,
            lineEndings: AtomicWriter.detectLineEnding(in: content)?.rawValue,
            hash: written.hash,
            taggedContent: written.taggedContent,
            correction: nil
        )
    }

    /// Resolves the find/replace batch in memory, and commits a batch that
    /// resolved.
    ///
    /// - Parameters:
    ///   - arguments: the arguments of the call, with the batch.
    ///   - url: the location that the guard gave for the path.
    ///   - showsContent: whether the caller can read the file.
    ///   - toolContext: the ambient context the verb read at the start of
    ///     its call, or `nil` on a bare session.
    /// - Returns: the batch status with its envelope, or the correction.
    private func applyPairs(
        of arguments: EditArguments, to url: URL, showsContent: Bool, through toolContext: ToolContext?
    ) async -> EditResult {
        let shownPath = context.pathGuard.shownPath(arguments.path)
        return await PathCorrective.readData(at: url, path: shownPath)
            .resolveAsync(corrective: Self.corrective) { data in
                guard let decoded = AtomicWriter.decode(data) else {
                    return Self.corrective(
                        PathCorrective.pathErrorMessage(description: Self.binaryDescription, path: shownPath))
                }
                let lineEnding = AtomicWriter.detectLineEnding(in: decoded.text)

                let pairs: [EditEngine.Pair]
                let skipped: [Int]
                switch EditEngine.normalize(Self.engineArguments(for: arguments)) {
                case .pairs(let shaped, let skippedPairs):
                    pairs = shaped
                    skipped = skippedPairs
                case .corrective(let message):
                    return Self.corrective(message)
                }

                let result: EditResult
                switch EditEngine.apply(pairs, to: decoded.text) {
                case .applied(let content, let edits):
                    result = await Self.commit(
                        content: content, edits: edits, to: url, decoded: decoded,
                        lineEnding: lineEnding, path: shownPath,
                        spelledPath: context.pathGuard.absolutePath(of: arguments.path), context: context,
                        through: toolContext)
                case .failed(_, let pair, let resolution):
                    result = Self.unresolvedResult(
                        path: url.path, pair: pair, resolution: resolution, showsContent: showsContent)
                }
                return Self.reporting(skipped: skipped, in: result)
            }
    }

    /// Adds the pairs skipped as no-ops to a batch result.
    ///
    /// A correction carries no batch field, so a commit that failed after the
    /// batch resolved keeps its correction alone.
    ///
    /// - Parameters:
    ///   - skipped: the 1-based numbers of the pairs skipped because they make no change.
    ///   - result: the applied or unresolved result, or the commit-failure correction.
    /// - Returns: the result naming the skipped pairs, or `result` unchanged
    ///   when none was skipped or it is a correction.
    private static func reporting(skipped: [Int], in result: EditResult) -> EditResult {
        guard result.correction == nil, let note = EditEngine.skippedNote(for: skipped) else { return result }
        var reported = result
        reported.skipped = skipped
        reported.note = note
        return reported
    }

    /// Builds the ``EditEngine/EditArguments`` for the verb's parameters.
    ///
    /// An absent array is treated as empty and an absent `replacesAll` as
    /// the default, thus ``EditEngine/normalize(_:)`` sees one canonical
    /// shape. The engine's `edits` object-array form is not a model-facing
    /// parameter of this verb, the same as in the ported sibling, thus it
    /// stays empty.
    ///
    /// - Parameter arguments: the verb's arguments.
    /// - Returns: the engine's normalized argument value.
    private static func engineArguments(for arguments: EditArguments) -> EditEngine.EditArguments {
        EditEngine.EditArguments(
            finds: arguments.find ?? [],
            replaces: arguments.replace ?? [],
            replaceAll: arguments.replacesAll ?? defaultReplacesAll,
            occurrence: arguments.occurrence
        )
    }

    // MARK: Commit

    /// Commits a fully resolved batch in a single atomic write, or answers
    /// a correction on failure.
    ///
    /// Re-encodes the committed content with the file's detected encoding
    /// (``AtomicWriter/encode(_:as:)``, the inverse of the decode that
    /// read it) and writes it through ``AtomicWriter/write(_:to:)``, which
    /// preserves the existing permission bits and removes its temporary
    /// file on any failure. The correction gives the cause, and it names a
    /// temporary file that cannot be removed. A landed commit is committed on
    /// the context's ``FileContext/changes`` journal as a ``FileChangeKind/modify``
    /// carrying the text on both sides — only here, after the write, thus
    /// an unresolved batch (which commits nothing) delivers nothing. The
    /// journal delivers the change to the session through `toolContext`, or
    /// keeps it for a drain when there is none, and it drops the change when
    /// the session is not recording. Under an ambient context, the journal
    /// also posts the display diff of the change, also when it does not
    /// record.
    ///
    /// - Parameters:
    ///   - content: the fully rewritten content to commit.
    ///   - edits: the per-pair applied-edit records.
    ///   - url: the resolved target URL.
    ///   - decoded: the decoded original, supplying the encoding to re-apply.
    ///   - lineEnding: the detected line-ending convention to report, or `nil`.
    ///   - path: the requested path in the form that the reader sees, for a
    ///     corrective message.
    ///   - spelledPath: the requested path made absolute, for the question of
    ///     the journal about the read of the file.
    ///   - context: the session context whose journal commits the change.
    ///   - toolContext: the ambient context the verb read at the start of
    ///     its call, or `nil` on a bare session.
    /// - Returns: the applied ``EditResult``, or the corrective one when
    ///   the atomic write fails.
    private static func commit(
        content: String,
        edits: [EditEngine.AppliedEdit],
        to url: URL,
        decoded: AtomicWriter.DecodedText,
        lineEnding: AtomicWriter.LineEnding?,
        path: String,
        spelledPath: String,
        context: FileContext,
        through toolContext: ToolContext?
    ) async -> EditResult {
        let data = AtomicWriter.encode(content, as: decoded.encoding)
        do {
            try AtomicWriter.write(data, to: url)
        } catch {
            return corrective(
                PathCorrective.writeFailureMessage(
                    description: commitFailureDescription, path: path, error: error,
                    shownPath: context.pathGuard.shownPath(of:)))
        }
        await context.changes.commit(
            [FileChange(kind: .modify, path: url.path, oldContent: decoded.text, newContent: content)],
            spelledPaths: [spelledPath],
            through: toolContext
        )
        return EditResult(
            path: url.path,
            status: EditOutcomeProjection.appliedStatus,
            applied: edits.count,
            outcomes: edits.map {
                EditOutcomeProjection.encodedText(
                    EditOutcomeProjection.outcome(for: $0.resolution, find: $0.pair.find))
            },
            bytesWritten: data.count,
            encoding: decoded.encoding.rawValue,
            lineEndings: lineEnding?.rawValue,
            hash: Hashline.wholeFileHash(bytes: data),
            taggedContent: Hashline.taggedLines(of: content),
            correction: nil
        )
    }

    /// Builds the byte-identical (uncommitted) result for a batch that
    /// short-circuited on an unresolved pair.
    ///
    /// The commit-only fields (`bytesWritten`, `encoding`, `lineEndings`,
    /// `hash`, `taggedContent`) are all `nil`: nothing was written and the
    /// file is byte-identical.
    ///
    /// - Parameters:
    ///   - path: the resolved absolute path.
    ///   - pair: the pair that failed to resolve.
    ///   - resolution: the non-definite resolution that short-circuited the batch.
    ///   - showsContent: whether the caller can read the file.
    /// - Returns: the structured, retryable ``EditResult``.
    private static func unresolvedResult(
        path: String,
        pair: EditEngine.Pair,
        resolution: EditEngine.Resolution,
        showsContent: Bool
    ) -> EditResult {
        EditResult(
            path: path,
            status: EditOutcomeProjection.statusName(for: resolution),
            applied: 0,
            outcomes: [
                EditOutcomeProjection.encodedOutcome(for: resolution, find: pair.find, showsContent: showsContent)
            ],
            bytesWritten: nil,
            encoding: nil,
            lineEndings: nil,
            hash: nil,
            taggedContent: nil,
            correction: nil
        )
    }
}

/// Edits a file's contents by a batch of find/replace pairs, committed
/// atomically with encoding and line-ending preservation, or replaces the
/// whole content of a file that exists.
///
/// ```swift
/// // In a snippet the model writes:
/// //   const edited = await tools.files.edit({ path: "notes/draft.md", find: ["old"], replace: ["new"] });
/// ```
///
/// The contract: each `find` resolves through the shape-inferred
/// ``EditEngine`` cascade — a hashline anchor from a prior read or write,
/// then a literal substring, then the recovery ladder — and the whole
/// batch resolves in memory before anything touches the disk. Only a fully
/// resolved batch is committed, in a single atomic write through
/// ``AtomicWriter`` that preserves the file's detected encoding, its line
/// endings, and its permission bits; the result's `hash` and
/// `taggedContent` are exactly what a subsequent read computes, thus a
/// chained edit resolves anchors without an intervening read. An
/// unresolved pair short-circuits before any mutation: the file stays
/// byte-identical and the `status` (`ambiguous`, `nearMiss`,
/// `alreadyApplied`, `consumedTarget`) with its JSON `outcomes` says how
/// to retry. A `find` that is only similar to a text never applies: the
/// status is `nearMiss`, with the most similar lines first. The path is
/// bounded through the session's ``PathGuard``, and the session's
/// ``FileChangeJournal`` delivers a landed commit to the session when it
/// is recording. Under an ambient context, the journal also
/// posts the display diff of the change to the client. A pair whose `find` and `replace` are
/// identical once `N:HH|` prefixes are removed makes no change: it is
/// skipped, the other pairs still apply, and the result's `skipped` and
/// `note` name it. A `replace` whose every line carries a pasted `N:HH|`
/// prefix is written without the prefixes. A call with `content` in place of
/// the pairs replaces the whole file as ``Write`` does, but the file must
/// exist; `content` together with an argument of the pairs is a correction.
/// The `updateFile` mutation of the `files` endpoint has these rules from this
/// verb. A payload that cannot normalize
/// (a batch whose every pair is such a no-op among them), a path outside the
/// root, a missing or binary file, a read-only target, a read-only session,
/// and a failed commit each come back as a `correction` rather than as an
/// error. A caller that cannot read the file gets the status and the line
/// numbers with no content of it (``FileReadAccess``).
///
/// The context it edits against is the context the files capability owns,
/// thus each verb of one capability answers for the same session.
struct Edit: Tool {

    /// The verb this tool renders as, which the files noun stands in front
    /// of: `tools.files.edit`.
    let name = "edit"

    /// The usage instructions, as the model reads them.
    let description = """
        edit changes part of a file that already exists, and leaves the rest of it as it stands. \
        To replace all of a file instead, use write. It changes a file by a batch \
        of find/replace pairs, committed in one atomic write that preserves the file's encoding, \
        line endings, and permission bits. Each find is a literal text, one N:HH|text hashline \
        anchor from a prior read or write, or a run of tagged lines pasted back as one find, \
        which names that whole span; thus a chained edit needs no intervening read. The find and \
        replace arrays are separate pairs, matched by position; to rewrite a block, send it as \
        one find and one replace. A replace is written without N:HH| prefixes. A pair whose find \
        and replace are identical makes no change: it is skipped, the other pairs apply, and \
        skipped and note name it. replacesAll rewrites every occurrence and occurrence selects \
        one site among several matches. Give content in place of find and replace to replace all \
        the text of an existing file; content together with find or replace is a correction. An \
        unresolved find commits nothing: the status (ambiguous, nearMiss, alreadyApplied, \
        consumedTarget) and the JSON outcomes say how to retry, and the file stays \
        byte-identical. A find that is only similar to a text of the file never applies: the \
        status is nearMiss, with the most similar lines first; send the exact text or an N:HH| \
        anchor. A payload that cannot resolve, a path outside the session root, a \
        missing or binary file, a read-only target, a read-only session, and a failed commit \
        each come back as a correction rather than as an error — read it, correct the call, and \
        ask again.
        """

    /// The session context this verb edits against, which the files capability owns.
    ///
    /// The compiler-synthesized memberwise initializer takes this one
    /// property, thus the capability makes the verb as `Edit(context:)`.
    let context: FileContext
}
