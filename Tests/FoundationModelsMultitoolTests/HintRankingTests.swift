import Foundation
import FoundationModelsExtras
import Testing

@testable import FoundationModelsMultitool
@testable import MultitoolTestSupport

/// Holds the did-you-mean ranker to naming the RUNNER for a guess that asks to
/// run a command, over the nine-entry files-and-shell surface.
///
/// **Why this suite exists.** Card `^pwn02m4` measured that
/// `terminal.runCommand`, `bash.run` and `terminal.runTests` were each answered
/// with the verb that READS what a command printed. The old registry compared
/// the trigrams of the guess with the whole block, so the shortest block won.
/// The registry now compares them with each short text of an entry, and this
/// package has no weights of its own (^ze55bj7). This suite holds the result.
///
/// **What it holds, and what it cannot.** This suite builds the bundle with no
/// embedder, so the reading is exact and costs no model. The gated
/// `UnknownToolHintLiveTests` holds the same three guesses with the shipped
/// embedder behind them.
@Suite("HintRankingTests")
struct HintRankingTests {

    /// Owns the temporary directory this test makes. Thus it goes away when the
    /// test ends, and the directories do not collect in `$TMPDIR` run after run.
    private let scratch = TestScratch()

    /// The name prefix of the temporary directory of one test. Thus a leaked
    /// directory is traceable to this suite.
    private static let testDirectoryNamePrefix = "hint-ranking-tests"

    /// The name of the shell store folder inside the directory of one test.
    private static let shellStoreDirectoryName = ".shell"

    /// The path the surface really defines for the work each guess asks for.
    private static let runnerPath = "shell.run"

    /// The wrong `tools.*` paths that each ask to run a command, and that the
    /// keyword ranking answers with the runner.
    ///
    /// `bash.run` and `terminal.runTests` have one word that matches, `run`. It
    /// is another name of the runner, and the two reader verbs call a shell
    /// command a "command", and never a "run" (card `^hd8266a`).
    private static let runACommandGuesses = [
        "terminal.runCommand", "bash.run", "terminal.runTests",
    ]

    /// The bundle a host really gets over the files-and-shell surface.
    ///
    /// - Parameter embedder: The embedder of the bundle, or `nil`, the default,
    ///   for none.
    /// - Returns: The registry, and the bundle built over it.
    /// - Throws: When the directory, the store or the registry does not prepare.
    private func makeBundle(
        embedder: (any PooledEmbedding)? = nil
    ) throws -> (registry: MultiTool.Registry, bundle: MultiTool.RegistryBundle) {
        let root = try scratch.makeDirectory(prefix: Self.testDirectoryNamePrefix)
        let registry = try MultiTool.Builder(mode: .open)
            .withFiles(root: root, readOnly: false, deniedPaths: .none, folderWatch: .testProcessWatcher)
            .withShell(
                storeDirectory: root.appendingPathComponent(
                    Self.shellStoreDirectoryName, isDirectory: true))
            .buildRegistry()
        let shape = MultiTool.RegistryBundleShape(
            bindsSearchTools: false, discovery: .none, embedder: embedder)
        return (registry, MultiTool.RegistryBundle(registry: registry, shape: shape))
    }

    @Test("a guess that asks to run a command is answered with the verb that runs one")
    func aRunACommandGuessIsAnsweredWithTheRunner() async throws {
        let (registry, bundle) = try makeBundle()
        for guess in Self.runACommandGuesses {
            let resolution = try #require(
                await UnknownToolHint.hint(
                    message: "TypeError: tools.\(guess) is not a function",
                    surface: registry.surface,
                    searcher: bundle.hintSearcher,
                    hasDiscovery: registry.supportsSearchTools
                )
            )

            // A verb under a made-up group is read as its bare verb first
            // (dotask24 django__django-14534), thus a shell verb answers by
            // the alias tier.
            #expect(
                [.catalogRelevance, .verbAlias].contains(resolution.tier),
                "\"\(guess)\" was answered by \(resolution.tier.rawValue), and no name resembles it")
            #expect(
                resolution.suggestedPaths.first == Self.runnerPath,
                """
                "\(guess)" asks to run a command and was answered with \
                \(resolution.suggestedPaths), and \(Self.runnerPath) is the verb that runs one
                """
            )
        }
    }

    /// A guess whose verb is a declared name of the runner is a lookup in
    /// ``VerbSynonyms``, and not a ranking: `command` is a word of each shell
    /// verb, so a ranking can answer it with a verb that reads.
    @Test(
        "a guess with a declared name of the runner is answered by the alias table",
        arguments: ["terminal.runCommand", "bash.run", "terminal.command", "terminal.exec"])
    func aDeclaredRunnerNameIsAnsweredByTheAliasTable(guess: String) async throws {
        let (registry, bundle) = try makeBundle()

        let resolution = try #require(
            await UnknownToolHint.hint(
                message: "TypeError: tools.\(guess) is not a function",
                surface: registry.surface,
                searcher: bundle.hintSearcher,
                hasDiscovery: registry.supportsSearchTools
            )
        )

        #expect(resolution.tier == .verbAlias)
        #expect(resolution.suggestedPaths == [Self.runnerPath])
    }

    /// Each wrong path in a real group, with the paths its hint names with no
    /// embedder. The trigram signal finds a short text by the query word, a
    /// prefix of it, or one edit (rule S of the registry, de0f02a). So
    /// `files.raed` finds only `files.read`. The files tool has no copy verb and
    /// no binding for one, and no verb of it is one edit from `copy`, so
    /// `files.copy` gets no near path.
    private static let nearPaths: [(String, [String])] = [
        ("files.raed", ["files.read"]),
        ("files.copy", []),
    ]

    @Test("a wrong path in a real group gets each near path of the search, and not only one")
    func aWrongPathInARealGroupGetsTheNearPaths() async throws {
        let (registry, bundle) = try makeBundle()
        for (guess, expected) in Self.nearPaths {
            let resolution = await UnknownToolHint.hint(
                message: "TypeError: tools.\(guess) is not a function",
                surface: registry.surface,
                searcher: bundle.hintSearcher,
                hasDiscovery: registry.supportsSearchTools
            )

            #expect((resolution?.suggestedPaths ?? []) == expected, "guess: \(guess)")
        }
    }

    /// The group of a wrong path is the group that the model asked for, so the
    /// hint names only verbs of that group. The embedder of this case gives each
    /// entry the same vector, so each entry of each group ranks.
    @Test("a wrong path in a real group gets only the verbs of that group")
    func aWrongPathInARealGroupGetsOnlyItsGroup() async throws {
        let (registry, bundle) = try makeBundle(embedder: RecordingEmbedder())
        await bundle.hintSearcher.waitForEmbeddings()

        let resolution = try #require(
            await UnknownToolHint.hint(
                message: "TypeError: tools.shell.raed is not a function",
                surface: registry.surface,
                searcher: bundle.hintSearcher,
                hasDiscovery: registry.supportsSearchTools
            )
        )

        #expect(!resolution.suggestedPaths.isEmpty)
        #expect(resolution.suggestedPaths.allSatisfy { $0.hasPrefix("shell.") }, "\(resolution.suggestedPaths)")
    }
}
