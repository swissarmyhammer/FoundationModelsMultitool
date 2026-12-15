// The run of a document on the composed schema (M3 of the unified namespace;
// Extras SHARED-SURFACES, "The unified namespace", parts 5 and 7; the half of
// Multitool, section 2).
//
// - The document is strict (Extras SHARED-SURFACES, "GraphQL is strict"): no
//   code rewrites it. A wrong name fails validation on the composed schema,
//   and its error gets the correction of `GraphQLNameCorrection`, with the
//   name hints of the groups.
//   One rewrite is the exception: a field that repeats the name of an earlier
//   field of its selection set with other arguments and no alias gets an
//   alias, with a warning (`RepeatedFieldAliasing`), because GraphQL would
//   keep only one of the fields and the engine does not refuse it. A
//   document short of the closers of its brackets at its end runs with them,
//   with a warning (`UnclosedBrackets`). A field of an object type with no
//   selection gets the fields of its type that give a value, with a warning
//   (`MissingSelections`). A mutation of query fields only runs as a
//   query, with a warning, and a mutation that mixes them is refused
//   (`QueryFieldsInMutation`). The item fields of a page selected on the
//   page go into its `items`, with a warning (`PageItems`). An enum value in
//   another form becomes the value of its enum (`EnumValueMatch`), and a
//   String variable in ID positions becomes an ID variable, or the reverse
//   (`VariableIDType`), and a page-size argument by another name becomes the
//   page-size argument of its field (`PageSizeArgument`), an id argument by
//   another name becomes `id` (`IDArgument`), a search argument by another
//   name becomes the search argument of its field (`SearchArgument`), and `items` on a type that is no
//   page goes into its one page field (`PageFieldItems`), each with a warning.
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
//   group selection and runs no package. The scope check (`GroupScopeCheck`)
//   checks each one. Only when nothing denies does the delegating run send the
//   documents.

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
    /// A field that repeats the name of an earlier field of its selection set, with other arguments and no alias,
    /// runs under the alias `<name>_2`, `<name>_3`… (``RepeatedFieldAliasing``), and `extensions.warnings` names
    /// each alias: GraphQL would give only one of those fields, and the engine does not refuse the document.
    ///
    /// A document that does not parse, and that parses with the closers of its open brackets at its end, runs with
    /// those closers (``UnclosedBrackets``), and `extensions.warnings` names them. A parse failure that the closers
    /// do not mend starts with the count of each bracket that does not balance.
    ///
    /// A field of an object, interface or union type with no selection of subfields gets the fields of its type that
    /// give a value (``MissingSelections``), and `extensions.warnings` names them. A mutation operation that selects
    /// only fields of the query types runs as a query, with a warning, and one that mixes them with mutation fields
    /// is refused before any group runs (``QueryFieldsInMutation``). A page selected with only the fields of its
    /// items gets them in `items { ... }` (``PageItems``). An enum value as a quoted string or in another case runs
    /// as the one value of its enum that it matches (``EnumValueMatch``), and a `String` variable that only `ID`
    /// positions read runs as an `ID` variable, or the reverse (``VariableIDType``). A page-size argument by another
    /// name, such as `limit` for `first`, runs as the one page-size argument of its field (``PageSizeArgument``), and
    /// `path` for `id` runs as `id` (``IDArgument``), and `query` for `message` runs as the one search argument of its
    /// field (``SearchArgument``). `items` on a type that is no page goes into the one page field of
    /// the type (``PageFieldItems``).
    ///
    /// The document is strict otherwise: the run does not change a name of the document or a key of a variable. A wrong name of
    /// a field, an argument or an `input` field fails validation, no group runs, and its error gives the correction
    /// of ``coded(_:groups:)``.
    ///
    /// A run after ``close()`` gives one error with the code ``ComposedGraphQLEndpointClosed/closedCode``, and no
    /// group runs.
    ///
    /// The root field `search` (``ComposedUnifiedSearch``) runs after the scope check of the group selections: its
    /// root checks refuse the whole call one time, and then the standard `search` of each search group runs at the
    /// same time, each as one call on this schema with the viewer, the session and the gate of this call
    /// (``searchOutcomes(of:in:)``).
    ///
    /// A document that the engine cannot read without a crash gets the coded refusal of ``GraphQLDocumentDoor``
    /// before the engine reads it, and no group runs.
    ///
    /// All or nothing: before any group runs, the scope check checks the scope of each group selection. The first
    /// refusal is the response, with no `data`, and no group runs. An error of the planning run, for example a package document that the composer cannot write,
    /// also refuses the whole call: no group runs, also when the other groups have no error.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    ///   - viewer: The client that makes the call, or `nil` for the agent of the session itself. Each package
    ///     document runs with it.
    ///   - session: The session of the call, or `nil`. The endpoint resolver of each group gets it.
    ///   - gate: The gate of the call: the groups of the session that the scope check reads. It has no default: the
    ///     caller states it.
    ///   - formatting: The formatting of the JSON text, for example `.sortedKeys`. Slashes are never escaped.
    /// - Returns: The response as JSON text.
    /// - Throws: An error that is not a GraphQL error, for example an error from the JSON encoder.
    public func execute(
        query: String, variables: [String: Map] = [:], operationName: String? = nil, viewer: GraphQLViewer?,
        session: String?, gate: ComposedGraphQLGate,
        formattedWith formatting: GraphQLJSONEncoder.OutputFormatting = []
    ) async throws -> String {
        let refusal = { (errors: [GraphQLError]) in
            try GraphQLResponse(result: GraphQLResult(errors: errors)).json(formattedWith: formatting)
        }
        var query = query
        var document: Document
        let mended: UnclosedBrackets.Mended?
        switch try admittedClosingBrackets(query, variables: variables, operationName: operationName) {
        case .success(let admitted):
            (document, mended) = admitted
            query = mended?.query ?? query
        case .failure(let error):
            return try refusal([error])
        }
        var rewriteWarnings: [ResponseWarning] = mended.map { mended in [mended.warning] } ?? []
        var operationName = operationName
        if let ignored = Self.ignoredOperationName(operationName, of: document) {
            operationName = nil
            rewriteWarnings.append(ignored)
        }
        // The query rewrite comes first: the selections that the others add depend on the type of the operation.
        let rewrites: [(String) -> Result<(query: String, warning: ResponseWarning), GraphQLError>?] = [
            { [schema] query in
                QueryFieldsInMutation.rewritten(query, schema: schema).map { $0.map { ($0.query, $0.warning) } }
            },
            { [schema] query in PageSizeArgument.matched(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in IDArgument.matched(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in SearchArgument.matched(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in EnumValueMatch.matched(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in VariableIDType.matched(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in PageFieldItems.wrapped(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { [schema] query in PageItems.wrapped(query, schema: schema).map { .success(($0.query, $0.warning)) } },
            { query in RepeatedFieldAliasing.aliased(query).map { .success(($0.query, $0.warning)) } },
            { [schema] query in
                MissingSelections.added(query, schema: schema).map { .success(($0.query, $0.warning)) }
            },
        ]
        for rewrite in rewrites {
            let rewritten: (query: String, warning: ResponseWarning)
            switch rewrite(query) {
            case nil:
                continue
            case .failure(let error):
                return try refusal([error])
            case .success(let outcome):
                rewritten = outcome
            }
            switch try admitted(rewritten.query, variables: variables, operationName: operationName) {
            case .success(let admitted):
                query = rewritten.query
                document = admitted
                rewriteWarnings.append(rewritten.warning)
            case .failure(let error):
                return try refusal([error])
            }
        }
        let groups: [GraphQLCatalogGroup]
        do {
            groups = try owner.openGroups()
        } catch {
            return try Self.closedResponse(of: error, formattedWith: formatting)
        }
        let request = GraphQLRequest(query: query, operationName: operationName, variables: variables)
        let typenameAlias: String
        let planning: GraphQLResult
        let planningRun: GroupRunContext
        do {
            typenameAlias = PackageDocument.typenameAlias(avoidingKeysOf: document)
            planningRun = GroupRunContext(
                owner: owner, viewer: viewer, session: session, typenameAlias: typenameAlias, phase: .planning)
            planning = try await engineResult(of: request, in: planningRun)
        } catch let error as GraphQLError {
            return try refusal([error.codedAsParseFailure()])
        }
        guard planning.errors.isEmpty else {
            return try refusal(coded(GraphQLResult(errors: planning.errors), groups: groups).errors)
        }
        let planningKeys = planning.data?.dictionary.map { data in Array(data.keys) } ?? []
        let searchRequests = planningRun.searchRequests(inOrderOf: planningKeys)
        let delegations: [String: GroupDelegation]
        do {
            let scopeCheck = GroupScopeCheck(session: session, gate: gate)
            delegations = try scopeCheck.delegations(of: planningRun.plans(inOrderOf: planningKeys))
        } catch let denial as any CodedError {
            return try refusal([GroupScopeCheck.responseError(of: denial)])
        }
        let searches: [String: UnifiedSearchOutcome]
        do {
            searches = try await searchOutcomes(
                of: searchRequests,
                in: UnifiedSearchCall(viewer: viewer, session: session, gate: gate))
        } catch {
            return try refusal([GroupScopeCheck.responseError(of: error)])
        }
        let run = GroupRunContext(
            owner: owner, viewer: viewer, session: session, typenameAlias: typenameAlias,
            phase: .delegating(delegations), searches: searches)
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
            warnings: rewriteWarnings + collected.warnings,
            notices: collected.notices,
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

    /// Admits the document of a caller through ``GraphQLDocumentDoor`` against the composed schema, before the
    /// engine parses or validates it.
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    /// - Returns: The admitted document, or the coded error of the response: the refusal of the door, or the
    ///   coded parse failure for a document that does not parse.
    /// - Throws: The error of a type that cannot give its fields.
    func admitted(
        _ query: String, variables: [String: Map], operationName: String?
    ) throws -> Result<Document, GraphQLError> {
        do {
            return .success(
                try GraphQLDocumentDoor.admit(
                    query, variables: variables, operationName: operationName, schema: schema
                ).document)
        } catch let refusal as GraphQLDocumentRefusal {
            return .failure(refusal.graphQLError)
        } catch let error as GraphQLError {
            return .failure(error.codedAsParseFailure())
        }
    }

    /// Admits the document of a caller as ``admitted(_:variables:operationName:)`` does, and admits it with the
    /// closers of its open brackets at its end when it does not parse as sent (``UnclosedBrackets``).
    ///
    /// - Parameters:
    ///   - query: The document.
    ///   - variables: The values of the variables of the document.
    ///   - operationName: The operation of the document to run, or `nil` when the document has one operation.
    /// - Returns: The admitted document with the closers that it got, or `nil` closers for a document admitted as
    ///   sent; or the coded error of the response. The parse error of a document that the closers do not mend
    ///   starts with the count of each bracket that does not balance.
    /// - Throws: The error of a type that cannot give its fields.
    /// The code of the warning of an operation name that the run left out.
    static let operationNameIgnoredWarningCode = "OPERATION_NAME_IGNORED"

    /// The warning of an operation name that names no operation of a document of one operation: the run leaves the
    /// name out and runs the one operation (default24b: 'Unknown operation named ...').
    ///
    /// - Parameters:
    ///   - operationName: The operation name of the call, or `nil`.
    ///   - document: The admitted document.
    /// - Returns: The warning, or `nil` when the call gives no name, the name names an operation, or the document has
    ///   more than one operation.
    static func ignoredOperationName(_ operationName: String?, of document: Document) -> ResponseWarning? {
        let operations = document.definitions.compactMap { definition in definition as? OperationDefinition }
        guard let operationName, operations.count == 1, operations[0].name?.value != operationName else {
            return nil
        }
        let named = operations[0].name.map { name in "is named \(name.value)" } ?? "has no name"
        return ResponseWarning(
            message: "The operation name \(operationName) names no operation of the document, so the run left it out "
                + "and ran the one operation of the document, which \(named). Give no operationName for a document of "
                + "one operation.",
            code: operationNameIgnoredWarningCode)
    }

    func admittedClosingBrackets(
        _ query: String, variables: [String: Map], operationName: String?
    ) throws -> Result<(Document, UnclosedBrackets.Mended?), GraphQLError> {
        let parseError: GraphQLError
        do {
            return .success(
                (
                    try GraphQLDocumentDoor.admit(
                        query, variables: variables, operationName: operationName, schema: schema
                    ).document, nil
                ))
        } catch let refusal as GraphQLDocumentRefusal {
            return .failure(refusal.graphQLError)
        } catch let error as GraphQLError {
            parseError = error
        }
        if let candidate = UnclosedBrackets.candidate(query),
            case .success(let document) = try admitted(
                candidate.query, variables: variables, operationName: operationName)
        {
            return .success((document, candidate))
        }
        return .failure(
            UnclosedBrackets.parseFailure(message: parseError.message, of: query) ?? parseError.codedAsParseFailure())
    }
}
