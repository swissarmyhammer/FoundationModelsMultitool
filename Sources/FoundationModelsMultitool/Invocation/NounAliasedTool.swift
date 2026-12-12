// `NounAliasedTool` — a tool whose arguments take the parameter aliases of
// the alias table of its noun (TestudoApp D250).

import FoundationModels
import FoundationModelsExtras

/// A tool whose arguments take the aliases of the parameters of the alias
/// table of its noun.
///
/// ``ToolInvoker`` reads each spelling of a parameter with
/// `ParameterReader.read(_:for:)` of Extras. The aliases come from
/// `OperationResolver.argumentRenames(verb:parameters:declaredAliases:in:)`:
/// the declared aliases of the tool, then the `parameters` of the table, then
/// the `operationParameters` of the verb of the tool. A tool with no table
/// (a tool of the host, a tool of an MCP server) takes the shared names
/// (``SharedArgumentNames``), and another case or separator of a name of its
/// schema.
///
/// For example, `file` is the `path` of a verb of `tools.files`, and `cwd`
/// is the `workingDirectory` of `tools.shell.run`.
protocol NounAliasedTool: Tool {
    /// The alias table of the noun of the tool.
    var aliasTable: NounAliasTable { get }

    /// The canonical verb of the tool in the table. It selects the aliases
    /// of `operationParameters`.
    var aliasVerb: String { get }

    /// The aliases that only this tool takes, by the name of the parameter.
    /// The default has none.
    var declaredArgumentAliases: [String: [String]] { get }

    /// The parameters whose aliases a call does not take, with the
    /// parameters that the call gives. The default has none.
    ///
    /// - Parameter names: The parameters that the call gives, by their name
    ///   in any case or separator, or by an alias of one parameter.
    /// - Returns: The parameters.
    func parametersWithNoAlias(besides names: Set<String>) -> Set<String>

    /// The parameters whose empty text is a value, for example the content of
    /// an empty file. For them, only null is no value. The default has none.
    var parametersThatAcceptEmptyText: Set<String> { get }
}

extension NounAliasedTool {
    /// No alias of the tool alone.
    var declaredArgumentAliases: [String: [String]] { [:] }

    /// An empty text is no value of any parameter.
    var parametersThatAcceptEmptyText: Set<String> { [] }

    /// Each parameter takes its aliases in each call.
    ///
    /// - Parameter names: The arguments that the call gives.
    /// - Returns: No parameter.
    func parametersWithNoAlias(besides names: Set<String>) -> Set<String> { [] }
}

/// A tool with operations that gives the alias table of each of its nouns,
/// so that each verb of code mode (``OperationVerbTool``) renames its
/// arguments with the table of the noun of its operation.
protocol AliasTableOwning {
    /// The alias table of each noun of the tool.
    var aliasTables: [NounAliasTable] { get }
}
