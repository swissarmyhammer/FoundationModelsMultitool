// `ShellNames` — the alias table of the noun of `tools.shell` (TestudoApp
// D250): the other names of its verbs and of their parameters.

import FoundationModelsExtras

/// The names and the aliases of the noun `command`, whose verbs are in the
/// group `shell`.
///
/// The sandbox reads the table ``command``: ``VerbSynonyms`` takes the other
/// names of the verbs of `tools.shell` from it, and ``ToolInvoker`` renames the
/// arguments of each verb with it. The resolver of ``ShellTool`` reads the
/// table ``shell``.
enum ShellNames {
    /// The group of the verbs in `tools`.
    static let group = ShellCapability.nounName

    /// The verb that runs a command.
    static let executeVerb = "execute"

    /// The names of a command to run that each tool took before the alias
    /// tables. No run names these. `tools.shell.run` and the `command` of
    /// an MCP server read this list.
    static let commandAliases = ["cmd", "script", "commandline"]

    /// The parameter of the folder that a command runs in.
    static let workingDirectoryParameter = "workingDirectory"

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
            workingDirectoryParameter: workingDirectoryAliases,
            // `search shell` takes the names of the pattern of `search files`.
            "pattern": FileNames.patternAliases,
        ])

    /// The names of the folder that a command runs in.
    static let workingDirectoryAliases = ["cwd", "dir", "directory", "workdir", "workingdir", "cd"]

    /// The verb of the operation of ``ShellTool`` that runs a command.
    static let runVerb = "run"

    /// The verb of the operation of ``ShellTool`` that reads stored output.
    static let readVerb = "read"

    /// The verb of the operation of ``ShellTool`` that searches stored output.
    static let searchVerb = "search"

    /// The other names of ``runVerb``: the names of `execute` in the words of
    /// a shell, which ``command`` lists, without ``runVerb`` itself. Thus each
    /// name that runs a command is also a row of ``VerbSynonyms``, and a made-up
    /// path with it gets the runner. The verb family of `run` (`start`, `run`
    /// and `use`, the user decision of 2026-12-08) is no alias here: it is
    /// `VerbFamilies` of Extras, which the resolver and ``VerbSynonyms`` read.
    static let runVerbAliases = [executeVerb] + (command.verbs[executeVerb] ?? []).filter { $0 != runVerb }

    /// The other name of ``readVerb``: the verb of `tools.shell` that reads
    /// stored output.
    static let readVerbAliases = ["getLines"]

    /// The other names of ``searchVerb``: the verb of `tools.shell` that
    /// searches stored output, and the universal alias of a search
    /// (``SearchNames/findVerb``).
    static let searchVerbAliases = ["grepHistory", SearchNames.findVerb]

    /// The noun `shell` in the plural.
    static let shellPlural = "shells"

    /// The table of the noun `shell`: the noun of the operations of
    /// ``ShellTool``.
    ///
    /// Each verb takes the names of the verb of `tools.shell` that does its
    /// work, and the noun takes `command`, the noun of the verbs of
    /// `tools.shell`. The parameters are the parameters of ``command``, thus
    /// the tool takes the same names as the verbs of `tools.shell`.
    static let shell = NounAliasTable(
        singular: group, plural: shellPlural,
        verbs: [runVerb: runVerbAliases, readVerb: readVerbAliases, searchVerb: searchVerbAliases],
        nouns: [command.singular], parameters: command.parameters)

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.shell`: the verbs
    /// of the `shell` noun tool, each with the aliases of its verb in
    /// ``shell``.
    static let verbSynonyms = VerbSynonyms.rows(
        group: group, table: shell,
        toolVerbs: [(runVerb, runVerb), (readVerb, readVerb), (searchVerb, searchVerb)], binds: true)
}

/// An engine of the `shell` noun tool. No registry of the package mounts it;
/// a caller that mounts it as a tool (a test) gets the aliases of
/// ``ShellNames/command`` for its parameters.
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
