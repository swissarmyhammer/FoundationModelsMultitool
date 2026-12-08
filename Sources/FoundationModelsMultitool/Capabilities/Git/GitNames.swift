// `GitNames` — the alias table of the noun of `tools.git` and of the `git`
// GraphQL endpoint (TestudoApp D250): the other names of the parameters of
// its verbs and of the arguments of its fields.

import FoundationModelsExtras

/// The names and the aliases of the noun `commit`, whose verbs are in the
/// group `git`.
///
/// These read the table:
///
/// - The sandbox: ``ToolInvoker`` renames the arguments of each verb of
///   `tools.git` with it.
/// - ``GitGraph`` takes the aliases of the arguments of its fields.
enum GitNames {
    /// The table of the noun `commit`.
    ///
    /// The verbs name a commit `ref`, and `git.blame` names it `rev`. Each of
    /// the two names is an alias of the other one. An alias that is the name
    /// of another parameter of a verb is no alias of that verb.
    static let commit: NounAliasTable = {
        var table = NounAliasTable(
            singular: "commit", plural: "commits",
            parameters: [
                // The git verbs take the names of a path of the files, in the
                // same order (the evidence is at ``FileNames/pathAliases``).
                "path": FileNames.pathAliases,
                // django__django-14999: `git.show({ sha })`.
                "ref": ["sha", "commit", "rev", "revision"],
                "rev": ["sha", "commit", "ref", "revision"],
            ])
        // The parameter aliases reach the arguments of a root field of the
        // table only, thus each root field of ``GitGraph`` with a `ref` or a
        // `path` is in the table, with no alias of its own name.
        table.rootFields = ["Query": Dictionary(uniqueKeysWithValues: graphFieldsWithParameters.map { ($0, []) })]
        return table
    }()

    /// The root fields of ``GitGraph`` that take a `ref` or a `path`.
    private static let graphFieldsWithParameters = ["commit", "commits", "blame"]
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
