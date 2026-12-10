import Foundation
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Coverage for the discovery search over the verbs of the environment
/// capability (task `^pykbc2k`).
///
/// Each verb is its own `APISurface.Entry`, and the searcher indexes the
/// block of each entry: the banner `// tools.environment.<verb>` and the
/// description of the verb. A model that asks for an environment variable,
/// the operating system, the date, or the time must find the verb that
/// answers it.
///
/// The git capability and the files capability stand beside the environment
/// capability, the same as in `GitSearchTests`. Thus each query has
/// distractors to miss the environment verbs among. The searcher has no
/// selection tier and no embedder, thus the ranking is the keyword signals
/// alone, and the unit target needs no model. The environment capability
/// reads ``InjectedEnvironment``, thus no verb can read the real process.
@Suite("EnvironmentSearchTests")
struct EnvironmentSearchTests {

    /// One query and the environment verb that the searcher must rank first
    /// for it.
    struct VerbQuery: Sendable, CustomTestStringConvertible {

        /// The words that the model searches with.
        let query: String

        /// The path of the verb that must come first.
        let firstPath: String

        /// The query, as the test report names the case.
        var testDescription: String { query }
    }

    /// The path of `tools.environment.variables`.
    private static let variablesPath = "environment.variables"

    /// The path of `tools.environment.os`.
    private static let operatingSystemPath = "environment.os"

    /// The path of `tools.environment.now`.
    private static let nowPath = "environment.now"

    /// The queries, each with the verb that answers it.
    static let verbQueries = [
        VerbQuery(query: "environment variable", firstPath: variablesPath),
        VerbQuery(query: "operating system", firstPath: operatingSystemPath),
        VerbQuery(query: "current date", firstPath: nowPath),
        VerbQuery(query: "what time is it", firstPath: nowPath),
    ]

    /// The number of matches that each test reads: the first one only.
    private static let firstMatchOnly = 1

    // MARK: - Helpers

    /// A registry with the environment capability over the injected context,
    /// and the git capability and the files capability over one temporary
    /// repository.
    ///
    /// - Parameter repository: The repository whose work folder is the root
    ///   of the git capability and of the files capability.
    /// - Returns: The registry.
    /// - Throws: What `InjectedEnvironment.context()` or `buildRegistry()`
    ///   throws.
    private static func makeRegistry(over repository: TemporaryGitRepository) throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open)
            .withEnvironment(context: InjectedEnvironment.context())
            .withGit(root: repository.workDirectory, deniedPaths: .none)
            .withFiles(root: repository.workDirectory, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .buildRegistry()
    }

    /// The first sentence of the description of `tools.environment.now` before
    /// 2026-12-07. It has no word of the queries "current date" and "what time is
    /// it", which a person asks with.
    static let earlierNowSentence = "now gives the date and the time now."

    /// The first sentence of the description of `tools.environment.now` now.
    static let nowSentence = "now gives the current date and the current time: what time is it, and what day is it."

    /// An entry with ``earlierNowSentence`` in place of ``nowSentence``, in each
    /// text: the description, and the doc comment and the source, which the block
    /// of the entry has.
    ///
    /// - Parameter entry: The entry of `tools.environment.now`.
    /// - Returns: The entry with the earlier text.
    private static func withTheEarlierNowText(_ entry: APISurface.Entry) -> APISurface.Entry {
        let earlier = { (text: String) in text.replacingOccurrences(of: nowSentence, with: earlierNowSentence) }
        let descriptor = entry.descriptor
        return APISurface.Entry(
            path: entry.path, group: entry.group,
            descriptor: ToolDescriptor(
                name: descriptor.name, description: earlier(descriptor.description),
                declaration: descriptor.declaration, doc: earlier(descriptor.doc), example: descriptor.example,
                source: earlier(descriptor.source), signature: descriptor.signature))
    }

    /// The entries of a registry, with the earlier text of `tools.environment.now`.
    ///
    /// - Parameter registry: The registry.
    /// - Returns: The entries, in their order.
    /// - Throws: An error when an entry of now has a word of the new text after
    ///   the change, so the fixture is not the earlier text.
    private static func entriesWithTheEarlierNowText(of registry: MultiTool.Registry) throws -> [APISurface.Entry] {
        try registry.surface.entries.map { entry in
            guard entry.path == nowPath else {
                return entry
            }
            let earlier = withTheEarlierNowText(entry)
            let texts = [earlier.renderBlock(), earlier.searchDescription, earlier.descriptor.doc]
            try #require(texts.allSatisfy { !$0.contains("current") && !$0.contains("what") })
            return earlier
        }
    }

    // MARK: - Tests

    /// Each query ranks the environment verb that answers it first.
    @Test("a search for what an environment verb answers ranks that verb first", arguments: verbQueries)
    func aSearchRanksTheVerbThatAnswersItFirst(_ verbQuery: VerbQuery) async throws {
        let repository = try TemporaryGitRepository()
        let registry = try Self.makeRegistry(over: repository)
        let searcher = SearchToolsTool.makeSearcher(over: registry.surface.entries, selection: nil, embedder: nil)

        let paths = try await searcher.entries(forPlainText: verbQuery.query, limit: Self.firstMatchOnly).map(\.id)

        #expect(paths == [verbQuery.firstPath], "the matches for \"\(verbQuery.query)\" were \(paths)")
    }

    /// The text of 2026-12-07 corrected these cases. This test keeps the earlier
    /// text as its fixture, and shows that the tests of these queries pass
    /// because of the words of the text, and not because of a change of the
    /// ranking alone.
    @Test(
        "the earlier text of now has no word of these queries, so the words of the text decide",
        arguments: verbQueries.filter { $0.firstPath == nowPath })
    func theEarlierNowTextDoesNotRankNowFirst(_ verbQuery: VerbQuery) async throws {
        let repository = try TemporaryGitRepository()
        let registry = try Self.makeRegistry(over: repository)
        let searcher = SearchToolsTool.makeSearcher(
            over: try Self.entriesWithTheEarlierNowText(of: registry), selection: nil, embedder: nil)

        let paths = try await searcher.entries(forPlainText: verbQuery.query, limit: Self.firstMatchOnly).map(\.id)

        #expect(paths.first != verbQuery.firstPath, "the matches for \"\(verbQuery.query)\" were \(paths)")
    }
}
