// `AtomicWriter` — atomic file writes plus the encoding and line-ending
// conventions the file verbs preserve.
//
// A behavioral port of `../FoundationModelsFileTool/Sources/FileTool/
// AtomicWriter.swift`. The sibling declares the type `public` for its own
// module surface; this package keeps it internal, the same way `Hashline`,
// `PathGuard`, and `PathCorrective` beside it do.
//
// eventplan.md § "Consolidation of the siblings": the Files capability gets
// `AtomicWriter`, and capabilities keep their own serialization where order
// is important (atomic file writes). The write verb (task ^p238zzp) and the
// edit verb (task ^v5xap97, which commits `EditEngine`'s content) consume
// this primitive; until they land, the ported suite (`AtomicWriterTests`)
// is the one caller.

import Darwin
import Foundation

/// Writes file bytes atomically and owns the encoding and line-ending conventions the write and edit operations preserve.
///
/// The write path never mutates the target in place. It writes the new bytes
/// to a sibling temporary file — `{path}.tmp.{UUID}` in the *same directory*
/// as the target, thus the final ``Foundation/FileManager``-free `rename`
/// stays on one filesystem and is therefore atomic — and only then renames
/// the temporary file onto the target, which atomically replaces any existing
/// file. A single cleanup path removes the temporary file on *any* failure (a
/// failed write, a failed permission re-application, or a failed rename),
/// thus an interrupted write can never leave a partial file or a stray
/// temporary behind. When the target already exists, its permission bits are
/// re-applied to the replacement, thus overwriting, for example, a `0755`
/// script keeps it executable.
///
/// The type also owns the text conventions the operations must preserve
/// across a rewrite: byte-order-mark-aware ``TextEncoding`` detection with a
/// UTF-8 fallback (``decode(_:)``), symmetric re-encoding (``encode(_:as:)``),
/// and ``LineEnding`` detection (``detectLineEnding(in:)``). The `write file`
/// operation writes freshly supplied UTF-8 content, thus it uses only the
/// write path; the `edit file` operation reads an existing file, detects its
/// encoding and line ending, and re-encodes the edited text with the same
/// convention, thus it consumes the detection and re-encode hooks as well.
enum AtomicWriter {
    // MARK: Temporary-file naming

    /// The infix between the target path and the unique suffix of a temporary file name.
    ///
    /// A temporary file is named `{target path}\(temporaryFileInfix){UUID}`,
    /// thus it sits in the same directory as the target and a directory scan
    /// can recognize a leftover by this infix.
    private static let temporaryFileInfix = ".tmp."

    // MARK: Write path

    /// What a write does when something is at its destination.
    enum ExistingFileRule: Sendable {
        /// The write replaces the file that is there.
        case replaced
        /// The write leaves the file that is there, and throws
        /// ``DestinationExistsError``. The file system decides in the same
        /// step that makes the file, so no other writer can make a file
        /// between the check and the write.
        case refused
    }

    /// Something is at the destination of a write whose rule is
    /// ``ExistingFileRule/refused``.
    struct DestinationExistsError: Error {}

    /// A write prepared on disk but not yet committed onto its destination.
    ///
    /// ``AtomicWriter/stage(_:to:)`` returns one of these after writing the
    /// new bytes to a sibling temporary file (permission bits already applied)
    /// but *before* renaming it onto the destination. This splits the
    /// single-shot ``AtomicWriter/write(_:to:)`` into two phases, thus a
    /// multi-file patch can stage every file first and only then ``commit()``
    /// them, shrinking the partial-write window to the sequence of renames. On
    /// any staging failure or an abandoned patch, ``discard()`` removes the
    /// temporary file, leaving the destination untouched.
    struct StagedWrite {
        /// The sibling temporary file holding the staged bytes.
        let temporaryURL: URL

        /// The destination the staged bytes commit onto.
        let destinationURL: URL

        /// The destination's permission bits when it already existed, else `nil`.
        ///
        /// Captured at stage time and already applied to ``temporaryURL``,
        /// thus the commit is a pure rename; retained for inspection and thus
        /// the staging contract is visible on the value.
        let permissionBits: mode_t?

        /// Rename the staged temporary file onto its destination, atomically.
        ///
        /// The commit phase of a staged write: a single rename that, by
        /// default, atomically replaces any existing destination on one
        /// filesystem. The caller removes the temporary file via
        /// ``discard()`` if a commit in a multi-file sequence fails.
        ///
        /// - Parameter existingFile: what to do when something is at the
        ///   destination; ``ExistingFileRule/replaced`` (the default)
        ///   replaces it.
        /// - Parameter steps: the file system calls of the rename.
        /// - Throws: a ``DestinationExistsError`` when something is at the
        ///   destination and the rule refuses it, or an ``AtomicWriteError``
        ///   when the rename fails for another cause.
        func commit(existingFile: ExistingFileRule = .replaced, steps: RenameSteps = .system) throws {
            try AtomicWriter.rename(temporaryURL, onto: destinationURL, existingFile: existingFile, steps: steps)
        }

        /// Remove the staged temporary file, leaving the destination untouched.
        ///
        /// Idempotent and non-throwing: a `discard()` after a successful
        /// ``commit()`` (the temporary file is gone, renamed onto the
        /// destination) or a second `discard()` is a no-op, thus it is safe
        /// to call on every staged write when rolling back an abandoned
        /// patch.
        func discard() {
            try? FileManager.default.removeItem(at: temporaryURL)
        }
    }

    /// Stage `data` for `url`: write it to a sibling temp without committing.
    ///
    /// The preparation phase of an atomic write. Creates the target's parent
    /// directories if they do not exist, writes the bytes to a sibling
    /// temporary file in the destination's own directory, and re-applies the
    /// destination's existing permission bits when overwriting — but does
    /// *not* rename onto the destination, thus the destination is untouched
    /// until ``StagedWrite/commit()``. On any failure the temporary file is
    /// removed and the error is rethrown, leaving nothing behind.
    ///
    /// - Parameters:
    ///   - data: the bytes to stage.
    ///   - url: the destination file URL.
    /// - Returns: a ``StagedWrite`` ready to commit or discard.
    /// - Throws: the underlying error when creating a directory or writing the
    ///   bytes fails, or an ``AtomicWriteError`` when re-applying permissions fails.
    static func stage(_ data: Data, to url: URL) throws -> StagedWrite {
        let originalPermissions = existingPermissionBits(of: url)
        try createParentDirectory(of: url)
        let temporaryURL = makeTemporaryURL(for: url)
        do {
            try data.write(to: temporaryURL)
            if let originalPermissions {
                try applyPermissionBits(originalPermissions, to: temporaryURL)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporaryURL)
            throw error
        }
        return StagedWrite(temporaryURL: temporaryURL, destinationURL: url, permissionBits: originalPermissions)
    }

    /// Write `data` to `url` atomically, creating parents and preserving permissions.
    ///
    /// A single-shot ``stage(_:to:)`` immediately followed by
    /// ``StagedWrite/commit()``, thus one temp+rename implementation serves
    /// both the single-file write and the multi-file staged commit. Creates
    /// the target's parent directories if they do not exist, writes the bytes
    /// to a sibling temporary file, re-applies the original file's permission
    /// bits when overwriting, and renames the temporary file onto the target.
    /// On any failure the temporary file is removed and the error is
    /// rethrown, leaving the target untouched.
    ///
    /// - Parameters:
    ///   - data: the bytes to write.
    ///   - url: the destination file URL.
    ///   - existingFile: what to do when something is at the destination;
    ///     ``ExistingFileRule/replaced`` (the default) replaces it.
    ///   - steps: the file system calls of the rename.
    /// - Throws: a ``DestinationExistsError`` when something is at the
    ///   destination and the rule refuses it, an ``AtomicWriteError`` when the
    ///   rename fails for another cause, or the underlying error when creating
    ///   a directory or writing the bytes fails.
    static func write(
        _ data: Data, to url: URL, existingFile: ExistingFileRule = .replaced, steps: RenameSteps = .system
    ) throws {
        let staged = try stage(data, to: url)
        do {
            try staged.commit(existingFile: existingFile, steps: steps)
        } catch {
            staged.discard()
            throw error
        }
    }

    /// The sibling temporary-file URL for a target, in the target's own directory.
    ///
    /// - Parameter url: the destination file URL.
    /// - Returns: a `{path}\(temporaryFileInfix){UUID}` URL in the same directory.
    private static func makeTemporaryURL(for url: URL) -> URL {
        URL(fileURLWithPath: url.path + temporaryFileInfix + UUID().uuidString)
    }

    /// A hidden temporary-file URL in the folder of a file. The name does not
    /// hold the name of the file, thus a long file name cannot make it too long.
    ///
    /// - Parameter url: the file URL.
    /// - Returns: a `\(temporaryFileInfix){UUID}` URL in the same directory.
    static func hiddenTemporaryURL(beside url: URL) -> URL {
        url.deletingLastPathComponent()
            .appendingPathComponent(temporaryFileInfix + UUID().uuidString, isDirectory: false)
    }

    /// Create the target's parent directory, including any missing intermediate directories.
    ///
    /// A no-op when the parent already exists. Extracted, thus the write path
    /// reads as a single sequence of steps.
    ///
    /// - Parameter url: the destination file URL whose parent to create.
    /// - Throws: the underlying error when the directory cannot be created.
    private static func createParentDirectory(of url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    // MARK: Renames

    /// The file system calls of a rename, as values. A test gives the calls of
    /// a filesystem that this Mac does not have.
    struct RenameSteps: Sendable {
        /// Calls `renamex_np` with a source, a destination and flags. Gives the
        /// `errno` of a failure, or `nil`.
        var rename: @Sendable (_ source: URL, _ destination: URL, _ flags: UInt32) -> Int32?

        /// Copies the bytes and the properties of the first open file into the
        /// second one. Gives the `errno` of a failure, or `nil`.
        var copy: @Sendable (_ source: Int32, _ destination: Int32) -> Int32?

        /// The calls of the system.
        static let system = RenameSteps(
            rename: { source, destination, flags in
                renamex_np(source.path, destination.path, flags) == 0 ? nil : errno
            },
            copy: { source, destination in
                fcopyfile(source, destination, nil, copyfile_flags_t(COPYFILE_ALL)) == 0 ? nil : errno
            })
    }

    /// Rename `source` onto `destination`.
    ///
    /// Uses `renamex_np`, thus the step is atomic on a single filesystem. With
    /// ``ExistingFileRule/replaced`` it is the POSIX `rename`, which replaces
    /// any existing file. With ``ExistingFileRule/refused`` the file system
    /// refuses a destination that exists. A filesystem that has no exclusive
    /// rename (exFAT and FAT give `ENOTSUP`) gets
    /// ``moveWithExclusiveCreate(_:to:steps:)``, which refuses such a
    /// destination too.
    ///
    /// - Parameters:
    ///   - source: the file to rename.
    ///   - destination: the target.
    ///   - existingFile: what to do when something is at the target.
    ///   - steps: the file system calls.
    /// - Throws: a ``DestinationExistsError`` when something is at the target
    ///   and the rule refuses it, or an ``AtomicWriteError`` carrying the
    ///   `errno` description when the rename fails for another cause (for
    ///   example, when a replaced `destination` is an existing directory).
    static func rename(
        _ source: URL, onto destination: URL, existingFile: ExistingFileRule, steps: RenameSteps = .system
    ) throws {
        guard let code = steps.rename(source, destination, existingFile.renameFlags) else { return }
        guard existingFile == .refused, code == ENOTSUP else {
            throw renameError(code: code, existingFile: existingFile, destination: destination)
        }
        try moveWithExclusiveCreate(source, to: destination, steps: steps)
    }

    /// Move `source` to a free `destination` on a filesystem that has no
    /// exclusive rename.
    ///
    /// Makes the destination with an exclusive `open`, copies the bytes and the
    /// properties of the source into it, then removes the source. It never
    /// replaces a file. The move is not atomic: until it ends, a reader can see
    /// a part of the bytes at the destination.
    ///
    /// - Parameters:
    ///   - source: the file to move.
    ///   - destination: the target, where nothing must be.
    ///   - steps: the file system calls.
    /// - Throws: a ``DestinationExistsError`` when something is at the target,
    ///   or an ``AtomicWriteError`` for another failure. After a failure, the
    ///   source is there, and the file that this call made is not.
    private static func moveWithExclusiveCreate(_ source: URL, to destination: URL, steps: RenameSteps) throws {
        let input = open(source.path, O_RDONLY | O_CLOEXEC)
        guard input >= 0 else {
            throw renameError(code: errno, existingFile: .refused, destination: destination)
        }
        defer { close(input) }
        let output = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, newFilePermissionBits)
        guard output >= 0 else {
            throw renameError(code: errno, existingFile: .refused, destination: destination)
        }
        let copyCode = steps.copy(input, output)
        let closeCode = close(output) == 0 ? nil : errno
        do {
            if let code = copyCode ?? closeCode {
                throw AtomicWriteError(code: code, replacing: destination)
            }
            try unlinkFile(at: source)
        } catch {
            // The copy can give the file a flag that refuses its removal.
            chflags(destination.path, 0)
            try? unlinkFile(at: destination)
            throw error
        }
    }

    /// The permission bits of the new file of
    /// ``moveWithExclusiveCreate(_:to:steps:)`` until it has those of the
    /// source: only the owner can use it.
    private static let newFilePermissionBits: mode_t = 0o600

    /// The error of a rename or of an exclusive `open` that failed.
    ///
    /// - Parameters:
    ///   - code: the `errno` of the failure.
    ///   - existingFile: the rule of the call.
    ///   - destination: the target of the call.
    /// - Returns: a ``DestinationExistsError`` when the rule refused something
    ///   at the target, or an ``AtomicWriteError``.
    private static func renameError(
        code: Int32, existingFile: ExistingFileRule, destination: URL
    ) -> any Error {
        existingFile == .refused && code == EEXIST
            ? DestinationExistsError() as any Error : AtomicWriteError(code: code, replacing: destination)
    }

    /// Exchange two files, thus each one is at the path of the other one.
    ///
    /// The exchange is one atomic step. A filesystem that has no such step, for
    /// example exFAT, gets ``exchangeWithRenames(_:with:steps:)``.
    ///
    /// - Parameters:
    ///   - source: the first file.
    ///   - destination: the second file, which must be a regular file. A folder
    ///     is refused, thus a write never moves a folder out of its place.
    ///   - steps: the file system calls.
    /// - Throws: an ``AtomicWriteError`` when the destination is not a regular
    ///   file or when the exchange fails. The two files then stay in place.
    static func exchange(_ source: URL, with destination: URL, steps: RenameSteps = .system) throws {
        var status = stat()
        guard lstat(destination.path, &status) == 0 else {
            throw AtomicWriteError(code: errno, replacing: destination)
        }
        guard status.st_mode & S_IFMT == S_IFREG else {
            throw AtomicWriteError("could not replace \(destination.path): it is not a regular file")
        }
        guard let code = steps.rename(source, destination, UInt32(RENAME_SWAP)) else { return }
        guard code == ENOTSUP else {
            throw AtomicWriteError(code: code, replacing: destination)
        }
        try exchangeWithRenames(source, with: destination, steps: steps)
    }

    /// Exchange two files on a filesystem that has no atomic exchange, with
    /// three renames. For a moment, nothing is at `destination`. A file that
    /// another writer makes there in that moment is not replaced: the exchange
    /// fails.
    ///
    /// - Parameters:
    ///   - source: the first file, which is a temporary file of this call. No
    ///     other writer uses its path.
    ///   - destination: the second file.
    ///   - steps: the file system calls.
    /// - Throws: the error of the rename that failed. The renames before it are
    ///   then undone.
    private static func exchangeWithRenames(
        _ source: URL, with destination: URL, steps: RenameSteps
    ) throws {
        let aside = hiddenTemporaryURL(beside: destination)
        try rename(destination, onto: aside, existingFile: .replaced, steps: steps)
        do {
            try rename(source, onto: destination, existingFile: .refused, steps: steps)
        } catch {
            try? rename(aside, onto: destination, existingFile: .refused, steps: steps)
            throw error
        }
        do {
            try rename(aside, onto: source, existingFile: .replaced, steps: steps)
        } catch {
            try? rename(destination, onto: source, existingFile: .replaced, steps: steps)
            try? rename(aside, onto: destination, existingFile: .refused, steps: steps)
            throw error
        }
    }

    /// Remove one file. It never removes a folder.
    ///
    /// - Parameter url: the file.
    /// - Throws: an ``AtomicWriteError`` when the file cannot be removed.
    static func unlinkFile(at url: URL) throws {
        guard unlink(url.path) == 0 else {
            throw AtomicWriteError("could not remove \(url.path): \(String(cString: strerror(errno)))")
        }
    }

    // MARK: Permission preservation

    /// The permission bits (`mode & 0o777`) of `url` when it already exists, else `nil`.
    ///
    /// - Parameter url: the file URL to inspect.
    /// - Returns: the permission bits when the file exists and can be stat-ed,
    ///   or `nil` when it does not exist (a fresh write, with nothing to preserve).
    private static func existingPermissionBits(of url: URL) -> mode_t? {
        var status = stat()
        guard stat(url.path, &status) == 0 else { return nil }
        return status.st_mode & permissionBitMask
    }

    /// Re-apply permission `bits` to `url`.
    ///
    /// - Parameters:
    ///   - bits: the permission bits to set.
    ///   - url: the file URL to change.
    /// - Throws: an ``AtomicWriteError`` when `chmod` fails.
    private static func applyPermissionBits(_ bits: mode_t, to url: URL) throws {
        let result = url.path.withCString { chmod($0, bits) }
        guard result == 0 else {
            throw AtomicWriteError("could not re-apply permissions to \(url.path): \(String(cString: strerror(errno)))")
        }
    }

    /// The mask selecting the user/group/other permission bits from a file mode.
    private static let permissionBitMask: mode_t = 0o777

    // MARK: Encoding detection and re-encode

    /// A text encoding the operations detect and preserve across a rewrite.
    ///
    /// Limited to the byte-order-mark-aware UTF-8 forms the file operations
    /// support; the raw name reads directly into an operation result's
    /// encoding field.
    enum TextEncoding: String, Sendable {
        /// UTF-8 with no byte-order mark.
        case utf8 = "utf-8"

        /// UTF-8 preceded by a byte-order mark.
        case utf8WithByteOrderMark = "utf-8 bom"
    }

    /// Decoded text paired with the encoding it was decoded from.
    ///
    /// Re-encoding ``text`` with ``encoding`` via ``AtomicWriter/encode(_:as:)``
    /// reproduces the original bytes, thus an edit can preserve the file's
    /// encoding without inspecting the raw bytes again.
    struct DecodedText: Sendable {
        /// The detected encoding of the source bytes.
        let encoding: TextEncoding

        /// The decoded text, with any byte-order mark stripped.
        let text: String
    }

    /// The first byte of the UTF-8 byte-order mark. Its value is `0xEF`.
    private static let utf8ByteOrderMarkFirstByte: UInt8 = 0xEF

    /// The second byte of the UTF-8 byte-order mark. Its value is `0xBB`.
    private static let utf8ByteOrderMarkSecondByte: UInt8 = 0xBB

    /// The third byte of the UTF-8 byte-order mark. Its value is `0xBF`.
    private static let utf8ByteOrderMarkThirdByte: UInt8 = 0xBF

    /// The UTF-8 byte-order mark bytes (`EF BB BF`).
    private static let utf8ByteOrderMark: [UInt8] = [
        utf8ByteOrderMarkFirstByte,
        utf8ByteOrderMarkSecondByte,
        utf8ByteOrderMarkThirdByte,
    ]

    /// Decode file bytes to text, detecting the encoding from a leading byte-order mark.
    ///
    /// Bytes beginning with the UTF-8 byte-order mark decode as
    /// ``TextEncoding/utf8WithByteOrderMark`` with the mark stripped from the
    /// returned text; all other bytes are decoded as plain
    /// ``TextEncoding/utf8``. Bytes that are not valid UTF-8 (a binary file)
    /// yield `nil` rather than a lossy decode.
    ///
    /// - Parameter data: the raw file bytes.
    /// - Returns: the decoded text and its encoding, or `nil` when the bytes
    ///   are not valid UTF-8.
    static func decode(_ data: Data) -> DecodedText? {
        if data.starts(with: utf8ByteOrderMark) {
            return decodeAsUTF8(from: data.dropFirst(utf8ByteOrderMark.count), encoding: .utf8WithByteOrderMark)
        }
        return decodeAsUTF8(from: data, encoding: .utf8)
    }

    /// The decoded text of the file at `url`, or `nil` when it is absent, unreadable, or not text.
    ///
    /// The best-effort read behind the change projection: the bytes a `write
    /// file` is about to clobber, or the bytes a patch's Delete is about to
    /// remove. It never throws and never fails a mutation — a missing,
    /// unreadable, or binary (undecodable) file yields `nil`, which the
    /// projection reports as text it could not capture rather than as an
    /// empty file.
    ///
    /// - Parameter url: the file to read.
    /// - Returns: the decoded text, or `nil`.
    static func decodedText(at url: URL) -> String? {
        (try? Data(contentsOf: url)).flatMap { decode($0)?.text }
    }

    /// Decode UTF-8 bytes, tagging the result with the encoding they came from.
    ///
    /// The guard-decode-return pattern shared by both branches of
    /// ``decode(_:)``: bytes that are not valid UTF-8 (a binary file) yield
    /// `nil` rather than a lossy decode.
    ///
    /// - Parameters:
    ///   - data: the UTF-8 bytes to decode, with any byte-order mark already stripped.
    ///   - encoding: the encoding to pair the decoded text with.
    /// - Returns: the decoded text paired with `encoding`, or `nil` when the
    ///   bytes are not valid UTF-8.
    private static func decodeAsUTF8(from data: Data, encoding: TextEncoding) -> DecodedText? {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return DecodedText(encoding: encoding, text: text)
    }

    /// Encode `text` as `encoding`, re-applying a byte-order mark when required.
    ///
    /// The inverse of ``decode(_:)``: encoding decoded text with its detected
    /// encoding reproduces the original bytes.
    ///
    /// - Parameters:
    ///   - text: the text to encode.
    ///   - encoding: the encoding to produce.
    /// - Returns: the encoded bytes.
    static func encode(_ text: String, as encoding: TextEncoding) -> Data {
        var data = Data()
        if encoding == .utf8WithByteOrderMark {
            data.append(contentsOf: utf8ByteOrderMark)
        }
        data.append(Data(text.utf8))
        return data
    }

    // MARK: Line-ending detection

    /// The line-ending convention of a text.
    ///
    /// The raw name reads directly into an operation result's line-ending field.
    enum LineEnding: String, Sendable {
        /// Every line ends with a line feed (`\n`).
        case lineFeed = "lf"

        /// Every line ends with a carriage return then a line feed (`\r\n`).
        case carriageReturnLineFeed = "crlf"

        /// Every line ends with a bare carriage return (`\r`).
        case carriageReturn = "cr"

        /// Lines end with more than one distinct terminator.
        case mixed = "mixed"
    }

    /// The terminator strings that map to each single-convention ``LineEnding``.
    ///
    /// Detection is data, not control flow: the set of distinct terminators
    /// is looked up here, thus recognizing a convention and reporting `mixed`
    /// share one code path and cannot drift apart.
    private static let lineEndingByTerminator: [String: LineEnding] = [
        "\n": .lineFeed,
        "\r\n": .carriageReturnLineFeed,
        "\r": .carriageReturn,
    ]

    /// Detect the line-ending convention of `text`.
    ///
    /// Reuses ``Hashline/splitLines(_:)`` — the single line model the anchors
    /// are numbered against — to collect the distinct terminators present.
    /// Text with a single terminator kind reports that convention; text with
    /// more than one reports ``LineEnding/mixed``; text with no line breaks
    /// reports `nil`.
    ///
    /// - Parameter text: the text to inspect.
    /// - Returns: the detected line ending, or `nil` when `text` has no line breaks.
    static func detectLineEnding(in text: String) -> LineEnding? {
        var terminators: Set<String> = []
        for line in Hashline.splitLines(text) where !line.terminator.isEmpty {
            terminators.insert(line.terminator)
        }
        guard let onlyTerminator = terminators.first else { return nil }
        return terminators.count == 1 ? lineEndingByTerminator[onlyTerminator] : .mixed
    }
}

extension AtomicWriter.ExistingFileRule {
    /// The flags of `renamex_np` for the rule.
    fileprivate var renameFlags: UInt32 {
        switch self {
        case .replaced: 0
        case .refused: UInt32(RENAME_EXCL)
        }
    }
}

/// A failed atomic write, carrying a description of the underlying failure.
///
/// Thrown by ``AtomicWriter`` when a `rename` or `chmod` fails; the
/// operations layer catches it and returns a corrective message rather than
/// propagating a throw out of an operation's `execute(in:)`.
struct AtomicWriteError: Error, CustomStringConvertible {
    /// The description of what failed.
    let description: String

    /// Creates an atomic-write error.
    ///
    /// - Parameter description: the description of what failed.
    init(_ description: String) {
        self.description = description
    }

    /// Creates the error of a rename that failed.
    ///
    /// - Parameters:
    ///   - code: the `errno` of the failure.
    ///   - destination: the target of the rename.
    fileprivate init(code: Int32, replacing destination: URL) {
        self.init("could not replace \(destination.path): \(String(cString: strerror(code)))")
    }
}
