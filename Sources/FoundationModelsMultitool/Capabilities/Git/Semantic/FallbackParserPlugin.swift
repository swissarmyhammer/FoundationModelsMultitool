import FoundationModelsCodeContext

// `FallbackParserPlugin` — the plugin of the semantic diff for each file that
// no other plugin reads.
//
// The Rust plugin `parser/plugins/fallback.rs` in
// `../swissarmyhammer/crates/swissarmyhammer-sem/src/` is the source of the
// struct `FallbackParserPlugin` and of the entity type `chunk`. The Rust
// plugin cuts a file into chunks of a fixed count of lines, and names each
// chunk by its line span. That count has no source other than the Rust code,
// thus this plugin cuts a file into paragraphs. A name by line span changes
// when a paragraph is added above it, thus this plugin names each chunk by
// the first line of its paragraph.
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
    /// line of whitespace only (``RustText/isBlank(_:)``). A paragraph is a
    /// run of non-blank lines, and the blank lines are in no chunk. A file
    /// with no blank line is one chunk. The own text of a paragraph gives
    /// its chunk:
    ///
    /// - The content is the lines of the paragraph joined by a newline, and
    ///   the content hash is the hash of that content.
    /// - The name is the first line with no whitespace at the two ends
    ///   (``RustText/trimmed(_:)``). When an earlier chunk of the file has
    ///   that name, the name gets ` (2)`, ` (3)`, and so on: the lowest
    ///   number that gives a name that is not in use. Thus no two chunks of
    ///   a file have the same id. The name has no length limit and keeps
    ///   each character of the line, as the name of a Markdown heading
    ///   (``MarkdownParserPlugin``): no limit has a source.
    ///
    /// Thus the id and the hash of a chunk do not change when a paragraph is
    /// added or removed before it or after it, with one exception: the
    /// number of a repeated first line follows the order of the file. Thus a
    /// new paragraph whose first line is the first line of a later paragraph
    /// takes the name of that paragraph, and that paragraph gets the next
    /// number. An edit in the first line changes the name, thus the matcher
    /// pairs the two chunks by similarity (`renamed`), or gives `deleted`
    /// and `added`. The start line and the end line are the 1-based first
    /// and last lines of the paragraph.
    func extractEntities(content: String, filePath: String) -> [SemanticEntity] {
        let lines = RustText.lines(of: content)
        var names = ChunkNames()
        return Self.paragraphs(of: lines).map { paragraph in
            let chunk = lines[paragraph].joined(separator: "\n")
            let name = names.claimName(fromFirstLine: RustText.trimmed(lines[paragraph.lowerBound]))
            return SemanticEntity(
                filePath: filePath, entityType: Self.chunkEntityType, name: name, content: chunk,
                contentHash: CodeEntities.contentHash(chunk), startLine: paragraph.lowerBound + 1,
                endLine: paragraph.upperBound)
        }
    }

    /// The 0-based range of the lines of each paragraph: each run of
    /// non-blank lines.
    ///
    /// - Parameter lines: The lines of the file.
    /// - Returns: The ranges in order, or no range for no non-blank line.
    private static func paragraphs(of lines: [String]) -> [Range<Int>] {
        let starts = lines.indices.filter { index in
            !RustText.isBlank(lines[index]) && (index == lines.startIndex || RustText.isBlank(lines[index - 1]))
        }
        return starts.map { start in
            start..<(lines[start...].firstIndex { RustText.isBlank($0) } ?? lines.endIndex)
        }
    }
}

/// The names of the chunks of one file so far, which keeps each name unique.
private struct ChunkNames {

    /// The number of a first line that has no number in its name: its first
    /// use.
    private static let firstUseNumber = 1

    /// The names in use.
    private var used: Set<String> = []

    /// For each first line, the number to try next. Thus each repeat of a
    /// first line starts after the numbers that are in use, and a file with
    /// many repeats of one line does not try each number again.
    private var nextNumbers: [String: Int] = [:]

    /// A name that is not in use, from the first line of a paragraph, and
    /// marks it as in use.
    ///
    /// - Parameter firstLine: The first line of the paragraph, trimmed.
    /// - Returns: `firstLine` when it is not in use, else `firstLine (n)`
    ///   with the lowest number `n` of 2 or more that is not in use.
    mutating func claimName(fromFirstLine firstLine: String) -> String {
        var number = nextNumbers[firstLine, default: Self.firstUseNumber]
        var name = Self.name(forFirstLine: firstLine, number: number)
        while !used.insert(name).inserted {
            number += 1
            name = Self.name(forFirstLine: firstLine, number: number)
        }
        nextNumbers[firstLine] = number + 1
        return name
    }

    /// The name of a first line with a number: the first line for its first
    /// use, else the first line and ` (<number>)`.
    private static func name(forFirstLine firstLine: String, number: Int) -> String {
        number == firstUseNumber ? firstLine : "\(firstLine) (\(number))"
    }
}
