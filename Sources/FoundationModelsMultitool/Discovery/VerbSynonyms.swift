// `VerbSynonyms` — the other names a model uses for a verb of a
// package-owned capability, in one table that three readers share.
//
// The `tools.*` preamble binds a synonym as a hidden alias of its verb, thus
// `tools.files.search(...)` runs `tools.files.grep(...)` ("Postel's rule": be
// liberal in what you accept — SWE-bench run bench24-1023b). The
// unknown-tool hint reads the same table, by meaning, before it compares
// names, thus a synonym that is not bound still names the right verb. And the
// names are metadata of the catalog entry (`APISurface.Entry.searchMetadata`),
// thus the search of the catalog finds an entry by them.

import FoundationModelsExtras

/// One row: a real path, and the verb names a model uses for it.
struct VerbSynonym: Sendable {

    /// The catalog path that does the work, without its `tools.` prefix.
    let path: String

    /// The verb names a model calls for that work, as the alias table of the
    /// noun writes them. A reader compares them with `NameMatcher`, thus
    /// `listFiles`, `list_files` and `ListFiles` are one name.
    let verbs: Set<String>

    /// Whether the preamble binds the names as callable aliases.
    ///
    /// `false` for a verb whose guess must never run the work unasked: a
    /// rollback, which undoes other work of the session. A delete binds since
    /// SWE-bench run bench24-1023b (django__django-13933): it is bounded to
    /// one file, or to an empty directory, inside the root.
    let binds: Bool

    /// The names that call the verb only in its own group, in the form of
    /// ``verbs``: the verbs that each catalog noun has, for example `add` and
    /// `all`. With no group, or in another group, such a name does not tell
    /// which noun the model means.
    var groupVerbs: Set<String> = []

    /// The names of ``verbs`` that call the verb only as a whole name. Such a
    /// name is not a part of a made-up name: `files.searchMatchFiles` is a
    /// search, and not the `matchFiles` of the `files` endpoint.
    var wholeVerbs: Set<String> = []
}

/// The table of ``VerbSynonym`` rows.
///
/// Each row is one path of a capability this package owns, so the path and
/// the work it does are known here. A row answers only when its path is in
/// the surface.
///
/// The rows come from the alias table of each noun (`NounAliasTable`), the
/// tables that the tool and the GraphQL endpoint read too (TestudoApp D250
/// (b), D251): ``FileNames`` for `files`, ``ShellNames`` for `shell`,
/// ``SnapshotNames`` for `snapshots`, and ``SessionNames`` for `sessions`.
/// This type has no list of words of its own, except the rows of
/// `code_context`: see ``codeContextRows``.
enum VerbSynonyms {

    /// The rows, one for each path.
    static let rows: [VerbSynonym] =
        FileNames.verbSynonyms + ShellNames.verbSynonyms + SnapshotNames.verbSynonyms + codeContextRows
        + SessionNames.verbSynonyms

    /// The rows of the read verbs of the `code_context` group.
    ///
    /// The package FoundationModelsCodeContext owns these verbs, and it must
    /// give their alias table. Until it gives the table, the rows stay here as
    /// they are. bench24-1023b, django__django-14411:
    /// `tools.code_context.search({ query })` for `searchSymbol`. A name that
    /// a files row holds too (`search`, `find`, `grep`) answers in the group
    /// it is called in.
    static let codeContextRows = [
        VerbSynonym(
            path: "code_context.searchSymbol",
            verbs: ["search", "find", "lookup", "symbol", "findsymbol", "searchsymbols"], binds: true),
        VerbSynonym(
            path: "code_context.getDefinition",
            verbs: ["definition", "goto", "gotodefinition", "finddefinition", "def"], binds: true),
        VerbSynonym(
            path: "code_context.getReferences",
            verbs: ["references", "refs", "usages", "findreferences", "findusages"], binds: true),
        VerbSynonym(
            path: "code_context.getInboundCalls",
            verbs: ["callers", "whocalls", "incomingcalls", "inboundcalls"], binds: true),
        VerbSynonym(
            path: "code_context.listSymbol", verbs: ["symbols", "outline", "listsymbols", "filesymbols"], binds: true),
        VerbSynonym(path: "code_context.grepCode", verbs: ["grep"], binds: true),
        VerbSynonym(path: "code_context.getCallgraph", verbs: ["callgraph"], binds: true),
        VerbSynonym(path: "code_context.getBlastradius", verbs: ["blastradius", "impact"], binds: true),
    ]

    /// The rows of the verbs of one alias table: for each verb, the verb and
    /// its aliases call the path of the verb.
    ///
    /// - Parameters:
    ///   - group: The group of the verbs in `tools`, for example `shell`.
    ///   - table: The alias table of the noun.
    ///   - toolVerbs: Each verb of the table, with the name of its verb in
    ///     the group.
    ///   - binds: Whether the preamble binds the names (see
    ///     ``VerbSynonym/binds``).
    /// - Returns: One row for each verb that has a name other than its verb
    ///   in the group.
    static func rows(
        group: String, table: NounAliasTable, toolVerbs: [(verb: String, toolVerb: String)], binds: Bool
    ) -> [VerbSynonym] {
        toolVerbs.compactMap { verb, toolVerb in
            let names = Self.names([verb] + (table.verbs[verb] ?? []), without: [toolVerb])
            guard !names.isEmpty else {
                return nil
            }
            return VerbSynonym(path: "\(group).\(toolVerb)", verbs: names, binds: binds)
        }
    }

    /// The names that do not have the words of an excluded name, each one
    /// time.
    ///
    /// - Parameters:
    ///   - names: The names, in the order of a table.
    ///   - excluded: The names to take out.
    /// - Returns: The first spelling of each name with other words.
    static func names(_ names: [String], without excluded: [String]) -> Set<String> {
        var kept: [String] = []
        for name in names where !(excluded + kept).contains(where: { NameMatcher.hasSameWords($0, as: name) }) {
            kept.append(name)
        }
        return Set(kept)
    }

    /// The shortest name, in the form of ``normalized(_:)``, that a reader
    /// finds inside a made-up name: the contained-verb table of the preamble
    /// and the unknown-tool hint. Shorter names (`rm`, `del`) stand inside
    /// too many words: `files.modelRm` is no delete.
    static let containedVerbMinimumLength = 4

    /// `name` in the form of the `norm` function of the `tools` preamble:
    /// lowercase, with no `_` or `-`.
    ///
    /// The preamble looks up a name in its tables by this form, thus each key
    /// of a table of the preamble has it. The unknown-tool hint finds a name
    /// inside another name in this form too, and the search metadata gives
    /// each other name in it (``names(ofPath:)``). To compare two names, use
    /// `NameMatcher`.
    ///
    /// - Parameter name: a verb name as a model wrote it.
    /// - Returns: the name in the form of the preamble.
    static func normalized(_ name: String) -> String {
        String(name.lowercased().filter { $0 != "_" && $0 != "-" })
    }

    /// The row whose verbs hold `verb`, or `nil`.
    ///
    /// - Parameter verb: a verb name as a model wrote it.
    /// - Returns: the row, or `nil` when no row names the verb.
    static func row(for verb: String) -> VerbSynonym? {
        rows(for: verb).first
    }

    /// Each row whose verbs hold `verb`, in table order: one name can mean a
    /// verb in each of two groups (`search` is `files.grep` and
    /// `code_context.searchSymbol`).
    ///
    /// - Parameter verb: a verb name as a model wrote it.
    /// - Returns: the rows.
    static func rows(for verb: String) -> [VerbSynonym] {
        rows.filter { row in row.verbs.contains { NameMatcher.hasSameWords($0, as: verb) } }
    }

    /// The other names of the entry at `path`, for its search metadata.
    ///
    /// Each name is in the form of ``normalized(_:)``, one word, as before
    /// the alias tables: the tokenizer of the registry splits a camel-case
    /// name into its words (`readFile` gives `read` and `file`), and the
    /// ranking of the catalog search was measured with the names as one word
    /// (``APISurface/Entry/searchMetadata``).
    ///
    /// - Parameter path: the catalog path.
    /// - Returns: the names in alphabetical order, so that equal catalogs have
    ///   equal metadata. None when no row has the path.
    static func names(ofPath path: String) -> [String] {
        Set(rows.filter { $0.path == path }.flatMap(\.verbs).map(normalized)).sorted()
    }
}
