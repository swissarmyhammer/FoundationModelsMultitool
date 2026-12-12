// `OutputCapture` — what is known of the bytes of one shell run while they go
// into its files.
//
// There is no size limit: each byte that arrives is stored, and the disk is the
// only bound. What limits a reader is the room of the model, which `read shell`
// ranges and the budget of the call handle.
//
//   - A null byte in the stored bytes marks the capture binary. The place of the
//     null byte in a chunk has no effect, because the pipe decides how it
//     divides the output.
//
// This type keeps counts and flags only, and it keeps no byte of the output.
// `ShellCommandOutput` writes the bytes.

import Foundation

/// The state of the capture of the stdout and the stderr of one command.
struct OutputCapture: Sendable {

    /// The byte that text does not have.
    static let nullByte = UInt8(ascii: "\0")

    /// Tells if the stored bytes have binary content (a null byte).
    private(set) var binaryDetected = false

    /// The number of stored bytes of the two streams together.
    private(set) var storedByteCount = 0

    /// Counts one chunk that is going to be stored.
    ///
    /// - Parameter chunk: The bytes that arrived on one stream.
    mutating func store(_ chunk: [UInt8]) {
        storedByteCount += chunk.count
        if !binaryDetected { binaryDetected = chunk.contains(Self.nullByte) }
    }
}
