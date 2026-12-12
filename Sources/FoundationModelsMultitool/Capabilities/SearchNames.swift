// `SearchNames` — the names of a search that each noun of the package shares.

/// The verb of a search, and its one universal alias.
///
/// The user decided (card ^jdxgekt, 2026-12-12, "find = search everywhere"): `find` means one thing on each noun. It
/// is an alias of `search`, so `find sessions`, `find files`, `find shell`, `find web` and `find mcpServers` are
/// `search <noun>`, and `tools.<noun>.find` is `tools.<noun>.search` in code mode. A noun with no search has no
/// `find`. On the files, `find` is the search of the files, by name or by text, and `glob` keeps its own name.
///
/// The catalog table of Extras (`NounAliasTable.makeCatalog`) has `find` already, thus the nouns of the catalog
/// (`files`, `sessions`, `mcpServers`) read it from there. The tables that are not of the catalog (`shell`, `web`)
/// state it with ``findVerb``. A GraphQL document takes the name of the field alone: `findSessions` is no field.
enum SearchNames {
    /// The verb of a search.
    static let verb = "search"

    /// The alias of ``verb`` on each noun that has a search.
    static let findVerb = "find"
}
