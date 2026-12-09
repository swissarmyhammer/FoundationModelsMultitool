import FoundationModelsCodeContext

// `FallbackParserPlugin` — the plugin of the semantic diff for each file that
// no other plugin reads.
//
// The Rust plugin `parser/plugins/fallback.rs` in
// `../swissarmyhammer/crates/swissarmyhammer-sem/src/` is the source of the
// struct `FallbackParserPlugin`, of the entity type `chunk`, and of the
// entity names. The Rust plugin cuts a file into chunks of a fixed count of
// lines. That count has no source other than the Rust code, thus this plugin
// cuts a file into paragraphs.
//
// The plugin claims no extension. ``ParserRegistry`` gives it each file whose
// extension no other plugin claims (git.md decision 13), and each file with
// no extension. It uses the default
// ``SemanticParserPlugin/similarity(between:and:)``.

/// The fallback plugin: one entity for each paragraph of a file.
struct FallbackParserPlugin: SemanticParserPlugin {

    /// The entity type of each chunk (`"chunk"` in Rust).
    static let chunkEntityType = "chunk"

    var id: String { ParserRegistry.fallbackPluginID }

    /// No extension: the registry selects this plugin by its id.
    var extensions: [String] { [] }

    /// The entities of one file: one chunk for each paragraph.
    ///
    /// The lines are the lines of the Rust `str::lines`. A blank line is a
    /// line of whitespace only (``RustText/isBlank(_:)``). The first line
    /// starts a chunk, and each non-blank line that follows a blank line
    /// starts a new chunk. Thus each line is in one chunk, the blank lines
    /// between two paragraphs end the chunk before them, and a file with no
    /// blank line is one chunk. Each chunk is named `lines <first>-<last>`
    /// with 1-based line numbers. The content is the lines joined by a
    /// newline.
    func extractEntities(content: String, filePath: String) -> [SemanticEntity] {
        let lines = RustText.lines(of: content)
        let starts = Self.chunkStarts(of: lines)
        let ends = starts.dropFirst() + [lines.count]
        return zip(starts, ends).map { start, end in
            let chunk = lines[start..<end].joined(separator: "\n")
            let name = SemanticEntity.lineSpanName(firstLine: start + 1, lastLine: end)
            return SemanticEntity(
                filePath: filePath, entityType: Self.chunkEntityType, name: name, content: chunk,
                contentHash: CodeEntities.contentHash(chunk), startLine: start + 1, endLine: end)
        }
    }

    /// The 0-based index of the first line of each chunk: the first line,
    /// and each non-blank line that follows a blank line.
    ///
    /// - Parameter lines: The lines of the file.
    /// - Returns: The indexes in order, or no index for no line.
    private static func chunkStarts(of lines: [String]) -> [Int] {
        lines.indices.filter { index in
            index == lines.startIndex || (!RustText.isBlank(lines[index]) && RustText.isBlank(lines[index - 1]))
        }
    }
}
