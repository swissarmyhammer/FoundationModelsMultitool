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

    /// The other names that a call can use, with the arguments that the call
    /// gives by a name that each tool takes. The default is each name of
    /// ``argumentAliases``.
    ///
    /// - Parameter names: The arguments, by the name in the schema.
    /// - Returns: The other names of each argument.
    func argumentAliases(besides names: Set<String>) -> [String: Set<String>]
}

extension ArgumentAliasing {
    /// Gives each name of ``argumentAliases``, for each call.
    ///
    /// - Parameter names: The arguments that the call gives.
    /// - Returns: The other names of each argument.
    func argumentAliases(besides names: Set<String>) -> [String: Set<String>] {
        argumentAliases
    }
}
