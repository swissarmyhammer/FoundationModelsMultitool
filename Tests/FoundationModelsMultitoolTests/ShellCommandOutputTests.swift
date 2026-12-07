import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Behavioral tests for `ShellCommandOutput` — the files with the output of one
/// command — and for the rules of its cap (`OutputCap`).
@Suite("ShellCommandOutputTests")
struct ShellCommandOutputTests {

    /// Owns the temporary directories this test makes.
    private let scratch = TestScratch()

    /// The line of a capture that was cut.
    private static let marker = "[Output truncated - exceeded size limit]"

    /// The cap of a test that does not fill the store.
    private static let spaciousCap = 1_000_000

    /// Makes an empty output.
    private func makeOutput(maxSize: Int = spaciousCap) throws -> ShellCommandOutput {
        try ShellCommandOutput(
            commandID: "test", in: scratch.makeDirectory(prefix: "command-output-tests"), maxSize: maxSize)
    }

    /// The texts of all lines that a reader gets now.
    private func texts(of output: ShellCommandOutput) throws -> [String] {
        try output.lines().map(\.text)
    }

    /// All stored bytes of one stream.
    private func stored(_ stream: ShellOutputStream, of output: ShellCommandOutput) throws -> [UInt8] {
        try output.bytes(of: stream, from: 0, count: .max)
    }

    /// The UTF-8 bytes of `text`.
    private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    // MARK: - Lines

    @Test("the lines have the order of arrival, and the bytes of each stream stay apart")
    func theLinesHaveTheOrderOfArrival() throws {
        let output = try makeOutput()
        try output.append(bytes("out 1\nout "), from: .stdout)
        try output.append(bytes("err 1\n"), from: .stderr)
        try output.append(bytes("2\n"), from: .stdout)

        #expect(
            try output.lines() == [
                LogLine(lineNumber: 1, text: "out 1"), LogLine(lineNumber: 2, text: "err 1"),
                LogLine(lineNumber: 3, text: "out 2"),
            ])
        #expect(try stored(.stdout, of: output) == bytes("out 1\nout 2\n"))
        #expect(try stored(.stderr, of: output) == bytes("err 1\n"))
    }

    @Test("a line with no line end is there after the finish only")
    func aPartLineComesAtTheFinish() throws {
        let output = try makeOutput()
        try output.append(bytes("a\npart"), from: .stdout)
        try output.append(bytes("error"), from: .stderr)
        #expect(try texts(of: output) == ["a"])

        try output.finish()
        try output.finish()

        #expect(try texts(of: output) == ["a", "part", "error"])
        #expect(output.lineCount == 3)
    }

    @Test("blank lines count, a trailing carriage return goes away, and bad UTF-8 gets replaced")
    func theTextOfALine() throws {
        let output = try makeOutput()
        try output.append(bytes("\n\r\nspaces  \r\na\r") + [0xFF, 0x80] + bytes("b\n"), from: .stdout)

        #expect(try texts(of: output) == ["", "", "spaces  ", "a\r\u{FFFD}\u{FFFD}b"])
    }

    @Test("a range gives its lines only, and a range with no line is empty")
    func aRangeGivesItsLines() throws {
        let output = try makeOutput()
        try output.append(bytes((1...10).map { "line \($0)\n" }.joined()), from: .stdout)

        #expect(try output.lines(from: 3, to: 4).map(\.text) == ["line 3", "line 4"])
        #expect(try output.lines(from: 9).map(\.lineNumber) == [9, 10])
        #expect(try output.lines(from: 9, to: 99).map(\.lineNumber) == [9, 10])
        #expect(try output.lines(from: 11).isEmpty)
        #expect(try output.lines(from: 4, to: 3).isEmpty)
    }

    /// The bytes of the other lines are not there, thus a reader that loads the
    /// full output fails.
    @Test("a read of the first lines does not read the rest of the output")
    func aRangeReadsItsBytesOnly() throws {
        let output = try makeOutput()
        try output.append(bytes("first\nsecond\n"), from: .stdout)
        for file in try FileManager.default.contentsOfDirectory(at: output.folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "log" {
            try Data("first\n".utf8).write(to: file)
        }

        #expect(try output.lines(from: 1, to: 1).map(\.text) == ["first"])
        #expect {
            try output.lines(from: 2)
        } throws: { error in
            guard case ShellStateError.outputUnreadable = error else { return false }
            return true
        }
    }

    @Test("each byte value comes back unchanged")
    func eachByteValueComesBack() throws {
        let output = try makeOutput()
        let all = Array(UInt8.min...UInt8.max)
        try output.append(all, from: .stderr)

        #expect(try stored(.stderr, of: output) == all)
        #expect(try output.bytes(of: .stderr, from: 10, count: 3) == [10, 11, 12])
    }

    // MARK: - The cap

    @Test("an output that fills the cap exactly is whole")
    func anOutputThatFillsTheCapIsWhole() throws {
        let output = try makeOutput(maxSize: 12)
        try output.append(bytes("line1\nline2\n"), from: .stdout)
        try output.finish()

        #expect(!output.info.truncated)
        #expect(try texts(of: output) == ["line1", "line2"])
    }

    @Test("the cut is at the last line end that fits, and the marker is the last line")
    func theCutIsAtALineEnd() throws {
        let output = try makeOutput(maxSize: 14)
        try output.append(bytes("line1\nline2\nline3\n"), from: .stdout)
        try output.finish()

        #expect(try texts(of: output) == ["line1", "line2", Self.marker])
        #expect(output.info.stdout == .init(storedByteCount: 12, arrivedByteCount: 18))
        #expect(
            output.loss == ShellOutputLoss(cause: .sizeLimit(byteCount: 14), missingByteCount: 6, unstoredByteCount: 6))
        #expect(!output.hasFailedWrite)
    }

    @Test("a cut with no line end does not cut a code point")
    func aCutKeepsACodePointWhole() throws {
        // Three bytes for each character, and the cap is inside the second one.
        let output = try makeOutput(maxSize: 5)
        try output.append(bytes("€€€"), from: .stdout)

        #expect(try stored(.stdout, of: output) == bytes("€"))
    }

    @Test("one cap holds the two streams together")
    func oneCapHoldsTheTwoStreams() throws {
        let output = try makeOutput(maxSize: 8)
        try output.append(bytes("aaaaa\n"), from: .stdout)
        try output.append(bytes("bbbbb\n"), from: .stderr)
        try output.finish()

        #expect(output.info.truncated)
        #expect(try texts(of: output) == ["aaaaa", "b", Self.marker])
    }

    /// The cut stores fewer bytes than the cap has room for, and the next chunk
    /// fits after the hole.
    @Test("a later chunk can stand after a hole")
    func aLaterChunkCanStandAfterAHole() throws {
        let output = try makeOutput(maxSize: 10)
        try output.append(bytes("abcdefghij\nk"), from: .stdout)
        try output.append(bytes("\nZZZ"), from: .stdout)

        #expect(try stored(.stdout, of: output) == bytes("abcdefghi\n"))
        #expect(output.info.stdout.arrivedByteCount == 16)
    }

    // MARK: - Binary content

    @Test("binary content is one line after the lines before it, and its bytes stay")
    func binaryContentIsOneLine() throws {
        let output = try makeOutput()
        try output.append(bytes("text\npart"), from: .stdout)
        try output.append([0] + bytes("bin\n"), from: .stdout)
        try output.append(bytes("more\n"), from: .stderr)
        #expect(try texts(of: output) == ["text"])
        try output.finish()

        #expect(output.info.binaryDetected && !output.info.truncated)
        #expect(output.loss == ShellOutputLoss(cause: .binaryContent, missingByteCount: 14, unstoredByteCount: 0))
        #expect(try texts(of: output) == ["text", "[Binary content: 19 bytes]"])
        #expect(try stored(.stdout, of: output) == bytes("text\npart") + [0] + bytes("bin\n"))
    }

    /// The pipe can divide the same output at each place.
    @Test("the lines of binary content do not depend on how the output is divided")
    func theDivisionDoesNotChangeBinaryContent() throws {
        let content = bytes("one\ntwo") + [0] + bytes("x\nthree\n")
        for place in 0...content.count {
            let output = try makeOutput()
            try output.append(Array(content[..<place]), from: .stdout)
            try output.append(Array(content[place...]), from: .stdout)
            try output.finish()

            #expect(output.info.binaryDetected)
            #expect(try texts(of: output) == ["one", "[Binary content: \(content.count) bytes]"], "place: \(place)")
        }
    }

    @Test("a null byte at the end of a long chunk means binary")
    func aLateNullByteMeansBinary() throws {
        let output = try makeOutput()
        try output.append([UInt8](repeating: UInt8(ascii: "a"), count: 100_000) + [0], from: .stdout)

        #expect(output.info.binaryDetected)
    }

    // MARK: - Failures

    @Test("a failed write ends the output, and the lines before it stay readable")
    func aFailedWriteEndsTheOutput() throws {
        let output = try makeOutput()
        try output.append(bytes("before\n"), from: .stdout)
        #expect(output.loss == nil)
        try output.failWrites()

        #expect(throws: (any Error).self) { try output.append(bytes("lost\n"), from: .stdout) }
        // The count goes on, and nothing more is written.
        try output.append(bytes("late\n"), from: .stderr)
        try output.finish()
        #expect(output.info.stdout == .init(storedByteCount: 7, arrivedByteCount: 12))
        #expect(output.info.stderr == .init(storedByteCount: 0, arrivedByteCount: 5))

        let loss = try #require(output.loss)
        #expect(loss.missingByteCount == 10 && loss.unstoredByteCount == 10)
        #expect(loss.cause == .failedWrite(reason: "Bad file descriptor (POSIX error 9)", stoppedCommand: false))
        #expect(try texts(of: output) == ["before"])
    }

    /// The bytes of the line are in the file of the stream. Only the record of
    /// the line is missing.
    @Test("a failed write of the index loses the line, and not the bytes")
    func aFailedIndexLosesTheLine() throws {
        let output = try makeOutput()
        try output.append(bytes("before\n"), from: .stdout)
        try output.failWrites(ofIndex: true)

        #expect(throws: (any Error).self) { try output.append(bytes("line\n"), from: .stdout) }

        let loss = try #require(output.loss)
        #expect(loss.missingByteCount == 5 && loss.unstoredByteCount == 0)
        #expect(!output.info.truncated)
        #expect(try output.bytes(of: .stdout, from: 0, count: 100) == bytes("before\nline\n"))
        #expect(try texts(of: output) == ["before"])
    }

    @Test("an output whose files were removed is gone, and not empty")
    func aRemovedOutputIsGone() throws {
        let output = try makeOutput()
        try output.append(bytes("text\n"), from: .stdout)
        try FileManager.default.removeItem(at: output.folder)

        #expect(throws: ShellStateError.self) { try output.lines() }
        #expect(throws: ShellStateError.self) { try output.bytes(of: .stdout, from: 0, count: 1) }
    }

    // MARK: - The folder name

    @Test("a folder name gives its process back, and another name gives none")
    func aFolderNameGivesItsProcess() {
        let owner = ProcessIdentity(pid: 7, startSeconds: 8, startMicroseconds: 9)
        let session = UUID().uuidString

        #expect(ShellOutputFolder.owner(ofName: ShellOutputFolder.name(sessionID: session, owner: owner)) == owner)
        #expect(ShellOutputFolder.owner(ofName: ShellOutputFolder.name(sessionID: session, owner: nil)) == nil)
        #expect(ShellOutputFolder.owner(ofName: "7-8-9-notes") == nil)
        #expect(ShellOutputFolder.owner(ofName: "log") == nil)
    }
}
