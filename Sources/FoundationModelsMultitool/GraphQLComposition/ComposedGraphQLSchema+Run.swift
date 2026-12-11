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
// - All or nothing (M3b): a planning run writes the package document of each
//   group selection and runs no package. The gate pre-pass (`GroupPrePass`)
//   checks each one. Only when nothing denies does the delegating run send the
//   checked documents, and it does not run the gate again.

import FoundationModelsExtras
import GraphQL

extension ComposedGraphQLSchema {
    /// The rules of the forgiving name rewrite of the composed schema: the general verbs, the names of the groups,
    /// so that each field of a group gets the position `NamePosition.groupField`, and the verb aliases of each field
    /// of a group (``GraphQLCatalogGroup/fieldAliases``) in a selection on its group type, so that `delete` finds
    /// `trash`. An exact name wins over an alias, and an alias of two fields is a tie. The long form of a field
    /// (`forkSession` for `fork`) is another spelling of its name and no alias: it gets the unknown-name answer.
    public var nameRules: GraphQLNameRules {
        Self.nameRules(of: groups)
    }

    /// Gives the rules of the forgiving name rewrite of some groups (``nameRules``).
    ///
    /// - Parameter groups: The groups of the schema.
    /// - Returns: The rules.
    static func nameRules(of groups: [GraphQLCatalogGroup]) -> GraphQLNameRules {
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
    /// A run after ``close()`` gives one error with the code ``ComposedGraphQLEndpointClosed/closedCode``, and no
    /// group runs.
    ///
    /// A document or a variable value over a limit of the package (at most 15,000 tokens with the comments,
    /// selection sets at most 30 deep, values at most 10 deep) gets `DOCUMENT_LIMIT` before any parse, and no group
    /// runs.
    ///
    /// A call with no viewer, or with an `.external` viewer, that gives a secret value of an MCP server gets
    /// `SECRET_VALUE_REFUSED` first, and no group runs.
    ///
    /// A document whose response key has two meanings (``ResponseKeyConflict``) gets `GRAPHQL_VALIDATION_FAILED`,
    /// and no group runs and no check of the host sees it: the engine would run it with other arguments than the
    /// ones that the checks see.
    ///
    /// All or nothing: before any group runs, the gate pre-pass runs the folder hook of the host for a call that
    /// has a session, then checks the scope of each group selection, then runs `GraphQLGate.check` on each
    /// package document. The first denial is the response, with no `data`, and no group runs. A call with no viewer is
    /// a call of a model, so a field that only a person can select gives `PERSON_ONLY`. The gate reads the marks of the
    /// endpoint of each package (``GraphQLEndpoint/fieldMarks``); the `fieldMarks` of its ``GraphQLCatalogGroup`` must
    /// be equal to them. An error of the planning run, for example a package document that the composer cannot write,
    /// also refuses the whole call: no group runs, also when the other groups have no error.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. Each package
    ///     document runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of each group gets it.
    ///   - gate: The gate of the call: the checks, the child-run flag, the groups of the session and the folder hook
    ///     that the pre-pass reads. The default has none of them.
    ///   - formatting: The formatting of the JSON text, for example `.sortedKeys`. Slashes are never escaped.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
    public func execute(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, gate: ComposedGraphQLGate = ComposedGraphQLGate(),
        formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> String {
        if let limit = GraphQLDocumentLimits.refusal(
            query: query, variables: variables, operationName: operationName, rules: nameRules,
            schema: { schema })
        {
            return try limit.responseJSON()
        }
        let groups: [GraphQLCatalogGroup]
        do {
            groups = try owner.openGroups()
        } catch {
            return try Self.closedResponse(of: error, formattedWith: formatting)
        }
        let refusal = { (errors: [GraphQLError], rewrites: [NameRewrite], warnings: [ResponseWarning]) in
            try GraphQLResponse(result: GraphQLResult(errors: errors), rewrites: rewrites, warnings: warnings)
                .json(formattedWith: formatting)
        }
        // A secret value of a model is refused before the pre-pass gives the arguments to the checks of the host, and
        // before the engine can show a value in an error text.
        let rules = Self.nameRules(of: groups)
        if let secretRefusal = try ModelSecretValueCheck.refusal(
            query: query, variables: variables, operationName: operationName, viewer: viewer, schema: schema,
            rules: rules)
        {
            return try refusal([GroupPrePass.responseError(of: secretRefusal)], [], [])
        }
        let rewritten: RewrittenDocument
        do {
            rewritten = try GraphQLDocumentLimits.rewrittenQuery(
                by: DocumentRewriter(for: schema, rules: rules), from: query, variables: variables,
                operationName: operationName)
        } catch let refused as FoundationModelsExtras.GraphQLDocumentRefusal {
            // The rewrite of Extras refuses a document past its ceilings, or with a name that selects no one
            // definition, with a code of its own. No group runs.
            return try refusal([GroupPrePass.responseError(of: refused)], [], [])
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()], [], [])
        }
        guard rewritten.ties.isEmpty else {
            return try refusal(
                rewritten.codedCallerResult(from: GraphQLResult(errors: rewritten.ties)).errors, rewritten.rewrites,
                rewritten.warnings)
        }
        let document: Document
        let typenameAlias: String
        let planning: GraphQLResult
        let planningRun: GroupRunContext
        do {
            document = try GraphQLDocumentLimits.parse(trusted: rewritten.text)
            typenameAlias = PackageDocument.typenameAlias(avoidingKeysOf: document)
            planningRun = GroupRunContext(
                viewer: viewer, session: session, typenameAlias: typenameAlias, phase: .planning)
            planning = try await engineResult(of: rewritten, operationName: operationName, in: planningRun)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()], rewritten.rewrites, rewritten.warnings)
        }
        guard planning.errors.isEmpty else {
            return try refusal(
                rewritten.codedCallerResult(from: GraphQLResult(errors: planning.errors)).errors, rewritten.rewrites,
                rewritten.warnings)
        }
        if let conflict = ResponseKeyConflict.first(in: document, on: schema) {
            return try refusal([GroupPrePass.responseError(of: conflict)], rewritten.rewrites, rewritten.warnings)
        }
        let delegations: [String: GroupDelegation]
        do {
            let prePass = GroupPrePass(
                viewer: viewer, session: session, gate: gate, packageSchemas: packageSchemas)
            delegations = try await prePass.delegations(
                of: planningRun.plans(inOrderOf: planning.data?.dictionary.map { data in Array(data.keys) } ?? []))
        } catch let denial as any CodedError {
            return try refusal([GroupPrePass.responseError(of: denial)], rewritten.rewrites, rewritten.warnings)
        }
        let run = GroupRunContext(
            viewer: viewer, session: session, typenameAlias: typenameAlias, phase: .delegating(delegations))
        let engineResult: GraphQLResult
        do {
            // An answer that shows what another read gives asks the checks of the gate about that read
            // (``ReadAccess``): a session that no argument names, and the content of a file in the error of a
            // mutation.
            engineResult = try await ReadAccess.asking(gate.checks, viewer: viewer) {
                try await self.engineResult(of: rewritten, operationName: operationName, in: run)
            }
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

    /// Runs the rewritten document on the composed schema in one run context.
    ///
    /// - Parameters:
    ///   - rewritten: The document after the name rewrite, with its variables.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - run: The context of the run: the planning run or the delegating run.
    /// - Returns: The result of the GraphQL engine.
    /// - Throws: A ``GraphQLError`` of the engine, for example for a document that does not parse.
    private func engineResult(
        of rewritten: RewrittenDocument, operationName: String?, in run: GroupRunContext
    ) async throws -> GraphQLResult {
        try await graphql(
            schema: schema, request: rewritten.text, rootValue: run, context: run,
            variableValues: rewritten.variables, operationName: operationName)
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
