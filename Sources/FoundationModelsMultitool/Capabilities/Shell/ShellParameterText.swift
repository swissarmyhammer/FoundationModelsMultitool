// `ShellParameterText` — the texts of the parameters of the shell, which the
// verbs of `tools.shell` and the operations of the `shell` tool share.
//
// A verb and an operation that take the same parameter read the same text
// here, thus the two surfaces tell the model the same rule.

/// The `@Guide` texts of the parameters of the shell verbs (`Execute`,
/// `GetLines`, `GrepHistory`) and of the operations of ``ShellTool``.
enum ShellParameterText {
    /// The command line that goes to `sh -c`.
    static let command = "The shell command to run."

    /// The time limit of a command, in seconds.
    static let timeout = "Seconds before the command and every process it started are killed. Omit it for no limit."

    /// The directory a command runs in.
    static let workingDirectory =
        "The directory the command runs in. Omit it to run in the session's working "
        + "directory; a relative path resolves against that directory."

    /// The extra environment variables of a command.
    static let environment =
        "Extra environment variables, as a JSON object of string values — for example "
        + "'{\"KEY\":\"value\"}'. They stand on top of the environment this process holds. "
        + "Omit it to add none."

    /// The commandID of `read shell`: the identifier that `run shell` gave.
    static let readCommandID =
        "The commandID of the command whose output to read — the identifier run shell answered with."

    /// The first line number of a read.
    static let start = "The first line number to read. Omit it to read from the first line."

    /// The last line number of a read.
    static let end = "The last line number to read. Omit it to read to the last line."

    /// The pattern of a search.
    static let pattern =
        "The regular expression to match against the captured output. With literal true it is "
        + "matched as exact text instead, thus no escaping is needed."

    /// The switch of a search for exact text.
    static let literal =
        "Match the pattern as exact text instead of as a regular expression. Omit it for a "
        + "regular expression."

    /// The command that a search searches inside.
    static let searchCommandID =
        "The completion token of one command to search inside. Omit it to search every "
        + "command of this session."

    /// The cap on the matches of a search.
    static let limit = "The most matches to answer with. Omit it for the default cap."
}
