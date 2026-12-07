import Foundation
import FoundationModels
import FoundationModelsExtras
import FoundationModelsMetadataRegistry
import TelemetryTestSupport
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the embedder the discovery and hint searchers rank with
/// (card `^zqz1zan`).
///
/// The `acp-agent` log of the SWE-bench run said, on every `searchTools`
/// call, `no embedder configured or catalog not yet embedded; results are
/// keyword-only`, although the agent's profile names an embedding model. The
/// embedder was resolved and resident, and nothing passed it into the
/// searchers. These tests hold the wiring that closes that gap:
///
/// 1. A bundle built with an embedder embeds its catalog, and each query
///    after it, through the discovery searcher and the hint searcher alike.
/// 2. The host-facing factories take the host's embedder as a
///    FoundationModelsExtras `PooledEmbedding`. The Router adapter has its own suite,
///    `RouterDiscoverySeamsTests`, in the nested `IntegrationTests` package.
/// 3. The searchers of equal catalogs share one embed when the embedder has an
///    `embeddingIdentity`. With no identity they share nothing, and the
///    package writes one log record for the session (^ze55bj7).
/// 4. A catalog embed that fails leaves the searcher answering keyword-only,
///    and the next bundle embeds again.
///
/// No search here reaches a model: the searchers run in retrieval alone, and
/// the embedder is `RecordingEmbedder`, so the reading is the list of batches
/// it was handed. No search waits for the embed, so each test that reads a
/// batch awaits `waitForEmbeddings()` first.
@Suite("Discovery embedder")
struct DiscoveryEmbedderTests {
    /// A two-entry catalog, so a batch of "each entry" is visibly a batch.
    private static func makeRegistry() throws -> MultiTool.Registry {
        try MultiTool.Builder(mode: .open).addTool(CitiesTool()).addTool(TempTool()).buildRegistry()
    }

    /// The shape `makeSessionToolsAndStaging` builds, with `embedder` in it and
    /// no selection tier, so every search is retrieval alone.
    private static func makeShape(embedder: (any PooledEmbedding)?) -> MultiTool.RegistryBundleShape {
        MultiTool.RegistryBundleShape(bindsSearchTools: true, discovery: .configured(selection: nil), embedder: embedder)
    }

    /// The batch that one embed of the catalog of ``makeRegistry()`` gives: the
    /// long text of each entry, in catalog order. The block has the
    /// description in it, so the long text is the block alone.
    private static func catalogBatch() throws -> [String] {
        try makeRegistry().surface.entries.map(\.block)
    }

    /// An identity that no other test has, so that no other test shares an
    /// embed with the test that uses it.
    private static func newIdentity() -> EmbeddingIdentity {
        EmbeddingIdentity(UUID())
    }

    /// Composes one session over a new registry, as a host does, and waits for
    /// the embed of its discovery searcher.
    ///
    /// The registry shares an embed only while a searcher holds it. Thus a test
    /// that wants two sessions to share keeps the first one.
    ///
    /// - Parameter embedder: The embedder of the session.
    /// - Returns: The tools of the session, which keep the session open.
    /// - Throws: What composing the session throws.
    private static func openSession(embedder: any PooledEmbedding) async throws -> [any Tool] {
        let mounted = try makeRegistry().makeSessionToolsAndStaging(selection: nil, embedder: embedder)
        let holder = try #require(mounted.staging as? MultiTool.RegistryHolder)
        await holder.current.discoverySearcher?.waitForEmbeddings()
        return mounted.tools
    }

    // MARK: - The wiring

    @Test("the discovery searcher embeds the catalog one time, then each query once")
    func discoverySearcherEmbedsTheCatalogOnceAndEachQueryOnce() async throws {
        let embedder = RecordingEmbedder()
        let bundle = MultiTool.RegistryBundle(
            registry: try Self.makeRegistry(), shape: Self.makeShape(embedder: embedder))
        let searcher = try #require(bundle.discoverySearcher)
        await searcher.waitForEmbeddings()

        _ = try await searcher.entries(forPlainText: "trip cities", limit: 1)
        _ = try await searcher.entries(forPlainText: "temperature", limit: 1)

        #expect(embedder.batches == [try Self.catalogBatch(), ["trip cities"], ["temperature"]])
    }

    @Test("the hint searcher embeds the catalog and the guess through the same embedder")
    func hintSearcherEmbedsThroughTheEmbedder() async throws {
        let embedder = RecordingEmbedder()
        let bundle = MultiTool.RegistryBundle(
            registry: try Self.makeRegistry(), shape: Self.makeShape(embedder: embedder))
        await bundle.hintSearcher.waitForEmbeddings()

        _ = try await bundle.hintSearcher.entries(forPlainText: "get itinerary", limit: 1)

        #expect(embedder.batches == [try Self.catalogBatch(), ["get itinerary"]])
    }

    @Test("a bundle built with no embedder embeds nothing and still answers")
    func bundleWithNoEmbedderStillAnswers() async throws {
        let bundle = MultiTool.RegistryBundle(registry: try Self.makeRegistry(), shape: Self.makeShape(embedder: nil))
        let searcher = try #require(bundle.discoverySearcher)

        let entries = try await searcher.entries(forPlainText: "trip cities", limit: 1)

        #expect(entries.map(\.path) == ["getCities"])
    }

    @Test("makeSessionToolsAndStaging ranks with the embedder of the host")
    func sessionToolsTakeTheHostEmbedder() async throws {
        let embedder = RecordingEmbedder()
        let tools = try await Self.openSession(embedder: embedder)
        let searchTools = try #require(tools.compactMap { $0 as? SearchToolsTool }.first)

        let feedback = try await searchTools.call(arguments: SearchToolsArguments(task: "trip cities"))

        #expect(feedback.contains("tools.getCities"))
        #expect(embedder.batches == [try Self.catalogBatch(), ["trip cities"]])
    }

    // MARK: - A failed embed

    @Test("a failed catalog embed leaves the searcher answering, and the next bundle embeds again")
    func failedCatalogEmbedLeavesTheSearcherAnsweringAndTheNextBundleRetries() async throws {
        let registry = try Self.makeRegistry()
        let embedder = RecordingEmbedder(alwaysFails: true, identity: Self.newIdentity())
        let bundle = MultiTool.RegistryBundle(registry: registry, shape: Self.makeShape(embedder: embedder))
        let searcher = try #require(bundle.discoverySearcher)
        await searcher.waitForEmbeddings()

        let entries = try await searcher.entries(forPlainText: "trip cities", limit: 1)
        #expect(entries.map(\.path) == ["getCities"])

        let nextBundle = MultiTool.RegistryBundle(registry: registry, shape: Self.makeShape(embedder: embedder))
        await nextBundle.discoverySearcher?.waitForEmbeddings()

        // The catalog, one time for each bundle. No query batch: with no
        // vector of an entry, a query vector has no use.
        let catalog = try Self.catalogBatch()
        #expect(embedder.batches == [catalog, catalog])
        withExtendedLifetime(bundle) {}
    }

    // MARK: - One embed for equal catalogs

    @Test("the two searchers of one bundle share one catalog embed")
    func bothSearchersOfOneBundleEmbedTheCatalogOneTime() async throws {
        // An embedder with no identity: the registry shares nothing across
        // sessions for it, but the two searchers of one bundle still share.
        let embedder = RecordingEmbedder()
        let bundle = MultiTool.RegistryBundle(
            registry: try Self.makeRegistry(), shape: Self.makeShape(embedder: embedder))

        await bundle.hintSearcher.waitForEmbeddings()
        await bundle.discoverySearcher?.waitForEmbeddings()

        #expect(embedder.batches == [try Self.catalogBatch()])
    }

    @Test("two open sessions whose embedders have an equal identity share one catalog embed")
    func twoSessionsWithAnEqualIdentityEmbedOneTime() async throws {
        let identity = Self.newIdentity()
        let firstEmbedder = RecordingEmbedder(identity: identity)
        let secondEmbedder = RecordingEmbedder(identity: identity)

        let first = try await Self.openSession(embedder: firstEmbedder)
        let second = try await Self.openSession(embedder: secondEmbedder)

        #expect(firstEmbedder.batches == [try Self.catalogBatch()])
        #expect(secondEmbedder.batches.isEmpty)
        withExtendedLifetime((first, second)) {}
    }

    // MARK: - An embedder with no identity

    /// The `catalog embedding not shared` records that `work` writes.
    ///
    /// - Parameter work: The work to record.
    /// - Returns: The metadata value of the embedder type of each record.
    /// - Throws: What `work` throws.
    private static func notSharedRecords(_ work: () async throws -> Void) async throws -> [String] {
        try await TelemetryCapture.run(forbidding: []) { context in
            try await work()
            return LogReadback.records(.catalogEmbeddingNotShared, in: context).compactMap {
                $0.metadata[MultitoolTelemetry.LogMetadataKey.embedderType.rawValue].map { "\($0)" }
            }
        }
    }

    @Test("each session with an embedder with no identity embeds the catalog, and writes one record")
    func aSessionWithNoIdentityWritesOneRecord() async throws {
        let embedder = RecordingEmbedder()

        for count in 1...2 {
            let records = try await Self.notSharedRecords {
                let tools = try await Self.openSession(embedder: embedder)
                let searchTools = try #require(tools.compactMap { $0 as? SearchToolsTool }.first)
                _ = try await searchTools.call(arguments: SearchToolsArguments(task: "trip cities"))
            }

            #expect(records == ["RecordingEmbedder"])
            let catalog = try Self.catalogBatch()
            #expect(embedder.batches.filter { $0 == catalog }.count == count)
        }
    }

    @Test("a searchTools tool with a fixed catalog writes the same record")
    func aFixedCatalogWritesTheSameRecord() async throws {
        let records = try await Self.notSharedRecords {
            _ = try SearchToolsTool(registry: Self.makeRegistry(), selection: nil, embedder: RecordingEmbedder())
        }

        #expect(records == ["RecordingEmbedder"])
    }

    @Test("an embedder with an identity, and no embedder, write no record")
    func anIdentityOrNoEmbedderWritesNoRecord() async throws {
        let records = try await Self.notSharedRecords {
            _ = try await Self.openSession(embedder: RecordingEmbedder(identity: Self.newIdentity()))
            _ = try Self.makeRegistry().makeSessionTools(selection: nil)
        }

        #expect(records.isEmpty)
    }
}
