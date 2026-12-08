// `ShellNames` — the alias table of the noun of `tools.shell` (TestudoApp
// D250): the other names of its verbs.

import FoundationModelsExtras

/// The names and the aliases of the noun `command`, whose verbs are in the
/// group `shell`.
enum ShellNames {
    /// The group of the verbs in `tools`.
    static let group = "shell"

    /// The verb that runs a command.
    static let executeVerb = "execute"

    /// The table of the noun `command`.
    ///
    /// The evidence: the SWE-bench run of 2026-10-05 called `run` for
    /// `shell.execute`, and run bench24-1023b, django__django-14915 (seq
    /// 21437), called `tools.shell.run(...)`. The other names are the same
    /// intent in the words of a shell.
    static let command = NounAliasTable(
        singular: "command", plural: "commands",
        verbs: [executeVerb: ["run", "exec", "runCommand", "command", "sh", "bash"]])

    /// The rows of ``VerbSynonyms`` for the verbs of `tools.shell`.
    static let verbSynonyms = VerbSynonyms.rows(
        group: group, table: command, toolVerbs: [(executeVerb, executeVerb)], binds: true)
}
