// `OutputCap` — which bytes of one shell run go into its files.
//
// The rules of the capture:
//
//   - One `maxSize` cap holds stdout and stderr together. The bytes past the
//     cap are not stored.
//   - A cut prefers a line boundary: the last `\n` inside the part that fits,
//     or else the last start of a UTF-8 code point. Thus the stored bytes never
//     cut through the middle of a code point.
//   - A null byte inside the first bytes of any chunk marks the whole capture
//     binary.
//
// This type keeps counts and flags only, and it keeps no byte of the output.
// `ShellCommandOutput` writes the bytes that it admits.

import Foundation

/// The byte cap of the stdout and the stderr of one command, and the state of
/// the capture.
struct OutputCap: Sendable {

    /// The number of bytes of a chunk that the binary scan reads: 8 KiB.
    ///
    /// A null byte after this many bytes does not mark the capture binary.
    static let binaryDetectionSampleBytes = 8_192

    /// The bit that a byte of one-byte (ASCII) UTF-8 does not carry.
    private static let utf8SingleByteMask: UInt8 = 0x80

    /// The two high bits that the first byte of a UTF-8 code point of more than
    /// one byte carries.
    private static let utf8LeadByteMask: UInt8 = 0xC0

    /// The cap on the stored bytes, which stdout and stderr share.
    let maxSize: Int

    /// Tells if output was dropped to stay under `maxSize`.
    private(set) var truncated = false

    /// Tells if a chunk carried binary content (a null byte).
    private(set) var binaryDetected = false

    /// The number of admitted bytes of the two streams together.
    private(set) var storedByteCount = 0

    /// Makes a cap.
    ///
    /// - Parameter maxSize: The cap on the stored bytes, for the two streams
    ///   together.
    init(maxSize: Int) {
        self.maxSize = maxSize
    }

    /// Decides how much of one chunk to store, and counts it.
    ///
    /// A cut can store fewer bytes than the cap had room for, and a later chunk
    /// can then fit. Thus the stored bytes of a truncated capture are not
    /// always the first part of the output.
    ///
    /// - Parameter chunk: The bytes that arrived on one stream.
    /// - Returns: The count of bytes to store, from the start of the chunk.
    mutating func admit(_ chunk: [UInt8]) -> Int {
        if !binaryDetected {
            binaryDetected = chunk.prefix(Self.binaryDetectionSampleBytes).contains(0)
        }
        let available = maxSize - storedByteCount
        let overflows = chunk.count > available
        if overflows { truncated = true }
        let admitted = overflows ? Self.safeCut(of: chunk, upTo: available) : chunk.count
        storedByteCount += admitted
        return admitted
    }

    /// The place to cut inside `data[0..<limit]`: the byte after the last `\n`,
    /// or else the last byte that starts a UTF-8 code point, or else `limit`.
    ///
    /// - Parameters:
    ///   - data: The bytes that arrived.
    ///   - limit: The number of bytes that fit under the cap.
    /// - Returns: The number of bytes to store.
    private static func safeCut(of data: [UInt8], upTo limit: Int) -> Int {
        if let lastNewline = data[..<limit].lastIndex(of: ShellCommandOutput.newlineByte) {
            return lastNewline + 1
        }
        return data[..<limit].lastIndex(where: startsCodePoint) ?? limit
    }

    /// Tells if `byte` starts a UTF-8 code point, thus a cut before it keeps
    /// each code point whole.
    ///
    /// - Parameter byte: The byte to examine.
    /// - Returns: `true` when the byte does not continue a code point.
    private static func startsCodePoint(_ byte: UInt8) -> Bool {
        byte & utf8SingleByteMask == 0 || byte & utf8LeadByteMask == utf8LeadByteMask
    }
}
