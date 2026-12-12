import Foundation
import Testing

@testable import FoundationModelsMultitool

/// Tests for the line model and the freshness token of ``FileLines``.
///
/// The freshness vectors are the MD5 digests that the Rust `swissarmyhammer-tools`
/// `shared_utils::whole_file_hash` gives for the same bytes.
@Suite struct FileLinesTests {

    // MARK: Whole-file freshness token

    @Test func theTokenOfNoBytesIsTheMD5OfTheEmptyString() {
        #expect(FileLines.wholeFileHash(bytes: Data()) == "d41d8cd98f00b204e9800998ecf8427e")
    }

    @Test func theTokenOfTwoLinesMatchesTheRustDigest() {
        #expect(FileLines.wholeFileHash(bytes: Data("alpha\nbeta\n".utf8)) == "852e77b490fb4e8653fbc11f4c6f89c2")
    }

    @Test func theTokenOfNonASCIIBytesMatchesTheRustDigest() {
        #expect(FileLines.wholeFileHash(bytes: Data("café\n".utf8)) == "6e99834b7c3e3fd53529a5489725d7e8")
    }

    @Test func theTokenOfCRLFBytesMatchesTheRustDigest() {
        #expect(FileLines.wholeFileHash(bytes: Data("a\r\nb\r\n".utf8)) == "59b0d7772f0561efb95518f3cb8abc60")
    }

    @Test func aChangedFileHasAnotherToken() {
        let before = FileLines.wholeFileHash(bytes: Data("alpha\nbeta\n".utf8))
        #expect(before != FileLines.wholeFileHash(bytes: Data("alpha\nBETA\n".utf8)))
    }

    // MARK: Line splitting

    @Test func emptyContentHasNoLines() {
        #expect(FileLines.splitLines("").isEmpty)
    }

    @Test func aTerminatedLastLineMakesNoPhantomLine() {
        #expect(FileLines.splitLines("a\nb\n").map(\.text) == ["a", "b"])
    }

    @Test func anUnterminatedLastLineIsALineWithNoTerminator() {
        #expect(FileLines.splitLines("a\nb").map(\.terminator) == ["\n", ""])
    }

    @Test func aCRLFIsOneTerminator() {
        #expect(FileLines.splitLines("a\r\nb").map(\.terminator) == ["\r\n", ""])
    }

    @Test func aLoneCRIsATerminator() {
        #expect(FileLines.splitLines("a\rb\r").map(\.text) == ["a", "b"])
    }

    @Test func aMixOfTerminatorsKeepsEachOne() {
        #expect(FileLines.splitLines("a\nb\r\nc\rd").map(\.terminator) == ["\n", "\r\n", "\r", ""])
    }

    @Test func aJoinOfTheLinesGivesTheContentBack() {
        let content = "one\r\ntwo\nthree\rfour\n\nsix"
        #expect(FileLines.splitLines(content).map { $0.text + $0.terminator }.joined() == content)
    }

    @Test func anEmptyLineIsALine() {
        #expect(FileLines.splitLines("a\n\nb\n").map(\.text) == ["a", "", "b"])
    }
}
