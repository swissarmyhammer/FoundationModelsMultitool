// `WebNames` — the alias table of the `web` operation tool (TestudoApp D250):
// the other names of its verbs.

import FoundationModelsExtras

/// The names and the aliases of the noun `web`.
///
/// The resolver of ``WebTool`` reads this table.
enum WebNames {
    /// The noun of the web: the group of `tools.web` and the name of
    /// ``WebTool``.
    static let noun = "web"

    /// The verb of `read web`.
    static let readVerb = "read"

    /// The verb of `search web`.
    static let searchVerb = SearchNames.verb

    /// The table of the noun `web`.
    ///
    /// `find` is the alias of `search` (``SearchNames``).
    ///
    /// `fetch` and `open` are the other verbs of the family of `read` (the
    /// user, 2026-12-08). Extras does not have the shared verb families yet,
    /// and its default table sends `fetch` to `get`. Thus this table states
    /// the family for the web only. The verbs go from this table when the
    /// verb families land in Extras (card 01M9ASBK7K1RZQZV4GG7J3EJSH).
    static let web = NounAliasTable(singular: noun, plural: noun, verbs: [readVerb: ["fetch", "open"], searchVerb: [SearchNames.findVerb]])

    /// The row of the verb `read` in the synonyms of the `tools.*` preamble:
    /// `tools.web.fetch(...)` and `tools.web.open(...)` run
    /// `tools.web.read(...)`, the family of ``web``.
    static let verbSynonyms = VerbSynonyms.rows(
        group: noun, table: web, toolVerbs: [(readVerb, readVerb), (searchVerb, searchVerb)], binds: true)
}
