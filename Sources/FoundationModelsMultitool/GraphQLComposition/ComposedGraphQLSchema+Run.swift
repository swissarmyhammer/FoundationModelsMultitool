// The run of a document on the composed schema (M3 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", parts 5 and 7; the half of
// Multitool, section 2).
//
// - The forgiving name rewrite runs on the composed schema, with the names of
//   the groups (`GraphQLNameRules.groups`), so a field of a group gets the
//   word order and the verbs of a root field.
// - Introspection runs on the composed schema only.
// - Each group selection runs as ONE package document. In a mutation, the
//   root fields of the composed document run in series, and the fields of one
//   package document run in series too, so the writes of distinct response
//   keys run in the order of the document. Two selections with ONE response
//   key merge into one field, as GraphQL merges them, and so into one
//   package document.
// - A feed `<group>Changed` or `<group><Feed>` runs as ONE package
//   subscription, whose one root field has the name of the composed field.

import FoundationModelsExtras
import GraphQL

extension ComposedGraphQLSchema {
    /// The rules of the forgiving name rewrite of the composed schema: the general verbs, the names of the groups,
    /// so that each field of a group gets the position `NamePosition.groupField`, and the aliases of each field of a
    /// group (`GraphQLCatalogGroup.fieldAliases`) in a selection on its group type, so that `delete` finds `trash`.
    /// An exact name wins over an alias, and an alias of two fields is a tie.
    public var nameRules: GraphQLNameRules {
        let groupTypes = groups.flatMap { group in
            [OperationType.query, .mutation].compactMap { operation in
                group.typeName(of: operation).map { typeName in
                    let fields = group.packageFields(of: operation)
                    return (typeName, group.fieldAliases.filter { field, _ in fields[field] != nil })
                }
            }
        }
        return GraphQLNameRules(
            aliases: GraphQLAliasTable(byType: Dictionary(groupTypes) { first, _ in first }),
            groups: Set(groups.map(\.name)))
    }

    /// Runs one query or mutation document on the composed schema.
    ///
    /// The response follows the GraphQL specification, as the response of a package endpoint does. Each error of a
    /// package has its path under its group, and keeps its `extensions`. The rewrites of the name rewrite come
    /// first in `extensions.rewrites`, then the rewrites of each package, with the response key of the group at the
    /// start of each path. The warnings of the name rewrite come first in `extensions.warnings`, then the warnings of
    /// each package, each message after "In the group `<group>`: ". Each other `extensions` key of a package is
    /// under `extensions.groups.<response key>.<key>`, with the response key of its group selection.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. Each package
    ///     document runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of each group gets it.
    ///   - formatting: The formatting of the JSON text, for example `.sortedKeys`. Slashes are never escaped.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
    public func execute(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> String {
        let refusal = { (errors: [GraphQLError], rewrites: [NameRewrite], warnings: [ResponseWarning]) in
            try GraphQLResponse(result: GraphQLResult(errors: errors), rewrites: rewrites, warnings: warnings)
                .json(formattedWith: formatting)
        }
        let rewritten: RewrittenDocument
        do {
            rewritten = try DocumentRewriter(for: schema, rules: nameRules)
                .rewrittenDocument(from: query, variables: variables, operationName: operationName)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()], [], [])
        }
        guard rewritten.ties.isEmpty else {
            return try refusal(
                rewritten.codedCallerResult(from: GraphQLResult(errors: rewritten.ties)).errors, rewritten.rewrites,
                rewritten.warnings)
        }
        let run: GroupRunContext
        let engineResult: GraphQLResult
        do {
            run = GroupRunContext(
                viewer: viewer, session: session,
                typenameAlias: PackageDocument.typenameAlias(avoidingKeysOf: try parse(source: rewritten.text)))
            engineResult = try await graphql(
                schema: schema, request: rewritten.text, rootValue: run, context: run,
                variableValues: rewritten.variables, operationName: operationName)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()], rewritten.rewrites, rewritten.warnings)
        }
        let collected = run.collected(inOrderOf: engineResult.data?.dictionary.map { data in Array(data.keys) } ?? [])
        let result = rewritten.codedCallerResult(
            from: GraphQLResult(
                data: engineResult.data,
                errors: engineResult.errors.filter { error in !Self.isRepeat(error, of: collected.errors) }))
        return try GraphQLResponse(
            result: GraphQLResult(data: result.data, errors: collected.errors + result.errors),
            rewrites: rewritten.rewrites + collected.rewrites, warnings: rewritten.warnings + collected.warnings,
            extensions: PackageResponse.groupsExtension(of: collected.extensions)
        ).json(formattedWith: formatting)
    }

    /// Tells if an error of the composed run only repeats the errors of a package: the error of a group whose
    /// package gave no `data`, when the package response has errors under the group.
    ///
    /// - Parameters:
    ///   - error: An error of the composed run.
    ///   - packageErrors: The errors of the packages, with their paths in the composed response.
    /// - Returns: `true` when the composed response gives the package errors in place of the error.
    private static func isRepeat(_ error: GraphQLError, of packageErrors: [GraphQLError]) -> Bool {
        guard let missing = error.originalError as? GroupDataMissing else {
            return false
        }
        return packageErrors.contains { packageError in
            packageError.path.elements.first == .key(missing.responseKey)
        }
    }
}
