import FoundationModelsMetadataRegistry

/// Conforms `APISurface.Entry` to the registry's `SearchableMetadata`
/// protocol (plan.md §4's catalog contract), so a rendered tool catalog can
/// be indexed and searched directly — no wrapper type, no re-derivation.
///
/// `id` is `path`: the fully-qualified `tools.*` call path, unique per
/// catalog (`MultiTool.Builder.build()` validates name collisions before an
/// `Entry` is ever constructed), and exactly what the selection grammar's id
/// enum and selection feedback need to name a tool by.
///
/// `renderBlock()` is `block`: the `// tools.<path>` banner plus
/// `descriptor.source` with its embedded `@example` call qualified to the
/// entry's fully-qualified `path` (see `Entry.block`/`Entry.qualify(_:)`)
/// — the same text `SearchToolsTool` splices, verbatim, into the main agent's
/// transcript for every selected entry.
///
/// `searchMetadata` gives the name, the description and the other names
/// (``VerbSynonyms``). The registry compares a query with the path, the name
/// and each other name by their trigrams. `renderBody(from:)` is the default of
/// the protocol, the block: the word signal and the embedder read it with the
/// description.
///
/// `renderSummaryBlock()` is `summaryBlock`. The registry seeds the selection
/// tier's prefix from this text, so the forked selection session reads one
/// description per tool and no signature text, while the main session still
/// gets the full block of each selected id.
///
/// ## Which texts the search reads, measured
///
/// One run on 2026-12-06 with registry 2399048 and the embedder
/// Qwen3-Embedding-0.6B, over the 8 agent-surface queries and the 12 held-out
/// queries of `RetrievalTextSurfaceDiscoveryTests`. The selection tier is off,
/// so the order is that of the retrieval tier. "Small" is the files-and-shell
/// surface, and "large" has the git and environment verbs too. "Keyword" has no
/// embedder: it is also the order of the first search of a session, which does
/// not wait for the embeddings. Each cell gives the queries with a correct path
/// at the first place, the queries with one in the first three places, and the
/// sum of the best places (a smaller sum is better), over the 20 queries.
///
///   texts                          small keyword  small embed   large keyword  large embed
///   the old registry               11, 17, 46     13, 17, 40    11, 16, 57     11, 16, 50
///   description                    10, 17, 42     10, 17, 46     9, 16, 52     10, 16, 53
///   description, block             10, 17, 44     11, 17, 42     9, 17, 53     10, 16, 56
///   description, other names       12, 17, 40     12, 17, 44    10, 15, 48     11, 17, 53
///   description, names, block      13, 16, 39     13, 17, 41    11, 16, 44     11, 17, 52
///
/// **The choice: the description, the other names and the block.** In each of
/// the four columns, no other row has more queries at the first place.
/// The other names are what moves the first place: with no other name, the
/// short texts of an entry are only its path and its verb.
///
/// **The same form with the corrected registry.** One run on 2026-12-07 with
/// registry ad82d0a (the trigram rule S and the order key I of 2026-12-07),
/// and the texts of files.edit and files.write of that day. In this run the
/// large catalog also has the verbs of mcpServers, rules, marketplaces and
/// models (63 entries), so its column is not the column above.
///
///   texts                          small keyword  small embed   large keyword  large embed
///   description, names, block      13, 17, 36     13, 18, 36    12, 15, 74     11, 15, 73
///
/// The small catalog is equal in this measurement at the first place, and the
/// sums are smaller. The larger catalog has more texts that share the words
/// of a query, so its sums are larger.
extension APISurface.Entry: SearchableMetadata {
    /// This entry's fully-qualified `tools.*` call path, used as its
    /// unique identifier within the catalog.
    public var id: String { path }

    /// The rendered content block for this entry.
    public func renderBlock() -> String { block }

    /// The name, the description and the other names of this entry, as the
    /// metadata of the registry.
    public var searchMetadata: SearchMetadata {
        SearchMetadata([
            SearchMetadata.Key.name: .text(descriptor.name),
            SearchMetadata.Key.description: .text(searchDescription),
            SearchMetadata.Key.aliases: .list(VerbSynonyms.names(ofPath: path).map { .text($0) }),
        ])
    }

    /// The banner and the description of this entry, for the selection
    /// prompt.
    public func renderSummaryBlock() -> String { summaryBlock }
}
