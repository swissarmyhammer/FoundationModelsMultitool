// `ShellOutputLoss` — what a failed write did to the stored output of a command.
//
// The end of a command and a loss of its output are two facts. A command can end
// with exit code 0, at its time limit or by a signal, and a part of its output
// can be lost in each case, for example on a full disk.
//
// `ShellCommandOutput` makes this value, and it is the one source of the loss.
// Each reader of the output gets its field or its text from it: the report of
// `execute`, the value of a snippet, `getLines`, `grepHistory`, and the
// `outputInfo(for:)` and the `snapshot(for:)` of `ShellOutputChunkStream`.

import Foundation

/// The loss of a part of the stored output of one command, because a write
/// failed.
public struct ShellOutputLoss: Sendable, Equatable {

    /// The reason of the system, for example `No space left on device (POSIX
    /// error 28)`. It has no path.
    public let reason: String

    /// Tells if the shell stopped the command because of the failed write. It
    /// is `false` when the command ended in a different way, for example with an
    /// exit code, by a signal, at its time limit or by a cancel.
    public let stoppedCommand: Bool

    /// The bytes that arrived and that are in no stored line. A verb that reads
    /// lines does not give them.
    public let missingByteCount: Int

    /// The bytes that arrived and that are not stored. This count is smaller
    /// than ``missingByteCount`` when the bytes of a line are stored but its
    /// place is not. `ShellOutputChunkStream.snapshot(for:)` gives such bytes.
    public let unstoredByteCount: Int

    /// The short text that the mark of a cut report has.
    static let shortNote = "A part of the output of this command is lost."

    /// The text about the loss, for a person or a model.
    public var note: String {
        let cause =
            stoppedCommand
            ? "The command was stopped, because its output could not be written: \(reason)."
            : "A part of the output of this command is lost, because it could not be written: \(reason). "
                + "The loss did not change how the command ended."
        let count = missingByteCount > 0 ? " \(missingByteCount) bytes of the output are not in the stored lines." : ""
        return cause + count
            + " The lines before that point are stored. A line that is not there can be in the lost part."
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
    private static func posixCode(of error: NSError) -> Int32? {
        if error.domain == NSPOSIXErrorDomain { return Int32(error.code) }
        return error.underlyingErrors.lazy.compactMap { posixCode(of: $0 as NSError) }.first
    }
}
