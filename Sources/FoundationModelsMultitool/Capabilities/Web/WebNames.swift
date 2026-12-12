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
    /// `find` is the alias of `search` (``SearchNames``). The verb family of
    /// `read`, with `fetch` and `open`, is no alias here: it is `VerbFamilies`
    /// of Extras (the user, 2026-12-08), which the resolver of ``WebTool`` and
    /// ``VerbSynonyms`` read.
    static let web = NounAliasTable(
        singular: noun, plural: noun, verbs: [searchVerb: [SearchNames.findVerb]])

    /// The rows of the verbs of the `tools.*` preamble: `tools.web.find(...)`
    /// runs `tools.web.search(...)`, and the family of `read` (`fetch` and
    /// `open`) runs `tools.web.read(...)`.
    static let verbSynonyms = VerbSynonyms.rows(
        group: noun, table: web, toolVerbs: [(readVerb, readVerb), (searchVerb, searchVerb)], binds: true)
}
