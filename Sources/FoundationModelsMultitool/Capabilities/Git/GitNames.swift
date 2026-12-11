// `GitNames` — the alias table of the noun of `tools.git` (TestudoApp D250):
// the other names of the parameters of its verbs. The `git` GraphQL endpoint
// reads no alias: GraphQL is strict (Extras SHARED-SURFACES, "GraphQL is
// strict").

import FoundationModelsExtras

/// The names and the aliases of the noun `commit`, whose verbs are in the
/// group `git`.
///
/// The sandbox reads the table: ``ToolInvoker`` renames the arguments of each
/// verb of `tools.git` with it.
enum GitNames {
    /// The table of the noun `commit`.
    ///
    /// The verbs name a commit `ref`, and `git.blame` names it `rev`. Each of
    /// the two names is an alias of the other one. An alias that is the name
    /// of another parameter of a verb is no alias of that verb. An alias of two
    /// parameters of a verb stands for none; `sha`, `commit` and `revision`
    /// are in the two lists, and they name one parameter because no verb has
    /// `ref` and `rev` (`ParameterSpellingTableTests`).
    static let commit = NounAliasTable(
        singular: "commit", plural: "commits",
        parameters: [
            // The git verbs take the names of a path of the files, in the
            // same order (the evidence is at ``FileNames/pathAliases``).
            "path": FileNames.pathAliases,
            // django__django-14999: `git.show({ sha })`.
            "ref": ["sha", "commit", "rev", "revision"],
            "rev": ["sha", "commit", "ref", "revision"],
        ])
}

/// An engine of the `git` GraphQL group. No registry of the package mounts
/// it; a caller that mounts it as a tool (a test) gets the aliases of
/// ``GitNames/commit`` for its parameters.
protocol GitVerb: NounAliasedTool {}

extension GitVerb {
    /// The table of the noun `commit`.
    var aliasTable: NounAliasTable {
        GitNames.commit
    }

    /// The name of the verb: the table has no alias of one verb only.
    var aliasVerb: String {
        name
    }
}

extension Blame: GitVerb {}
extension Log: GitVerb {}
extension Commit: GitVerb {}
extension Branches: GitVerb {}
extension Changes: GitVerb {}
extension Diff: GitVerb {
    /// An empty text is one side of an inline diff: all lines of the other
    /// side are added or removed.
    var parametersThatAcceptEmptyText: Set<String> {
        ["leftText", "rightText"]
    }
}
