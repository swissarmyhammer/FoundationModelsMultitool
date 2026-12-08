// `WebNames` — the alias table of the `web` operation tool (TestudoApp D250):
// the other names of its verbs.

import FoundationModelsExtras

/// The names and the aliases of the noun `web`.
///
/// The resolver of ``WebTool`` reads this table. The web has no GraphQL
/// group, so no `GraphQLNameRules` reads it.
enum WebNames {
    /// The noun of the web: the group of `tools.web` and the name of
    /// ``WebTool``.
    static let noun = "web"

    /// The verb of `read web`.
    static let readVerb = "read"

    /// The table of the noun `web`.
    ///
    /// `fetch` and `open` are the other verbs of the family of `read` (the
    /// user, 2026-12-08). Extras does not have the shared verb families yet,
    /// and its default table sends `fetch` to `get`. Thus this table states
    /// the family for the web only. The verbs go from this table when the
    /// verb families land in Extras (card 01M9ASBK7K1RZQZV4GG7J3EJSH).
    static let web = NounAliasTable(singular: noun, plural: noun, verbs: [readVerb: ["fetch", "open"]])
}
