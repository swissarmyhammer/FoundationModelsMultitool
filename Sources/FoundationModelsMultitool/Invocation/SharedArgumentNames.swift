// `SharedArgumentNames` — the argument names that the noun tables share, as
// the one `ArgumentAliasTable` of the tools that have no noun table: the
// tools of the host, and the tools of a connected MCP server (card ^hty67g9).

import FoundationModelsExtras
import Operations

/// The shared argument names of the alias tables of the nouns, for a tool that
/// has no table of a noun.
///
/// A name is shared when more than one noun table gives it: the names of a
/// path (`file`, `filePath`, `dir`: the tables of the files, of git and of the
/// export of a session), the names of a folder that a command runs in
/// (`cwd`: the shell), and the names of a pattern (the search of the files
/// and of the shell). The lists are the lists of ``FileNames`` and
/// ``ShellNames``, so no name is written twice.
///
/// The table is under the name of every tool (`ArgumentAliasTable.everyTool`).
/// A table never takes a name that a tool declares: a tool that declares
/// `file` keeps it.
enum SharedArgumentNames {
    /// The table of the shared names. It is made one time.
    static let table = ArgumentAliasTable([
        ArgumentAliasTable.everyTool: [
            FileNames.key: FileNames.pathAliases,
            ShellNames.workingDirectoryParameter: ShellNames.workingDirectoryAliases,
            FileNames.patternParameter: FileNames.patternAliases,
        ]
    ])

    /// The spellings of the parameters that a tool declares, with the shared
    /// names added to them.
    ///
    /// Only a parameter of the tool gets a name. The table lists a parameter
    /// that the tool does not declare too, and `merged(tool:declared:)` of
    /// Extras appends it after the declared ones. Such a parameter is
    /// dropped: a call must not give a tool a name that its schema does not
    /// have. So `dir` is the `path` of a tool that declares `path` and the
    /// `workingDirectory` of a tool that declares `workingDirectory`, and it
    /// is the name of neither parameter in a tool that declares both.
    ///
    /// - Parameters:
    ///   - tool: The name of the tool.
    ///   - parameters: The names of the parameters of the tool, from its
    ///     schema.
    /// - Returns: One value for each parameter, in the order of `parameters`.
    static func spellings(ofTool tool: String, parameters: [String]) -> [ParameterSpellings] {
        let declared = parameters.map { ParameterSpellings(name: $0) }
        return Array(table.merged(tool: tool, declared: declared).prefix(declared.count))
    }
}
