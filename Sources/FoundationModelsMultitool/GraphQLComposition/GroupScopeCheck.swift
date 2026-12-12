// The scope check of a call on the composed schema (M3b of the unified
// namespace; the half of Multitool, sections 4 and 5).
//
// It reads the plan of each group selection, in the order of the document,
// and gives the first denial of two steps, in this order:
// 1. the folder hook of the host, for every call that has a session: for each
//    group that the call selects or that `search` can search;
// 2. the scope of each selection (`UNKNOWN_GROUP`, `SESSION_REQUIRED`).
// The folder comes first, because each later denial tells about the session:
// the groups that it has. So the hook also runs for a call that selects only
// `server` groups, or no group.
// Only a call with no denial gets the delegations that the run sends, so a
// denial in any group means that no group runs. The check does not read the
// fields of a package document: a rule of the host sees the whole call as one
// event of the session.

import FoundationModelsExtras
import GraphQL

/// The scope check of one call on the composed schema.
struct GroupScopeCheck {
    /// The client that makes the call, or `nil` for the agent of the session itself (a model).
    let viewer: GraphQLViewer?

    /// The session of the call, or `nil`.
    let session: String?

    /// The gate of the call.
    let gate: ComposedGraphQLGate

    /// Checks each group selection of a call, and gives what the run sends for each one.
    ///
    /// - Parameters:
    ///   - plans: The plan of each group selection, in the order of the document.
    ///   - searchGroups: The groups that the root field `search` of the call can search: each search group of the
    ///     schema when the document selects `search`, else none. The folder hook runs for each one, also for one
    ///     that the call does not search, so the choice tells nothing of the session.
    /// - Returns: The delegation of each selection, by the response key of its group.
    /// - Throws: The first denial: a ``GraphQLFieldDenial`` of the folder hook, or a ``ComposedGraphQLRefusal`` of the
    ///   scope of a group.
    func delegations(
        of plans: [GroupSelectionPlan], searching searchGroups: [UnifiedSearchGroup]
    ) async throws -> [String: GroupDelegation] {
        if let denial = await folderDenial(of: plans.map(\.group.name) + searchGroups.map(\.name)) {
            throw denial
        }
        try plans.forEach(checkScope(of:))
        return Dictionary(plans.map { plan in (plan.responseKey, delegation(of: plan)) }) { first, _ in first }
    }

    /// Gives the error of a denial of the check for the response, with the code of the denial in
    /// `extensions.code`.
    ///
    /// - Parameter denial: The denial that ``delegations(of:searching:)`` throws.
    /// - Returns: The error.
    static func responseError(of denial: any CodedError) -> GraphQLError {
        GraphQLError(message: denial.message, originalError: denial).codedAsResultError()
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
            .package(document, plan.group.endpoint(session), noticePath: plan.noticePath)
        } ?? .empty
    }

    /// Runs the folder hook of the host for a call that has a session, one time for each group of the call, in their
    /// order. A call that selects no group, for example a call of `__typename` only, asks it one time for the
    /// endpoint (``ComposedGraphQLEndpoint/oneEndpointName``), so no call with a session goes past it.
    ///
    /// - Parameter groups: The names of the groups of the call: the selected groups in the order of the document, then
    ///   the groups that `search` can search. A name can occur more than one time.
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
