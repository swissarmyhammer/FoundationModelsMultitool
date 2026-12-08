// `GitNames` — the alias table of the noun of `tools.git` (TestudoApp D250):
// the other names of the parameters of its verbs.

import FoundationModelsExtras

/// The names and the aliases of the noun `commit`, whose verbs are in the
/// group `git`.
///
/// Only the sandbox reads this table: ``ToolInvoker`` renames the arguments
/// of each verb of `tools.git` with it.
enum GitNames {
    /// The table of the noun `commit`.
    ///
    /// The verbs name a commit `ref`, and `git.blame` names it `rev`. Each of
    /// the two names is an alias of the other one. An alias that is the name
    /// of another parameter of a verb is no alias of that verb.
    static let commit = NounAliasTable(
        singular: "commit", plural: "commits",
        parameters: [
            // SWE-bench run bench24-1023: the model called
            // `tools.files.read({ file: "…" })` and got "missing its required
            // argument \"path\"". The git verbs take the same names of a path.
            "path": ["file", "filepath", "filename", "dir", "directory", "folder", "dirpath", "pathname"],
            // django__django-14999: `git.show({ sha })`.
            "ref": ["sha", "commit", "rev", "revision"],
            "rev": ["sha", "commit", "ref", "revision"],
        ])
}

/// A verb of `tools.git`: its parameters take the aliases of
/// ``GitNames/commit``.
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
extension Show: GitVerb {}
extension Log: GitVerb {}
extension Commit: GitVerb {}
extension Status: GitVerb {}
extension Branches: GitVerb {}
extension Changes: GitVerb {}
extension Diff: GitVerb {}
