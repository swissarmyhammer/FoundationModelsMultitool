// `ShellNames` — the alias table of the noun of `tools.shell` (TestudoApp
// D250): the other names of its verbs and of their parameters.

import FoundationModelsExtras

/// The names and the aliases of the noun `command`, whose verbs are in the
/// group `shell`.
///
/// Only the sandbox reads this table: ``VerbSynonyms`` takes the other names
/// of the verbs of `tools.shell` from it, and ``ToolInvoker`` renames the
/// arguments of each verb with it. The shell has no GraphQL endpoint, so no
/// `GraphQLNameRules` reads it.
enum ShellNames {
    /// The group of the verbs in `tools`.
    static let group = ShellCapability.nounName

    /// The verb that runs a command.
    static let executeVerb = "execute"

    /// The names of a command to run that each tool took before the alias
    /// tables. No run names these. `tools.shell.execute` and the `command` of
    /// an MCP server read this list.
    static let commandAliases = ["cmd", "script", "commandline"]

    /// The table of the noun `command`.
    ///
    /// The evidence of the verbs: the SWE-bench run of 2026-10-05 called
    /// `run` for `shell.execute`, and run bench24-1023b, django__django-14915
    /// (seq 21437), called `tools.shell.run(...)`. The other names are the
    /// same intent in the words of a shell.
    ///
    /// `command` is the noun, and it is a verb alias of `execute` too:
    /// `tools.shell.command(...)` ran the command before the table, and the
    /// shell has no other verb of the noun, so the name has one meaning in
    /// the group. `fieldAliases` gives no `commandCommand`, and the shell has
    /// no endpoint field.
    static let command = NounAliasTable(
        singular: "command", plural: "commands",
        verbs: [executeVerb: ["run", "exec", "runCommand", "command", "sh", "bash"]],
        parameters: [
            "command": commandAliases,
            // django__django-14534: `shell.execute({ command, cwd: "." })`.
            "workingDirectory": ["cwd", "dir", "directory", "workdir", "workingdir", "cd"],
            // `shell.grepHistory` takes the names of the pattern of
            // `files.grep`.
            "pattern": FileNames.patternAliases,
        ])

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.shell`.
    static let verbSynonyms = VerbSynonyms.rows(
        group: group, table: command, toolVerbs: [(executeVerb, executeVerb)], binds: true)
}

/// A verb of `tools.shell`: its parameters take the aliases of
/// ``ShellNames/command``.
protocol ShellVerb: NounAliasedTool {}

extension ShellVerb {
    /// The table of the noun `command`.
    var aliasTable: NounAliasTable {
        ShellNames.command
    }

    /// The name of the verb: the table has no alias of one verb only.
    var aliasVerb: String {
        name
    }
}

extension Execute: ShellVerb {}
extension GetLines: ShellVerb {}
extension GrepHistory: ShellVerb {}
