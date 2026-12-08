// `ArgumentAliases` — the names that one call of one tool can give for each
// parameter of the tool, from the alias table of its noun (TestudoApp D250).

import FoundationModels
import FoundationModelsExtras
import Operations

/// The names that one call of one tool can give for each parameter: another
/// case or separator of the name, and the aliases of
/// `OperationResolver.argumentRenames(verb:parameters:declaredAliases:in:)`.
///
/// ``ToolInvoker/renamingArguments(_:for:)`` reads it.
struct ArgumentAliases {
    /// One name of a call that stands for one parameter.
    struct Claim {
        /// The name, as the call gives it.
        let key: String

        /// The parameter that the name stands for.
        let parameter: String

        /// The order of the name among the names of the parameter: a smaller
        /// rank wins when two names of one call stand for one parameter.
        let rank: Int
    }

    /// The rank of a name that is a parameter in another case or separator:
    /// it comes before each alias.
    private static let sameNameRank = 0

    /// The rank of the first alias of a parameter: the place after
    /// ``sameNameRank``.
    private static let firstAliasRank = sameNameRank + 1

    /// The parameter of each alias that names one parameter, by the form of
    /// `OperationKeys.normalized`.
    private let parameterOfAlias: [String: String]

    /// The parameters of each alias that names two or more parameters, by
    /// the form of `OperationKeys.normalized`.
    private let parametersOfConflict: [String: [String]]

    /// The rank of each alias of each parameter, by the parameter and then by
    /// the form of `OperationKeys.normalized`: its place in the declared
    /// aliases of the tool, then in the `parameters` of the table, then in
    /// the `operationParameters` of the verb, after ``sameNameRank``.
    private let ranks: [String: [String: Int]]

    /// The parameters of the tool, by the form of `OperationKeys.normalized`.
    private let parameterOfName: [String: String]

    /// Makes the aliases of one call.
    ///
    /// - Parameters:
    ///   - tool: The tool that the call goes to.
    ///   - parameters: The names of the parameters, from the schema of the
    ///     tool.
    ///   - keys: The names that the call gives.
    init(tool: any Tool, parameters: [String], keys: Set<String>) {
        parameterOfName = Dictionary(parameters.map { (OperationKeys.normalized($0), $0) }) { first, _ in first }
        guard let aliased = tool as? any NounAliasedTool else {
            parameterOfAlias = [:]
            parametersOfConflict = [:]
            ranks = [:]
            return
        }
        let allRenames = Self.renames(of: parameters, for: aliased)
        let named = Self.parametersNamed(by: keys, among: parameters, renames: allRenames)
        let excluded = aliased.parametersWithNoAlias(besides: named)
        let aliasedParameters = parameters.filter { !excluded.contains($0) }
        let renames = excluded.isEmpty ? allRenames : Self.renames(of: aliasedParameters, for: aliased)
        parameterOfAlias = Dictionary(renames.renames.map { (OperationKeys.normalized($0.key), $0.value) }) {
            first, _ in first
        }
        parametersOfConflict = Dictionary(
            renames.conflicts.map { (OperationKeys.normalized($0.alias), $0.parameters) }
        ) { first, _ in first }
        ranks = Dictionary(
            uniqueKeysWithValues: aliasedParameters.map { parameter in
                (parameter, Self.ranks(of: parameter, for: aliased))
            })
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

    /// The rank of each alias of one parameter.
    ///
    /// - Parameters:
    ///   - parameter: The parameter.
    ///   - tool: The tool.
    /// - Returns: The rank of each alias, by the form of
    ///   `OperationKeys.normalized`. The first place of a form wins.
    private static func ranks(of parameter: String, for tool: any NounAliasedTool) -> [String: Int] {
        let table = tool.aliasTable
        let aliases =
            (tool.declaredArgumentAliases[parameter] ?? []) + (table.parameters[parameter] ?? [])
            + (table.operationParameters[tool.aliasVerb]?[parameter] ?? [])
        let forms = aliases.enumerated().map { index, alias in
            (OperationKeys.normalized(alias), firstAliasRank + index)
        }
        return Dictionary(forms) { first, _ in first }
    }

    /// The parameter that a name of the call stands for alone, among the
    /// parameters that the call does not give: the same name in another case
    /// or separator, or an alias of one parameter.
    ///
    /// - Parameters:
    ///   - key: The name, which the schema does not have.
    ///   - absent: The parameters that the call does not give.
    /// - Returns: The claim, or `nil` when the name stands for no absent
    ///   parameter alone.
    func claim(of key: String, among absent: Set<String>) -> Claim? {
        let form = OperationKeys.normalized(key)
        if let parameter = parameterOfName[form] {
            return absent.contains(parameter) ? Claim(key: key, parameter: parameter, rank: Self.sameNameRank) : nil
        }
        guard let parameter = parameterOfAlias[form], absent.contains(parameter) else {
            return nil
        }
        return claim(of: key, as: parameter, form: form)
    }

    /// The parameter that a name of the call stands for when the name is an
    /// alias of two or more parameters: the one of them that the call does
    /// not give and that no other name of the call claims.
    ///
    /// - Parameters:
    ///   - key: The name, which the schema does not have.
    ///   - absent: The parameters that no name of the call gives or claims.
    /// - Returns: The claim, or `nil` when the name is no such alias, or none
    ///   of its parameters is absent.
    /// - Throws: `ToolInvokerError` when two or more of its parameters are
    ///   absent.
    func ambiguousClaim(of key: String, among absent: Set<String>) throws -> Claim? {
        let form = OperationKeys.normalized(key)
        let candidates = (parametersOfConflict[form] ?? []).filter(absent.contains)
        guard candidates.count > 1 else {
            return candidates.first.map { claim(of: key, as: $0, form: form) }
        }
        throw ToolInvokerError(
            kind: .invalidArguments, field: key, message: Self.ambiguityMessage(of: key, parameters: candidates))
    }

    /// The claim of a name for one parameter, with the rank of the alias.
    ///
    /// - Parameters:
    ///   - key: The name.
    ///   - parameter: The parameter.
    ///   - form: The name in the form of `OperationKeys.normalized`.
    /// - Returns: The claim.
    private func claim(of key: String, as parameter: String, form: String) -> Claim {
        Claim(key: key, parameter: parameter, rank: ranks[parameter]?[form] ?? Int.max)
    }

    /// The corrective of a name that is an alias of two or more parameters,
    /// for example "dir can mean path or workingDirectory; give one of them."
    ///
    /// - Parameters:
    ///   - key: The name, as the call gives it.
    ///   - parameters: The parameters, sorted.
    /// - Returns: The corrective.
    static func ambiguityMessage(of key: String, parameters: [String]) -> String {
        let named = parameters.dropLast().joined(separator: ", ") + " or " + (parameters.last ?? "")
        return "\(key) can mean \(named); give one of them."
    }
}
