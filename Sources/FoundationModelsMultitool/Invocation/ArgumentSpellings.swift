// `ArgumentSpellings` — the spellings of each parameter of one tool in one
// call, for the one reader of Extras, `ParameterReader.read(_:for:)`
// (TestudoApp D250, card ^cwftyje).

import FoundationModels
import FoundationModelsExtras
import Operations

/// The spellings of the parameters of one tool in one call: the name of each
/// parameter, and the aliases that
/// `OperationResolver.argumentRenames(verb:parameters:declaredAliases:in:)`
/// gives it. An alias of two parameters stands for none.
///
/// ``ToolInvoker/renamingArguments(_:for:)`` reads it. A tool with no alias
/// table (``NounAliasedTool``), a tool of the host or of an MCP server, takes
/// the shared names (``SharedArgumentNames``).
enum ArgumentSpellings {
    /// The spellings of each parameter of a tool.
    ///
    /// - Parameters:
    ///   - tool: The tool that the call goes to.
    ///   - parameters: The names of the parameters, from the schema of the
    ///     tool.
    ///   - keys: The names that the call gives.
    /// - Returns: One value for each parameter.
    static func of(_ tool: any Tool, parameters: [String], keys: Set<String>) -> [ParameterSpellings] {
        guard let aliased = tool as? any NounAliasedTool else {
            return SharedArgumentNames.spellings(ofTool: tool.name, parameters: parameters)
        }
        let allRenames = renames(of: parameters, for: aliased)
        let named = parametersNamed(by: keys, among: parameters, renames: allRenames)
        let excluded = aliased.parametersWithNoAlias(besides: named)
        let accepted =
            excluded.isEmpty ? allRenames : renames(of: parameters.filter { !excluded.contains($0) }, for: aliased)
        let aliases = Dictionary(grouping: accepted.renames.keys.sorted()) { accepted.renames[$0] ?? "" }
        let emptyTexts = aliased.parametersThatAcceptEmptyText
        return parameters.map { parameter in
            ParameterSpellings(
                name: parameter, aliases: aliases[parameter] ?? [], acceptsEmptyText: emptyTexts.contains(parameter))
        }
    }

    /// The notes about the names that a call gives and that two parameters of
    /// a tool of no noun claim. Such a name names none of them, and the call
    /// keeps it as it wrote it. A tool of a noun has no note: its table has
    /// no such name to report.
    ///
    /// - Parameters:
    ///   - tool: The tool that the call goes to.
    ///   - spellings: The spellings of the parameters of the tool (``of(_:parameters:keys:)``).
    ///   - keys: The names that the call gives.
    /// - Returns: One note for each such name that the call gives.
    static func notesOnRepeatedNames(
        of tool: any Tool, spellings: [ParameterSpellings], keys: Set<String>
    ) -> [String] {
        guard !(tool is any NounAliasedTool) else { return [] }
        let forms = Set(keys.map(OperationKeys.normalized))
        return ArgumentAliasTable.repeatedAliases(among: spellings)
            .filter { forms.contains(OperationKeys.normalized($0.alias)) }
            .map { conflict in
                "\"\(conflict.alias)\" names each of \(conflict.parameters.joined(separator: ", ")), "
                    + "thus it names none of them, and stays as the call wrote it."
            }
    }

    /// The renames of the aliases of some parameters of a tool.
    ///
    /// - Parameters:
    ///   - parameters: The parameters.
    ///   - tool: The tool.
    /// - Returns: The renames and the conflicts.
    private static func renames(of parameters: [String], for tool: any NounAliasedTool) -> ArgumentRenames {
        OperationResolver().argumentRenames(
            verb: tool.aliasVerb, parameters: parameters, declaredAliases: tool.declaredArgumentAliases,
            in: tool.aliasTable)
    }

    /// The parameters that the names of a call give: by the name of the
    /// parameter in any case or separator, or by an alias of one parameter.
    /// For example, `oldText` gives `find` in `files.edit`.
    ///
    /// - Parameters:
    ///   - keys: The names that the call gives.
    ///   - parameters: The names of the parameters.
    ///   - renames: The renames of the aliases of each parameter.
    /// - Returns: The parameters.
    private static func parametersNamed(
        by keys: Set<String>, among parameters: [String], renames: ArgumentRenames
    ) -> Set<String> {
        let forms = Set(keys.map(OperationKeys.normalized))
        let byName = parameters.filter { forms.contains(OperationKeys.normalized($0)) }
        let byAlias = renames.renames.filter { forms.contains(OperationKeys.normalized($0.key)) }.map(\.value)
        return Set(byName + byAlias)
    }
}

extension ParameterReading {
    /// The fields of the call after the read: each parameter under its name,
    /// and each field that spells no parameter.
    var merged: [String: GeneratedContent] {
        parameters.merging(others) { parameter, _ in parameter }
    }
}
