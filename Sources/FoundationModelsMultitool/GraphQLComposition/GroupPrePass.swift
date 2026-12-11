// The gate pre-pass of a call on the composed schema (M3b of the unified
// namespace; the half of Multitool, sections 4 and 5).
//
// It reads the plan of each group selection, in the order of the document,
// and gives the first denial of three steps, in this order:
// 1. the folder hook of the host, for every call that has a session: for each
//    group that the call selects;
// 2. the scope of each selection (`UNKNOWN_GROUP`, `SESSION_REQUIRED`);
// 3. `GraphQLGate.check` on each package document: the caller, then the
//    rules.
// The folder comes first, because each later denial tells about the session:
// the groups that it has, and the rules that it has. So the hook also runs
// for a call that selects only `server` groups, or no group: no rule of a
// session is read before it.
// Only a call with no denial gets the delegations that the run sends, so a
// denial in any group means that no group runs.

import FoundationModelsExtras
import GraphQL

/// The gate pre-pass of one call on the composed schema.
struct GroupPrePass {
    /// The client that makes the call, or `nil` for the agent of the session itself (a model).
    let viewer: GraphQLViewer?

    /// The session of the call, or `nil`.
    let session: String?

    /// The gate of the call.
    let gate: ComposedGraphQLGate

    /// The schema of the package of each group (``ComposedGraphQLSchema/packageSchemas``).
    let packageSchemas: [String: GraphQLSchema]

    /// Checks each group selection of a call, and gives what the run sends for each one.
    ///
    /// The pre-pass calls the endpoint resolver of a group one time for each selection that has a package
    /// document, and the run sends the document to that same endpoint.
    ///
    /// - Parameter plans: The plan of each group selection, in the order of the document.
    /// - Returns: The delegation of each selection, by the response key of its group.
    /// - Throws: The first denial: a ``GraphQLFieldDenial`` of the folder hook, a ``ComposedGraphQLRefusal`` of the
    ///   scope of a group, or a ``GraphQLFieldDenial`` of the gate of a package document; the error of
    ///   ``gatedEndpoint(_:of:)``.
    func delegations(of plans: [GroupSelectionPlan]) async throws -> [String: GroupDelegation] {
        if let denial = await folderDenial(of: plans.map(\.group.name)) {
            throw denial
        }
        try plans.forEach(checkScope(of:))
        let delegations = plans.map { plan in (plan, delegation(of: plan)) }
        for (plan, delegation) in delegations {
            if case .package(let document, let endpoint, let reads) = delegation,
                let denial = await gateDenial(
                    of: document, on: endpoint, gatedBy: try gatedEndpoint(endpoint, of: plan), in: plan, reads: reads)
            {
                throw denial
            }
        }
        return Dictionary(delegations.map { plan, delegation in (plan.responseKey, delegation) }) { first, _ in first }
    }

    /// Gives the error of a denial of the pre-pass for the response, with the code of the denial in
    /// `extensions.code`.
    ///
    /// - Parameter denial: The denial that ``delegations(of:)`` throws.
    /// - Returns: The error.
    static func responseError(of denial: any CodedError) -> GraphQLError {
        GraphQLError(message: denial.message, originalError: denial).codedAsResultError()
    }

    /// Gives the endpoint whose marks the gate reads for one group selection: the endpoint of the package, and for a
    /// mutation, with the marks of the objects that the mutations return (``MutationReturnReads``).
    ///
    /// - Parameters:
    ///   - endpoint: The endpoint of the package.
    ///   - plan: The plan of the selection.
    /// - Returns: The endpoint for the gate.
    /// - Throws: `INTERNAL` for a mutation of a group with no package schema in ``packageSchemas``: the gate fails
    ///   closed. That is a fault of the code: it is logged, and a debug build stops. The error of a type whose fields
    ///   do not build.
    private func gatedEndpoint(
        _ endpoint: any GraphQLEndpoint, of plan: GroupSelectionPlan
    ) throws -> any GraphQLEndpoint {
        guard plan.operation == .mutation else {
            return endpoint
        }
        guard let schema = packageSchemas[plan.group.name] else {
            let message = "The composed schema has no package schema of the group \(plan.group.name)."
            MultitoolTelemetry.logger.error("\(message)")
            assertionFailure(message)
            throw GraphQLToolkitError.internalFailure(detail: message)
        }
        return try MutationReturnReads.gating(endpoint, of: plan.group.name, schema: schema)
    }

    /// Checks the scope of one group selection.
    ///
    /// - Parameter plan: The plan of the selection.
    /// - Throws: ``ComposedGraphQLRefusal/unknownGroup(group:sessionGroups:)`` for a group that the session does not
    ///   have, and ``ComposedGraphQLRefusal/sessionRequired(groupPath:)`` for a `sessionFolder` group with no session.
    private func checkScope(of plan: GroupSelectionPlan) throws(ComposedGraphQLRefusal) {
        if let sessionGroups = gate.sessionGroups, !sessionGroups.contains(plan.group.name) {
            throw .unknownGroup(group: plan.group.name, sessionGroups: sessionGroups)
        }
        if plan.group.scope == .sessionFolder, session == nil {
            throw .sessionRequired(groupPath: plan.groupPath)
        }
    }

    /// Gives what the run sends for one group selection: its package document and the endpoint of its group for the
    /// session of the call, or nothing when the selection asks nothing of the package.
    ///
    /// - Parameter plan: The plan of the selection.
    /// - Returns: The delegation.
    private func delegation(of plan: GroupSelectionPlan) -> GroupDelegation {
        plan.document.map { document in
            .package(document, plan.group.endpoint(session), reads: gate.checks.isEmpty ? nil : ReadQuestions())
        } ?? .empty
    }

    /// Runs `GraphQLGate.check` on one package document, with the viewer, the checks and the child-run flag of the
    /// call, and the group path of each root field of the document, for example `mutation.notes.trash`.
    ///
    /// Each check gets the work of a nested field with only the ids that the document proves
    /// (``NestedFieldProof``): the gate gives a nested field the arguments of its root field, and an id there can
    /// name another item than the one that the nested field reads.
    ///
    /// The gate reads the marks of the endpoint (``GraphQLEndpoint/fieldMarks``), not the `fieldMarks` of the group.
    /// A group must give the same marks as the endpoint of its package. For a mutation, the gate reads the marks of
    /// `gatedBy`, which has the reads of the objects that the mutations return too.
    ///
    /// A document that the gate cannot judge is denied before the gate reads it (``GraphQLGateVerdictCheck``),
    /// because the gate gives no denial for it.
    ///
    /// - Parameters:
    ///   - document: The package document.
    ///   - endpoint: The endpoint of the package, which the run sends the document to.
    ///   - gatedBy: The endpoint whose marks the gate reads (``gatedEndpoint(_:of:)``).
    ///   - plan: The plan of the group selection.
    ///   - reads: Gets the second question of each check that allows a field, or `nil` when the gate has no check.
    /// - Returns: The denial, or `nil` when the document can run.
    private func gateDenial(
        of document: PackageDocument, on endpoint: any GraphQLEndpoint, gatedBy: any GraphQLEndpoint,
        in plan: GroupSelectionPlan, reads: ReadQuestions?
    ) async -> GraphQLFieldDenial? {
        if let refusal = GraphQLDocumentLimits.refusal(
            query: document.text, variables: document.variables, operationName: nil, on: gatedBy)
        {
            return GraphQLFieldDenial(
                code: refusal.code, message: "\(refusal.message) \(refusal.correction ?? "")")
        }
        // The gate applies no default of a variable, which the run applies: the checks get the values with them.
        let values =
            (try? GraphQLDocumentLimits.parse(trusted: document.text)).map { parsed in
                TouchedPaths.withDefaults(document.variables, of: parsed, operationName: nil)
            } ?? document.variables
        return await GraphQLGate.check(
            query: document.text, variables: values, operationName: nil, endpoint: gatedBy,
            viewer: viewer, checks: checks(of: document, on: endpoint, in: plan, reads: reads),
            groupPaths: plan.fieldPaths,
            isChildRun: gate.isChildRun)
    }

    /// Gives the checks of the call for one package document: each check of the gate, behind the proof of the ids
    /// of the document. A group with no package schema proves no id, and gets no second question, so a read of its
    /// files is refused. For a group whose endpoint can take a secret value, each check gets the arguments with no
    /// secret value (``SecretFreeArgumentsCheck``), also in the second question: a call of a device of the user can
    /// give one.
    ///
    /// - Parameters:
    ///   - document: The package document.
    ///   - endpoint: The endpoint of the package.
    ///   - plan: The plan of the group selection.
    ///   - reads: Gets the second question of each check that allows a field, or `nil` when the gate has no check.
    /// - Returns: The checks.
    private func checks(
        of document: PackageDocument, on endpoint: any GraphQLEndpoint, in plan: GroupSelectionPlan,
        reads: ReadQuestions?
    ) -> [any GraphQLFieldCheck] {
        // A check of a field of a file group gets the files that the field touches, before it runs.
        let hostChecks = endpoint.declaringTouchedPaths(
            ModelSecretValueCheck.takesSecretValue(endpoint)
                ? gate.checks.map { check in SecretFreeArgumentsCheck(hostCheck: check) }
                : gate.checks)
        guard let reads, let packageSchema = packageSchemas[plan.group.name] else {
            return hostChecks
        }
        let proof = NestedFieldProof(document: document.text, schema: packageSchema, fieldPaths: plan.fieldPaths)
        return hostChecks.map { check in ProvenArgumentsCheck(hostCheck: check, proof: proof, reads: reads) }
    }

    /// Runs the folder hook of the host for a call that has a session, one time for each group of the call, in their
    /// order. A call that selects no group, for example a call of `__typename` only, asks it one time for the
    /// endpoint (``ComposedGraphQLEndpoint/oneEndpointName``), so no call with a session goes past it.
    ///
    /// - Parameter groups: The names of the groups of the call: the selected groups in the order of the document.
    ///   A name can occur more than one time.
    /// - Returns: The first denial, or `nil` when no hook denies, when the gate has no hook, or when the call has no
    ///   session (then the scope check refuses each `sessionFolder` group of the call).
    private func folderDenial(of groups: [String]) async -> GraphQLFieldDenial? {
        guard let folderCheck = gate.folderCheck, let session else {
            return nil
        }
        let asked = groups.isEmpty ? [ComposedGraphQLEndpoint.oneEndpointName] : groups
        for (index, group) in asked.enumerated() where !asked[..<index].contains(group) {
            if let denial = await folderCheck.checkFolder(group: group, session: session, viewer: viewer) {
                return denial
            }
        }
        return nil
    }
}
