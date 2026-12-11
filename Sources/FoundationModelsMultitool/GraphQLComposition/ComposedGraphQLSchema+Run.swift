// The run of a document on the composed schema (M3 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", parts 5 and 7; the half of
// Multitool, section 2).
//
// - The document is strict (Extras SHARED-SURFACES, "GraphQL is strict"): no
//   code rewrites it. A wrong name fails validation on the composed schema,
//   and its error gets the correction of `GraphQLNameCorrection`, with the
//   name hints of the groups.
// - Introspection runs on the composed schema only.
// - Each group selection runs as ONE package document. In a mutation, the
//   root fields of the composed document run in series, and the fields of one
//   package document run in series too, so the writes of distinct response
//   keys run in the order of the document. Two selections with ONE response
//   key merge into one field, as GraphQL merges them, and so into one
//   package document.
// - A feed `<group>Changed` or `<group><Feed>` runs as ONE package
//   subscription, whose one root field has the name of the composed field.
// - The root field `search` of the unified search fans out to the standard
//   `search` of each search group, after the pre-pass
//   (`ComposedGraphQLSchema+Search.swift`).
// - All or nothing (M3b): a planning run writes the package document of each
//   group selection and runs no package. The gate pre-pass (`GroupPrePass`)
//   checks each one. Only when nothing denies does the delegating run send the
//   checked documents, and it does not run the gate again.

import FoundationModelsExtras
import GraphQL

extension ComposedGraphQLSchema {
    /// Gives each error of a run on the composed schema with its code, and with the two-part error of a wrong name
    /// when the error states one: `GRAPHQL_VALIDATION_FAILED`, a message for a person, and the correction in
    /// `extensions.correction`, which names the near real names, the real name of a name hint of a group, and the
    /// list of the real names (`GraphQLNameCorrection.coded(_:in:hints:)`). The `data` does not change.
    ///
    /// - Parameters:
    ///   - result: The result of the GraphQL engine on the composed schema.
    ///   - groups: The groups of the call, whose name hints the correction reads
    ///     (`GraphQLCatalogGroup.composedNameHints(of:)`).
    /// - Returns: The result with coded errors.
    func coded(_ result: GraphQLResult, groups: [GraphQLCatalogGroup]) -> GraphQLResult {
        GraphQLNameCorrection.coded(result, in: schema, hints: GraphQLCatalogGroup.composedNameHints(of: groups))
    }

    /// Runs one query or mutation document on the composed schema.
    ///
    /// The response follows the GraphQL specification, as the response of a package endpoint does. Each error of a
    /// package has its path under its group, and keeps its `extensions`. The response has the warnings of each
    /// package in `extensions.warnings`, each message after "In the group `<group>`: ". It has the notices of each
    /// package for the person (``PersonNotice``) in `extensions.notice`, in the order of the document, each with the
    /// path of its selection (``GroupSelectionPlan/noticePath``): the field path, for example `mutation.notes.trash`,
    /// for a selection with one field of its group, and else the group path, for example `mutation.notes`; the
    /// composer posts no notice to the sink of the
    /// host, because the resolver of the package posted it at the change. Each other `extensions` key
    /// of a package is under `extensions.groups.<response key>.<key>`, with the response key of its group selection.
    ///
    /// The document is strict: the run does not change a name of the document or a key of a variable. A wrong name of
    /// a field, an argument or an `input` field fails validation, no group runs, and its error gives the correction
    /// of ``coded(_:groups:)``.
    ///
    /// A run after ``close()`` gives one error with the code ``ComposedGraphQLEndpointClosed/closedCode``, and no
    /// group runs.
    ///
    /// The root field `search` (``ComposedUnifiedSearch``) runs after the gate pre-pass of the group selections: its
    /// root checks refuse the whole call one time, and then the standard `search` of each search group runs at the
    /// same time, each as one call on this schema with the viewer, the session and the gate of this call
    /// (``searchOutcomes(of:in:)``).
    ///
    /// A document or a variable value over a limit of the package (at most 15,000 tokens with the comments,
    /// selection sets at most 30 deep, values at most 10 deep) gets `DOCUMENT_LIMIT` before any parse, and no group
    /// runs.
    ///
    /// A call with no viewer or with an `.external` viewer whose document or variables give a secret value gets
    /// `SECRET_VALUE_REFUSED` first (``ModelSecretValueCheck``): before the parse, the pre-pass and the checks of the
    /// host, so no error text and no check holds the value.
    ///
    /// A document in which a name selects no one definition (``GraphQLDocumentLimits/nameRefusal(of:)``) gets
    /// `GRAPHQL_VALIDATION_FAILED` before the engine validates it, and no group runs.
    ///
    /// A document whose response key has two meanings (``ResponseKeyConflict``) gets `GRAPHQL_VALIDATION_FAILED`,
    /// and no group runs and no check of the host sees it: the engine would run it with other arguments than the
    /// ones that the checks see.
    ///
    /// All or nothing: before any group runs, the gate pre-pass runs the folder hook of the host for a call that has a
    /// session, then checks the scope of each group selection, then runs `GraphQLGate.check` on each package document.
    /// The first denial is the response, with no `data`, and no group runs. A call with no viewer is a call of a model,
    /// so a field that only a person can select gives `PERSON_ONLY`. The gate reads the marks of the endpoint of each
    /// package (``GraphQLEndpoint/fieldMarks``); the `fieldMarks` of its ``GraphQLCatalogGroup`` must be equal to
    /// them. An error of the planning run, for example a package document that the composer cannot write, also refuses
    /// the whole call: no group runs, also when the other groups have no error.
    ///
    /// An answer of the run can show what another read gives (``ReadAccess``), only when each check of the gate allows
    /// that read: the title and the folder of a session that no argument names, for example a match of an ambiguous
    /// reference (``SessionShowAccess``), and the content of a file in the error of a mutation (``FileReadAccess``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. Each package
    ///     document runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of each group gets it.
    ///   - gate: The gate of the call: the checks, the child-run flag, the groups of the session and the folder hook
    ///     that the pre-pass reads. It has no default: the caller states it.
    ///   - formatting: The formatting of the JSON text, for example `.sortedKeys`. Slashes are never escaped.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
    public func execute(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, gate: ComposedGraphQLGate,
        formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> String {
        try await ReadAccess.asking(gate.checks, viewer: viewer) {
            try await executeAsking(
                query: query, variables: variables, operationName: operationName, viewer: viewer, session: session,
                gate: gate, formattedWith: formatting)
        }
    }

    /// Runs one document as ``execute(query:variables:operationName:viewer:session:gate:formattedWith:)`` does,
    /// inside the questions that it bound. The search of a group of the root field `search` is a run of this form:
    /// it is inside the questions of its call, so a second binding would ask each check two times.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil`.
    ///   - viewer: The client of the call, or `nil`.
    ///   - session: The session of the call, or `nil`.
    ///   - gate: The gate of the call.
    ///   - formatting: The formatting of the JSON text.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error.
    func executeAsking(
        query: String, variables: [String: Map], operationName: String?, viewer: GraphQLViewer?, session: String?,
        gate: ComposedGraphQLGate, formattedWith formatting: GraphQLJSONEncoder.OutputFormatting
    ) async throws -> String {
        if let limit = GraphQLDocumentLimits.refusal(query: query, variables: variables, schema: { schema }) {
            return try limit.responseJSON()
        }
        let groups: [GraphQLCatalogGroup]
        do {
            groups = try owner.openGroups()
        } catch {
            return try Self.closedResponse(of: error, formattedWith: formatting)
        }
        let refusal = { (errors: [GraphQLError]) in
            try GraphQLResponse(result: GraphQLResult(errors: errors)).json(formattedWith: formatting)
        }
        if let secretRefusal = ModelSecretValueCheck.refusal(query: query, variables: variables, viewer: viewer) {
            return try refusal([GroupPrePass.responseError(of: secretRefusal)])
        }
        let request = GraphQLRequest(query: query, operationName: operationName, variables: variables)
        let document: Document
        let typenameAlias: String
        let planning: GraphQLResult
        let planningRun: GroupRunContext
        do {
            document = try GraphQLDocumentLimits.parse(query)
            if let nameRefusal = GraphQLDocumentLimits.nameRefusal(of: document) {
                return try refusal([GroupPrePass.responseError(of: nameRefusal)])
            }
            typenameAlias = PackageDocument.typenameAlias(avoidingKeysOf: document)
            planningRun = GroupRunContext(
                viewer: viewer, session: session, typenameAlias: typenameAlias, phase: .planning)
            planning = try await engineResult(of: request, in: planningRun)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()])
        }
        guard planning.errors.isEmpty else {
            return try refusal(coded(GraphQLResult(errors: planning.errors), groups: groups).errors)
        }
        if let conflict = ResponseKeyConflict.first(in: document, on: schema) {
            return try refusal([GroupPrePass.responseError(of: conflict)])
        }
        let planningKeys = planning.data?.dictionary.map { data in Array(data.keys) } ?? []
        let searchRequests = planningRun.searchRequests(inOrderOf: planningKeys)
        let delegations: [String: GroupDelegation]
        do {
            let prePass = GroupPrePass(
                viewer: viewer, session: session, gate: gate, gateSchemas: gateSchemas, packageSchemas: packageSchemas)
            delegations = try await prePass.delegations(
                of: planningRun.plans(inOrderOf: planningKeys),
                searching: searchRequests.isEmpty ? [] : unifiedSearch.groups)
        } catch let denial as any CodedError {
            return try refusal([GroupPrePass.responseError(of: denial)])
        }
        let searches: [String: UnifiedSearchOutcome]
        do {
            searches = try await searchOutcomes(
                of: searchRequests,
                in: UnifiedSearchCall(viewer: viewer, session: session, gate: gate))
        } catch {
            return try refusal([GroupPrePass.responseError(of: error)])
        }
        let run = GroupRunContext(
            viewer: viewer, session: session, typenameAlias: typenameAlias, phase: .delegating(delegations),
            searches: searches)
        let engineResult: GraphQLResult
        do {
            engineResult = try await self.engineResult(of: request, in: run)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()])
        }
        let collected = run.collected(inOrderOf: engineResult.data?.dictionary.map { data in Array(data.keys) } ?? [])
        let result = coded(
            GraphQLResult(
                data: engineResult.data,
                errors: engineResult.errors.filter { error in !Self.isRepeat(error, of: collected.errors) }),
            groups: groups)
        return try GraphQLResponse(
            result: GraphQLResult(data: result.data, errors: collected.errors + result.errors),
            warnings: collected.warnings, notices: collected.notices,
            extensions: PackageResponse.groupsExtension(of: collected.extensions)
        ).json(formattedWith: formatting)
    }

    /// Runs the document of the caller on the composed schema in one run context.
    ///
    /// - Parameters:
    ///   - request: The document of the caller, with its variables and the name of its operation.
    ///   - run: The context of the run: the planning run or the delegating run.
    /// - Returns: The result of the GraphQL engine.
    /// - Throws: A ``GraphQLError`` of the engine, for example for a document that does not parse.
    private func engineResult(of request: GraphQLRequest, in run: GroupRunContext) async throws -> GraphQLResult {
        try await graphql(
            schema: schema, request: request.query, rootValue: run, context: run,
            variableValues: request.variables, operationName: request.operationName)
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
