// `ShellOutputLoss` — the part of the output of a command that is not in its
// stored lines.
//
// The end of a command and a loss of its output are two facts. A command can end
// with exit code 0, at its time limit or by a signal, and a part of its output
// can be missing in each case.
//
// `ShellCommandOutput` makes this value, and it is the one source of the loss.
// Each reader of the output gets its field or its text from it: the report of
// `execute`, the value of a snippet, `getLines`, `grepHistory`, and the
// `outputInfo(for:)` and the `snapshot(for:)` of `ShellOutputChunkStream`. The
// answer of `runCode` tells it too, because a snippet can return only a text of
// the output. See `OutputLossRecord`.

import Foundation

/// The part of the output of one command that is not in its stored lines.
public struct ShellOutputLoss: Sendable, Equatable {

    /// Why a part of the output is not in the stored lines.
    public enum Cause: Sendable, Equatable {
        /// A write failed, for example on a full disk.
        ///
        /// `reason` is the reason of the system, for example `No space left on
        /// device (POSIX error 28)`. It has no path. `stoppedCommand` tells if
        /// the shell stopped the command because of the failed write. It is
        /// `false` when the command ended in a different way, for example with
        /// an exit code, by a signal, at its time limit or by a cancel.
        case failedWrite(reason: String, stoppedCommand: Bool)

        /// The output is longer than the size limit of the store, in bytes.
        case sizeLimit(byteCount: Int)

        /// The output has a null byte. The store keeps the bytes after it, but
        /// it makes no lines of them.
        case binaryContent
    }

    /// Why a part is missing. When there is more than one cause, this is the
    /// first one in the order of ``Cause``.
    public let cause: Cause

    /// The bytes that arrived and that are in no stored line. A verb that reads
    /// lines does not give them.
    public let missingByteCount: Int

    /// The bytes that arrived and that are not stored. This count is smaller
    /// than ``missingByteCount`` when the bytes of a line are stored but its
    /// place is not. `ShellOutputChunkStream.snapshot(for:)` gives such bytes.
    public let unstoredByteCount: Int

    /// Puts the cause of a loss with its counts.
    ///
    /// The shell makes this value. This initializer is for a test of a host that
    /// shows it.
    ///
    /// - Parameters:
    ///   - cause: Why a part is missing.
    ///   - missingByteCount: The bytes that are in no stored line.
    ///   - unstoredByteCount: The bytes that are not stored.
    public init(cause: Cause, missingByteCount: Int, unstoredByteCount: Int) {
        self.cause = cause
        self.missingByteCount = missingByteCount
        self.unstoredByteCount = unstoredByteCount
    }

    /// The short text that the mark of a cut report has.
    static let shortNote = "A part of the output of this command is missing."

    /// The text about the loss, for a person or a model.
    public var note: String {
        let text =
            switch cause {
            case .failedWrite(let reason, stoppedCommand: true):
                "The command was stopped, because its output could not be written: \(reason)."
            case .failedWrite(let reason, stoppedCommand: false):
                "A part of the output of this command is lost, because it could not be written: \(reason). "
                    + "The loss did not change how the command ended."
            case .sizeLimit(let byteCount):
                "The output of this command is longer than the limit of \(byteCount) bytes, thus a part of it "
                    + "is not stored."
            case .binaryContent:
                "The output of this command has binary content, thus the part from the line with the first null "
                    + "byte is not stored as lines."
            }
        let count = missingByteCount > 0 ? " \(missingByteCount) bytes of the output are not in the stored lines." : ""
        return text + count + " A line that is not in the stored lines can be in the missing part."
    }

    /// The reason of the system for an error, with no path.
    ///
    /// The description of an error of Foundation can have the name or the path
    /// of a file, and an answer must not tell where a folder is on the disk.
    ///
    /// - Parameter error: The error of a file operation.
    /// - Returns: The text of the POSIX code, or the domain and the code of the
    ///   error when it has no such code.
    static func systemReason(of error: any Error) -> String {
        let error = error as NSError
        guard let code = posixCode(of: error) else { return "\(error.domain) error \(error.code)" }
        return "\(String(cString: strerror(code))) (POSIX error \(code))"
    }

    /// The POSIX code of an error, or of the error below it.
    ///
    /// - Parameter error: The error.
    /// - Returns: The code, or `nil` for none.
    static func posixCode(of error: NSError) -> Int32? {
        if error.domain == NSPOSIXErrorDomain { return Int32(error.code) }
        return error.underlyingErrors.lazy.compactMap { posixCode(of: $0 as NSError) }.first
    }
}
