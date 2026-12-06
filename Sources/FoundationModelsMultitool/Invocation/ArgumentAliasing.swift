// `ArgumentAliasing` — a tool whose arguments have names that only this tool
// takes.

import FoundationModels

/// A tool that takes other names for its arguments, beside the names that each
/// tool takes (``ToolInvoker/argumentSynonyms``).
///
/// For example, `id` is the `path` of a file in `tools.files`, and it is not a
/// path in a tool of the host.
protocol ArgumentAliasing: Tool {
    /// The other names of each argument, by the name in the schema. Each other
    /// name is in lowercase, with no `_` or `-`.
    var argumentAliases: [String: Set<String>] { get }
}
