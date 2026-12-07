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
    /// How a bundle builds the searcher `searchTools` reads over its entries.
    enum DiscoverySearch: Sendable {
        /// No `searchTools` reads this bundle, so no discovery searcher is
        /// built. The bundle of a `MultiTool` made with `init(registry:)`.
        case none

        /// A discovery searcher over the entries, with `selection` as its
        /// selection tier, or retrieval alone when `selection` is `nil`
        /// (``SearchToolsTool/makeSearcher(over:selection:embedder:)``). The
        /// bundle `makeSessionToolsAndStaging` builds.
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
        /// name against. In `.retrieval` mode: no selection tier, so repairing
        /// a wrong guess costs no generation. It ranks with ``shape``'s
        /// embedder when the host gave one. The first hint starts the embed of
        /// the catalog and does not wait for it, and each hint after the embed
        /// costs one query embed.
        let hintSearcher: MetadataSearcher<APISurface.Entry>

        /// The searcher `searchTools` forwards every call to, or `nil` when
        /// ``shape``'s discovery is `.none`.
        let discoverySearcher: MetadataSearcher<APISurface.Entry>?

        /// The shape this bundle was built in, kept so the next bundle of the
        /// same holder is built the same way.
        let shape: RegistryBundleShape

        /// Builds every value a run needs from `registry`, in `shape`.
        ///
        /// The registry keeps the built index, and the vectors of an embedder
        /// with an `embeddingIdentity`, while a searcher with an equal catalog
        /// lives. Thus the two searchers of a bundle, and each session with an
        /// equal catalog, share them, and this package keeps no cache.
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
            let entries = registry.surface.entries
            self.hintSearcher = MetadataSearcher(items: entries, mode: .retrieval, embedder: shape.embedder)
            switch shape.discovery {
            case .none:
                self.discoverySearcher = nil
            case .configured(let selection):
                self.discoverySearcher = SearchToolsTool.makeSearcher(
                    over: entries, selection: selection, embedder: shape.embedder)
            }
        }
    }
}
