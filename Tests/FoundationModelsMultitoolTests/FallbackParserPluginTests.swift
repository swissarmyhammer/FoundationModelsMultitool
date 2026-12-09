import Foundation
import FoundationModelsCodeContext
import Testing

@testable import FoundationModelsMultitool

/// Tests for ``FallbackParserPlugin``: the plugin of the semantic diff for
/// each file that no other plugin reads.
///
/// The plugin cuts a file into paragraphs. A new chunk starts at each
/// non-blank line that follows a blank line, each line is in one chunk, and
/// a file with no blank line is one chunk. The default registry gives the
/// plugin each file that no other plugin reads.
@Suite("FallbackParserPluginTests")
struct FallbackParserPluginTests {

    /// The entities that the fallback plugin reads from `content` at
    /// `filePath`.
    private static func entities(_ content: String, at filePath: String = "file.txt") -> [SemanticEntity] {
        FallbackParserPlugin().extractEntities(content: content, filePath: filePath)
    }

    /// The names of the entities of `content`.
    private static func chunkNames(_ content: String) -> [String] {
        entities(content).map(\.name)
    }

    /// The text of `count` lines `line 1` to `line <count>`, with no newline
    /// after the last line.
    private static func numberedLines(_ count: Int) -> String {
        (1...count).map { "line \($0)" }.joined(separator: "\n")
    }

    /// An empty file has no chunk.
    @Test("an empty file has no chunk")
    func anEmptyFileHasNoChunk() {
        #expect(Self.entities("").isEmpty)
    }

    /// The count of lines in each chunk of the old Rust plugin: `CHUNK_SIZE`
    /// in `parser/plugins/fallback.rs`. This plugin does not use it. The
    /// tests use it to show that no count of lines cuts a chunk.
    private static let oldRustChunkLineCount = 20

    /// A file with no blank line is one chunk, at each length. The first
    /// three lengths are one line, the old Rust chunk, and one line more than
    /// it. The last length is more than two old Rust chunks.
    @Test(
        "a file with no blank line is one chunk",
        arguments: [1, oldRustChunkLineCount, oldRustChunkLineCount + 1, 2 * oldRustChunkLineCount + 1])
    func aFileWithNoBlankLineIsOneChunk(lineCount: Int) {
        #expect(Self.chunkNames(Self.numberedLines(lineCount)) == ["lines 1-\(lineCount)"])
    }

    /// The type of each chunk is ``FallbackParserPlugin/chunkEntityType``.
    @Test("the type of a chunk is chunk")
    func theTypeOfAChunkIsChunk() {
        #expect(Self.entities("a\n\nb\n").map(\.entityType) == ["chunk", "chunk"])
    }

    /// A non-blank line that follows a blank line starts a new chunk.
    @Test("a non-blank line after a blank line starts a chunk")
    func aNonBlankLineAfterABlankLineStartsAChunk() {
        #expect(Self.chunkNames("a\nb\n\nc\n") == ["lines 1-3", "lines 4-4"])
    }

    /// The blank lines between two paragraphs are in the chunk before them.
    @Test("the blank lines between two paragraphs are in the chunk before them")
    func theBlankLinesBetweenTwoParagraphsAreInTheChunkBeforeThem() {
        #expect(Self.chunkNames("a\n\n\nb\n") == ["lines 1-3", "lines 4-4"])
    }

    /// The blank lines at the end of a file are in the last chunk.
    @Test("the blank lines at the end of a file are in the last chunk")
    func theBlankLinesAtTheEndOfAFileAreInTheLastChunk() {
        #expect(Self.chunkNames("a\n\nb\n\n\n") == ["lines 1-2", "lines 3-5"])
    }

    /// The blank lines at the start of a file are a chunk: the first
    /// non-blank line follows a blank line, thus it starts a new chunk.
    @Test("the blank lines at the start of a file are a chunk")
    func theBlankLinesAtTheStartOfAFileAreAChunk() {
        #expect(Self.chunkNames("\n\na\n") == ["lines 1-2", "lines 3-3"])
    }

    /// A file of blank lines only is one chunk: no non-blank line starts a
    /// second chunk.
    @Test("a file of blank lines only is one chunk")
    func aFileOfBlankLinesOnlyIsOneChunk() {
        #expect(Self.chunkNames("\n\n\n") == ["lines 1-3"])
    }

    /// A line of spaces and tabs is blank.
    @Test("a line of spaces and tabs is blank")
    func aLineOfSpacesAndTabsIsBlank() {
        #expect(Self.chunkNames("a\n \t\nb\n") == ["lines 1-2", "lines 3-3"])
    }

    /// The content of a chunk is its lines joined by a newline, with no
    /// newline at the end. The blank line at the end of a chunk is in its
    /// content.
    @Test("the content of a chunk is its lines")
    func theContentOfAChunkIsItsLines() {
        #expect(Self.entities("alpha\nbeta\n\ngamma\n").map(\.content) == ["alpha\nbeta\n", "gamma"])
    }

    /// The content hash of a chunk is the hash of its content, and a chunk
    /// has no structural hash.
    @Test("the hash of a chunk is the hash of its content")
    func theHashOfAChunkIsTheHashOfItsContent() throws {
        let entity = try #require(Self.entities("alpha\nbeta\n").first)

        #expect(entity.contentHash == CodeEntities.contentHash("alpha\nbeta"))
        #expect(entity.structuralHash == nil)
    }

    /// The start line and the end line of each chunk are 1-based.
    @Test("the lines of a chunk are 1-based")
    func theLinesOfAChunkAreOneBased() {
        let entities = Self.entities("a\n\nb\nc\n")

        #expect(entities.map(\.startLine) == [1, 3])
        #expect(entities.map(\.endLine) == [2, 4])
    }

    /// The path of the file is the path of each chunk and the start of its
    /// id.
    @Test("the id of a chunk starts with the file path")
    func theIDOfAChunkStartsWithTheFilePath() throws {
        let entity = try #require(Self.entities("hello\n", at: "src/notes.txt").first)

        #expect(entity.filePath == "src/notes.txt")
        #expect(entity.id == "src/notes.txt::chunk::lines 1-1")
    }

    /// A change in one paragraph of a text file is one modified chunk: the
    /// other paragraphs give no change.
    @Test("an edit in one paragraph gives one modified chunk")
    func anEditInOneParagraphGivesOneModifiedChunk() throws {
        let before = "Alpha one.\nAlpha two.\n\nBeta one.\nBeta two.\n\nGamma one.\nGamma two.\n"
        let after = "Alpha one.\nAlpha two.\n\nBeta one.\nBeta 2.\n\nGamma one.\nGamma two.\n"
        let fileChange = SemanticFileChange(
            filePath: "notes.txt", status: .modified, oldFilePath: nil, beforeContent: before, afterContent: after)

        let result = SemanticDiffer.computeSemanticDiff(
            fileChanges: [fileChange], registry: .makeDefault(), commitSHA: nil, author: nil)

        #expect(
            result.changes.map { "\($0.changeType.rawValue) \($0.entityName)" } == ["modified lines 4-6"])
    }

    /// The default registry gives the fallback plugin each extension that no
    /// other plugin claims, and each file with no extension (git.md decision
    /// 13).
    @Test(
        "the default registry selects the fallback plugin for an unclaimed extension",
        arguments: ["notes.txt", "data.xyz", "Makefile", "src/.gitignore", "archive.json.gz"])
    func theDefaultRegistrySelectsTheFallback(filePath: String) {
        #expect(ParserRegistry.makeDefault().plugin(forFilePath: filePath)?.id == ParserRegistry.fallbackPluginID)
    }
}
