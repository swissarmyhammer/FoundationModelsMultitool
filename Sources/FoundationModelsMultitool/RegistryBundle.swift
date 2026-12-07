// `MultiTool.RegistryBundle` — everything a `runCode` run derives from one
// `Registry`, built in one function so a swap replaces all of it at once.
//
// eventplan.md § "Consolidation of the siblings": MultiTool swaps it in
// atomically at the next submission boundary. Before the swap existed, `MultiTool`
// held the registry and the four values precomputed from it as separate
// `let`s set in `init`. A swap that replaced them one at a time could let a
// run see a preamble from one registry and live tools from another. One
// value, built by one initializer, is what makes the swap atomic.

import FoundationModelsExtras
import FoundationModelsMetadataRegistry

extension MultiTool {
    /// The weight of a signal ``hintSearchWeights`` keeps whole.
    private static let wholeHintSignalWeight = 1.0

    /// The weight of a signal ``hintSearchWeights`` drops.
    private static let droppedHintSignalWeight = 0.0

    /// The per-signal fusion weights ``RegistryBundle/hintSearcher`` ranks
    /// with: BM25 and cosine whole, and the character-trigram signal dropped.
    ///
    /// **Why this searcher alone drops the trigram signal.** The trigram
    /// signal is a signal of SPELLING: it is the Dice overlap of the
    /// character trigrams of the query with the character trigrams of the
    /// whole rendered block. `UnknownToolHint` already answers a wrong
    /// spelling one tier earlier, with the trigram overlap of the guessed
    /// NAME against the catalog names, and it reaches this searcher only when
    /// that tier rejects the guess. What is left to rank is a guess that
    /// resembles no name — a plain-language intent against nine blocks of
    /// prose — and over that input the trigram signal measures the length of
    /// a block and nothing else.
    ///
    /// **Measured on 2026-09-10, over the nine-entry files-and-shell
    /// surface.** A three-word intent shares its trigrams with every block
    /// that holds the words, so the count of shared trigrams saturates and
    /// `2·|shared| / (|query| + |block|)` falls to the reciprocal of the size
    /// of the block. `shell.execute` renders the largest block of the nine
    /// (703 trigrams) and `shell.getLines` the smallest (480), thus the
    /// trigram list ranked the reader over the runner for every guess that
    /// asks to run a command:
    ///
    ///     intent                 bm25            cosine          trigram
    ///     terminal run command   shell.execute   shell.execute   shell.getLines
    ///     bash run               shell.execute   shell.execute   shell.getLines
    ///     terminal run tests     shell.execute   shell.execute   shell.getLines
    ///
    /// The two signals that read what an entry MEANS both named
    /// `shell.execute` first, and the reciprocal-rank fusion of three lists
    /// still answered `shell.getLines`, because `shell.execute` stood sixth
    /// and ninth on the trigram list. No wording of the descriptions repairs
    /// that: the ranking follows the size of the block. Card `^pwn02m4`
    /// measured it and dropped the signal here.
    ///
    /// **`searchTools` keeps every signal.** That searcher ranks the words a
    /// person really wrote, where a near-spelling of a tool name is evidence
    /// rather than noise, and `SearchToolsTool.makeSearcher(over:selection:
    /// embedder:)` therefore takes the default weights.
    static let hintSearchWeights = Weights(
        bm25: wholeHintSignalWeight,
        trigram: droppedHintSignalWeight,
        cosine: wholeHintSignalWeight)

    /// How a bundle builds the searcher `searchTools` reads over its entries.
    enum DiscoverySearch: Sendable {
        /// No `searchTools` reads this bundle, so no discovery searcher is
        /// built. The bundle of a `MultiTool` made with `init(registry:)`.
        case none

        /// A discovery searcher over the entries, in `.auto` mode, with
        /// `selection` as its selection tier — or retrieval alone when
        /// `selection` is `nil`. The bundle `makeSessionToolsAndStaging`
        /// builds.
        case configured(selection: SelectionConfig?)
    }

    /// The shape every bundle of one holder is built in: what does not
    /// change across a swap, so ``RegistryHolder/applyStaged()`` can build
    /// the next bundle exactly as the first one was built.
    struct RegistryBundleShape: Sendable {
        /// Whether the preamble binds `tools.searchTools` — `true` when the
        /// `MultiTool` mounts a discovery tool, `false` otherwise.
        let bindsSearchTools: Bool

        /// How the bundle builds its discovery searcher.
        let discovery: DiscoverySearch

        /// The embedder both searchers of the bundle rank with, or `nil` for
        /// keyword-only ranking. The host's resolved profile carries one, and
        /// `makeSessionToolsAndStaging(selection:embedder:sampleModel:)`
        /// is where the host hands it over.
        let embedder: (any PooledEmbedding)?

        /// The cache that gives both searchers of the bundle their index.
        /// Thus a bundle builds its index one time, and each bundle over an
        /// equal catalog uses the same index.
        let indexCache: SearchIndexCache

        /// Creates a shape.
        ///
        /// - Parameters:
        ///   - bindsSearchTools: whether the preamble binds `tools.searchTools`.
        ///   - discovery: how the bundle builds its discovery searcher.
        ///   - embedder: the embedder of both searchers, or `nil`.
        ///   - indexCache: the cache of the search index. The default is
        ///     ``SearchIndexCache/shared``.
        init(
            bindsSearchTools: Bool,
            discovery: DiscoverySearch,
            embedder: (any PooledEmbedding)?,
            indexCache: SearchIndexCache = .shared
        ) {
            self.bindsSearchTools = bindsSearchTools
            self.discovery = discovery
            self.embedder = embedder
            self.indexCache = indexCache
        }
    }

    /// The catalog, the live tools, and every value `runCode` precomputes
    /// from them, as one value.
    ///
    /// A run reads the current bundle one time at its start and keeps it to
    /// its end. A swap replaces the whole bundle in the holder, and never a
    /// field of it, so nothing a run holds changes below it.
    struct RegistryBundle: Sendable {
        /// The catalog + live tool instances this bundle dispatches into.
        let registry: Registry

        /// Every registry entry that has a live tool to dispatch to, paired
        /// with the flat host-function name its `tools.*` binding installs
        /// under. The `AsyncHostFunction`s built from it are not precomputed:
        /// each one closes over the invocation's own `RunBinding`.
        let liveTools: [LiveTool]

        /// The stores of the shell verbs that this bundle dispatches into. The
        /// run of a command in the background is in one of them by its token.
        var shellStores: [ShellState] { liveTools.compactMap { ($0.tool as? Execute)?.runner.state } }

        /// The `tools.*` assignment glue prepended to every snippet.
        let preamble: String

        /// The catalog ranker `UnknownToolHint` resolves an invented `tools.*`
        /// name against when no real path resembles its spelling. In
        /// `.retrieval` mode: no selection tier, so repairing a wrong guess
        /// costs no generation. It ranks with ``shape``'s embedder when the
        /// host gave one, which costs one catalog embed at the first hint and
        /// one query embed per hint after it — see
        /// ``SearchToolsTool/makeSearcher(over:selection:embedder:)`` for who
        /// pays that first embed. It ranks with ``MultiTool/hintSearchWeights``
        /// rather than with the default weights, which is where the reason
        /// stands.
        let hintSearcher: MetadataSearcher<APISurface.Entry>

        /// The searcher `searchTools` forwards every call to, or `nil` when
        /// ``shape``'s discovery is `.none`.
        let discoverySearcher: MetadataSearcher<APISurface.Entry>?

        /// The shape this bundle was built in, kept so the next bundle of the
        /// same holder is built the same way.
        let shape: RegistryBundleShape

        /// Builds every value a run needs from `registry`, in `shape`.
        ///
        /// Both searchers use the one index that ``RegistryBundleShape/indexCache``
        /// gives for the entries of `registry`. Thus the bundle builds its
        /// index at most one time, and not at all when the cache holds the
        /// index of an equal catalog.
        ///
        /// With an embedder, both searchers share the one catalog embed that
        /// the cache gives (``SearchIndexCache/sharedEmbedding(for:embedder:)``).
        /// Thus the bundle embeds its catalog at most one time, at the first
        /// search of either searcher, and not at all when an earlier bundle
        /// with an equal catalog and the same embedder embedded it.
        ///
        /// - Parameters:
        ///   - registry: the catalog + live tool instances to expose as
        ///     `tools.*`.
        ///   - shape: what the bundle binds and which searchers it builds.
        init(registry: Registry, shape: RegistryBundleShape) {
            self.registry = registry
            self.shape = shape
            self.liveTools = MultiTool.makeLiveTools(for: registry)
            self.preamble = MultiTool.makePreamble(for: registry, bindsSearchTools: shape.bindsSearchTools)
            let source = SearchSource(entries: registry.surface.entries, shape: shape)
            self.hintSearcher = source.makeSearcher(
                mode: .retrieval, weights: MultiTool.hintSearchWeights, selection: nil)
            switch shape.discovery {
            case .none:
                self.discoverySearcher = nil
            case .configured(let selection):
                self.discoverySearcher = source.makeSearcher(mode: .auto, weights: Weights(), selection: selection)
            }
        }
    }

    /// What both searchers of one bundle search: the cached index alone, or
    /// the cached shared catalog embed when the bundle has an embedder.
    enum SearchSource {
        /// The index of the catalog, with no embedder.
        case index(MetadataIndex<APISurface.Entry>)

        /// The shared catalog embed of the catalog and the embedder.
        case shared(SharedCatalogEmbedding<APISurface.Entry>)

        /// Gets the source of `entries` from the cache of `shape`.
        ///
        /// - Parameters:
        ///   - entries: the catalog entries.
        ///   - shape: the shape that gives the embedder and the cache.
        init(entries: [APISurface.Entry], shape: RegistryBundleShape) {
            if let embedder = shape.embedder {
                self = .shared(shape.indexCache.sharedEmbedding(for: entries, embedder: embedder))
            } else {
                self = .index(shape.indexCache.index(for: entries))
            }
        }

        /// Makes one searcher over this source.
        ///
        /// - Parameters:
        ///   - mode: the search mode of the searcher.
        ///   - weights: the per-signal fusion weights.
        ///   - selection: the selection tier, or `nil` for none.
        /// - Returns: the searcher.
        func makeSearcher(
            mode: SearchMode, weights: Weights, selection: SelectionConfig?
        ) -> MetadataSearcher<APISurface.Entry> {
            switch self {
            case .index(let index):
                MetadataSearcher(index: index, mode: mode, weights: weights, embedder: nil, selection: selection)
            case .shared(let shared):
                MetadataSearcher(sharing: shared, mode: mode, weights: weights, selection: selection)
            }
        }
    }
}
