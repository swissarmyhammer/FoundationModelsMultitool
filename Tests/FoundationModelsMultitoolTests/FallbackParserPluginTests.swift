import Foundation
import FoundationModelsCodeContext
import Testing

@testable import FoundationModelsMultitool

/// Tests for ``FallbackParserPlugin``: the plugin of the semantic diff for
/// each file that no other plugin reads.
///
/// The plugin cuts a file into paragraphs. A paragraph is a run of
/// non-blank lines, and the blank lines are in no chunk. The own text of a
/// paragraph gives its content, its hash, and its name: the name is its
/// first line with no whitespace at the two ends. Thus a new paragraph does
/// not change the chunk before it. The default registry gives the plugin
/// each file that no other plugin reads.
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

    /// The 1-based first line and last line of each entity of `content`, as
    /// `first-last`.
    private static func chunkSpans(_ content: String) -> [String] {
        entities(content).map { "\($0.startLine)-\($0.endLine)" }
    }

    /// The text of `count` lines `line 1` to `line <count>`, with no newline
    /// after the last line.
    private static func numberedLines(_ count: Int) -> String {
        (1...count).map { "line \($0)" }.joined(separator: "\n")
    }

    /// The changes of the default registry from `before` to `after` in one
    /// text file, each as `<change type> <entity name>`.
    private static func changeLines(from before: String, to after: String) -> [String] {
        let fileChange = SemanticFileChange(
            filePath: "notes.txt", status: .modified, oldFilePath: nil, beforeContent: before, afterContent: after)
        let result = SemanticDiffer.computeSemanticDiff(
            fileChanges: [fileChange], registry: .makeDefault(), commitSHA: nil, author: nil)
        return result.changes.map { "\($0.changeType.rawValue) \($0.entityName)" }
    }

    /// A text of two paragraphs: Alpha and Gamma.
    private static let twoParagraphs = "Alpha one.\nAlpha two.\n\nGamma one.\nGamma two.\n"

    /// The text of ``twoParagraphs`` with the paragraph Beta between Alpha
    /// and Gamma.
    private static let threeParagraphs = "Alpha one.\nAlpha two.\n\nBeta one.\nBeta two.\n\nGamma one.\nGamma two.\n"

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
        #expect(Self.chunkSpans(Self.numberedLines(lineCount)) == ["1-\(lineCount)"])
    }

    /// The type of each chunk is ``FallbackParserPlugin/chunkEntityType``.
    @Test("the type of a chunk is chunk")
    func theTypeOfAChunkIsChunk() {
        #expect(Self.entities("a\n\nb\n").map(\.entityType) == ["chunk", "chunk"])
    }

    /// A blank line ends a paragraph, and the next non-blank line starts a
    /// new chunk.
    @Test("a blank line ends a paragraph")
    func aBlankLineEndsAParagraph() {
        #expect(Self.chunkSpans("a\nb\n\nc\n") == ["1-2", "4-4"])
    }

    /// The blank lines between two paragraphs are in no chunk.
    @Test("the blank lines between two paragraphs are in no chunk")
    func theBlankLinesBetweenTwoParagraphsAreInNoChunk() {
        #expect(Self.chunkSpans("a\n\n\nb\n") == ["1-1", "4-4"])
    }

    /// The blank lines at the end of a file are in no chunk.
    @Test("the blank lines at the end of a file are in no chunk")
    func theBlankLinesAtTheEndOfAFileAreInNoChunk() {
        #expect(Self.chunkSpans("a\n\nb\n\n\n") == ["1-1", "3-3"])
    }

    /// The blank lines at the start of a file are in no chunk.
    @Test("the blank lines at the start of a file are in no chunk")
    func theBlankLinesAtTheStartOfAFileAreInNoChunk() {
        #expect(Self.chunkSpans("\n\na\n") == ["3-3"])
    }

    /// A file of blank lines only has no chunk.
    @Test("a file of blank lines only has no chunk")
    func aFileOfBlankLinesOnlyHasNoChunk() {
        #expect(Self.entities("\n\n\n").isEmpty)
    }

    /// A line of spaces and tabs is blank.
    @Test("a line of spaces and tabs is blank")
    func aLineOfSpacesAndTabsIsBlank() {
        #expect(Self.chunkSpans("a\n \t\nb\n") == ["1-1", "3-3"])
    }

    /// The content of a chunk is the lines of its paragraph joined by a
    /// newline, with no blank line and no newline at the end.
    @Test("the content of a chunk is the lines of its paragraph")
    func theContentOfAChunkIsTheLinesOfItsParagraph() {
        #expect(Self.entities("alpha\nbeta\n\ngamma\n").map(\.content) == ["alpha\nbeta", "gamma"])
    }

    /// The content hash of a chunk is the hash of its content, and a chunk
    /// has no structural hash.
    @Test("the hash of a chunk is the hash of its content")
    func theHashOfAChunkIsTheHashOfItsContent() throws {
        let entity = try #require(Self.entities("alpha\nbeta\n\n").first)

        #expect(entity.contentHash == CodeEntities.contentHash("alpha\nbeta"))
        #expect(entity.structuralHash == nil)
    }

    /// The start line and the end line of each chunk are 1-based.
    @Test("the lines of a chunk are 1-based")
    func theLinesOfAChunkAreOneBased() {
        let entities = Self.entities("a\n\nb\nc\n")

        #expect(entities.map(\.startLine) == [1, 3])
        #expect(entities.map(\.endLine) == [1, 4])
    }

    /// The name of a chunk is the first line of its paragraph, with no
    /// whitespace at the two ends.
    @Test("the name of a chunk is the first line of its paragraph")
    func theNameOfAChunkIsTheFirstLineOfItsParagraph() {
        #expect(Self.chunkNames(" \tAlpha one. \nAlpha two.\n\nBeta one.\n") == ["Alpha one.", "Beta one."])
    }

    /// A paragraph whose first line is the name of an earlier chunk gets
    /// the name with ` (2)`, ` (3)`, and so on: the lowest number that gives
    /// a name that is not in use.
    @Test("a repeated first line gets the next free number")
    func aRepeatedFirstLineGetsTheNextFreeNumber() {
        #expect(Self.chunkNames("a\n\na\nb\n\na\n") == ["a", "a (2)", "a (3)"])
    }

    /// A first line that is the same as a numbered name gets a number too,
    /// thus no two chunks of a file have the same id.
    @Test("a first line equal to a numbered name gets a number")
    func aFirstLineEqualToANumberedNameGetsANumber() {
        #expect(Self.chunkNames("a\n\na\n\na (2)\n") == ["a", "a (2)", "a (2) (2)"])
    }

    /// The path of the file is the path of each chunk and the start of its
    /// id, and the name of the chunk is the end of its id.
    @Test("the id of a chunk is the file path and the name")
    func theIDOfAChunkIsTheFilePathAndTheName() throws {
        let entity = try #require(Self.entities("hello\n", at: "src/notes.txt").first)

        #expect(entity.filePath == "src/notes.txt")
        #expect(entity.id == "src/notes.txt::chunk::hello")
    }

    /// A change in one paragraph of a text file is one modified chunk: the
    /// other paragraphs give no change.
    @Test("an edit in one paragraph gives one modified chunk")
    func anEditInOneParagraphGivesOneModifiedChunk() {
        let after = "Alpha one.\nAlpha two.\n\nBeta one.\nBeta 2.\n\nGamma one.\nGamma two.\n"

        #expect(Self.changeLines(from: Self.threeParagraphs, to: after) == ["modified Beta one."])
    }

    /// A new paragraph between two paragraphs is one added chunk: the
    /// paragraph before it and the paragraph after it give no change.
    @Test("a new paragraph gives one added chunk")
    func aNewParagraphGivesOneAddedChunk() {
        #expect(Self.changeLines(from: Self.twoParagraphs, to: Self.threeParagraphs) == ["added Beta one."])
    }

    /// A deleted paragraph between two paragraphs is one deleted chunk: the
    /// paragraph before it and the paragraph after it give no change.
    @Test("a deleted paragraph gives one deleted chunk")
    func aDeletedParagraphGivesOneDeletedChunk() {
        #expect(Self.changeLines(from: Self.threeParagraphs, to: Self.twoParagraphs) == ["deleted Beta one."])
    }

    /// An edit in the first line of a paragraph changes the name of its
    /// chunk. When the rest of the text stays, the matcher pairs the two
    /// chunks by similarity and gives one renamed chunk. The paragraph has
    /// nine more words, thus the similarity is 10 of 12 words, more than
    /// ``EntityMatcher/fuzzyMatchThreshold``.
    @Test("an edit in the first line of a paragraph gives one renamed chunk")
    func anEditInTheFirstLineOfAParagraphGivesOneRenamedChunk() {
        let before = "Alpha one.\na b c d e f g h i\n"
        let after = "Alpha 1.\na b c d e f g h i\n"

        #expect(Self.changeLines(from: before, to: after) == ["renamed Alpha 1."])
    }

    /// An edit in the first line of a paragraph that changes all of its
    /// text gives one deleted chunk and one added chunk.
    @Test("a new text in a one-line paragraph gives one deleted and one added chunk")
    func aNewTextInAOneLineParagraphGivesOneDeletedAndOneAddedChunk() {
        #expect(Self.changeLines(from: "hello\n", to: "world\n") == ["deleted hello", "added world"])
    }

    /// The number of a repeated first line follows the order of the file.
    /// Thus a new paragraph whose first line is the first line of a later
    /// paragraph takes the name of that paragraph, and that paragraph gets
    /// the next number: the result is one modified chunk and one added
    /// chunk.
    @Test("a new paragraph with a repeated first line before its twin gives one modified and one added chunk")
    func aNewParagraphWithARepeatedFirstLineBeforeItsTwin() {
        #expect(Self.changeLines(from: "x\n1\n", to: "x\n0\n\nx\n1\n") == ["modified x", "added x (2)"])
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
