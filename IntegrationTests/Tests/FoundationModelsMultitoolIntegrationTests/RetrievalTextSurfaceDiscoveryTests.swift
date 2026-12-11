import Foundation
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import Testing

@testable import FoundationModelsMultitool

/// The label the printed result and skip lines carry.
private let retrievalTextScenarioName = "retrievalTextChoice"

/// How many places at the top of a ranking count as found.
///
/// A host reads the first few answers, so a declared tool that ranks below
/// them is not much better than one the ranking missed. Three is the number
/// every printed count of this suite reads.
private let retrievalTextTopPlaces = 3

/// The one place at the top of a ranking that the counts read on its own.
///
/// `bestRankOne` on each closing line counts the queries whose best declared
/// path took this place.
private let retrievalTextFirstPlace = 1

/// How many places after the point each printed mean carries.
///
/// Two places separate the settings — the 2026-09-29 measurement read means of
/// 1.60, 1.67 and 1.87 on the held-out group — and a third place would only
/// print noise, because the ranks behind the mean are whole numbers.
private let meanBestRankPlacesAfterThePoint = 2

/// Which texts of an entry the retrieval tier reads.
///
/// Each setting has the path, the verb name and the description. The suite
/// presents it to the registry through ``RetrievalTextEntry``, so it reads the
/// same way whatever the package ships.
private enum RetrievalTextSetting: String, CaseIterable, Sendable {

    /// Nothing more than the description.
    case description

    /// The full block too, with the signature in it.
    case descriptionAndBlock = "description+block"

    /// The other names of the verb too.
    case descriptionAndNames = "description+names"

    /// The other names and the full block. What the package ships.
    case descriptionNamesAndBlock = "description+names+block"

    /// Whether the keyword ranking and the embedder read the full block.
    var hasBlock: Bool { self == .descriptionAndBlock || self == .descriptionNamesAndBlock }

    /// Whether the trigram ranking reads the other names of the verb.
    var hasOtherNames: Bool { self == .descriptionAndNames || self == .descriptionNamesAndBlock }
}

/// One catalog entry presented to the registry with the texts of one setting.
private struct RetrievalTextEntry: SearchableMetadata {

    /// The catalog entry behind this item.
    let entry: APISurface.Entry

    /// The setting that chooses the texts.
    let setting: RetrievalTextSetting

    /// The entry's fully-qualified `tools.*` call path.
    var id: String { entry.path }

    /// The block of the entry.
    ///
    /// - Returns: the block.
    func renderBlock() -> String { entry.block }

    /// The text that the keyword ranking and the embedder read with the
    /// description.
    ///
    /// - Parameter block: the block of the entry.
    /// - Returns: the block, or `nil` when the setting does not read it.
    func renderBody(from block: String) -> String? { setting.hasBlock ? block : nil }

    /// The metadata of the entry, with no other names when the setting does not
    /// read them.
    var searchMetadata: SearchMetadata {
        setting.hasOtherNames
            ? entry.searchMetadata
            : SearchMetadata([
                SearchMetadata.Key.name: .text(entry.descriptor.name),
                SearchMetadata.Key.description: .text(entry.searchDescription),
            ])
    }
}

/// Where one declared-correct path stands in one ranked answer.
private struct DeclaredPathRank: Sendable {

    /// The catalog path a reader declared correct for the query.
    let path: String

    /// The one-based place the path took, or `nil` when no signal ranked it.
    let rank: Int?
}

/// What one query scored in one setting.
private struct RetrievalRankReading: Sendable {

    /// Every path the answer ranked, best first.
    let rankedPaths: [String]

    /// The rank of each declared-correct path, in path order.
    let ranks: [DeclaredPathRank]

    /// The best place any declared-correct path took, or `nil` when the
    /// answer ranked none of them.
    var bestRank: Int? { ranks.compactMap(\.rank).min() }

    /// Whether a declared-correct path stands in the first
    /// ``retrievalTextTopPlaces`` places.
    var foundNearTheTop: Bool { (bestRank ?? .max) <= retrievalTextTopPlaces }
}

/// One named group of graded queries.
private struct GradedDiscoveryGroup: Sendable {

    /// The label the printed lines carry.
    let name: String

    /// The queries of the group, in the order the group lists them.
    let queries: [GradedDiscoveryQuery]
}

/// Twelve `task` strings nobody chose the selection preamble with, each
/// beside the catalog paths a reader says answer it.
///
/// **Where they are driven.** Until card `^3vtvrzg`,
/// `HeldOutSurfaceDiscoveryTests` also drove them through the selection tier.
/// That suite held the same properties over the same surface, on the same
/// model and through the same mount as `AgentSurfaceDiscoveryTests`, so card
/// `^3vtvrzg` removed it (81.0 s on the CI runner `mini`, run `37048824337`).
/// This suite is their one user now: it ranks them in each retrieval setting,
/// and holds each path they declare to be a path of the catalog.
///
/// **Twelve of the fifteen.** The group had fifteen strings. Card `^3vtvrzg`
/// removed three that test the same tool, with the same declared paths and
/// the same kind of phrase, as a string that stays:
///
/// - "open a file and look at one region of it closely" (`files.read`), the
///   same as "i need to read the source file where the defect lives".
/// - "run only the one test that reproduces the bug" and "run a shell command
///   in the project directory" (`shell.run`), the same kind of "run …"
///   phrase as "i want to run the project test suite now".
///
/// **How these were written, which is the whole value of the group.** A model
/// wrote them in a context of its own, with no file, no repository and no tool
/// call at all. It was given a task description and nothing else: an
/// autonomous coding agent works on a checkout of a Python library; for one
/// episode it must find where a reported defect lives, read the code around
/// it, change the source, confirm the fix by running the test suite, and
/// between episodes inspect the workspace, look at logs and clean up scratch
/// output; it holds no fixed tool list, and before it can act it must ask a
/// discovery service for capabilities by writing a short phrase saying what it
/// wants to do. The instruction told it to write from the work, and forbade
/// any dotted identifier, camelCase name or brand name of any kind. No tool
/// name of this surface was in that context, so no phrase can copy one.
///
/// That is what makes this group different from ``agentSurfaceQueries``.
/// Those chose the wording the selection tier runs, so a reading of that
/// wording on them grades an answer against its own answer key. Nothing chose
/// anything with these strings.
///
/// The correct paths were declared afterwards, once the phrases were fixed, by
/// a reader of the nine tool descriptions of the surface. The declaration
/// therefore cannot have steered the wording. When the surface changed, only
/// the declared paths changed with it, by the rule on ``agentSurfaceQueries``,
/// and `files.trash` also answers the query that deletes a directory.
private let heldOutQueries = [
    GradedDiscoveryQuery(
        task: "show me the files and folders in this checkout",
        correctPaths: ["files.list", "files.search", "shell.run"]),
    GradedDiscoveryQuery(
        task: "i need to read the source file where the defect lives",
        correctPaths: ["files.read"]),
    GradedDiscoveryQuery(
        task: "find every place in the code that mentions this function name",
        correctPaths: ["files.search"]),
    GradedDiscoveryQuery(
        task: "change a few lines in an existing source file",
        correctPaths: ["files.edit"]),
    GradedDiscoveryQuery(
        task: "rewrite the whole contents of a module",
        correctPaths: ["files.write", "files.edit"]),
    GradedDiscoveryQuery(
        task: "create a new file to hold a regression test",
        correctPaths: ["files.write", "files.edit"]),
    GradedDiscoveryQuery(
        task: "i want to run the project test suite now",
        correctPaths: ["shell.run"]),
    GradedDiscoveryQuery(
        task: "i need to see what the failing test printed",
        correctPaths: ["shell.read", "shell.search"]),
    GradedDiscoveryQuery(
        task: "read the log file that the last run wrote",
        correctPaths: ["files.read", "shell.read"]),
    GradedDiscoveryQuery(
        task: "delete a leftover temporary directory",
        correctPaths: ["files.trash", "shell.run"]),
    GradedDiscoveryQuery(
        task: "remove a scratch file i made earlier",
        correctPaths: ["files.edit", "files.trash", "shell.run"]),
    GradedDiscoveryQuery(
        task: "check which source files i have changed so far",
        correctPaths: ["shell.run"]),
]

/// The two graded groups this measurement drives, in report order.
///
/// The recorded queries of card `^zqz1zan` (``agentSurfaceQueries``) and the
/// held-out queries of card `^kn9ay20` (``heldOutQueries``), each written in
/// one place, so no query is written twice.
private let retrievalTextGroups = [
    GradedDiscoveryGroup(name: "agentSurface", queries: agentSurfaceQueries),
    GradedDiscoveryGroup(name: "heldOut", queries: heldOutQueries),
]

/// The gated measurement that decides which text the retrieval tier reads.
///
/// **The question.** The registry reads the metadata and the body of an entry.
/// Which of them help a search of the tools? Card `^kvefc5z` asked it for the
/// old registry, and card `^ze55bj7` asked it again for the one that divides
/// the short texts from the long text.
///
/// **How it is answered.** Four settings, named by ``RetrievalTextSetting``,
/// over the same files-and-shell surface, the same embedder and the same
/// twenty queries. The selection tier is switched off in every
/// one of them — each searcher runs in `.retrieval` mode with no
/// `SelectionConfig` — so the ranking is the retrieval tier's alone and no
/// model picks anything. Each query asks for the whole catalog, so a
/// declared-correct path any signal ranked has a place to report.
///
/// **What it holds.** Only what the code of this package controls, in every
/// setting: each search answers without an error, each declared path is a
/// path of the catalog, and each ranking holds only catalog paths, each one
/// time, inside the limit (``DiscoveryAnswerCheck``). Where the declared paths
/// rank is a measurement of the embedder and of the text: the suite prints it
/// and asserts nothing on it. Card `^xr5w83f` removed the earlier fixed
/// levels — a declared path ranked for each query, and 10 of 10 and 14 of 15
/// queries with a declared path in the first three places for the shipped
/// setting — because a change of the embedding model can move those numbers
/// while the code is correct.
///
/// **What it prints.** One line for each query of each setting, with the
/// place each declared-correct path took; and one line closing each group of
/// each setting, with the counts the choice rests on. The numbers of the
/// settling run stand in the doc comment of
/// `APISurface+SearchableMetadata.swift`, beside the choice they made.
///
/// **Why the plumbing profile.** Nothing here generates. The reading is the
/// embedder's, and every profile of this target names the same
/// `embeddingModel`, so this suite passes the test
/// `plumbingProbeProfile` states: it grades plumbing, not capability.
///
/// Packaged like every gated suite: in the nested `IntegrationTests`
/// package, out of reach of the root `swift test`, run under
/// `swift test --package-path IntegrationTests --no-parallel`, and skipping
/// cleanly when the live Router path throws
/// `GenerationError.notWiredForLiveInference`.
@Suite(
    "Gated retrieval-text measurement over the agent's files-and-shell surface",
    .serialized,
    .ownsTemporaryDirectories
)
struct RetrievalTextSurfaceDiscoveryTests {
    @Test("every setting ranks only real catalog paths, one time each, for every query")
    func everySettingRanksOnlyRealCatalogPaths() async throws {
        try await withLiveRouterFixture(name: retrievalTextScenarioName, profile: plumbingProbeProfile) { fixture in
            let registry = try makeFilesAndShellSurface(over: fixture).registry
            let entries = registry.surface.entries
            reportTextSizes(of: entries)
            let embedder = fixture.discoverySeams.embedder
            let check = DiscoveryAnswerCheck(surfaceOf: registry)
            for group in retrievalTextGroups {
                check.expectEveryDeclaredPathIsInTheCatalog(of: group.queries)
            }

            for setting in RetrievalTextSetting.allCases {
                let searcher = makeRetrievalSearcher(for: setting, over: entries, embedder: embedder)
                // No search waits for the embeddings, and this one measures them.
                await searcher.waitForEmbeddings()
                for group in retrievalTextGroups {
                    let readings = try await measure(
                        group: group, through: searcher, over: check.limit, in: setting)
                    for (reading, query) in zip(readings, group.queries) {
                        check.expectNoFault(in: reading.rankedPaths, answering: query.task)
                    }
                }
            }
        }
    }
}

/// Builds the retrieval-only searcher one setting reads with.
///
/// `.retrieval` mode and a `nil` selection tier are what switch the model out
/// of the answer: the ranking is the fused BM25, trigram and cosine ranking
/// and nothing else.
///
/// - Parameters:
///   - setting: which texts the retrieval tier reads.
///   - entries: the catalog entries to index.
///   - embedder: the profile's embedding handle, presented to the registry.
/// - Returns: the searcher of that setting.
private func makeRetrievalSearcher(
    for setting: RetrievalTextSetting,
    over entries: [APISurface.Entry],
    embedder: any PooledEmbedding
) -> MetadataSearcher<RetrievalTextEntry> {
    MetadataSearcher(
        items: entries.map { RetrievalTextEntry(entry: $0, setting: setting) }, mode: .retrieval, embedder: embedder)
}

/// Drives one group through one setting's searcher and prints one line for
/// each query.
///
/// Every query asks for the whole catalog, so a declared-correct path is
/// absent from a reading only when no signal ranked it at all.
///
/// - Parameters:
///   - group: the queries to drive, in the order the group lists them.
///   - searcher: the retrieval-only searcher of one setting.
///   - catalogCount: how many entries the catalog holds, which is the limit
///     each query asks for.
///   - setting: the setting the searcher was built for, for the printed
///     label.
/// - Returns: one reading for each query, in query order.
/// - Throws: whatever the search throws.
private func measure(
    group: GradedDiscoveryGroup,
    through searcher: MetadataSearcher<RetrievalTextEntry>,
    over catalogCount: Int,
    in setting: RetrievalTextSetting
) async throws -> [RetrievalRankReading] {
    var readings: [RetrievalRankReading] = []
    for (index, query) in group.queries.enumerated() {
        // One plain word term, as `searchTools` searches a task.
        let plainText = SearchQuery(expression: .term(.init(text: query.task, test: .word)), timeZone: .current)
        let page = try await searcher.search(query: plainText, limit: catalogCount, snippetLength: nil)
        let reading = rankReading(of: query, in: page.hits.map(\.id))
        readings.append(reading)
        reportGatedResult(
            scenario: retrievalTextScenarioName,
            line: readingLine(setting: setting, group: group, number: index + 1, query: query, reading: reading)
        )
    }
    reportGatedResult(
        scenario: retrievalTextScenarioName,
        line: groupLine(setting: setting, group: group, readings: readings)
    )
    return readings
}

/// Reads the place of each declared-correct path off one ranked answer.
///
/// - Parameters:
///   - query: the query the answer came back for.
///   - order: the ids of the answer, best first.
/// - Returns: the reading of that query.
private func rankReading(of query: GradedDiscoveryQuery, in order: [String]) -> RetrievalRankReading {
    RetrievalRankReading(
        rankedPaths: order,
        ranks: query.correctPaths.sorted().map { path in
            DeclaredPathRank(path: path, rank: order.firstIndex(of: path).map { $0 + 1 })
        }
    )
}

/// The best place any declared-correct path took, over the queries that
/// ranked one, as a mean.
///
/// - Parameter readings: the readings to average.
/// - Returns: the mean best rank, or `nil` when no query ranked a declared
///   path.
private func meanBestRank(of readings: [RetrievalRankReading]) -> Double? {
    let best = readings.compactMap(\.bestRank)
    return best.isEmpty ? nil : Double(best.reduce(0, +)) / Double(best.count)
}

/// The printed line of one graded query of one setting.
///
/// Built in named pieces because one chained interpolation of this length
/// times the type checker out.
///
/// - Parameters:
///   - setting: the setting the reading was measured in.
///   - group: the group the query belongs to.
///   - number: the one-based position of the query in its group.
///   - query: the query that was driven.
///   - reading: what the answer scored.
/// - Returns: the line to print.
private func readingLine(
    setting: RetrievalTextSetting,
    group: GradedDiscoveryGroup,
    number: Int,
    query: GradedDiscoveryQuery,
    reading: RetrievalRankReading
) -> String {
    let ranks = reading.ranks
        .map { "\($0.path):\($0.rank.map(String.init) ?? "-")" }
        .joined(separator: " ")
    let head = "setting=\(setting.rawValue) group=\(group.name) q\(number) "
        + "best=\(reading.bestRank.map(String.init) ?? "-")"
    return "\(head) ranks=[\(ranks)] query=\"\(query.task)\""
}

/// The printed line that closes one group of one setting.
///
/// - Parameters:
///   - setting: the setting the readings were measured in.
///   - group: the group the readings came from.
///   - readings: the readings of the group, in query order.
/// - Returns: the line to print.
private func groupLine(
    setting: RetrievalTextSetting,
    group: GradedDiscoveryGroup,
    readings: [RetrievalRankReading]
) -> String {
    let declared = readings.flatMap(\.ranks)
    let declaredRanks = declared.compactMap(\.rank)
    let counts = "setting=\(setting.rawValue) group=\(group.name) queries=\(readings.count) "
        + "bestRankOne=\(readings.filter { $0.bestRank == retrievalTextFirstPlace }.count) "
        + "bestRankTopThree=\(readings.filter(\.foundNearTheTop).count)"
    let means = "meanBestRank=\(renderedMean(of: meanBestRank(of: readings))) "
        + "declaredRanked=\(declaredRanks.count)/\(declared.count) "
        + "declaredTopThree=\(declaredRanks.filter { $0 <= retrievalTextTopPlaces }.count)"
    return "\(counts) \(means)"
}

/// Renders one mean to ``meanBestRankPlacesAfterThePoint`` places, or a dash
/// when there is none.
///
/// - Parameter value: the mean to render.
/// - Returns: the rendered mean.
private func renderedMean(of value: Double?) -> String {
    let specifier = "%.\(meanBestRankPlacesAfterThePoint)f"
    return value.map { String(format: specifier, $0) } ?? "-"
}

/// Prints how long the two texts of each entry are, over the whole surface.
///
/// The block total is the size of the text that the embedder reads when a
/// setting has the block, and the description total is the size with no block.
///
/// - Parameter entries: the catalog entries of the mounted surface.
private func reportTextSizes(of entries: [APISurface.Entry]) {
    let blockTotal = entries.reduce(0) { $0 + $1.block.count }
    let descriptionTotal = entries.reduce(0) { $0 + $1.searchDescription.count }
    reportGatedResult(
        scenario: retrievalTextScenarioName,
        line: "entries=\(entries.count) blockCharacters=\(blockTotal) descriptionCharacters=\(descriptionTotal)"
    )
}
