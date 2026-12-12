// The scope check of a call on the composed schema (M3b of the unified
// namespace; the half of Multitool, sections 4 and 5).
//
// It reads the plan of each group selection, in the order of the document,
// and gives the first refusal of the scope of a selection (`UNKNOWN_GROUP`,
// `SESSION_REQUIRED`).
// Only a call with no refusal gets the delegations that the run sends, so a
// denial in any group means that no group runs. The check does not read the
// fields of a package document: a rule of the host sees the whole call as one
// event of the session.

import FoundationModelsExtras
import GraphQL

/// The scope check of one call on the composed schema.
struct GroupScopeCheck {
    /// The session of the call, or `nil`.
    let session: String?

    /// The gate of the call.
    let gate: ComposedGraphQLGate

    /// Checks each group selection of a call, and gives what the run sends for each one.
    ///
    /// - Parameter plans: The plan of each group selection, in the order of the document.
    /// - Returns: The delegation of each selection, by the response key of its group.
    /// - Throws: The first ``ComposedGraphQLRefusal`` of the scope of a group.
    func delegations(of plans: [GroupSelectionPlan]) throws -> [String: GroupDelegation] {
        try plans.forEach(checkScope(of:))
        return Dictionary(plans.map { plan in (plan.responseKey, delegation(of: plan)) }) { first, _ in first }
    }

    /// Gives the error of a denial of the check for the response, with the code of the denial in
    /// `extensions.code`.
    ///
    /// - Parameter denial: The denial that ``delegations(of:)`` throws.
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
}
